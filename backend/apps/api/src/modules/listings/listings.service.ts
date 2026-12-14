import { randomUUID } from 'node:crypto';
import { createFeedThumbnail } from './feed-thumbnail';
import { Optional } from '@nestjs/common';
import { SavedSearchAlertsService } from '../saved-searches/saved-search-alerts.service';
import {
  BadRequestException,
  ForbiddenException,
  Injectable,
  NotFoundException,
} from '@nestjs/common';
import {
  ListingStatus,
  NotificationType,
  Prisma,
  Promotion,
  PromotionType,
  PromotionStatus,
  UserStatus,
} from '@prisma/client';

import {
  buildListingSearchSql,
  buildListingSearchRankSql,
  buildListingSearchWhere,
  normalizeOemPartNumber,
} from '../../common/listing-search';
import { AdminDashboardSignal } from '../../common/admin-dashboard-signal';
import { NotificationsService } from '../notifications/notifications.service';
import {
  LISTING_PUBLICATION_NOT_READY,
  LISTING_DRAFT_TITLE_PLACEHOLDER,
  isListingReadyForPublication,
  requiresPublicationReadiness,
} from '../../common/listing-publication';
import {
  listingStatusFromInput,
  listingStatusToResponse,
  serializeListing,
} from '../../common/serializers';
import {
  attachSellerCardMetrics,
  getSellerCardMetrics,
} from '../../common/seller-level';
import { normalizeRussianPhone, validateRussianPhoneOrThrow } from '../../common/phone';
import {
  listingContactRolloutStage,
  normalizeListingContactPhone,
  resolveListingContactPhone,
} from '../../common/listing-contact-rollout';
import { AuthenticatedUser } from '../auth/auth.types';
import { PrismaService } from '../prisma/prisma.service';
import { PromotionsService } from '../promotions/promotions.service';
import { StorageService } from '../storage/storage.service';
import { UserBlocksService } from '../user-blocks/user-blocks.service';
import { UploadedImageFile } from '../storage/uploaded-image-file.type';
import { CreateListingDto } from './dto/create-listing.dto';
import { ArchiveListingDto } from './dto/archive-listing.dto';
import { UpdateListingDto } from './dto/update-listing.dto';
import { resolveListingVideo } from './listing-video';
import { IncrementListingViewDto } from './dto/increment-listing-view.dto';
import { RecordSearchAttemptDto } from './dto/record-search-attempt.dto';

export { normalizeOemPartNumber } from '../../common/listing-search';

export const listingInclude = {
  owner: {
    include: {
      adminProfile: true,
    },
  },
  photos: {
    orderBy: {
      sortOrder: 'asc',
    },
  },
  promotions: {
    where: {
      status: PromotionStatus.ACTIVE,
    },
    orderBy: {
      createdAt: 'desc',
    },
  },
} satisfies Prisma.ListingInclude;

export type ListingWithPublicRelations = Prisma.ListingGetPayload<{
  include: typeof listingInclude;
}>;

const OWNER_ARCHIVE_REASON = 'Объявление снято с публикации.';
const OWNER_ARCHIVE_REASONS = new Set([
  OWNER_ARCHIVE_REASON,
  'Снято владельцем с публикации.',
]);

export const canViewListing = (
  listing: ListingWithPublicRelations,
  authUser?: AuthenticatedUser,
) => {
  const isAdmin = authUser?.role === 'admin';
  const isOwner = authUser?.userId === listing.ownerId;
  const isPublic =
    listing.status === ListingStatus.APPROVED &&
    listing.photos.length > 0 &&
    listing.deletedAt == null &&
    listing.owner?.deletedAt == null &&
    listing.owner?.status === UserStatus.ACTIVE;

  return isPublic || isOwner || isAdmin;
};

export const LISTING_STATUSES = [
  'pending',
  'approved',
  'rejected',
  'sold',
  'deleted',
  'archived',
] as const;

export const LISTING_PHOTO_REQUIRED = 'LISTING_PHOTO_REQUIRED';
export { LISTING_PUBLICATION_NOT_READY };

const toInputJson = (value: Record<string, unknown> | undefined) =>
  (value ?? {}) as Prisma.InputJsonValue;

const toNullableInputJson = (value: Record<string, unknown> | undefined) =>
  (value ?? Prisma.JsonNull) as Prisma.InputJsonValue | typeof Prisma.JsonNull;

type PromotionLike = Partial<Promotion> | null | undefined;

type FeedListingLike = {
  publishedAt: Date | null;
  createdAt: Date;
  id: string;
  promotions?: PromotionLike[] | null;
};

type PaidFeedRank = {
  tier: 'turbo' | 'vip' | 'bump' | 'none';
  activatedAt: Date | null;
};

type FeedCursorPayload = {
  searchRank?: number | null;
  bumpRotation?: number;
  promotedAt: string | null;
  sortGroup: number | null;
  sortAt: string | null;
  publishedAt: string | null;
  createdAt: string;
  id: string;
};

type VipListingsCursorPayload = {
  createdAt: string;
  id: string;
};

type ListingWithModerationSnapshot = Prisma.ListingGetPayload<{
  include: {
    photos: true;
  };
}>;

type ListingPublicationCandidate = Pick<
  ListingWithPublicRelations,
  | 'title'
  | 'description'
  | 'category'
  | 'subcategory'
  | 'price'
  | 'city'
  | 'phone'
  | 'photos'
>;

type ModerationQueueCandidate = ListingPublicationCandidate & {
  status: ListingStatus;
  owner?: { phone?: string | null } | null;
};

const PROTECTED_FEED_HEAD_SIZE = 10;
const FREE_ARCHIVE_REPUBLISH_AFTER_MS = 30 * 24 * 60 * 60 * 1000;
const VIP_INTERLEAVE_FEED_MODE = 'vip_interleave_v1';
const PUBLIC_ARCHIVE_MODE = 'archive';
const AUTO_PARTS_CATEGORY = 'Запчасти';

const trimOptional = (value: string | null | undefined) => {
  const trimmed = value?.trim() ?? '';
  return trimmed.length > 0 ? trimmed : null;
};

const isAutoPartsCategory = (category: string | null | undefined) =>
  category?.trim() === AUTO_PARTS_CATEGORY;

const parsePromotionDate = (value: Date | string | null | undefined) => {
  const parsed = value instanceof Date ? value : value == null ? null : new Date(value);
  if (!(parsed instanceof Date) || Number.isNaN(parsed.getTime())) {
    return null;
  }
  return parsed;
};

const compareFeedByFreshness = (
  a: Pick<FeedListingLike, 'publishedAt' | 'createdAt' | 'id'>,
  b: Pick<FeedListingLike, 'publishedAt' | 'createdAt' | 'id'>,
) => {
  const aPublished = a.publishedAt?.getTime() ?? 0;
  const bPublished = b.publishedAt?.getTime() ?? 0;
  if (aPublished !== bPublished) {
    return bPublished - aPublished;
  }

  const createdDiff = b.createdAt.getTime() - a.createdAt.getTime();
  if (createdDiff !== 0) {
    return createdDiff;
  }

  return b.id.localeCompare(a.id);
};

const publicFeedOrderBy = [
  {
    publishedAt: {
      sort: 'desc',
      nulls: 'last',
    },
  },
  {
    createdAt: 'desc',
  },
  {
    id: 'desc',
  },
] satisfies Prisma.ListingOrderByWithRelationInput[];

const buildPublicFeedCursorWhere = (
  cursor: FeedCursorPayload | null,
): Prisma.ListingWhereInput | null => {
  if (cursor == null) {
    return null;
  }

  const createdAt = new Date(cursor.createdAt);
  if (Number.isNaN(createdAt.getTime())) {
    return null;
  }

  if (cursor.publishedAt == null) {
    return {
      publishedAt: null,
      OR: [
        {
          createdAt: {
            lt: createdAt,
          },
        },
        {
          createdAt,
          id: {
            lt: cursor.id,
          },
        },
      ],
    };
  }

  const publishedAt = new Date(cursor.publishedAt);
  if (Number.isNaN(publishedAt.getTime())) {
    return null;
  }

  return {
    OR: [
      {
        publishedAt: {
          lt: publishedAt,
        },
      },
      {
        publishedAt,
        createdAt: {
          lt: createdAt,
        },
      },
      {
        publishedAt,
        createdAt,
        id: {
          lt: cursor.id,
        },
      },
      {
        publishedAt: null,
      },
    ],
  };
};

const getPaidFeedRank = (promotions?: PromotionLike[] | null): PaidFeedRank => {
  const latestByTier = new Map<PaidFeedRank['tier'], Date>();
  const now = Date.now();

  for (const promotion of promotions ?? []) {
    if (!promotion || typeof promotion !== 'object') {
      continue;
    }

    if (promotion.status !== PromotionStatus.ACTIVE) {
      continue;
    }

    const endsAt = parsePromotionDate(promotion.endsAt);
    if (endsAt == null || endsAt.getTime() <= now) {
      continue;
    }

    const createdAt = parsePromotionDate(promotion.createdAt);
    if (createdAt == null) {
      continue;
    }

    const tier =
      promotion.type === PromotionType.TURBO
        ? 'turbo'
        : promotion.type === PromotionType.VIP
          ? 'vip'
          : promotion.type === PromotionType.BUMP
            ? 'bump'
            : 'none';

    if (tier === 'none') {
      continue;
    }

    const current = latestByTier.get(tier);
    if (current == null || createdAt.getTime() > current.getTime()) {
      latestByTier.set(tier, createdAt);
    }
  }

  if (latestByTier.has('turbo')) {
    return { tier: 'turbo', activatedAt: latestByTier.get('turbo') ?? null };
  }
  if (latestByTier.has('vip')) {
    return { tier: 'vip', activatedAt: latestByTier.get('vip') ?? null };
  }
  if (latestByTier.has('bump')) {
    return { tier: 'bump', activatedAt: latestByTier.get('bump') ?? null };
  }

  return { tier: 'none', activatedAt: null };
};

const comparePaidFeedListings = (a: FeedListingLike, b: FeedListingLike) => {
  const aRank = getPaidFeedRank(a.promotions);
  const bRank = getPaidFeedRank(b.promotions);

  const activatedDiff =
    (bRank.activatedAt?.getTime() ?? 0) - (aRank.activatedAt?.getTime() ?? 0);
  if (activatedDiff !== 0) {
    return activatedDiff;
  }

  return compareFeedByFreshness(a, b);
};

const buildPublicFeedOrder = <T extends FeedListingLike>(
  listings: T[],
  headSize = PROTECTED_FEED_HEAD_SIZE,
) => {
  const freshnessSorted = [...listings].sort(compareFeedByFreshness);
  const promotionInsertIndex = Math.max(0, headSize - 1);
  const movedPaid = freshnessSorted
    .slice(headSize)
    .filter((listing) => getPaidFeedRank(listing.promotions).tier !== 'none')
    .sort(comparePaidFeedListings);

  if (movedPaid.length === 0) {
    return freshnessSorted;
  }

  const movedIds = new Set(movedPaid.map((listing) => listing.id));
  return [
    ...freshnessSorted.slice(0, promotionInsertIndex),
    ...movedPaid,
    ...freshnessSorted
      .slice(promotionInsertIndex)
      .filter((listing) => !movedIds.has(listing.id)),
  ];
};

