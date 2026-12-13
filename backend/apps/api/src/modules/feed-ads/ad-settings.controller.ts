import { BadRequestException, Body, ConflictException, Controller, Get, Post, UseGuards } from '@nestjs/common';
import { AdminGuard } from '../auth/admin.guard';
import { JwtAuthGuard } from '../auth/jwt-auth.guard';
import { CurrentUser } from '../auth/current-user.decorator';
import { AuthenticatedUser } from '../auth/auth.types';
import { PrismaService } from '../prisma/prisma.service';
import { RedisService } from '../redis/redis.service';
import { change, publicSettings, settings } from './ad-settings';

type Revision = {version: number; config: unknown; created: Date | null};
const key = 'advertising:public:v2';

@Controller()
export class AdSettingsController {
  constructor(private db: PrismaService, private redis: RedisService) {}

  private async latest(): Promise<Revision> {
    const [row] = await this.db.$queryRaw<Revision[]>
      `SELECT version, config, created FROM ad_revisions ORDER BY version DESC LIMIT 1`;
    return row ?? {version: 0, config: settings.parse({}), created: null};
  }

  @Get('advertising/config')
  async read() {
    const cached = await this.redis.get(key).catch(() => null);
    if (cached) return JSON.parse(cached);
    const row = await this.latest();
    const config = publicSettings(row.config, process.env.ADS_PRODUCTION === 'true');
    const slides = config.house && (config.carouselEnabled || config.rotate || config.slides.some(s => s !== 'house'))
      ? await this.db.$queryRaw<{id:string; url:string|null}[]>`
        SELECT a.id, a.campaign, a.title, a.image_url, a.target_url, a.is_active, a.created_at, a.expires_at, v.url FROM feed_ads a LEFT JOIN ad_videos v ON v.cover=a.image_url
        WHERE a.is_active AND (a.activated_at IS NULL OR a.activated_at<=now()) AND (a.expires_at IS NULL OR a.expires_at > now())
        ORDER BY coalesce((a.campaign->>'order')::int,0), a.activated_at, a.created_at, a.id` : [];
    const result = {version:row.version, config, slides};
    await this.redis.setWithTtl(key, JSON.stringify(result), 10).catch(() => {});
    return result;
  }

  @UseGuards(JwtAuthGuard, AdminGuard)
  @Get(['admin/advertising', 'admin/feed-ads/settings'])
  async admin() {
    const row = await this.latest();
    const [feed, top] = await Promise.all([
      this.db.feedAd.aggregate({_sum: {clickCount: true, impressionCount: true}}),
      this.db.topBanner.aggregate({_sum: {clickCount: true, impressionCount: true}}),
    ]);
    const totals = (item: typeof feed) => ({
      clicks: Number(item._sum.clickCount ?? 0), views: Number(item._sum.impressionCount ?? 0),
    });
    return {...row, config: settings.parse(row.config), feed: totals(feed), top: totals(top),
      production: process.env.ADS_PRODUCTION === 'true',
      tokenConfigured: !!process.env.YANDEX_ADS_OAUTH?.trim()};
  }

  @UseGuards(JwtAuthGuard, AdminGuard)
  @Post(['admin/advertising', 'admin/feed-ads/settings'])
  async save(@CurrentUser() user: AuthenticatedUser, @Body() input: unknown) {
    const parsed = change.safeParse(input);
    if (!parsed.success) throw new BadRequestException('Некорректные настройки рекламы');
    const {version, config, confirmReview} = parsed.data;
    const current = await this.latest();
    if (version !== current.version) throw new ConflictException();
    const old = settings.parse(current.config);
    const sameUnits = JSON.stringify([old.ios, old.android]) === JSON.stringify([config.ios, config.android]);
    config.reviewedAt = confirmReview ? new Date().toISOString() : sameUnits ? old.reviewedAt : null;
    const count = await this.db.$executeRaw`
      INSERT INTO ad_revisions(version, actor, config)
      VALUES (${version+1}, ${user.userId}::uuid, ${JSON.stringify(config)}::jsonb)
      ON CONFLICT DO NOTHING`;
    if (!count) throw new ConflictException();
    await this.redis.del(key).catch(() => {});
    return {version: version+1, config};
  }
}
