import { BadRequestException, Body, Controller, Get, OnModuleDestroy, OnModuleInit, Post, Query, Req, UseGuards } from '@nestjs/common';
import { createHash } from 'node:crypto';
import { z } from 'zod';
import { PrismaService } from '../prisma/prisma.service';
import { RedisService } from '../redis/redis.service';
import { RateLimitService } from '../rate-limit/rate-limit.service';
import { JwtAuthGuard } from '../auth/jwt-auth.guard';
import { AdminGuard } from '../auth/admin.guard';

const date = z.string().regex(/^\d{4}-\d\d-\d\d$/).refine(s =>
  Number.isFinite(Date.parse(s)) && new Date(s).toISOString().startsWith(s));
const day = (ago = 0) => new Date(Date.now()+10800000-ago*86400000).toISOString().slice(0,10);
const events = z.object({
  platform: z.enum(['ios','android']),
  items: z.array(z.object({
    id:z.string().uuid(), unit:z.string().uuid(),
    kind:z.enum(['shows','clicks','starts','completions']),
  }).strict()).min(1).max(10),
}).strict();

const measure = z.number().finite().nonnegative().nullable().optional();
export const report = z.object({data:z.object({
  is_last_page:z.literal(true),
  points:z.array(z.object({
    dimensions:z.object({date:z.tuple([date])}),
    measures:z.tuple([z.object({shows:measure,hits:measure,hits_render:measure,
      clicks:measure,fillrate:measure,partner_wo_nds:measure})]),
  })).max(8),
})});

const stateKey = 'ads:sync:status';
@Controller()
export class AdMetrics implements OnModuleInit, OnModuleDestroy {
  constructor(private db:PrismaService, private redis:RedisService, private rate:RateLimitService) {}
  private timer?:NodeJS.Timeout;
  onModuleInit(){
    this.timer=setInterval(()=>void this.maintain().catch(()=>{}),45*60000);
    this.timer.unref();
  }
  onModuleDestroy(){clearInterval(this.timer);}
  private async maintain(){
    await this.db.$executeRaw`DELETE FROM ad_receipts WHERE id IN
      (SELECT id FROM ad_receipts WHERE created < now()-interval '2 days' ORDER BY created LIMIT 20000)`;
    if(process.env.YANDEX_ADS_OAUTH) await this.sync();
  }

  @Post('advertising/events')
  async record(@Req() req:{ip:string},@Body() body:unknown){
    const parsed=events.safeParse(body);
    if(!parsed.success) throw new BadRequestException();
    const ip=createHash('sha256').update(req.ip || 'unknown').digest('hex');
    await this.rate.consumeOrThrow('ads:batch:'+ip,{limit:30,windowMs:60000});
    const {items,platform}=parsed.data;
    const today=day();
    await this.db.$transaction(async tx=>{
      for(const {id,unit,kind} of [...items].sort((a,b)=>a.unit.localeCompare(b.unit)||a.id.localeCompare(b.id))){
        const accepted=await tx.$executeRaw`INSERT INTO ad_receipts(id)
          SELECT ${id}::uuid FROM feed_ads WHERE id=${unit}::uuid AND is_active AND (activated_at IS NULL OR activated_at<=now())
            AND (expires_at IS NULL OR expires_at>now()) ON CONFLICT DO NOTHING`;
        if(!accepted)continue;
        if(kind==='shows'||kind==='clicks'){
          await tx.feedAd.update({where:{id:unit},data:kind==='shows'
            ?{impressionCount:{increment:1}}:{clickCount:{increment:1}}});
        }
        await tx.$executeRaw`INSERT INTO ad_daily(day,source,placement,platform,unit,metrics)
          VALUES(${today}::date,'atta','carousel',${platform},${unit},jsonb_build_object(${kind}::text,1))
          ON CONFLICT(day,source,placement,platform,unit) DO UPDATE SET
          metrics=ad_daily.metrics || jsonb_build_object(${kind}::text,
            coalesce((ad_daily.metrics->>${kind}::text)::int,0)+1),updated=now()`;
      }
    });
    return {ok:true};
  }

  @UseGuards(JwtAuthGuard,AdminGuard)
  @Get('admin/advertising/report')
  async read(@Query('from') from=day(6),@Query('to') to=day()){
    if(!date.safeParse(from).success||!date.safeParse(to).success||from>to)throw new BadRequestException();
    const rows=await this.db.$queryRaw`SELECT day::text, source, placement, platform, unit, metrics
      FROM ad_daily WHERE day BETWEEN ${from}::date AND ${to}::date
      ORDER BY day DESC,source,placement,platform,unit LIMIT 2001`;
    const [last]=await this.db.$queryRaw<{time:Date|null}[]>`SELECT max(updated) AS time FROM ad_daily WHERE source='yandex'`;
    return {rows,from,to,last:last.time,status:await this.redis.get(stateKey).catch(()=>null)};
  }

  @UseGuards(JwtAuthGuard,AdminGuard)
  @Post('admin/advertising/sync')
  async sync(){
    const token=process.env.YANDEX_ADS_OAUTH?.trim();
    const page=process.env.YANDEX_ADS_PAGE_ID?.trim();
    if(!token||!page||!/^\d{1,15}$/.test(page))return {status:'Не настроено'};
    if(await this.redis.setNxWithTtl('ads:sync:lock','1',60)!=='OK')
      return {status:'Повторите через минуту'};
    let status='Ошибка получения отчёта';
    try{
      const url=new URL('https://partner.yandex.ru/api/statistics2/get.json');
      const q=url.searchParams;
      q.set('lang','ru');
      q.set('currency','RUB');
      q.set('dimension_field','date|day');
      q.set('filter',JSON.stringify(['page_id','=',page]));
      q.append('period',day(6));
      q.append('period',day());
      for(const field of ['shows','hits','hits_render','fillrate','clicks','partner_wo_nds'])q.append('field',field);
      const response=await fetch(url,{headers:{Authorization:'OAuth '+token},redirect:'error',signal:AbortSignal.timeout(12000)});
      if([401,403].includes(response.status))status='Проверьте токен и права';
      else if(response.status===429)status='Превышен лимит РСЯ';
      else if(response.ok){
        const {data}=report.parse(await response.json());
        await this.db.$transaction(data.points.map(p=>this.db.$executeRaw`
          INSERT INTO ad_daily(day,source,placement,platform,unit,metrics)
          VALUES(${p.dimensions.date[0]}::date,'yandex','page','all',${page},${JSON.stringify(p.measures[0])}::jsonb)
          ON CONFLICT(day,source,placement,platform,unit) DO UPDATE SET metrics=EXCLUDED.metrics,updated=now()`));
        status=data.points.length?'Отчёт получен':'Нет данных';
      }
    }catch{ /* Never expose upstream bodies, tokens or request headers. */ }
    await this.redis.setWithTtl(stateKey,status,86400);
    return {status};
  }
}