const toFeedCursorPayload = (listing: FeedListingLike): FeedCursorPayload => ({
  promotedAt: getPaidFeedRank(listing.promotions).activatedAt?.toISOString() ?? null,
  sortGroup: null,
  sortAt: null,
  publishedAt: listing.publishedAt?.toISOString() ?? null,
  createdAt: listing.createdAt.toISOString(),
  id: listing.id,
});

const toRankedFeedCursorPayload = (row: PublicFeedRankRow): FeedCursorPayload => ({
  searchRank: row.searchRank,
  promotedAt: row.promotedAt?.toISOString() ?? null,
  sortGroup: row.sortGroup,
  sortAt: row.sortAt.toISOString(),
  publishedAt: row.publishedAt?.toISOString() ?? null,
  createdAt: row.createdAt.toISOString(),
  id: row.id,
});

const encodeFeedCursor = (listing: FeedListingLike) =>
  Buffer.from(JSON.stringify(toFeedCursorPayload(listing))).toString('base64url');

const parseFeedCursor = (rawCursor?: string): FeedCursorPayload | null => {
  const cursor = rawCursor?.trim() ?? '';
  if (!cursor) {
    return null;
  }

  try {
    const parsed = JSON.parse(
      Buffer.from(cursor, 'base64url').toString('utf8'),
    ) as Partial<FeedCursorPayload>;
    if (
      typeof parsed.createdAt !== 'string' ||
      typeof parsed.id !== 'string' ||
      parsed.createdAt.trim().length === 0 ||
      parsed.id.trim().length === 0
    ) {
      return null;
    }

    return {
      searchRank: typeof parsed.searchRank === 'number' && Number.isFinite(parsed.searchRank)
        ? parsed.searchRank : null,
      // Keep BUMP rotation fixed for every page in this feed session.
      bumpRotation: typeof parsed.bumpRotation === 'number' && Number.isFinite(parsed.bumpRotation)
        ? Math.max(0, Math.trunc(parsed.bumpRotation)) : undefined,
      promotedAt:
        typeof parsed.promotedAt === 'string' && parsed.promotedAt.trim().length > 0
          ? parsed.promotedAt
          : null,
      sortGroup:
        typeof parsed.sortGroup === 'number' && Number.isFinite(parsed.sortGroup)
          ? parsed.sortGroup
          : null,
      sortAt:
        typeof parsed.sortAt === 'string' && parsed.sortAt.trim().length > 0
          ? parsed.sortAt
          : null,
      publishedAt:
        typeof parsed.publishedAt === 'string' &&
        parsed.publishedAt.trim().length > 0
          ? parsed.publishedAt
          : null,
      createdAt: parsed.createdAt,
      id: parsed.id,
    };
  } catch {
    return null;
  }
};

const encodeVipListingsCursor = (
  promotion: Pick<Promotion, 'createdAt' | 'id'>,
) =>
  Buffer.from(
    JSON.stringify({
      createdAt: promotion.createdAt.toISOString(),
      id: promotion.id,
    } satisfies VipListingsCursorPayload),
  ).toString('base64url');

const parseVipListingsCursor = (
  rawCursor?: string,
): VipListingsCursorPayload | null => {
  const cursor = rawCursor?.trim() ?? '';
  if (!cursor) {
    return null;
  }

  try {
    const parsed = JSON.parse(
      Buffer.from(cursor, 'base64url').toString('utf8'),
    ) as Partial<VipListingsCursorPayload>;
    if (
      typeof parsed.createdAt !== 'string' ||
      typeof parsed.id !== 'string' ||
      parsed.createdAt.trim().length === 0 ||
      parsed.id.trim().length === 0
    ) {
      return null;
    }
    return {
      createdAt: parsed.createdAt,
      id: parsed.id,
    };
  } catch {
    return null;
  }
};

type PublicFeedRankRow = {
  id: string;
  searchRank: number;
  promotedAt: Date | null;
  sortGroup: number;
  sortAt: Date;
  publishedAt: Date | null;
  createdAt: Date;
};

const parseRankRowDate = (value: Date | string | null | undefined) =>
  value == null ? null : value instanceof Date ? value : new Date(value);

@Injectable()
export class ListingsService {
  constructor(
    private readonly prisma: PrismaService,
    private readonly storageService: StorageService,
    private readonly promotionsService: PromotionsService,
    private readonly userBlocksService: UserBlocksService = {
      assertNotBlocked: async () => undefined,
    } as unknown as UserBlocksService,
    @Optional() private readonly savedSearchAlerts?: SavedSearchAlertsService,
    @Optional() private readonly adminDashboardSignal?: AdminDashboardSignal,
    @Optional() private readonly notificationsService?: NotificationsService,
  ) {}

  private cleanupTimer?: NodeJS.Timeout;

  onModuleInit() {
    if (process.env.LISTING_FILE_CLEANUP !== 'true') return;
    this.cleanupTimer = setInterval(() => {
      void this.cleanupExpiredDrafts().catch(() => console.warn('Listing cleanup deferred'));
    }, 60_000);
    this.cleanupTimer.unref();
  }

  onModuleDestroy() {
    clearInterval(this.cleanupTimer);
  }

  async cleanupExpiredDrafts() {
    await this.prisma.$executeRaw`
      UPDATE listings SET status='DELETED', deleted_at=now()
      WHERE id IN (SELECT id FROM listings WHERE title=${LISTING_DRAFT_TITLE_PLACEHOLDER}
        AND description=${LISTING_DRAFT_TITLE_PLACEHOLDER} AND price=0
        AND status='PENDING' AND published_at IS NULL AND deleted_at IS NULL
        AND created_at >= (SELECT started_at FROM listing_cleanup_start)
        AND updated_at < now() - interval '24 hours'
        AND NOT EXISTS (SELECT 1 FROM listing_photos p WHERE p.listing_id=listings.id
          AND p.created_at >= now() - interval '24 hours')
        LIMIT 25 FOR UPDATE SKIP LOCKED)`;
    await this.prisma.$executeRaw`
      DELETE FROM listing_photos WHERE id IN (
        SELECT p.id FROM listing_photos p JOIN listings l ON p.listing_id=l.id
        WHERE l.status='DELETED' AND l.deleted_at >= (SELECT started_at FROM listing_cleanup_start) LIMIT 50)`;
    const files = await this.prisma.$queryRaw<{storage_key:string;bucket:string}[]>`
      UPDATE listing_file_cleanup SET retry_at=now()+interval '10 minutes'
      WHERE storage_key IN (SELECT q.storage_key FROM listing_file_cleanup q
        WHERE retry_at<=now() AND NOT EXISTS (SELECT 1 FROM listing_photos p
          WHERE p.storage_key=q.storage_key OR p.feed_preview_key=q.storage_key
            OR p.public_url=q.public_url)
        ORDER BY retry_at LIMIT 30 FOR UPDATE SKIP LOCKED)
      RETURNING storage_key,bucket`;
    for (const file of files) {
      try {
        await this.storageService.deleteStoredFile('listings',file.storage_key,file.bucket);
        await this.prisma.$executeRaw`DELETE FROM listing_file_cleanup WHERE storage_key=${file.storage_key}`;
      } catch {
        console.warn('Listing photo cleanup will retry');
      }
    }
  }

  async discardDraft(id: string, user: AuthenticatedUser) {
    return this.prisma.$transaction(async tx => {
      const result = await tx.listing.updateMany({
        where: {id,ownerId:user.userId,status:ListingStatus.PENDING,
          title:LISTING_DRAFT_TITLE_PLACEHOLDER, publishedAt:null,deletedAt:null},
        data: {status:ListingStatus.DELETED,deletedAt:new Date()},
      });
      if (result.count) await tx.listingPhoto.deleteMany({where:{listingId:id}});
      return result;
    });
  }

  async touchDraft(id: string, user: AuthenticatedUser) {
    return this.prisma.listing.updateMany({
      where: {id,ownerId:user.userId,status:ListingStatus.PENDING,
        title:LISTING_DRAFT_TITLE_PLACEHOLDER, publishedAt:null,deletedAt:null},
      data: {updatedAt:new Date()},
    });
  }

  private prepareCover(listing: {id:string;ownerId:string;title:string;status:ListingStatus;
    photos: {id:string;storageKey:string;storageBucket:string;sizeBytes:number|null}[]}) {
    const cover = listing.photos?.[0];
    const sold = listing.status === ListingStatus.SOLD;
    if (!cover || listing.title === LISTING_DRAFT_TITLE_PLACEHOLDER ||
        listing.status === ListingStatus.DELETED || cover.storageKey.startsWith('placeholder/') ||
        (!sold && (cover as {feedPreviewKey?:string}).feedPreviewKey) ||
        (cover.sizeBytes ?? 0) <= (sold ? 20 : 50)*1024) return;
    void this.storageService.readStoredFile('listings',cover.storageKey,cover.storageBucket)
      .then(bytes => createFeedThumbnail(this.prisma,this.storageService,cover.id,
        listing.id, listing.ownerId, bytes,sold)).catch(() => {});
  }

  private validateLocation(location?: Record<string, unknown>) {
    if (location == null) return;
    const latitude = location['latitude'];
    const longitude = location['longitude'];
    if (latitude == null && longitude == null) return;
    if (
      typeof latitude !== 'number' ||
      typeof longitude !== 'number' ||
      !Number.isFinite(latitude) ||
      !Number.isFinite(longitude) ||
      latitude < -90 ||
      latitude > 90 ||
      longitude < -180 ||
      longitude > 180
    ) {
      throw new BadRequestException('Некорректные координаты объявления');
    }
  }

  private entersModerationQueue(
    before: ModerationQueueCandidate | null,
    after: ModerationQueueCandidate,
  ) {
    if (
      after.status !== ListingStatus.PENDING ||
      !this.isListingReadyForCurrentRollout(after)
    ) {
      return false;
    }
    return before == null ||
      before.status !== ListingStatus.PENDING ||
      !this.isListingReadyForCurrentRollout(before);
  }

  private async notifyAdminsOfModeration(listing: {
    id: string;
    updatedAt: Date;
  }) {
    try {
      await this.notificationsService?.createAdminEventNotifications({
        eventKey: `admin_moderation:${listing.id}:${listing.updatedAt.toISOString()}`,
        title: 'ATTA — Модерация',
        body: 'Новое объявление ожидает проверки.',
        type: NotificationType.MODERATION,
        payload: {
          actionType: 'admin_moderation_new',
          listingId: listing.id,
        },
      });
    } catch {
      // Administrative delivery must not roll back a completed listing write.
    }
  }

  async recordSearchAttempt(dto: RecordSearchAttemptDto, userId?: string) {
    const identityRecorded = Boolean(userId) || dto.identityContextKnown === true;
    const query = dto.query.normalize('NFKC').trim().replace(/\s+/g, ' ').slice(0, 240);
    const normalizedQuery = query
      .toLocaleLowerCase('ru-RU')
      .replace(/[ё]/g, 'е')
      .replace(/[^\p{L}\p{N}]+/gu, ' ')
      .trim()
      .replace(/\s+/g, ' ');
    if (query.length < 2 || !normalizedQuery) {
      await this.prisma.searchAttempt.deleteMany({ where: { attemptId: dto.attemptId } });
      await this.prisma.zeroResultSearch.deleteMany({ where: { attemptId: dto.attemptId } });
      return { recorded: false };
    }
    await this.prisma.searchAttempt.upsert({
      where: { attemptId: dto.attemptId },
      create: { attemptId: dto.attemptId, userId, identityRecorded, query, normalizedQuery, resultCount: dto.resultCount },
      update: { userId, identityRecorded, query, normalizedQuery, resultCount: dto.resultCount, createdAt: new Date() },
    });
    if (dto.resultCount > 0 || dto.hasRestrictiveFilters) {
      await this.prisma.zeroResultSearch.deleteMany({
        where: { attemptId: dto.attemptId },
      });
      this.adminDashboardSignal?.changed('searches');
      return { recorded: true };
    }
    await this.prisma.zeroResultSearch.upsert({
      where: { attemptId: dto.attemptId },
      create: { attemptId: dto.attemptId, userId, identityRecorded, query, normalizedQuery },
      update: { userId, identityRecorded, query, normalizedQuery, createdAt: new Date() },
    });
    this.adminDashboardSignal?.changed('searches');
    return { recorded: true };
  }

  async create(authUser: AuthenticatedUser, dto: CreateListingDto) {
    await this.userBlocksService.assertNotBlocked(authUser.userId);
    this.validateLocation(dto.location);

    const owner = await this.prisma.user.findUnique({
      where: {
        id: authUser.userId,
      },
    });

    if (!owner || owner.status === UserStatus.DELETED) {
      throw new NotFoundException('Listing owner was not found');
    }

    const nextPhone = this.pickListingPhone(
      dto.phone?.trim() ? dto.phone : undefined,
      owner.phone,
    );
    const requestedStatus = listingStatusFromInput(dto.status);
    const nextStatus =
      authUser.role === 'admin' ? requestedStatus : ListingStatus.PENDING;
    const category = dto.category.trim();
    const oemPartNumber = isAutoPartsCategory(category)
      ? trimOptional(dto.oem_part_number)
      : null;
    const video = dto.video_url?.trim()
      ? await resolveListingVideo(dto.video_url)
      : null;

    if (
      nextStatus === ListingStatus.APPROVED &&
      !isListingReadyForPublication({
        ...dto,
        phone: nextPhone,
        title: dto.title,
        description: dto.description,
        category: dto.category,
        subcategory: dto.subcategory,
        price: dto.price,
        city: dto.city,
        photos: dto.photo_urls ?? [],
      })
    ) {
      throw new BadRequestException(LISTING_PUBLICATION_NOT_READY);
    }
    if (
      dto.title.trim() !== LISTING_DRAFT_TITLE_PLACEHOLDER &&
      !normalizeRussianPhone(nextPhone)
    ) {
      throw new BadRequestException('Введите корректный номер телефона');
    }

    const listing = await this.prisma.listing.create({
      data: {
        ownerId: authUser.userId,
        ownerEmail: owner.email ?? dto.owner_email?.trim() ?? null,
        ownerName:
          dto.owner_name?.trim() ||
          owner.displayName ||
          owner.name ||
          owner.email ||
          'Пользователь',
        title: dto.title.trim(),
        description: dto.description.trim(),
        category,
        subcategory: dto.subcategory?.trim() ?? '',
        oemPartNumber,
        oemPartNumberNormalized: normalizeOemPartNumber(oemPartNumber),
        video: video ? toInputJson(video) : undefined,
        price: dto.price,
        city: dto.city?.trim() ?? '',
        address: dto.address?.trim() ?? '',
        latitude:
          dto.location && typeof dto.location['latitude'] === 'number'
            ? dto.location['latitude']
            : undefined,
        longitude:
          dto.location && typeof dto.location['longitude'] === 'number'
            ? dto.location['longitude']
            : undefined,
        phone: nextPhone,
        phoneHidden: dto.phone_hidden ?? false,
        status: nextStatus,
        delivery: toInputJson(dto.delivery),
        locationJson: toInputJson(dto.location),
        car: dto.car ? toNullableInputJson(dto.car) : undefined,
        dealType: dto.deal_type?.trim() || null,
        realEstateType: dto.real_estate_type?.trim() || null,
        clothesType: dto.clothes_type?.trim() || null,
        clothesSize:
          category === 'Одежда'
            ? dto.clothes_size?.trim() || null
            : null,
        publishedAt: nextStatus === ListingStatus.APPROVED ? new Date() : null,
        photos: dto.photo_urls?.length
          ? {
              create: dto.photo_urls.map((url, index) => ({
                storageKey: `placeholder/${authUser.userId}/${index}`,
                publicUrl: url,
                sortOrder: index,
              })),
            }
          : undefined,
      },
      include: listingInclude,
    });

    if (listing.status === ListingStatus.APPROVED) {
      await this.savedSearchAlerts?.notifyApprovedListing(listing.id);
    }
    this.adminDashboardSignal?.changed('listings');
    if (this.entersModerationQueue(null, listing)) {
      await this.notifyAdminsOfModeration(listing);
    }
    return {
      listing: serializeListing(listing, { includePrivateContact: true }),
      allowed_statuses: LISTING_STATUSES,
    };
  }

  async findAll(params?: {
    search?: string;
    category?: string;
    city?: string;
    minPrice?: number;
    maxPrice?: number;
    ownerId?: string;
    ownerMe?: string;
    status?: string;
    publicMode?: string;
    limit?: number;
    cursor?: string;
    feedMode?: string;
    vipRotation?: number;
    bumpRotation?: number;
  }) {
    const search = params?.search?.trim();
    const category = params?.category?.trim();
    const city = params?.city?.trim();
    const ownerId = params?.ownerId?.trim();
    const ownerMe = params?.ownerMe?.trim();
    const status = params?.status?.trim();
    const publicMode = params?.publicMode?.trim();
    const limit = Math.max(1, Math.min(params?.limit ?? 20, 50));
    const cursor = parseFeedCursor(params?.cursor);
    const feedMode = params?.feedMode?.trim();
    const vipRotation = Number.isFinite(params?.vipRotation)
      ? Math.max(0, Math.trunc(params?.vipRotation ?? 0))
      : 0;
    const bumpRotation = cursor?.bumpRotation ?? (Number.isFinite(params?.bumpRotation)
      ? Math.max(0, Math.trunc(params?.bumpRotation ?? 0))
      : 0);
    const andConditions: Prisma.ListingWhereInput[] = [];

    const where: Prisma.ListingWhereInput = {
      deletedAt: null,
    };

    if (ownerMe) {
      where.ownerId = ownerMe;
    } else if (ownerId) {
      where.ownerId = ownerId;
    }

    const isPublicArchive = !ownerMe && !!ownerId && publicMode === PUBLIC_ARCHIVE_MODE;
    if (isPublicArchive) {
      where.status = { in: [ListingStatus.ARCHIVED, ListingStatus.SOLD] };
      where.publishedAt = { not: null };
      where.OR = [
        { status: ListingStatus.SOLD },
        { status: ListingStatus.ARCHIVED, moderatedBy: null },
      ];
      where.owner = {
        deletedAt: null,
        status: UserStatus.ACTIVE,
      };
    } else if (!ownerMe && ownerId) {
      const requestedStatus = status ? listingStatusFromInput(status) : null;
      if (requestedStatus && requestedStatus !== ListingStatus.APPROVED) {
        return {
          items: [],
          nextCursor: null,
          hasMore: false,
          allowed_statuses: LISTING_STATUSES,
        };
      }
      where.status = ListingStatus.APPROVED;
      where.photos = {
        some: {},
      };
      where.owner = {
        deletedAt: null,
        status: UserStatus.ACTIVE,
      };
    } else if (status) {
      const requestedStatus = listingStatusFromInput(status);
      if (requestedStatus !== ListingStatus.APPROVED) {
        return {
          items: [],
          nextCursor: null,
          hasMore: false,
          allowed_statuses: LISTING_STATUSES,
        };
      }
      where.status = ListingStatus.APPROVED;
      where.photos = {
        some: {},
      };
      where.owner = {
        deletedAt: null,
        status: UserStatus.ACTIVE,
      };
    } else if (!ownerMe && !ownerId) {
      where.status = ListingStatus.APPROVED;
      where.photos = {
        some: {},
      };
      where.owner = {
        deletedAt: null,
        status: UserStatus.ACTIVE,
      };
    }

    if (category && category.toLowerCase() != 'все') {
      where.category = category;
    }

    if (city) {
      andConditions.push({
        OR: [
          {
            city: {
              contains: city,
              mode: 'insensitive',
            },
          },
          {
            address: {
              contains: city,
              mode: 'insensitive',
            },
          },
        ],
      });
    }

    if (typeof params?.minPrice === 'number' || typeof params?.maxPrice === 'number') {
      where.price = {
        ...(typeof params?.minPrice === 'number'
          ? { gte: BigInt(params.minPrice) }
          : {}),
        ...(typeof params?.maxPrice === 'number'
          ? { lte: BigInt(params.maxPrice) }
          : {}),
      };
    }

    const searchWhere = buildListingSearchWhere(search);
    if (searchWhere != null) {
      andConditions.push(searchWhere);
    }

    if (andConditions.length > 0) {
      where.AND = andConditions;
    }

    const isPublicFeed = !ownerMe && !ownerId && !status;
    if (isPublicFeed && typeof this.prisma.$queryRaw === 'function') {
      const rankedRows = await this.findPublicFeedRankedRows({
        search,
        category,
        city,
        minPrice: params?.minPrice,
        maxPrice: params?.maxPrice,
        cursor,
        limit,
        feedMode,
        vipRotation,
        bumpRotation,
      });
      const pageRows = rankedRows.slice(0, limit);
      const hasMore = rankedRows.length > limit;
      const ids = pageRows.map((row) => row.id);
      const listings = ids.length === 0
        ? []
        : await this.prisma.listing.findMany({
            where: {
              id: {
                in: ids,
              },
            },
            include: listingInclude,
          });
      const listingsById = new Map(listings.map((listing) => [listing.id, listing]));
      const pageItems = ids
        .map((id) => listingsById.get(id))
        .filter((listing): listing is (typeof listings)[number] => listing != null);
      const nextCursor =
        hasMore && pageRows.length > 0
          ? Buffer.from(
              JSON.stringify({
                ...toRankedFeedCursorPayload(pageRows[pageRows.length - 1]!),
                ...(feedMode === VIP_INTERLEAVE_FEED_MODE ? { bumpRotation } : {}),
              }),
            ).toString('base64url')
          : null;

      const metrics = await getSellerCardMetrics(this.prisma, pageItems.map((listing) => listing.ownerId));
      const enrichedItems = attachSellerCardMetrics(pageItems, metrics);
      return {
        items: enrichedItems.map((listing) => serializeListing(listing)),
        nextCursor,
        hasMore,
        allowed_statuses: LISTING_STATUSES,
      };
    }

    const cursorWhere = buildPublicFeedCursorWhere(cursor);
    if (cursorWhere != null) {
      if (where.AND == null) {
        where.AND = [cursorWhere];
      } else if (Array.isArray(where.AND)) {
        where.AND.push(cursorWhere);
      }
    }

    const listings = await this.prisma.listing.findMany({
      where,
      include: listingInclude,
      orderBy: publicFeedOrderBy,
      take: limit + 1,
    });

    const orderedListings = isPublicFeed
      ? buildPublicFeedOrder(listings)
      : listings;
    const pageItems = orderedListings.slice(0, limit);
    const hasMore = orderedListings.length > limit;
    const nextCursor =
      hasMore && pageItems.length > 0
        ? encodeFeedCursor(pageItems[pageItems.length - 1]!)
        : null;

    const metrics = await getSellerCardMetrics(this.prisma, pageItems.map((listing) => listing.ownerId));
    const enrichedItems = attachSellerCardMetrics(pageItems, metrics);
    return {
      items: enrichedItems.map((listing) => {
        const serialized = serializeListing(listing);
        if (!isPublicArchive) return serialized;
        return {
          id: serialized.id,
          owner_id: serialized.owner_id,
          title: serialized.title,
          price: serialized.price,
          status: serialized.status,
          photo_urls: serialized.photo_urls.slice(0, 1),
          created_at: serialized.created_at,
          archived_at: serialized.archived_at,
        };
      }),
      nextCursor,
      hasMore,
      allowed_statuses: LISTING_STATUSES,
    };
  }

  async findVipListings(params?: {
    limit?: number;
    cursor?: string;
    category?: string;
    search?: string;
  }) {
    await this.promotionsService.expirePromotionsByTime();

    const limit = Math.max(1, Math.min(params?.limit ?? 20, 50));
    const category = params?.category?.trim();
    const search = params?.search?.trim();
    const cursor = parseVipListingsCursor(params?.cursor);
    const cursorDate = cursor ? new Date(cursor.createdAt) : null;
    const cursorId = cursor?.id;
    const cursorWhere =
      cursorDate != null &&
      cursorId != null &&
      !Number.isNaN(cursorDate.getTime())
        ? {
            OR: [
              {
                createdAt: {
                  lt: cursorDate,
                },
              },
              {
                createdAt: cursorDate,
                id: {
                  lt: cursorId,
                },
              },
            ],
          }
        : {};

    const listingAndConditions: Prisma.ListingWhereInput[] = [];
    const searchWhere = buildListingSearchWhere(search);
    if (searchWhere != null) {
      listingAndConditions.push(searchWhere);
    }

    const promotions = await this.prisma.promotion.findMany({
      where: {
        type: PromotionType.VIP,
        status: PromotionStatus.ACTIVE,
        endsAt: {
          gt: new Date(),
        },
        ...cursorWhere,
        listing: {
          status: ListingStatus.APPROVED,
          deletedAt: null,
          archivedAt: null,
          photos: {
            some: {},
          },
          owner: {
            deletedAt: null,
            status: UserStatus.ACTIVE,
          },
          ...(category && category.toLowerCase() !== 'все'
            ? { category }
            : {}),
          ...(listingAndConditions.length > 0
            ? { AND: listingAndConditions }
            : {}),
        },
      },
      include: {
        listing: {
          include: listingInclude,
        },
      },
      orderBy: [
        {
          createdAt: 'desc',
        },
        {
          id: 'desc',
        },
      ],
      take: limit + 1,
    });

    const pageItems = promotions.slice(0, limit);
    const hasMore = promotions.length > limit;
    const nextCursor =
      hasMore && pageItems.length > 0
        ? encodeVipListingsCursor(pageItems[pageItems.length - 1]!)
        : null;

    const metrics = await getSellerCardMetrics(
      this.prisma,
      pageItems.map((promotion) => promotion.listing.ownerId),
    );
    const enrichedItems = attachSellerCardMetrics(
      pageItems.map((promotion) => promotion.listing),
      metrics,
    );
    return {
      items: enrichedItems.map((listing) => serializeListing(listing)),
      nextCursor,
      hasMore,
    };
  }

  async findRealEstateMap(params: {
    north: number;
    south: number;
    east: number;
    west: number;
    subcategory?: string;
    city?: string;
    search?: string;
    dealType?: string;
    minPrice?: number;
    maxPrice?: number;
    limit?: number;
  }) {
    const { north, south, east, west } = params;
    if (
      ![north, south, east, west].every(Number.isFinite) ||
      north <= south || north > 90 || south < -90 ||
      east > 180 || east < -180 || west > 180 || west < -180
    ) {
      throw new BadRequestException('Некорректная видимая область карты');
    }

    const and: Prisma.ListingWhereInput[] = [];
    const subcategory = params.subcategory?.trim();
    if (subcategory && subcategory.toLocaleLowerCase('ru-RU') !== 'все') {
      const legacySubcategoryAliases: Record<string, string[]> = {
        'Квартиры': ['Квартира'],
        'Комнаты': ['Комната'],
        'Дома': ['Дом'],
        'Таунхаусы': ['Таунхаус'],
        'Дачи': ['Дача'],
        'Коттеджи': ['Коттедж'],
        'Земельные участки': ['Земельный участок'],
        'Гаражи': ['Гараж'],
        'Машино-места': ['Машино-место'],
        'Коммерческие помещения': ['Коммерческая недвижимость'],
        'Офисы': ['Офис'],
        'Склады': ['Склад'],
        'Производственные помещения': ['Производственное помещение'],
      };
      and.push({ subcategory: { in: [subcategory, ...(legacySubcategoryAliases[subcategory] ?? [])] } });
    }
    const city = params.city?.trim();
    if (city) {
      and.push({ OR: [
        { city: { contains: city, mode: 'insensitive' } },
        { address: { contains: city, mode: 'insensitive' } },
      ] });
    }
    const dealType = params.dealType?.trim();
    if (dealType) and.push({ dealType });
    const searchWhere = buildListingSearchWhere(params.search?.trim());
    if (searchWhere) and.push(searchWhere);

    const longitudeBounds: Prisma.ListingWhereInput = east >= west
      ? { longitude: { gte: west, lte: east } }
      : { OR: [{ longitude: { gte: west } }, { longitude: { lte: east } }] };
    and.push(longitudeBounds);

    // Older listings may have their coordinates only in location_json. Select
    // those IDs with a read-only, type-checked SQL predicate so malformed JSON
    // (including numeric-looking strings) can never be cast or treated as a
    // point. The normal scalar-coordinate query remains the primary path.
    const jsonCoordinateRows = typeof this.prisma.$queryRaw === 'function'
      ? await this.prisma.$queryRaw<Array<{ id: string }>>(Prisma.sql`
      SELECT id
      FROM listings
      WHERE (latitude IS NULL OR longitude IS NULL)
        AND jsonb_typeof(location_json->'latitude') = 'number'
        AND jsonb_typeof(location_json->'longitude') = 'number'
        AND CASE WHEN jsonb_typeof(location_json->'latitude') = 'number'
          THEN (location_json->>'latitude')::numeric BETWEEN ${south} AND ${north}
          ELSE FALSE END
        AND CASE WHEN jsonb_typeof(location_json->'longitude') = 'number'
          THEN (
            ${east} >= ${west}
            AND (location_json->>'longitude')::numeric BETWEEN ${west} AND ${east}
          ) OR (
            ${east} < ${west}
            AND ((location_json->>'longitude')::numeric >= ${west}
              OR (location_json->>'longitude')::numeric <= ${east})
          )
          ELSE FALSE END
      `)
      : [];
    const jsonCoordinateIds = jsonCoordinateRows.map(({ id }) => id);

    const limit = Math.max(1, Math.min(params.limit ?? 500, 500));
    const listings = await this.prisma.listing.findMany({
      where: {
        category: 'Недвижимость',
        status: ListingStatus.APPROVED,
        deletedAt: null,
        photos: { some: {} },
        owner: { deletedAt: null, status: UserStatus.ACTIVE },
        ...(typeof params.minPrice === 'number' || typeof params.maxPrice === 'number'
          ? { price: {
              ...(typeof params.minPrice === 'number' ? { gte: BigInt(params.minPrice) } : {}),
              ...(typeof params.maxPrice === 'number' ? { lte: BigInt(params.maxPrice) } : {}),
            } }
          : {}),
        AND: [{
          OR: [
            {
              latitude: { not: null, gte: south, lte: north },
              ...longitudeBounds,
            },
            ...(jsonCoordinateIds.length > 0 ? [{ id: { in: jsonCoordinateIds } }] : []),
          ],
        }, ...and.filter((condition) => condition !== longitudeBounds)],
      },
      select: {
        id: true,
        title: true,
        price: true,
        city: true,
        address: true,
        latitude: true,
        longitude: true,
        locationJson: true,
        subcategory: true,
        dealType: true,
        photos: { orderBy: { sortOrder: 'asc' }, take: 1, select: { publicUrl: true } },
      },
      orderBy: [{ publishedAt: 'desc' }, { id: 'desc' }],
      take: limit,
    });

    const items = listings.flatMap((listing) => {
      const columnLatitude = listing.latitude == null ? null : Number(listing.latitude);
      const columnLongitude = listing.longitude == null ? null : Number(listing.longitude);
      const columnsValid = columnLatitude != null && columnLongitude != null &&
        Number.isFinite(columnLatitude) && Number.isFinite(columnLongitude) &&
        columnLatitude >= -90 && columnLatitude <= 90 &&
        columnLongitude >= -180 && columnLongitude <= 180;
      const location = listing.locationJson;
      const jsonLatitude = typeof location === 'object' && location !== null && !Array.isArray(location)
        ? (location as Record<string, unknown>)['latitude'] : undefined;
      const jsonLongitude = typeof location === 'object' && location !== null && !Array.isArray(location)
        ? (location as Record<string, unknown>)['longitude'] : undefined;
      const latitude = columnsValid ? columnLatitude : jsonLatitude;
      const longitude = columnsValid ? columnLongitude : jsonLongitude;
      if (typeof latitude !== 'number' || typeof longitude !== 'number' ||
          !Number.isFinite(latitude) || !Number.isFinite(longitude) ||
          latitude < -90 || latitude > 90 || longitude < -180 || longitude > 180) {
        return [];
      }
      return [{
        id: listing.id,
        title: listing.title,
        price: Number(listing.price),
        city: listing.city,
        address: listing.address,
        latitude,
        longitude,
        subcategory: listing.subcategory,
        deal_type: listing.dealType,
        photo_url: listing.photos[0]?.publicUrl ?? null,
      }];
    });

    return {
      items,
      truncated: listings.length === limit,
      limit,
    };
  }

  private async findPublicFeedRankedRows(params: {
    search?: string;
    category?: string;
    city?: string;
    minPrice?: number;
    maxPrice?: number;
    cursor: FeedCursorPayload | null;
    limit: number;
    feedMode?: string;
    vipRotation: number;
    bumpRotation: number;
  }): Promise<PublicFeedRankRow[]> {
    const whereParts: Prisma.Sql[] = [
      Prisma.sql`l."deleted_at" IS NULL`,
      Prisma.sql`l."status"::text = 'APPROVED'`,
      Prisma.sql`EXISTS (
        SELECT 1
        FROM "listing_photos" lp
        WHERE lp."listing_id" = l."id"
      )`,
      Prisma.sql`u."deleted_at" IS NULL`,
      Prisma.sql`u."status"::text = 'ACTIVE'`,
    ];

    if (params.category && params.category.toLowerCase() !== 'все') {
      whereParts.push(Prisma.sql`l."category" = ${params.category}`);
    }

    if (params.city) {
      const cityPattern = `%${params.city}%`;
      whereParts.push(Prisma.sql`(
        l."city" ILIKE ${cityPattern}
        OR l."address" ILIKE ${cityPattern}
      )`);
    }

    if (typeof params.minPrice === 'number') {
      whereParts.push(Prisma.sql`l."price" >= ${params.minPrice}`);
    }
    if (typeof params.maxPrice === 'number') {
      whereParts.push(Prisma.sql`l."price" <= ${params.maxPrice}`);
    }

    const searchSql = buildListingSearchSql(params.search);
    const searchRankSql = buildListingSearchRankSql(params.search);
    if (searchSql != null) {
      whereParts.push(searchSql);
    }

    const cursor = this.buildRankedFeedCursorSql(params.cursor);
    if (params.feedMode === VIP_INTERLEAVE_FEED_MODE) {
      return this.findPublicFeedVipInterleavedRows({
        whereParts,
        searchRankSql,
        cursor,
        limit: params.limit,
        vipRotation: params.vipRotation,
        bumpRotation: params.bumpRotation,
      });
    }

    const rows = await this.prisma.$queryRaw<Array<{
      id: string;
      search_rank: number | bigint;
      promoted_at: Date | string | null;
      sort_group: number | bigint;
      sort_at: Date | string;
      published_at: Date | string | null;
      created_at: Date | string;
    }>>`
      WITH base AS (
        SELECT
          l."id",
          ${searchRankSql} AS search_rank,
          l."published_at",
          l."created_at",
          MAX(p."created_at") FILTER (
            WHERE p."status"::text = 'ACTIVE'
              AND p."ends_at" > NOW()
              AND p."type"::text IN ('VIP', 'BUMP', 'TURBO')
          ) AS promoted_at
        FROM "listings" l
        JOIN "users" u ON u."id" = l."owner_id"
        LEFT JOIN "promotions" p ON p."listing_id" = l."id"
        WHERE ${Prisma.join(whereParts, ' AND ')}
        GROUP BY l."id", l."published_at", l."created_at"
      ),
      ranked AS (
        SELECT
          base.*,
          ROW_NUMBER() OVER (
            ORDER BY
              base."published_at" DESC NULLS LAST,
              base."created_at" DESC,
              base."id" DESC
          ) AS natural_rank
        FROM base
      ),
      moved AS (
        SELECT
          ranked.*,
          COUNT(*) FILTER (
            WHERE promoted_at IS NOT NULL
              AND natural_rank > ${PROTECTED_FEED_HEAD_SIZE}
          ) OVER () AS moved_count
        FROM ranked
      ),
      queued AS (
        SELECT
          moved.*,
          CASE
            WHEN promoted_at IS NOT NULL
              AND natural_rank > ${PROTECTED_FEED_HEAD_SIZE}
              THEN ROW_NUMBER() OVER (
                PARTITION BY (
                  promoted_at IS NOT NULL
                    AND natural_rank > ${PROTECTED_FEED_HEAD_SIZE}
                )
                ORDER BY
                  promoted_at DESC,
                  created_at DESC,
                  "id" DESC
              )
            ELSE NULL
          END AS promotion_queue_rank
        FROM moved
      ),
      ordered AS (
        SELECT
          "id",
          search_rank,
          promoted_at,
          published_at,
          created_at,
          CASE
            WHEN promoted_at IS NOT NULL
              AND natural_rank > ${PROTECTED_FEED_HEAD_SIZE}
              THEN ${PROTECTED_FEED_HEAD_SIZE} + promotion_queue_rank - 1
            WHEN natural_rank >= ${PROTECTED_FEED_HEAD_SIZE}
              THEN natural_rank + moved_count
            ELSE natural_rank
          END AS sort_group,
          CASE
            WHEN promoted_at IS NOT NULL
              AND natural_rank > ${PROTECTED_FEED_HEAD_SIZE}
              THEN promoted_at
            ELSE COALESCE("published_at", "created_at")
          END AS sort_at
        FROM queued
      )
      SELECT
        "id",
        search_rank,
        promoted_at,
        sort_group,
        sort_at,
        published_at,
        created_at
      FROM ordered
      WHERE ${cursor}
      ORDER BY
        search_rank ASC,
        sort_group ASC,
        sort_at DESC,
        created_at DESC,
        "id" DESC
      LIMIT ${params.limit + 1}
    `;

    return rows.map((row) => ({
      id: row.id,
      searchRank: Number(row.search_rank),
      promotedAt: parseRankRowDate(row.promoted_at),
      sortGroup: Number(row.sort_group),
      sortAt: parseRankRowDate(row.sort_at) ?? new Date(0),
      publishedAt: parseRankRowDate(row.published_at),
      createdAt: parseRankRowDate(row.created_at) ?? new Date(0),
    }));
  }

  private async findPublicFeedVipInterleavedRows(params: {
    whereParts: Prisma.Sql[];
    searchRankSql: Prisma.Sql;
    cursor: Prisma.Sql;
    limit: number;
    vipRotation: number;
    bumpRotation: number;
  }): Promise<PublicFeedRankRow[]> {
    const rows = await this.prisma.$queryRaw<Array<{
      id: string;
      search_rank: number | bigint;
      promoted_at: Date | string | null;
      sort_group: number | bigint;
      sort_at: Date | string;
      published_at: Date | string | null;
      created_at: Date | string;
    }>>`
      WITH base AS (
        SELECT
          l."id",
          ${params.searchRankSql} AS search_rank,
          l."published_at",
          l."created_at",
          MAX(p."created_at") FILTER (
            WHERE p."status"::text = 'ACTIVE'
              AND p."ends_at" > NOW()
              AND p."type"::text = 'VIP'
          ) AS vip_purchased_at,
          MAX(p."created_at") FILTER (
            WHERE p."status"::text = 'ACTIVE'
              AND p."ends_at" > NOW()
              AND p."type"::text = 'BUMP'
          ) AS bump_promoted_at
        FROM "listings" l
        JOIN "users" u ON u."id" = l."owner_id"
        LEFT JOIN "promotions" p ON p."listing_id" = l."id"
        WHERE ${Prisma.join(params.whereParts, ' AND ')}
        GROUP BY l."id", l."published_at", l."created_at"
      ),
      ranked_natural AS (
        SELECT base.*,
          ROW_NUMBER() OVER (
            ORDER BY
              base."published_at" DESC NULLS LAST,
              base."created_at" DESC,
              base."id" DESC
          ) AS natural_rank
        FROM base
      ),
      ranked AS (
        SELECT
          ranked_natural."id",
          ranked_natural.search_rank,
          ranked_natural."published_at",
          ranked_natural."created_at",
          ranked_natural."bump_promoted_at",
          CASE WHEN natural_rank > ${PROTECTED_FEED_HEAD_SIZE}
            THEN vip_purchased_at ELSE NULL END AS vip_promoted_at,
          ROW_NUMBER() OVER (
            PARTITION BY (natural_rank <= ${PROTECTED_FEED_HEAD_SIZE} OR vip_purchased_at IS NULL)
            ORDER BY
              ranked_natural."published_at" DESC NULLS LAST,
              ranked_natural."created_at" DESC,
              ranked_natural."id" DESC
          ) AS ordinary_rank,
          ROW_NUMBER() OVER (
            PARTITION BY (natural_rank > ${PROTECTED_FEED_HEAD_SIZE} AND vip_purchased_at IS NOT NULL)
            ORDER BY
              vip_purchased_at DESC,
              ranked_natural."created_at" DESC,
              ranked_natural."id" DESC
          ) AS vip_queue_rank,
          COUNT(*) FILTER (WHERE natural_rank > ${PROTECTED_FEED_HEAD_SIZE} AND vip_purchased_at IS NOT NULL) OVER () AS vip_count,
          LEAST(
            COUNT(*) FILTER (WHERE natural_rank <= ${PROTECTED_FEED_HEAD_SIZE} OR vip_purchased_at IS NULL) OVER (),
            ${PROTECTED_FEED_HEAD_SIZE}
          ) AS ordinary_head_count
        FROM ranked_natural
      ),
      -- Reorder only the ordinary tail; the VIP interleave below stays unchanged.
      bump_candidates AS (
        SELECT ranked.*,
          (vip_promoted_at IS NULL AND ordinary_rank > ordinary_head_count
            AND bump_promoted_at IS NOT NULL) AS is_bump
        FROM ranked
      ),
      bump_ranked AS (
        SELECT bump_candidates.*,
          ROW_NUMBER() OVER (
            PARTITION BY is_bump
            ORDER BY bump_promoted_at DESC, created_at DESC, "id" DESC
          ) AS bump_queue_rank,
          COUNT(*) FILTER (WHERE is_bump) OVER () AS bump_count,
          COUNT(*) FILTER (
            WHERE vip_promoted_at IS NULL AND ordinary_rank > ordinary_head_count
              AND NOT is_bump
          ) OVER (ORDER BY ordinary_rank ROWS UNBOUNDED PRECEDING) AS tail_rank
        FROM bump_candidates
      ),
      bump_slots AS (
        SELECT bump_ranked.*,
          CASE
            WHEN is_bump THEN 1 + (
              (bump_queue_rank - 1 - (${params.bumpRotation} % GREATEST(bump_count, 1))
                + bump_count) % GREATEST(bump_count, 1)
            ) * 5
            ELSE tail_rank + CEIL(tail_rank::numeric / 4.0)::int
          END AS bump_slot
        FROM bump_ranked
      ),
      ordinary_reordered AS (
        SELECT bump_slots.*,
          ROW_NUMBER() OVER (
            PARTITION BY (vip_promoted_at IS NULL)
            ORDER BY
              CASE WHEN ordinary_rank <= ordinary_head_count THEN 0 ELSE 1 END,
              CASE WHEN ordinary_rank <= ordinary_head_count
                THEN ordinary_rank ELSE bump_slot END,
              ordinary_rank
          ) AS bumped_ordinary_rank
        FROM bump_slots
      ),
      ordered AS (
        SELECT
          "id",
          search_rank,
          vip_promoted_at AS promoted_at,
          published_at,
          created_at,
          CASE
            WHEN vip_promoted_at IS NULL AND bumped_ordinary_rank <= ordinary_head_count
              THEN bumped_ordinary_rank
            WHEN vip_promoted_at IS NOT NULL
              THEN ordinary_head_count
                + 1
                + (
                  (
                    (
                      vip_queue_rank
                      - 1
                      - (${params.vipRotation} % GREATEST(vip_count, 1))
                    )
                    + vip_count
                  ) % GREATEST(vip_count, 1)
                ) * 3
            ELSE ordinary_head_count
              + (bumped_ordinary_rank - ordinary_head_count)
              + CEIL((bumped_ordinary_rank - ordinary_head_count)::numeric / 2.0)::int
          END AS sort_group,
          CASE
            WHEN vip_promoted_at IS NOT NULL
              THEN vip_promoted_at
            ELSE COALESCE("published_at", "created_at")
          END AS sort_at
        FROM ordinary_reordered
      )
      SELECT
        "id",
        search_rank,
        promoted_at,
        sort_group,
        sort_at,
        published_at,
        created_at
      FROM ordered
      WHERE ${params.cursor}
      ORDER BY
        search_rank ASC,
        sort_group ASC,
        sort_at DESC,
        created_at DESC,
        "id" DESC
      LIMIT ${params.limit + 1}
    `;

    return rows.map((row) => ({
      id: row.id,
      searchRank: Number(row.search_rank),
      promotedAt: parseRankRowDate(row.promoted_at),
      sortGroup: Number(row.sort_group),
      sortAt: parseRankRowDate(row.sort_at) ?? new Date(0),
      publishedAt: parseRankRowDate(row.published_at),
      createdAt: parseRankRowDate(row.created_at) ?? new Date(0),
    }));
  }

  private buildRankedFeedCursorSql(cursor: FeedCursorPayload | null) {
    if (
      cursor == null ||
      cursor.sortGroup == null ||
      cursor.sortAt == null
    ) {
      return Prisma.sql`TRUE`;
    }

    const sortAt = new Date(cursor.sortAt);
    const createdAt = new Date(cursor.createdAt);
    if (
      Number.isNaN(sortAt.getTime()) ||
      Number.isNaN(createdAt.getTime())
    ) {
      return Prisma.sql`TRUE`;
    }

    const position = Prisma.sql`(
      sort_group > ${cursor.sortGroup}
      OR (
        sort_group = ${cursor.sortGroup}
        AND (
          sort_at < ${sortAt}
          OR (
            sort_at = ${sortAt}
            AND created_at < ${createdAt}
          )
          OR (
            sort_at = ${sortAt}
            AND created_at = ${createdAt}
            AND "id" < ${cursor.id}::uuid
          )
        )
      )
    )`;
    if (cursor.searchRank == null) return position;
    return Prisma.sql`(
      search_rank > ${cursor.searchRank}
      OR (search_rank = ${cursor.searchRank} AND ${position})
    )`;
  }

  async findOne(id: string, authUser?: AuthenticatedUser) {
    const listing = await this.prisma.listing.findUnique({
      where: {
        id,
      },
      include: listingInclude,
    });

    if (!listing) {
      throw new NotFoundException('Listing not found');
    }

    if (!canViewListing(listing, authUser)) {
      throw new NotFoundException('Listing not found');
    }

    const sellerMetrics = (await getSellerCardMetrics(this.prisma, [listing.ownerId])).get(listing.ownerId);
    const listingWithSellerLevel = {
      ...listing,
      owner: listing.owner
        ? {
            ...listing.owner,
            seller_level: sellerMetrics?.level ?? null,
            sellerLevel: sellerMetrics?.level ?? null,
            rating_avg: sellerMetrics?.ratingAverage ?? 0,
            rating_count: sellerMetrics?.ratingCount ?? 0,
          }
        : listing.owner,
    };

    return {
      listing: serializeListing(listingWithSellerLevel, {
        includePrivateContact:
          authUser?.role === 'admin' || authUser?.userId === listing.ownerId,
      }),
      ...this.promotionsService.enrichListing(listing, authUser),
    };
  }

  async getCallContact(id: string, authUser: AuthenticatedUser) {
    await this.userBlocksService.assertNotBlocked(authUser.userId);
    const listing = await this.prisma.listing.findUnique({
      where: { id },
      include: listingInclude,
    });
    if (!listing || !canViewListing(listing, authUser)) {
      throw new NotFoundException('Listing not found');
    }
    const phone = resolveListingContactPhone(
      listing.phone,
      listing.owner?.phone,
    );
    if (!phone) {
      throw new BadRequestException('LISTING_CONTACT_PHONE_UNAVAILABLE');
    }
    return { phone };
  }

  async getOwnerCallContact(
    ownerId: string,
    authUser: AuthenticatedUser,
  ) {
    await this.userBlocksService.assertNotBlocked(authUser.userId);
    const listings = await this.prisma.listing.findMany({
      where: {
        ownerId,
        status: ListingStatus.APPROVED,
        publishedAt: { not: null },
        deletedAt: null,
      },
      select: { phone: true },
      distinct: ['phone'],
    });
    const phones = new Set(
      listings
        .map((listing) => normalizeListingContactPhone(listing.phone))
        .filter((phone) => phone.length > 0),
    );
    if (phones.size === 0) {
      throw new BadRequestException('LISTING_CONTACT_PHONE_UNAVAILABLE');
    }
    if (phones.size > 1) {
      throw new BadRequestException('LISTING_CONTACT_PHONE_AMBIGUOUS');
    }
    return { phone: [...phones][0] };
  }

  async update(id: string, authUser: AuthenticatedUser, dto: UpdateListingDto) {
    await this.userBlocksService.assertNotBlocked(authUser.userId);
    this.validateLocation(dto.location);

    const listing = await this.prisma.listing.findUnique({
      where: {
        id,
      },
      include: listingInclude,
    });

    if (!listing) {
      throw new NotFoundException('Listing not found');
    }

    if (listing.ownerId !== authUser.userId) {
      throw new ForbiddenException('Only owner can update listing');
    }

    if (
      dto.status &&
      dto.status.trim().toLowerCase() !== listing.status.toLowerCase() &&
      authUser.role !== 'admin'
    ) {
      throw new ForbiddenException(
        'Use explicit archive endpoint for sold/archive status changes',
      );
    }

    const requestedStatus = dto.status
      ? listingStatusFromInput(dto.status)
      : undefined;
    const nextStatus =
      requestedStatus != null && requestedStatus !== ListingStatus.APPROVED
        ? requestedStatus
        : this.statusAfterOwnerEdit(listing, authUser);

    const hasPhoneInput = Object.prototype.hasOwnProperty.call(dto, 'phone');
    const nextPhone = hasPhoneInput
      ? this.pickListingPhone(dto.phone, listing.phone, {
          legacyOwnerPhone: listing.owner?.phone,
          preserveMatchingLegacyValue: true,
        })
      : listing.phone;
    const nextCategory = dto.category?.trim() ?? listing.category;
    const shouldUpdateOem = Object.prototype.hasOwnProperty.call(
      dto,
      'oem_part_number',
    );
    const nextOemPartNumber = isAutoPartsCategory(nextCategory)
      ? trimOptional(dto.oem_part_number)
      : null;
    const shouldUpdateVideo = Object.prototype.hasOwnProperty.call(dto, 'video_url');
    const nextVideo = shouldUpdateVideo && dto.video_url?.trim()
      ? await resolveListingVideo(dto.video_url)
      : null;

    const updated = await this.prisma.$transaction(async (tx) => {
      await this.createOwnerApprovedSnapshotIfNeeded(tx, listing);

      const savedListing = await tx.listing.update({
        where: {
          id, deletedAt: null, status: {notIn: [ListingStatus.SOLD, ListingStatus.DELETED]},
        },
        data: {
          title: dto.title?.trim(),
          description: dto.description?.trim(),
          category: dto.category?.trim(),
          subcategory: dto.subcategory?.trim(),
          price: dto.price,
          city: dto.city?.trim(),
          address: dto.address?.trim(),
          latitude:
            dto.location == null
              ? undefined
              : typeof dto.location['latitude'] === 'number'
                ? dto.location['latitude']
                : null,
          longitude:
            dto.location == null
              ? undefined
              : typeof dto.location['longitude'] === 'number'
                ? dto.location['longitude']
                : null,
          phone: nextPhone,
          phoneHidden: dto.phone_hidden,
          delivery: dto.delivery ? toInputJson(dto.delivery) : undefined,
          locationJson: dto.location ? toInputJson(dto.location) : undefined,
          car: dto.car ? toNullableInputJson(dto.car) : undefined,
          oemPartNumber: isAutoPartsCategory(nextCategory)
            ? shouldUpdateOem
              ? nextOemPartNumber
              : undefined
            : null,
          oemPartNumberNormalized: isAutoPartsCategory(nextCategory)
            ? shouldUpdateOem
              ? normalizeOemPartNumber(nextOemPartNumber)
              : undefined
            : null,
          video: shouldUpdateVideo
            ? nextVideo
              ? toInputJson(nextVideo)
              : Prisma.DbNull
            : undefined,
          dealType: dto.deal_type?.trim(),
          realEstateType: dto.real_estate_type?.trim(),
          clothesType: dto.clothes_type?.trim(),
          clothesSize:
            dto.category?.trim() === 'Одежда' || listing.category === 'Одежда'
              ? dto.clothes_size?.trim()
              : undefined,
          status: nextStatus,
          ...(nextStatus === ListingStatus.PENDING &&
          listing.status === ListingStatus.APPROVED
            ? this.pendingModerationUpdateData()
            : {}),
          archivedAt:
            nextStatus === ListingStatus.ARCHIVED ? new Date() : listing.archivedAt,
        },
        include: listingInclude,
      });

      if (dto.photo_urls) {
        const existing = new Map(listing.photos.map(photo => [photo.publicUrl, photo]));
        const retained: string[] = [];
        const additions: {listingId:string; storageKey:string; publicUrl:string; sortOrder:number}[] = [];
        for (const [index, url] of dto.photo_urls.entries()) {
          const photo = existing.get(url);
          if (photo) {
            existing.delete(url);
            retained.push(photo.id);
            await tx.listingPhoto.update({where:{id:photo.id},data:{sortOrder:index}});
          } else {
            additions.push({
              listingId:id, publicUrl:url, sortOrder:index,
              storageKey:`placeholder/${id}/${randomUUID()}`,
            });
          }
        }
        await tx.listingPhoto.deleteMany({
          where: {listingId:id, id:{notIn:retained}},
        });
        if (additions.length) await tx.listingPhoto.createMany({data:additions});
      }

      const updatedListing = await tx.listing.findUniqueOrThrow({
        where: { id },
        include: listingInclude,
      });

      this.assertListingReadyForStatus(updatedListing, nextStatus);

      return updatedListing;
    });

    this.prepareCover(updated);
    if (updated.status === ListingStatus.APPROVED && listing.status !== ListingStatus.APPROVED) {
      await this.savedSearchAlerts?.notifyApprovedListing(updated.id);
    }
    this.adminDashboardSignal?.changed('listings');
    if (this.entersModerationQueue(listing, updated)) {
      await this.notifyAdminsOfModeration(updated);
    }
    return {
      listing: serializeListing(updated, { includePrivateContact: true }),
    };
  }

  async remove(id: string, authUser: AuthenticatedUser) {
    if (authUser.role !== 'admin') {
      await this.userBlocksService.assertNotBlocked(authUser.userId);
    }

    const listing = await this.prisma.listing.findUnique({
      where: {
        id,
      },
    });

    if (!listing) {
      throw new NotFoundException('Listing not found');
    }

    const canDelete =
      listing.ownerId === authUser.userId || authUser.role === 'admin';
    if (!canDelete) {
      throw new ForbiddenException(
        'Удалять объявление может только владелец или администратор',
      );
    }

    const updated = await this.prisma.listing.update({
      where: {
        id,
      },
      data: {
        status: ListingStatus.DELETED,
        deletedAt: new Date(),
      },
      include: listingInclude,
    });

    await this.storageService.deleteListingPhotosForListings([id]);
    this.adminDashboardSignal?.changed('listings');

    return {
      listing: serializeListing(updated, { includePrivateContact: true }),
      status_after_delete: listingStatusToResponse(ListingStatus.DELETED),
    };
  }

  async archive(
    id: string,
    authUser: AuthenticatedUser,
    dto?: ArchiveListingDto,
  ) {
    if (authUser.role !== 'admin') {
      await this.userBlocksService.assertNotBlocked(authUser.userId);
    }

    const listing = await this.prisma.listing.findUnique({
      where: {
        id,
      },
    });

    if (!listing) {
      throw new NotFoundException('Listing not found');
    }

    if (listing.ownerId !== authUser.userId) {
      throw new ForbiddenException('Only owner can archive listing');
    }

    if (
      listing.status === ListingStatus.SOLD ||
      listing.status === ListingStatus.DELETED ||
      listing.deletedAt != null
    ) {
      throw new BadRequestException('LISTING_ARCHIVE_NOT_ALLOWED');
    }

    if (
      listing.status === ListingStatus.ARCHIVED &&
      listing.moderatedBy != null &&
      !this.isLegacyOwnerArchivedListing(listing)
    ) {
      throw new BadRequestException('LISTING_ARCHIVE_NOT_ALLOWED');
    }

    const nextStatus = dto?.status?.trim().toLowerCase() === 'sold'
      ? ListingStatus.SOLD
      : ListingStatus.ARCHIVED;
    const nextNote = dto?.note?.trim();
    const updated = await this.prisma.listing.update({
      where: {
        id,
      },
      data: {
        status: nextStatus,
        rejectionReason:
          nextNote && nextNote.length > 0
            ? nextNote
            : nextStatus === ListingStatus.SOLD
              ? 'Объявление отмечено как проданное.'
              : OWNER_ARCHIVE_REASON,
        moderationNote:
          listing.status === ListingStatus.ARCHIVED ? listing.moderationNote : null,
        moderatedBy:
          listing.status === ListingStatus.ARCHIVED ? listing.moderatedBy : null,
        moderatedAt:
          listing.status === ListingStatus.ARCHIVED ? listing.moderatedAt : null,
        archivedAt: new Date(),
      },
      include: listingInclude,
    });
    if (process.env.LISTING_FILE_CLEANUP === 'true' &&
        nextStatus === ListingStatus.SOLD && updated.photos?.length) {
      this.prepareCover(updated);
      await this.prisma.listingPhoto.deleteMany({
        where: {listingId:id, id:{not:updated.photos[0].id}, listing:{status:ListingStatus.SOLD}},
      });
      updated.photos.splice(1);
    }
    this.adminDashboardSignal?.changed('listings');

    return {
      listing: serializeListing(updated, { includePrivateContact: true }),
      status_after_archive: listingStatusToResponse(nextStatus),
    };
  }

  async resubmit(id: string, authUser: AuthenticatedUser) {
    await this.userBlocksService.assertNotBlocked(authUser.userId);

    const listing = await this.prisma.listing.findUnique({
      where: { id },
      include: listingInclude,
    });

    if (!listing) {
      throw new NotFoundException('Listing not found');
    }

    if (listing.ownerId !== authUser.userId) {
      throw new ForbiddenException('Only owner can resubmit listing');
    }

    if (!this.canOwnerResubmitListing(listing)) {
      throw new BadRequestException('LISTING_RESUBMIT_NOT_ALLOWED');
    }

    this.assertListingReadyForStatus(listing, ListingStatus.PENDING);

    const refreshPublishedAt =
      listing.status === ListingStatus.ARCHIVED &&
      listing.archivedAt != null &&
      Date.now() - listing.archivedAt.getTime() >= FREE_ARCHIVE_REPUBLISH_AFTER_MS;

    const updated = await this.prisma.$transaction(async (tx) => {
      await this.createOwnerResubmitSnapshotIfNeeded(tx, listing);

      return tx.listing.update({
        where: { id },
        data: {
          status: ListingStatus.PENDING,
          ...this.pendingModerationUpdateData(),
          publishedAt:
            listing.status === ListingStatus.ARCHIVED && !refreshPublishedAt
              ? listing.publishedAt
              : null,
        },
        include: listingInclude,
      });
    });
    this.adminDashboardSignal?.changed('listings');
    if (this.entersModerationQueue(listing, updated)) {
      await this.notifyAdminsOfModeration(updated);
    }

    return {
      listing: serializeListing(updated, { includePrivateContact: true }),
      status_after_resubmit: listingStatusToResponse(ListingStatus.PENDING),
    };
  }

  async incrementView(
    listingId: string,
    authUser?: AuthenticatedUser,
    dto?: IncrementListingViewDto,
  ) {
    const listing = await this.prisma.listing.findUnique({
      where: {
        id: listingId,
      },
    });

    if (!listing) {
      throw new NotFoundException('Listing not found');
    }

    const viewerUserId = authUser?.userId;
    const rawViewerDeviceId = dto?.viewer_device_id?.trim();
    const viewerDeviceId =
      rawViewerDeviceId != null &&
      /^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$/.test(
        rawViewerDeviceId,
      )
        ? rawViewerDeviceId
        : null;
    if (viewerUserId != null && listing.ownerId === viewerUserId) {
      return {
        listing_id: listingId,
        view_count: listing.viewCount,
      };
    }

    const updated = await this.prisma.$transaction(async (tx) => {
      const isAdmin = authUser?.role === 'admin';
      const shouldDeduplicate =
        !isAdmin && (viewerUserId != null || viewerDeviceId != null);

      if (shouldDeduplicate) {
        await tx.$executeRaw`
          SELECT pg_advisory_xact_lock(
            hashtextextended(${`listing-view:${listingId}:${viewerUserId ?? viewerDeviceId}`}, 0)
          )
        `;
        if (viewerUserId != null && viewerDeviceId != null) {
          await tx.$executeRaw`
            SELECT pg_advisory_xact_lock(
              hashtextextended(${`listing-view:${listingId}:${viewerDeviceId}`}, 0)
            )
          `;
        }

        const existingView = await tx.listingView.findFirst({
          where: {
            listingId,
            OR: [
              ...(viewerUserId != null ? [{ viewerUserId }] : []),
              ...(viewerDeviceId != null ? [{ viewerDeviceId }] : []),
            ],
          },
          select: {
            id: true,
            viewerUserId: true,
          },
        });

        if (existingView) {
          if (viewerUserId != null && existingView.viewerUserId == null) {
            await tx.listingView.update({
              where: {
                id: existingView.id,
              },
              data: {
                viewerUserId,
              },
            });
          }
          return listing;
        }
      }

      await tx.listingView.create({
        data: {
          listingId,
          viewerUserId: viewerUserId || null,
          viewerDeviceId: isAdmin ? null : viewerDeviceId,
        },
      });

      return tx.listing.update({
        where: {
          id: listingId,
        },
        data: {
          viewCount: {
            increment: 1,
          },
        },
      });
    });
    if (listing.viewCount === 0 && updated.viewCount > 0) {
      this.adminDashboardSignal?.changed('listings');
    }

    return {
      listing_id: listingId,
      view_count: updated.viewCount,
    };
  }

  async findMy(
    authUser: AuthenticatedUser,
    params?: { status?: string; limit?: number; cursor?: string },
  ) {
    const status = params?.status?.trim();
    const limit = Math.max(1, Math.min(params?.limit ?? 20, 50));
    const cursor = parseFeedCursor(params?.cursor);
    const cursorWhere = buildPublicFeedCursorWhere(cursor);
    const where: Prisma.ListingWhereInput = {
      deletedAt: null,
      ownerId: authUser.userId,
      ...(status ? { status: listingStatusFromInput(status) } : {}),
    };
    if (cursorWhere != null) {
      where.AND = [cursorWhere];
    }
    const listings = await this.prisma.listing.findMany({
      where,
      include: listingInclude,
      orderBy: publicFeedOrderBy,
      take: limit + 1,
    });

    const orderedListings = listings.sort(compareFeedByFreshness);
    const pageItems = orderedListings.slice(0, limit);
    const hasMore = orderedListings.length > limit;
    const nextCursor =
      hasMore && pageItems.length > 0
        ? encodeFeedCursor(pageItems[pageItems.length - 1]!)
        : null;

    const listingIds = pageItems.map((listing) => listing.id);
    const favorites = listingIds.length === 0
      ? []
      : await this.prisma.favorite.findMany({
          where: {
            listingId: {
              in: listingIds,
            },
            userId: {
              not: authUser.userId,
            },
          },
          select: {
            listingId: true,
          },
        });

    const favoriteCountByListingId = new Map<string, number>();
    for (const favorite of favorites) {
      favoriteCountByListingId.set(
        favorite.listingId,
        (favoriteCountByListingId.get(favorite.listingId) ?? 0) + 1,
      );
    }

    const metrics = await getSellerCardMetrics(this.prisma, pageItems.map((listing) => listing.ownerId));
    const enrichedItems = attachSellerCardMetrics(pageItems, metrics);
    return {
      items: enrichedItems.map((listing) =>
        serializeListing(listing, {
          includePrivateContact: true,
          favoriteCount: favoriteCountByListingId.get(listing.id) ?? 0,
        }),
      ),
      nextCursor,
      hasMore,
      limit,
      allowed_statuses: LISTING_STATUSES,
    };
  }

  async uploadPhoto(
    authUser: AuthenticatedUser,
    listingId: string,
    file: UploadedImageFile,
    sortOrder?: number,
  ) {
    const listing = await this.prisma.listing.findUnique({
      where: {
        id: listingId,
      },
      include: listingInclude,
    });
    if (!listing) {
      throw new NotFoundException('Listing not found');
    }
    if (listing.ownerId !== authUser.userId && authUser.role !== 'admin') {
      throw new ForbiddenException('Only owner or admin can upload listing photo');
    }
    if (
      listing.deletedAt != null ||
      listing.status === ListingStatus.DELETED ||
      listing.status === ListingStatus.SOLD
    ) {
      throw new BadRequestException('Нельзя добавить фото к проданному или удалённому объявлению');
    }
    if (listing.photos.length >= 10) {
      throw new BadRequestException('Listing photo limit is 10');
    }

    const uploaded = await this.storageService.saveUploadedFile({
      buffer: file.buffer,
      category: 'listings',
      contentType: file.mimetype,
      context: {
        listingId,
        userId: authUser.userId,
      },
      originalName: file.originalname,
    });

    const photo = await this.runListingTransaction(async (tx) => {
      await this.createOwnerApprovedSnapshotIfNeeded(tx, listing);
      const created = await tx.listingPhoto.create({
        data: {
          listingId,
          storageBucket: uploaded.bucket ?? 'local',
          storageKey: uploaded.key,
          publicUrl: uploaded.url,
          sortOrder:
            typeof sortOrder === 'number' && Number.isFinite(sortOrder) && sortOrder >= 0
              ? Math.trunc(sortOrder)
              : listing.photos.length,
          sizeBytes: uploaded.sizeBytes,
          mimeType: uploaded.mimeType,
        },
      });
      await this.resubmitPublishedListingAfterOwnerEdit(listing, authUser, tx);
      return created;
    });

    const updated = await this.prisma.listing.findUniqueOrThrow({
      where: { id: listingId },
      include: listingInclude,
    });

    this.prepareCover(updated);
    if (this.entersModerationQueue(listing, updated)) {
      this.adminDashboardSignal?.changed('listings');
      await this.notifyAdminsOfModeration(updated);
    }

    return {
      source: 'timeweb',
      photo: {
        id: photo.id,
        url: photo.publicUrl,
        sort_order: photo.sortOrder,
      },
      listing: serializeListing(updated, { includePrivateContact: true }),
    };
  }

  async deletePhoto(
    authUser: AuthenticatedUser,
    listingId: string,
    photoId: string,
  ) {
    const listing = await this.prisma.listing.findUnique({
      where: {
        id: listingId,
      },
      include: {
        photos: {
          orderBy: {
            sortOrder: 'asc',
          },
        },
      },
    });
    if (!listing) {
      throw new NotFoundException('Listing not found');
    }
    if (listing.ownerId !== authUser.userId && authUser.role !== 'admin') {
      throw new ForbiddenException('Only owner or admin can delete listing photo');
    }

    const photo = listing.photos.find((item) => item.id === photoId);
    if (!photo) {
      throw new NotFoundException('Listing photo not found');
    }
    const isTemporaryUploadDraft =
      listing.status === ListingStatus.PENDING &&
      (listing.title?.trim() ?? '') === LISTING_DRAFT_TITLE_PLACEHOLDER &&
      listing.publishedAt == null;
    if (
      listing.photos.length <= 1 &&
      this.requiresPhotoBeforePublication(listing.status) &&
      !isTemporaryUploadDraft
    ) {
      throw new BadRequestException(LISTING_PHOTO_REQUIRED);
    }

    await this.storageService.deleteStoredFile('listings', photo.storageKey);
    const previewKey = (photo as {feedPreviewKey?: string}).feedPreviewKey;
    if (previewKey && previewKey !== photo.storageKey) {
      await this.storageService.deleteStoredFile('listings', previewKey).catch(() => {});
    }
    await this.runListingTransaction(async (tx) => {
      await this.createOwnerApprovedSnapshotIfNeeded(tx, listing);
      await tx.listingPhoto.delete({
        where: {
          id: photoId,
        },
      });

      const remaining = await tx.listingPhoto.findMany({
        where: {
          listingId,
        },
        orderBy: {
          sortOrder: 'asc',
        },
      });
      await Promise.all(
        remaining.map((item, index) =>
          tx.listingPhoto.update({
            where: { id: item.id },
            data: { sortOrder: index },
          }),
        ),
      );

      await this.resubmitPublishedListingAfterOwnerEdit(listing, authUser, tx);
    });

    const updated = await this.prisma.listing.findUniqueOrThrow({
      where: { id: listingId },
      include: listingInclude,
    });

    this.prepareCover(updated);
    if (this.entersModerationQueue(listing, updated)) {
      this.adminDashboardSignal?.changed('listings');
      await this.notifyAdminsOfModeration(updated);
    }

    return {
      source: 'timeweb',
      deleted: true,
      photo_id: photoId,
      listing: serializeListing(updated, { includePrivateContact: true }),
    };
  }

  private pickListingPhone(
    rawPhone: string | undefined,
    fallbackPhone: string | null | undefined,
    options?: {
      legacyOwnerPhone?: string | null;
      preserveMatchingLegacyValue?: boolean;
    },
  ) {
    const raw = rawPhone?.trim() ?? '';
    const fallback = fallbackPhone?.trim() ?? '';
    const candidate = raw || fallback;
    if (!candidate) {
      return resolveListingContactPhone(
        null,
        options?.legacyOwnerPhone,
        listingContactRolloutStage,
      );
    }

    const normalized = normalizeListingContactPhone(candidate);
    if (!normalized) {
      const canPreserveHistoricalValue =
        listingContactRolloutStage === 'transitional' &&
        options?.preserveMatchingLegacyValue === true &&
        raw.length > 0 &&
        raw === fallback &&
        resolveListingContactPhone(
          fallback,
          options.legacyOwnerPhone,
          'transitional',
        ).length > 0;
      if (canPreserveHistoricalValue) {
        return fallback;
      }
      throw new BadRequestException('Введите корректный номер телефона');
    }
    validateRussianPhoneOrThrow(normalized);
    return normalized;
  }

  private statusAfterOwnerEdit(
    listing: { ownerId: string; status: ListingStatus },
    authUser: AuthenticatedUser,
  ) {
    if (
      listing.ownerId === authUser.userId &&
      listing.status === ListingStatus.APPROVED
    ) {
      return ListingStatus.PENDING;
    }

    return listing.status;
  }

  private pendingModerationUpdateData() {
    return {
      rejectionReason: null,
      moderationNote: null,
      moderatedBy: null,
      moderatedAt: null,
      archivedAt: null,
      deletedAt: null,
    };
  }

  private canOwnerResubmitListing(listing: {
    status: ListingStatus;
    rejectionReason: string | null;
    moderatedBy: string | null;
    deletedAt: Date | null;
  }) {
    if (
      listing.status === ListingStatus.SOLD ||
      listing.status === ListingStatus.DELETED ||
      listing.deletedAt != null
    ) {
      return false;
    }

    if (listing.status === ListingStatus.REJECTED) {
      return true;
    }

    return (
      listing.status === ListingStatus.ARCHIVED &&
      (listing.moderatedBy == null || this.isLegacyOwnerArchivedListing(listing))
    );
  }

  private isLegacyOwnerArchivedListing(listing: {
    status: ListingStatus;
    rejectionReason: string | null;
  }) {
    return (
      listing.status === ListingStatus.ARCHIVED &&
      OWNER_ARCHIVE_REASONS.has(listing.rejectionReason?.trim() ?? '')
    );
  }

  private requiresPhotoBeforePublication(status: ListingStatus) {
    switch (status) {
      case ListingStatus.APPROVED:
      case ListingStatus.PENDING:
      case ListingStatus.REJECTED:
      case ListingStatus.ARCHIVED:
        return true;
      default:
        return false;
    }
  }

  private assertListingReadyForStatus(
    listing: ListingPublicationCandidate,
    status: ListingStatus,
  ) {
    if (!requiresPublicationReadiness(status)) {
      return;
    }

    if (!this.isListingReadyForCurrentRollout(listing)) {
      throw new BadRequestException(LISTING_PUBLICATION_NOT_READY);
    }
  }

  private isListingReadyForCurrentRollout(
    listing: ListingPublicationCandidate & {
      owner?: { phone?: string | null } | null;
    },
  ) {
    return isListingReadyForPublication({
      ...listing,
      phone: resolveListingContactPhone(
        listing.phone,
        listing.owner?.phone,
        listingContactRolloutStage,
      ),
    });
  }

  private async resubmitPublishedListingAfterOwnerEdit(
    listing: { id: string; ownerId: string; status: ListingStatus },
    authUser: AuthenticatedUser,
    tx: Prisma.TransactionClient = this.prisma,
  ) {
    if (this.statusAfterOwnerEdit(listing, authUser) !== ListingStatus.PENDING) {
      return;
    }

    await tx.listing.update({
      where: { id: listing.id },
      data: {
        status: ListingStatus.PENDING,
        ...this.pendingModerationUpdateData(),
      },
    });
  }

  private async createOwnerApprovedSnapshotIfNeeded(
    tx: Prisma.TransactionClient,
    listing: ListingWithModerationSnapshot,
  ) {
    if (listing.status !== ListingStatus.APPROVED) {
      return;
    }

    const revisions = tx.listingModerationRevision;
    if (!revisions) {
      return;
    }

    const existing = await revisions.findFirst({
      where: {
        listingId: listing.id,
        resolvedAt: null,
      },
      select: {
        id: true,
      },
    });
    if (existing) {
      return;
    }

    await revisions.create({
      data: {
        listingId: listing.id,
        snapshot: this.buildModerationSnapshot(listing),
      },
    });
  }

  private async createOwnerResubmitSnapshotIfNeeded(
    tx: Prisma.TransactionClient,
    listing: ListingWithModerationSnapshot,
  ) {
    const revisions = tx.listingModerationRevision;
    if (!revisions) {
      return;
    }

    await revisions.create({
      data: {
        listingId: listing.id,
        snapshot: this.buildModerationSnapshot(listing),
      },
    });
  }

  private buildModerationSnapshot(listing: ListingWithModerationSnapshot) {
    return {
      title: listing.title,
      description: listing.description,
      category: listing.category,
      subcategory: listing.subcategory,
      price:
        typeof listing.price === 'bigint'
          ? listing.price.toString()
          : String(listing.price ?? 0),
      phone_hidden: listing.phoneHidden,
      city: listing.city,
      address: listing.address,
      latitude: listing.latitude == null ? null : Number(listing.latitude),
      longitude: listing.longitude == null ? null : Number(listing.longitude),
      location: listing.locationJson ?? {},
      delivery: listing.delivery ?? {},
      car: listing.car ?? null,
      deal_type: listing.dealType,
      real_estate_type: listing.realEstateType,
      clothes_type: listing.clothesType,
      clothes_size: listing.clothesSize,
      oem_part_number: listing.oemPartNumber,
      photos: listing.photos.map((photo) => ({
        id: photo.id,
        storage_key: photo.storageKey,
        url: photo.publicUrl,
        sort_order: photo.sortOrder,
      })),
    };
  }

  private async runListingTransaction<T>(
    handler: (tx: Prisma.TransactionClient) => Promise<T>,
  ) {
    if (typeof this.prisma.$transaction === 'function') {
      return this.prisma.$transaction(handler);
    }
    return handler(this.prisma as unknown as Prisma.TransactionClient);
  }

}
