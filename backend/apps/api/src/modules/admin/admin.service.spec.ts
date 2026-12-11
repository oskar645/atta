import type { AccountDeletionService } from '../auth/account-deletion.service';
import type { SavedSearchAlertsService } from '../saved-searches/saved-search-alerts.service';
import { test } from 'node:test';
import assert from 'node:assert/strict';

import { BadRequestException } from '@nestjs/common';
import {
  ListingStatus,
  PaymentProvider,
  PaymentStatus,
  ReferralRewardStatus,
  UserStatus,
  WalletTransactionReason,
  WalletTransactionType,
} from '@prisma/client';

import { buildReferralCode } from '../../common/referral-code';
import { LISTING_DRAFT_TITLE_PLACEHOLDER } from '../../common/listing-publication';
import { AdminGuard } from '../auth/admin.guard';
import { AdminService, moscowCalendarBounds } from './admin.service';

const adminUser = {
  userId: 'admin-1',
  sessionId: 'session-1',
  role: 'admin' as const,
};

const moscowNow = () => new Date(Date.now() + 3 * 60 * 60 * 1000);

test('permanent listing deletion is restricted to already deleted listings', async () => {
  let storageCleanupCalled = false;
  const service = new AdminService(
    {
      listing: {
        findUnique: async () => ({
          id: 'listing-active',
          ownerId: 'owner-1',
          title: 'Активное объявление',
          status: ListingStatus.APPROVED,
          deletedAt: null,
        }),
      },
    } as any,
    {} as any,
    {} as any,
    {} as any,
    {
      deleteListingPhotosForListings: async () => {
        storageCleanupCalled = true;
      },
    } as any,
    {} as any,
    undefined,
    {} as any,
  );

  await assert.rejects(
    () => service.permanentlyDeleteListing('listing-active', adminUser),
    BadRequestException,
  );
  assert.equal(storageCleanupCalled, false);
});

test('permanent listing deletion removes deleted record and keeps audit log', async () => {
  const deletedAt = new Date('2026-11-01T10:00:00.000Z');
  const cleanedIds: string[][] = [];
  const audited: Record<string, any>[] = [];
  const deletedIds: string[] = [];
  const prisma = {
    listing: {
      findUnique: async () => ({
        id: 'listing-deleted',
        ownerId: 'owner-1',
        title: 'Удалённое объявление',
        status: ListingStatus.DELETED,
        deletedAt,
      }),
    },
    $transaction: async (action: (tx: any) => Promise<void>) => action({
      auditLog: {
        create: async ({ data }: { data: Record<string, any> }) => {
          audited.push(data);
        },
      },
      listing: {
        delete: async ({ where }: { where: { id: string } }) => {
          deletedIds.push(where.id);
        },
      },
    }),
  };
  const service = new AdminService(
    prisma as any,
    {} as any,
    {} as any,
    {} as any,
    {
      deleteListingPhotosForListings: async (ids: string[]) => {
        cleanedIds.push(ids);
      },
    } as any,
    {} as any,
    undefined,
    {} as any,
  );

  const result = await service.permanentlyDeleteListing(
    'listing-deleted',
    adminUser,
  );

  assert.deepEqual(cleanedIds, [['listing-deleted']]);
  assert.deepEqual(deletedIds, ['listing-deleted']);
  assert.equal(audited[0]?.['action'], 'listing.permanently_delete');
  assert.equal(audited[0]?.['entityId'], 'listing-deleted');
  assert.deepEqual(result, {
    source: 'timeweb',
    deleted: true,
    id: 'listing-deleted',
  });
});

test('moderation list hydrates only the database-selected eligible page', async () => {
  let capturedWhere: Record<string, unknown> | undefined;

  const service = new AdminService(
    {
      listing: {
        findMany: async (args: Record<string, unknown>) => {
          capturedWhere = args['where'] as Record<string, unknown> | undefined;
          return [];
        },
        count: async () => 0,
      },
      user: { count: async () => 0 },
      userPresence: { count: async () => 0 },
      supportTicket: { count: async () => 0 },
      report: { count: async () => 0 },
      feedAd: { count: async () => 0 },
      promotion: { aggregate: async () => ({ _sum: { price: 0 } }) },
      walletTransaction: { aggregate: async () => ({ _sum: { amount: 0 } }) },
      $queryRaw: async (sql: { text: string }) => sql.text.includes('count(*)') ? [{ count: BigInt(0) }] : [],
    } as any,
    { countToday: async () => 0, listToday: async () => ({ items: [] }) } as any,
    { countToday: async () => 0, listToday: async () => ({ items: [] }) } as any,
    { countToday: async () => 0, listToday: async () => ({ items: [] }) } as any,
    {} as any,
    {} as any,
    { notifyApprovedListing: async () => undefined } satisfies Pick<SavedSearchAlertsService, 'notifyApprovedListing'> as unknown as SavedSearchAlertsService,
    {
      deleteUser: async () => {
        throw new Error('Unexpected account deletion in this test');
      },
    } satisfies Pick<AccountDeletionService, 'deleteUser'> as unknown as AccountDeletionService,
  );

  await service.listListings('pending');

  assert.deepEqual(capturedWhere, { id: { in: [] } });
});

test('moderation list preserves eligible database page and total', async () => {
  const createdAt = new Date('2026-07-01T10:00:00.000Z');
  const baseListing = {
    id: 'listing-valid',
    ownerId: 'owner-1',
    ownerEmail: 'owner@example.com',
    ownerName: 'Owner',
    title: 'Фара Toyota',
    description: 'Оригинальная фара',
    category: 'Запчасти',
    subcategory: 'Оптика',
    price: BigInt(1000),
    phone: '79281234567',
    phoneHidden: false,
    city: 'Грозный',
    address: '',
    latitude: null,
    longitude: null,
    locationJson: {},
    delivery: {},
    car: null,
    dealType: null,
    realEstateType: null,
    clothesType: null,
    clothesSize: null,
    oemPartNumber: null,
    oemPartNumberNormalized: null,
    status: ListingStatus.PENDING,
    rejectionReason: null,
    moderationNote: null,
    moderatedBy: null,
    moderatedAt: null,
    publishedAt: null,
    archivedAt: null,
    deletedAt: null,
    viewCount: 0,
    createdAt,
    updatedAt: createdAt,
    owner: null,
    photos: [
      {
        id: 'photo-1',
        listingId: 'listing-valid',
        storageBucket: 'local',
        storageKey: 'listings/photo.jpg',
        publicUrl: 'https://example.com/photo.jpg',
        sortOrder: 0,
        sizeBytes: 128,
        mimeType: 'image/jpeg',
        createdAt,
      },
    ],
    moderationRevisions: [],
  };

  const service = new AdminService(
    {
      listing: {
        findMany: async () => [baseListing],
        count: async () => 1,
      },
      user: { count: async () => 0 },
      userPresence: { count: async () => 0 },
      supportTicket: { count: async () => 0 },
      report: { count: async () => 0 },
      feedAd: { count: async () => 0 },
      promotion: { aggregate: async () => ({ _sum: { price: 0 } }) },
      walletTransaction: { aggregate: async () => ({ _sum: { amount: 0 } }) },
      $queryRaw: async (sql: { text: string }) => sql.text.includes('count(*)') ? [{ count: BigInt(1) }] : [{ id: baseListing.id }],
    } as any,
    { countToday: async () => 0, listToday: async () => ({ items: [] }) } as any,
    { countToday: async () => 0, listToday: async () => ({ items: [] }) } as any,
    { countToday: async () => 0, listToday: async () => ({ items: [] }) } as any,
    {} as any,
    {} as any,
    { notifyApprovedListing: async () => undefined } satisfies Pick<SavedSearchAlertsService, 'notifyApprovedListing'> as unknown as SavedSearchAlertsService,
    {
      deleteUser: async () => {
        throw new Error('Unexpected account deletion in this test');
      },
    } satisfies Pick<AccountDeletionService, 'deleteUser'> as unknown as AccountDeletionService,
  );

  const response = await service.getModerationQueue();

  assert.equal(response.total, 1);
  assert.equal(response.pendingModeration, 1);
  assert.deepEqual(
    response.items.map((item: { id: string }) => item.id),
    ['listing-valid'],
  );
});

test('recent moderation history sorts all listing statuses by last update', async () => {
  let capturedOrderBy: unknown;
  let capturedWhere: unknown;
  const service = new AdminService(
    {
      listing: {
        findMany: async (args: Record<string, unknown>) => {
          capturedOrderBy = args.orderBy;
          capturedWhere = args.where;
          return [];
        },
        count: async () => 0,
      },
      $queryRaw: async () => [{ count: BigInt(0) }],
    } as any,
    {} as any,
    {} as any,
    {} as any,
    {} as any,
    {} as any,
    undefined,
    {} as any,
  );

  await service.listListings({ status: 'recent' });

  assert.deepEqual(capturedOrderBy, [{ updatedAt: 'desc' }, { id: 'desc' }]);
  assert.deepEqual(capturedWhere, { deletedAt: null });
});

test('users list excludes soft-deleted users', async () => {
  let capturedWhere: Record<string, unknown> | undefined;

  const service = new AdminService(
    {
      listing: {
        findMany: async () => [],
        count: async () => 0,
      },
      user: {
        findMany: async (args: Record<string, unknown>) => {
          capturedWhere = args['where'] as Record<string, unknown> | undefined;
          return [];
        },
        count: async () => 0,
      },
      userPresence: { count: async () => 0 },
      supportTicket: { count: async () => 0 },
      report: { count: async () => 0 },
      feedAd: { count: async () => 0 },
      promotion: { aggregate: async () => ({ _sum: { price: 0 } }) },
      walletTransaction: { aggregate: async () => ({ _sum: { amount: 0 } }) },
      $queryRaw: async () => [],
    } as any,
    { countToday: async () => 0, listToday: async () => ({ items: [] }) } as any,
    {} as any,
    {} as any,
    {} as any,
    {} as any,
    { notifyApprovedListing: async () => undefined } satisfies Pick<SavedSearchAlertsService, 'notifyApprovedListing'> as unknown as SavedSearchAlertsService,
    {
      deleteUser: async () => {
        throw new Error('Unexpected account deletion in this test');
      },
    } satisfies Pick<AccountDeletionService, 'deleteUser'> as unknown as AccountDeletionService,
  );

  await service.listUsers();

  assert.deepEqual(capturedWhere, {
    deletedAt: null,
    status: {
      not: UserStatus.DELETED,
    },
  });

  await service.listUsers({ search: 'member@example.com' });
  const searchWhere = capturedWhere as Record<string, unknown> | undefined;
  const searchConditions = (searchWhere?.['OR'] ?? []) as Array<
    Record<string, unknown>
  >;
  assert.ok(
    searchConditions.some(
      (condition) =>
        (condition['email'] as Record<string, unknown> | undefined)?.[
          'contains'
        ] === 'member@example.com',
    ),
  );
});

test('dashboard stats count spent wallet points for last 30 days', async () => {
  let capturedUserCountWhere: Record<string, unknown> | undefined;
  let capturedWalletAggregateWhere: Record<string, unknown> | undefined;
  const listingCountWheres: Array<Record<string, any>> = [];
  let zeroResultSearchWhere: any;

  const service = new AdminService(
    {
      listing: {
        count: async (args?: any) => {
          listingCountWheres.push(args?.where ?? {});
          return 0;
        },
        findMany: async () => [],
      },
      user: {
        count: async (args?: Record<string, unknown>) => {
          capturedUserCountWhere = args?.['where'] as
            | Record<string, unknown>
            | undefined;
          return 5;
        },
      },
      userPresence: { count: async () => 0 },
      supportTicket: { count: async () => 0 },
      report: { count: async () => 0 },
      feedAd: { count: async () => 0 },
      zeroResultSearch: {
        count: async (args: any) => {
          zeroResultSearchWhere = args.where;
          return 0;
        },
      },
      searchAttempt: { count: async () => 0 },
      walletTransaction: {
        aggregate: async (args: Record<string, unknown>) => {
          capturedWalletAggregateWhere =
            (args['where'] as Record<string, unknown> | undefined);
          return { _sum: { amount: 415 } };
        },
        groupBy: async () => [],
      },
      payment: {
        aggregate: async () => ({ _sum: { amountRub: null } }),
      },
      $queryRaw: async () => {
        return [
        {
          count: BigInt(0),
          total_amount_rub: '0',
          total_points: BigInt(0),
          purchases_count: BigInt(0),
          unique_buyers_count: BigInt(0),
        },
        ];
      },
    } as any,
    { countToday: async () => 0, listToday: async () => ({ items: [] }) } as any,
    {} as any,
    {} as any,
    {} as any,
    {} as any,
    { notifyApprovedListing: async () => undefined } satisfies Pick<SavedSearchAlertsService, 'notifyApprovedListing'> as unknown as SavedSearchAlertsService,
    {
      deleteUser: async () => {
        throw new Error('Unexpected account deletion in this test');
      },
    } satisfies Pick<AccountDeletionService, 'deleteUser'> as unknown as AccountDeletionService,
  );

  const result = await service.getDashboardStats(
    new Date('2027-01-01T00:01:00+03:00'),
  );

  assert.equal(result.stats.spentPoints30d, 415);
  assert.deepEqual(capturedUserCountWhere, {
    deletedAt: null,
    status: {
      not: UserStatus.DELETED,
    },
  });
  assert.equal(
    capturedWalletAggregateWhere?.['type'],
    WalletTransactionType.SPEND,
  );
  assert.equal(
    typeof (capturedWalletAggregateWhere?.['createdAt'] as Record<string, unknown>)
      ?.['gte'],
    'object',
  );
  const sales30dWhere = listingCountWheres.find(
    (where) => where.status === ListingStatus.SOLD && where.archivedAt,
  );
  assert.ok(sales30dWhere?.archivedAt.gte instanceof Date);
  assert.equal(
    listingCountWheres.some(
      (where) => where.status === ListingStatus.SOLD && where.updatedAt,
    ),
    false,
  );
  assert.equal(
    zeroResultSearchWhere.createdAt.gte.toISOString(),
    '2026-12-31T21:00:00.000Z',
  );
});

test('Moscow calendar bounds cross day, month and year at Moscow midnight', () => {
  const before = moscowCalendarBounds(new Date('2026-12-31T20:59:00.000Z'));
  const midnight = moscowCalendarBounds(new Date('2026-12-31T21:00:00.000Z'));
  const after = moscowCalendarBounds(new Date('2026-12-31T21:01:00.000Z'));

  assert.equal(before.year, 2026);
  assert.equal(before.month, 12);
  assert.equal(midnight.year, 2027);
  assert.equal(midnight.month, 1);
  assert.equal(after.year, 2027);
  assert.equal(after.dayStart.toISOString(), '2026-12-31T21:00:00.000Z');
  assert.equal(after.monthStart.toISOString(), '2026-12-31T21:00:00.000Z');
  assert.equal(after.yearStart.toISOString(), '2026-12-31T21:00:00.000Z');
});

test('dashboard revenue uses credited successful YooKassa payments and Moscow calendar days', async () => {
  const wheres: any[] = [];
  const totals = ['1250.50', '8400.00', '29100.25'];
  const service = new AdminService(
    {
      payment: {
        aggregate: async (args: any) => {
          wheres.push(args.where);
          return { _sum: { amountRub: totals[wheres.length - 1] } };
        },
      },
    } as any,
    {} as any, {} as any, {} as any, {} as any, {} as any,
    undefined, {} as any,
  );
  const now = new Date('2027-01-10T10:00:00.000Z');

  const result = await service.getDashboardRevenue(now);

  assert.deepEqual(result, {
    todayRub: 1250.5,
    days7Rub: 8400,
    days30Rub: 29100.25,
  });
  assert.deepEqual(
    wheres.map((where) => where.creditedAt.gte.toISOString()),
    [
      '2027-01-09T21:00:00.000Z',
      '2027-01-03T21:00:00.000Z',
      '2026-12-11T21:00:00.000Z',
    ],
  );
  for (const where of wheres) {
    assert.equal(where.provider, PaymentProvider.YOOKASSA);
    assert.equal(where.status, PaymentStatus.SUCCEEDED);
    assert.equal(where.currency, 'RUB');
    assert.equal(where.creditedAt.lte, now);
  }
});

test('dashboard promotions count only successful promotion spends by real type', async () => {
  let capturedWhere: any;
  const service = new AdminService(
    {
      walletTransaction: {
        groupBy: async (args: any) => {
          capturedWhere = args.where;
          return [
            {
              reason: WalletTransactionReason.PROMOTION_BUMP,
              _count: { _all: 2 },
              _sum: { amount: 50 },
            },
            {
              reason: WalletTransactionReason.PROMOTION_VIP,
              _count: { _all: 1 },
              _sum: { amount: 125 },
            },
          ];
        },
      },
    } as any,
    {} as any, {} as any, {} as any, {} as any, {} as any,
    undefined, {} as any,
  );

  const result = await service.getDashboardPromotions(
    new Date('2027-01-01T00:01:00+03:00'),
  );

  assert.deepEqual(result, {
    byType: { bump: 2, vip: 1, showcase: 0, turbo: 0 },
    total: 3,
    pointsSpent: 175,
  });
  assert.equal(capturedWhere.type, WalletTransactionType.SPEND);
  assert.deepEqual(capturedWhere.reason.in, [
    WalletTransactionReason.PROMOTION_BUMP,
    WalletTransactionReason.PROMOTION_VIP,
    WalletTransactionReason.PROMOTION_SHOWCASE,
    WalletTransactionReason.PROMOTION_TURBO,
  ]);
  assert.equal(
    capturedWhere.createdAt.gte.toISOString(),
    '2026-12-31T21:00:00.000Z',
  );
});

test('targeted payments and promotions scopes return both new dashboard blocks', async () => {
  const service = new AdminService(
    {} as any, {} as any, {} as any, {} as any, {} as any, {} as any,
    undefined, {} as any,
  );
  (service as any).getPointsPurchasesSummary = async () => ({
    purchasesCount: 2,
  });
  (service as any).getDashboardRevenue = async () => ({ todayRub: 1250 });
  (service as any).getDashboardPromotions = async () => ({ total: 11 });

  const result = await service.getDashboardMetrics(
    'payments,promotions',
    new Date('2027-01-01T10:00:00.000Z'),
  );

  assert.deepEqual(result.scopes, ['payments', 'promotions']);
  assert.deepEqual(result.stats, {
    pointsPurchasesMonth: { purchasesCount: 2 },
    revenue: { todayRub: 1250 },
    promotionsToday: { total: 11 },
  });
});

test('admin month and day ranges use Moscow boundaries while week stays rolling', () => {
  const service = new AdminService(
    {} as any,
    {} as any,
    {} as any,
    {} as any,
    {} as any,
    {} as any,
    undefined,
    {} as any,
  );
  const now = new Date('2026-12-31T21:01:00.000Z');
  const month = (service as any).resolveAnalyticsRange({ period: 'month' }, now);
  const day = (service as any).resolveAnalyticsRange({ period: 'day' }, now);
  const week = (service as any).resolveAnalyticsRange({ period: 'week' }, now);
  const purchases = (service as any).resolvePointsPurchasesRange({}, now);

  assert.equal(month.gte.toISOString(), '2026-12-31T21:00:00.000Z');
  assert.equal(day.gte.toISOString(), '2026-12-31T21:00:00.000Z');
  assert.equal(
    week.gte.toISOString(),
    new Date(now.getTime() - 7 * 24 * 60 * 60 * 1000).toISOString(),
  );
  assert.equal(purchases.fromDate.toISOString(), '2026-12-31T21:00:00.000Z');
});

test('promotion day and month summary use Moscow calendar boundaries', async () => {
  const countWheres: any[] = [];
  const aggregateWheres: any[] = [];
  const service = new AdminService(
    {
      promotion: {
        updateMany: async () => ({ count: 0 }),
        count: async (args: any) => {
          countWheres.push(args.where);
          return 0;
        },
        aggregate: async (args: any) => {
          aggregateWheres.push(args.where);
          return { _sum: { costBonus: 0, impressionsCount: 0, clicksCount: 0 } };
        },
      },
    } as any,
    {} as any,
    {} as any,
    {} as any,
    {} as any,
    {} as any,
    undefined,
    {} as any,
  );
  const now = new Date('2026-12-31T21:01:00.000Z');

  await service.getPromotionsSummary(now);

  assert.ok(
    countWheres.some(
      (where) =>
        where.endsAt?.gte?.toISOString() === '2026-12-31T21:00:00.000Z',
    ),
  );
  assert.ok(
    aggregateWheres.some(
      (where) =>
        where.createdAt?.gte?.toISOString() === '2026-12-31T21:00:00.000Z',
    ),
  );
});

test('admin registration stats aggregate users by selected year without personal data', async () => {
  const now = moscowNow();
  const currentYear = now.getUTCFullYear();
  const previousYear = currentYear - 1;
  const currentMonth = now.getUTCMonth() + 1;
  const firstCreatedAt = new Date(Date.UTC(previousYear, 5, 10));
  const queryYears: number[] = [];
  const countRanges: Array<{ gte: Date; lt: Date }> = [];
  let earliestUserWhere: unknown = 'not-called';

  const service = new AdminService(
    {
      user: {
        count: async (args?: any) => {
          const registrationMethod = args?.where?.registrationMethod;
          if (registrationMethod === 'PHONE') return 4;
          if (registrationMethod === 'EMAIL') return 3;
          if (registrationMethod === 'LEGACY_UNKNOWN') return 2;
          const createdAt = args?.where?.createdAt;
          if (createdAt?.gte && createdAt?.lt) {
            countRanges.push({ gte: createdAt.gte, lt: createdAt.lt });
            const rangeMs =
              createdAt.lt.getTime() - createdAt.gte.getTime();
            return rangeMs <= 24 * 60 * 60 * 1000 ? 1 : 2;
          }
          return 9;
        },
        findFirst: async (args: any) => {
          earliestUserWhere = args.where;
          return { createdAt: firstCreatedAt };
        },
      },
      $queryRaw: async (
        strings: TemplateStringsArray,
        ...values: unknown[]
      ) => {
        assert.ok(strings.join('').includes('GROUP BY month'));
        const yearStart = values.find(
          (value) =>
            value instanceof Date &&
            value.getUTCMonth() === 11 &&
            value.getUTCDate() === 31 &&
            value.getUTCHours() === 21,
        ) as Date;
        const moscowYear = yearStart.getUTCFullYear() + 1;
        queryYears.push(moscowYear);
        if (moscowYear === currentYear) {
          return [
            { month: currentMonth, count: BigInt(2) },
            { month: Math.max(currentMonth - 2, 1), count: BigInt(3) },
          ];
        }
        return [
          { month: 12, count: BigInt(4) },
          { month: 6, count: BigInt(1) },
        ];
      },
    } as any,
    { countToday: async () => 0, listToday: async () => ({ items: [] }) } as any,
    {} as any,
    {} as any,
    {} as any,
    {} as any,
    { notifyApprovedListing: async () => undefined } satisfies Pick<SavedSearchAlertsService, 'notifyApprovedListing'> as unknown as SavedSearchAlertsService,
    {
      deleteUser: async () => {
        throw new Error('Unexpected account deletion in this test');
      },
    } satisfies Pick<AccountDeletionService, 'deleteUser'> as unknown as AccountDeletionService,
  );

  const currentStats = await service.getUserRegistrationStats({
    year: currentYear,
  });
  const previousStats = await service.getUserRegistrationStats({
    year: previousYear,
  });
  for (const futureYear of [2027, 2028, 2030, 2035, 2050, 2100, 2101]) {
    const futureStats = await service.getUserRegistrationStats({
      year: futureYear,
    });
    assert.equal(futureStats.year, futureYear);
  }

  assert.deepEqual(queryYears, [
    currentYear,
    previousYear,
    2027,
    2028,
    2030,
    2035,
    2050,
    2100,
    2101,
  ]);
  assert.equal(earliestUserWhere, undefined);
  assert.ok(
    countRanges.some(
      (range) =>
        range.lt.getTime() - range.gte.getTime() === 24 * 60 * 60 * 1000 &&
        range.gte.getUTCHours() === 21,
    ),
  );
  assert.equal(currentStats.total_users, 9);
  assert.equal(currentStats.todayCount, 1);
  assert.equal(currentStats.yesterday_count, 1);
  assert.equal(currentStats.last_7_days_count, 2);
  assert.equal(currentStats.current_month_count, 2);
  assert.equal(currentStats.phone_registration_count, 4);
  assert.equal(currentStats.email_registration_count, 3);
  assert.equal(currentStats.unknown_registration_count, 2);
  assert.equal(
    currentStats.phone_registration_count +
      currentStats.email_registration_count +
      currentStats.unknown_registration_count,
    currentStats.total_users,
  );
  assert.deepEqual(currentStats.available_years, [previousYear, currentYear]);
  assert.equal(currentStats.months[0].month, currentMonth);
  assert.equal(currentStats.months[0].count, 2);
  if (currentMonth >= 2) {
    assert.equal(currentStats.months[1].count, 0);
  }
  assert.equal(
    currentStats.months.find((item: any) => item.month === Math.max(currentMonth - 2, 1))?.count,
    3,
  );
  assert.equal(previousStats.months[0].month, 12);
  assert.equal(previousStats.months[0].count, 4);
  assert.equal(previousStats.months.at(-1)?.month, 6);
  assert.equal(previousStats.months.at(-1)?.count, 1);
  await assert.rejects(
    () => service.getUserRegistrationStats({ year: 9999 }),
    BadRequestException,
  );
  const serialized = JSON.stringify(currentStats);
  assert.equal(serialized.includes('"phone":'), false);
  assert.equal(serialized.includes('"email":'), false);
  assert.equal(serialized.includes('display_name'), false);
});

test('admin registration stats returns empty months without users', async () => {
  const service = new AdminService(
    {
      user: {
        count: async () => 0,
        findFirst: async () => null,
      },
      $queryRaw: async () => [],
    } as any,
    { countToday: async () => 0, listToday: async () => ({ items: [] }) } as any,
    {} as any,
    {} as any,
    {} as any,
    {} as any,
    { notifyApprovedListing: async () => undefined } satisfies Pick<SavedSearchAlertsService, 'notifyApprovedListing'> as unknown as SavedSearchAlertsService,
    {
      deleteUser: async () => {
        throw new Error('Unexpected account deletion in this test');
      },
    } satisfies Pick<AccountDeletionService, 'deleteUser'> as unknown as AccountDeletionService,
  );

  const stats = await service.getUserRegistrationStats({});

  assert.equal(stats.total_users, 0);
  assert.equal(stats.todayCount, 0);
  assert.equal(stats.yesterday_count, 0);
  assert.equal(stats.last_7_days_count, 0);
  assert.equal(stats.current_month_count, 0);
  assert.equal(stats.phone_registration_count, 0);
  assert.equal(stats.email_registration_count, 0);
  assert.equal(stats.unknown_registration_count, 0);
  assert.deepEqual(stats.months, []);
});

test('non-admin user cannot access admin guarded endpoints', () => {
  const guard = new AdminGuard();

  assert.throws(
    () =>
      guard.canActivate({
        switchToHttp: () => ({
          getRequest: () => ({
            authUser: {
              userId: 'user-1',
              sessionId: 'session-1',
              role: 'user',
            },
          }),
        }),
      } as any),
    /Доступ разрешён только администраторам/,
  );
});

test('referral search returns user A personal stats and not app summary', async () => {
  const { service, users } = createReferralSearchService();

  const result = await service.listReferrals({ search: 'Alice' });
  const item = result.items[0] as any;

  assert.equal(result.items.length, 1);
  assert.equal(item.inviter.id, users.a.id);
  assert.equal(item.openedCount, 2);
  assert.equal(item.registeredCount, 1);
  assert.equal(item.rewardedCount, 1);
  assert.equal(item.referralPoints, 50);
  assert.equal(item.unfinishedCount, 1);
  assert.equal(item.rejectedCount, 1);
});

test('referral search returns different stats for users A and B', async () => {
  const { service, users } = createReferralSearchService();

  const resultA = await service.listReferrals({ search: 'Alice' });
  const resultB = await service.listReferrals({ search: 'Bob' });
  const itemA = resultA.items[0] as any;
  const itemB = resultB.items[0] as any;

  assert.equal(itemA.inviter.id, users.a.id);
  assert.equal(itemB.inviter.id, users.b.id);
  assert.notDeepEqual(
    {
      opened: itemA.openedCount,
      registered: itemA.registeredCount,
      rewarded: itemA.rewardedCount,
      points: itemA.referralPoints,
    },
    {
      opened: itemB.openedCount,
      registered: itemB.registeredCount,
      rewarded: itemB.rewardedCount,
      points: itemB.referralPoints,
    },
  );
});

test('referral search supports phone, nickname/name, referralCode and userId', async () => {
  const { service, users } = createReferralSearchService();

  const byPhone = await service.listReferrals({ search: '+7 (999) 111-22-33' });
  const byNickname = await service.listReferrals({ search: 'alice_nick' });
  const byName = await service.listReferrals({ search: 'Alice' });
  const byReferralCode = await service.listReferrals({
    search: buildReferralCode(users.b.id),
  });
  const byUserId = await service.listReferrals({ userId: users.b.id });

  assert.equal((byPhone.items[0] as any).inviter.id, users.a.id);
  assert.equal((byNickname.items[0] as any).inviter.id, users.a.id);
  assert.equal((byName.items[0] as any).inviter.id, users.a.id);
  assert.equal((byReferralCode.items[0] as any).inviter.id, users.b.id);
  assert.equal((byUserId.items[0] as any).inviter.id, users.b.id);
});

test('referral search returns empty items for no matches', async () => {
  const { service } = createReferralSearchService();

  const result = await service.listReferrals({ search: 'nobody' });

  assert.deepEqual(result.items, []);
});

test('empty referral search keeps global inviter list separate from summary', async () => {
  const { service } = createReferralSearchService();

  const list = await service.listReferrals({});
  const summary = await service.getReferralSummary({});

  assert.equal(list.items.length, 2);
  assert.equal(summary.newRegistrationsByInvite, 2);
  assert.equal(summary.rewardedReferralBonuses, 2);
  assert.equal(summary.referralPointsAwarded, 80);
  assert.equal((list.items[0] as any).newRegistrationsByInvite, undefined);
  assert.equal((list.items[0] as any).referralPointsAwarded, undefined);
});

test('moderator cannot approve listing without photos', async () => {
  const service = createApproveListingService({
    photos: [],
    status: ListingStatus.PENDING,
  });

  await assert.rejects(
    () => service.approveListing('listing-1', adminUser),
    (error) =>
      error instanceof BadRequestException &&
      error.message === 'LISTING_PHOTO_REQUIRED',
  );
});

test('moderator can approve listing with one photo', async () => {
  let updateArgs: Record<string, any> | undefined;
  const service = createApproveListingService({
    photos: [listingPhoto('photo-1')],
    status: ListingStatus.PENDING,
    onUpdate: (args) => {
      updateArgs = args;
    },
  });

  const response = await service.approveListing('listing-1', adminUser);

  assert.equal(updateArgs?.data.status, ListingStatus.APPROVED);
  assert.ok(updateArgs?.data.publishedAt instanceof Date);
  assert.equal(response.listing.status, 'approved');
  assert.equal(response.listing.photo_urls.length, 1);
});

test('moderator approval records price reduction from public snapshot', async () => {
  let updateArgs: Record<string, any> | undefined;
  const service = createApproveListingService({
    photos: [listingPhoto('photo-1')],
    status: ListingStatus.PENDING,
    price: BigInt(9000),
    moderationSnapshot: {
      price: '10000',
    },
    onUpdate: (args) => {
      updateArgs = args;
    },
  });

  await service.approveListing('listing-1', adminUser);

  assert.equal(updateArgs?.data.previousPrice, BigInt(10000));
  assert.ok(updateArgs?.data.priceReducedAt instanceof Date);
});

test('moderator approval clears price reduction on public increase', async () => {
  let updateArgs: Record<string, any> | undefined;
  const service = createApproveListingService({
    photos: [listingPhoto('photo-1')],
    status: ListingStatus.PENDING,
    price: BigInt(11000),
    moderationSnapshot: {
      price: '9000',
    },
    onUpdate: (args) => {
      updateArgs = args;
    },
  });

  await service.approveListing('listing-1', adminUser);

  assert.equal(updateArgs?.data.previousPrice, null);
  assert.equal(updateArgs?.data.priceReducedAt, null);
});

test('moderator approval preserves OEM fields on pending listing', async () => {
  const service = createApproveListingService({
    photos: [listingPhoto('photo-1')],
    status: ListingStatus.PENDING,
    oemPartNumber: '81150-06C70',
    oemPartNumberNormalized: '8115006C70',
  });

  const response = await service.approveListing('listing-1', adminUser);

  assert.equal(response.listing.oem_part_number, '81150-06C70');
});

test('re-moderation without photos is rejected', async () => {
  const service = createApproveListingService({
    photos: [],
    status: ListingStatus.REJECTED,
  });

  await assert.rejects(
    () => service.approveListing('listing-1', adminUser),
    (error) =>
      error instanceof BadRequestException &&
      error.message === 'LISTING_PHOTO_REQUIRED',
  );
});

test('moderator approval rejects incomplete pending listing with placeholder title', async () => {
  const service = createApproveListingService({
    photos: [listingPhoto('photo-1')],
    status: ListingStatus.PENDING,
    title: LISTING_DRAFT_TITLE_PLACEHOLDER,
  });

  await assert.rejects(
    () => service.approveListing('listing-1', adminUser),
    (error) =>
      error instanceof BadRequestException &&
      error.message === 'LISTING_PUBLICATION_NOT_READY',
  );
});

test('points purchases summary serializes successful paid totals', async () => {
  const service = new AdminService(
    {
      $queryRaw: async () => [
        {
          total_amount_rub: '24500.00',
          total_points: BigInt(24500),
          purchases_count: BigInt(37),
          unique_buyers_count: BigInt(18),
        },
      ],
    } as any,
    {} as any,
    {} as any,
    {} as any,
    {} as any,
    {} as any,
    { notifyApprovedListing: async () => undefined } satisfies Pick<SavedSearchAlertsService, 'notifyApprovedListing'> as unknown as SavedSearchAlertsService,
    {
      deleteUser: async () => {
        throw new Error('Unexpected account deletion in this test');
      },
    } satisfies Pick<AccountDeletionService, 'deleteUser'> as unknown as AccountDeletionService,
  );

  const result = await service.getPointsPurchasesSummary({
    from: '2026-08-01T00:00:00.000Z',
    to: '2026-08-08T12:00:00.000Z',
  });

  assert.equal(result.totalAmountRub, 24500);
  assert.equal(result.totalPoints, 24500);
  assert.equal(result.purchasesCount, 37);
  assert.equal(result.uniqueBuyersCount, 18);
});

test('raffle summary uses successful credited purchases and ticket totals', async () => {
  let sql = '';
  let parameters: unknown[] = [];
  const service = new AdminService(
    { $queryRaw: async (query: { strings: string[]; values: unknown[] }) => {
      sql = query.strings.join(' ');
      parameters = query.values;
      return [{ participants: BigInt(2), tickets: BigInt(3), amount: '1700.00' }];
    } } as any,
    {} as any, {} as any, {} as any, {} as any, {} as any,
    {} as any, {} as any,
  );
  const result = await service.getRaffleSummary({
    from: '2026-08-01T00:00:00.000Z', to: '2026-08-31T23:59:59.999Z',
    ticketPrice: '2100',
  });
  assert.equal(result.participants, 2);
  assert.equal(result.tickets, 3);
  assert.equal(result.amountRub, 1700);
  assert.equal(result.ticketPriceRub, '2100');
  assert.match(sql, /FLOOR\(total_rub \/ /);
  assert.match(sql, /HAVING SUM\(p\."amount_rub" - p\."refunded_amount_rub"\) >= /);
  assert.match(sql, /p\."is_test" = false/);
  assert.match(sql, /GROUP BY p\."user_id"/);
  assert.equal(parameters.filter((value) => String(value) === '2100').length, 2);
  assert.ok(parameters.includes('SUCCEEDED'));
  assert.ok(parameters.includes('YOOKASSA'));
  assert.ok(parameters.includes('POINTS_PURCHASE'));
  assert.match(sql, /credited_at/);
  assert.match(sql, /wallet_transactions/);
});

test('raffle participant page keeps one row per user and full admin phone', async () => {
  const userId = '11111111-1111-4111-8111-111111111111';
  const date = new Date('2026-08-08T12:00:00.000Z');
  const service = new AdminService(
    { $queryRaw: async () => [{ user_id: userId, display_name: 'Иван', name: '',
      phone: '+79991112233', total_rub: '1200.00',
      first_at: date, last_at: date }] } as any,
    {} as any, {} as any, {} as any, {} as any, {} as any,
    {} as any, {} as any,
  );
  const result = await service.listRaffleParticipants({
    from: '2026-08-01T00:00:00.000Z', to: '2026-08-31T23:59:59.999Z',
    ticketPrice: '500', limit: 1,
  });
  assert.deepEqual(result.items.map((item) => [item.tickets, item.remainderRub, item.phone]),
    [[2, 200, '+79991112233']]);
  assert.equal(result.nextCursor, null);
});

test('raffle ticket page expands only a bounded page with stable ticket numbers', async () => {
  let sql = '';
  const service = new AdminService(
    { $queryRaw: async (query: { strings: string[] }) => {
      sql = query.strings.join(' ');
      return [
        { ticket_no: 41n, user_id: '11111111-1111-4111-8111-111111111111',
          display_name: 'Иван', name: '', phone: '+79991112233' },
        { ticket_no: 42n, user_id: '11111111-1111-4111-8111-111111111111',
          display_name: 'Иван', name: '', phone: '+79991112233' },
        { ticket_no: 43n, user_id: '22222222-2222-4222-8222-222222222222',
          display_name: 'Анна', name: '', phone: '+79994445566' },
      ];
    } } as any,
    {} as any, {} as any, {} as any, {} as any, {} as any,
    {} as any, {} as any,
  );
  const result = await service.listRaffleTickets({
    from: '2026-08-01T00:00:00.000Z', to: '2026-08-31T23:59:59.999Z',
    ticketPrice: '500', limit: 2, cursor: '40',
  });

  assert.deepEqual(result.items.map((item) => item.ticketNumber), ['41', '42']);
  assert.equal(result.nextCursor, '42');
  assert.match(sql, /generate_series/);
  assert.match(sql, /SUM\(ticket_count\) OVER/);
  assert.match(sql, /LIMIT/);
});

test('raffle rejects zero, negative, missing and fractional ticket prices before querying', async () => {
  const service = new AdminService(
    { $queryRaw: async () => { throw new Error('Database must not be queried'); } } as any,
    {} as any, {} as any, {} as any, {} as any, {} as any,
    {} as any, {} as any,
  );
  for (const ticketPrice of [0, -1, undefined, 1.5, '', '0', '-1', '1.5']) {
    await assert.rejects(
      () => service.getRaffleSummary({
        from: '2026-08-01T00:00:00.000Z',
        to: '2026-08-31T23:59:59.999Z',
        ticketPrice,
      } as any),
      BadRequestException,
    );
  }
});

test('raffle freeze is atomic and repeated request returns the same snapshot', async () => {
  const snapshot = {
    id: '11111111-1111-4111-8111-111111111111',
    from: new Date('2026-10-01T00:00:00.000Z'),
    to: new Date('2026-10-31T23:59:59.999Z'),
    ticketPriceRub: { toString: () => '1000' },
    participantsCount: 2,
    ticketsCount: 5n,
    amountRub: { toString: () => '5200' },
    createdAt: new Date('2026-11-01T00:00:00.000Z'),
  };
  let existing: typeof snapshot | null = null;
  let inserts = 0;
  const transaction = {
    raffleSnapshot: {
      findUnique: async () => existing,
      create: async () => { existing = snapshot; return snapshot; },
    },
    $executeRaw: async () => { inserts += 1; return 1; },
  };
  const prisma = {
    raffleSnapshot: { findUnique: async () => existing },
    $transaction: async (handler: (client: typeof transaction) => Promise<unknown>) => handler(transaction),
  };
  const service = new AdminService(
    prisma as any, {} as any, {} as any, {} as any, {} as any, {} as any,
    {} as any, {} as any,
  );
  const query = {
    from: '2026-10-01T00:00:00.000Z',
    to: '2026-10-31T23:59:59.999Z',
    ticketPrice: '1000',
  };

  const first = await service.freezeRaffle(query, adminUser);
  const repeated = await service.freezeRaffle(query, adminUser);

  assert.equal(first.snapshotId, snapshot.id);
  assert.equal(repeated.snapshotId, snapshot.id);
  assert.equal(inserts, 2);
});

test('points purchases list masks phone and returns cursor for next page', async () => {
  const createdAt = new Date('2026-08-08T12:00:00.000Z');
  const rows = [0, 1].map((index) => ({
    payment_id:
      index === 0
        ? '11111111-1111-4111-8111-111111111111'
        : '22222222-2222-4222-8222-222222222222',
    user_id: '33333333-3333-4333-8333-333333333333',
    display_name: 'Alice',
    username: 'alice_nick',
    phone: '+7 (999) 111-22-33',
    amount_rub: '500.00',
    points: 500,
    status: 'SUCCEEDED',
    created_at: createdAt,
  }));
  const service = new AdminService(
    {
      $queryRaw: async () => rows,
    } as any,
    {} as any,
    {} as any,
    {} as any,
    {} as any,
    {} as any,
    { notifyApprovedListing: async () => undefined } satisfies Pick<SavedSearchAlertsService, 'notifyApprovedListing'> as unknown as SavedSearchAlertsService,
    {
      deleteUser: async () => {
        throw new Error('Unexpected account deletion in this test');
      },
    } satisfies Pick<AccountDeletionService, 'deleteUser'> as unknown as AccountDeletionService,
  );

  const result = await service.listPointsPurchases({
    from: '2026-08-01T00:00:00.000Z',
    to: '2026-08-08T12:00:00.000Z',
    limit: 1,
  });

  assert.equal(result.items.length, 1);
  assert.equal((result.items[0] as any).phone, '***2233');
  assert.equal((result.items[0] as any).status, 'Оплачено');
  assert.equal(result.nextCursor != null, true);
});

function createReferralSearchService() {
  const now = new Date('2026-08-04T10:00:00.000Z');
  const users = {
    a: referralUser({
      id: '11111111-1111-4111-8111-111111111111',
      displayName: 'alice_nick',
      name: 'Alice A',
      phone: '+79991112233',
      createdAt: now,
    }),
    b: referralUser({
      id: '22222222-2222-4222-8222-222222222222',
      displayName: 'bob_nick',
      name: 'Bob B',
      phone: '+79994445566',
      createdAt: now,
    }),
    invitedA: referralUser({
      id: '33333333-3333-4333-8333-333333333333',
      displayName: 'invited_a',
      name: 'Invited A',
      phone: '+79990000001',
      createdAt: now,
    }),
    invitedB: referralUser({
      id: '44444444-4444-4444-8444-444444444444',
      displayName: 'invited_b',
      name: 'Invited B',
      phone: '+79990000002',
      createdAt: now,
    }),
  };
  const referrals = [
    referralRecord({
      id: 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',
      inviter: users.a,
      invited: users.invitedA,
      rewardStatus: ReferralRewardStatus.REWARDED,
      rewardAmount: 50,
      openedAt: now,
      registeredAt: now,
    }),
    referralRecord({
      id: 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',
      inviter: users.a,
      invited: null,
      rewardStatus: ReferralRewardStatus.NOT_REWARDED,
      rewardAmount: 0,
      openedAt: now,
      registeredAt: null,
      failureReason: 'USER_ALREADY_REGISTERED',
    }),
    referralRecord({
      id: 'cccccccc-cccc-4ccc-8ccc-cccccccccccc',
      inviter: users.b,
      invited: users.invitedB,
      rewardStatus: ReferralRewardStatus.REWARDED,
      rewardAmount: 30,
      openedAt: now,
      registeredAt: now,
    }),
  ];
  const allUsers = Object.values(users);
  const prisma = {
    user: {
      findMany: async (args: any) => allUsers.filter((user) => matchesUserWhere(user, args.where)),
      findFirst: async (args: any) =>
        allUsers.find((user) => user.id === args.where.id) ?? null,
    },
    referral: {
      findMany: async (args: any) => {
        const inviterUserId = args.where?.inviterUserId;
        if (inviterUserId) {
          return referrals.filter((item) => item.inviterUserId === inviterUserId);
        }
        return referrals;
      },
    },
    walletTransaction: {
      aggregate: async () => ({ _sum: { amount: 0 } }),
    },
  };

  const service = new AdminService(
    prisma as any,
    { countToday: async () => 0, listToday: async () => ({ items: [] }) } as any,
    {} as any,
    {} as any,
    {} as any,
    {} as any,
    { notifyApprovedListing: async () => undefined } satisfies Pick<SavedSearchAlertsService, 'notifyApprovedListing'> as unknown as SavedSearchAlertsService,
    {
      deleteUser: async () => {
        throw new Error('Unexpected account deletion in this test');
      },
    } satisfies Pick<AccountDeletionService, 'deleteUser'> as unknown as AccountDeletionService,
  );
  return { service, users };
}

function createApproveListingService(params: {
  photos: ReturnType<typeof listingPhoto>[];
  status: ListingStatus;
  title?: string;
  price?: bigint;
  oemPartNumber?: string | null;
  oemPartNumberNormalized?: string | null;
  moderationSnapshot?: Record<string, unknown>;
  onUpdate?: (args: Record<string, any>) => void;
}) {
  return new AdminService(
    {
      listing: {
        findUnique: async () =>
          listingForModeration(params.status, params.photos, {
            title: params.title,
            price: params.price,
            oemPartNumber: params.oemPartNumber,
            oemPartNumberNormalized: params.oemPartNumberNormalized,
            moderationSnapshot: params.moderationSnapshot,
          }),
        update: async (args: Record<string, any>) => {
          params.onUpdate?.(args);
          return {
            ...listingForModeration(
              (args.data as { status: ListingStatus }).status,
              params.photos,
              {
                price: params.price,
                title: params.title,
                previousPrice:
                  (args.data as { previousPrice?: bigint | null }).previousPrice ??
                  null,
                priceReducedAt:
                  (args.data as { priceReducedAt?: Date | null }).priceReducedAt ??
                  null,
                oemPartNumber: params.oemPartNumber,
                oemPartNumberNormalized: params.oemPartNumberNormalized,
              },
            ),
            rejectionReason:
              (args.data as { rejectionReason?: string | null }).rejectionReason ??
              null,
            moderationNote:
              (args.data as { moderationNote?: string | null }).moderationNote ??
              null,
            moderatedBy:
              (args.data as { moderatedBy?: string | null }).moderatedBy ?? null,
            moderatedAt:
              (args.data as { moderatedAt?: Date | null }).moderatedAt ?? null,
            publishedAt:
              (args.data as { publishedAt?: Date | null }).publishedAt ?? null,
          };
        },
      },
    } as any,
    {} as any,
    {
      createSystemNotification: async () => undefined,
    } as any,
    {} as any,
    {} as any,
    {} as any,
    { notifyApprovedListing: async () => undefined } satisfies Pick<SavedSearchAlertsService, 'notifyApprovedListing'> as unknown as SavedSearchAlertsService,
    {
      deleteUser: async () => {
        throw new Error('Unexpected account deletion in this test');
      },
    } satisfies Pick<AccountDeletionService, 'deleteUser'> as unknown as AccountDeletionService,
  );
}

function listingForModeration(
  status: ListingStatus,
  photos: ReturnType<typeof listingPhoto>[],
  options?: {
    title?: string;
    price?: bigint;
    previousPrice?: bigint | null;
    priceReducedAt?: Date | null;
    oemPartNumber?: string | null;
    oemPartNumberNormalized?: string | null;
    moderationSnapshot?: Record<string, unknown>;
  },
) {
  const now = new Date('2026-08-04T10:00:00.000Z');
  return {
    id: 'listing-1',
    ownerId: 'owner-1',
    ownerEmail: 'owner@example.com',
    ownerName: 'Owner',
    title: options?.title ?? 'Listing',
    description: 'Description',
    category: 'Другое',
    subcategory: '',
    price: options?.price ?? BigInt(100),
    previousPrice: options?.previousPrice ?? null,
    priceReducedAt: options?.priceReducedAt ?? null,
    phone: '79281234567',
    phoneHidden: false,
    city: 'Грозный',
    address: '',
    latitude: null,
    longitude: null,
    locationJson: {},
    delivery: {},
    car: null,
    dealType: null,
    realEstateType: null,
    clothesType: null,
    clothesSize: null,
    oemPartNumber: options?.oemPartNumber ?? null,
    oemPartNumberNormalized: options?.oemPartNumberNormalized ?? null,
    status,
    rejectionReason: null,
    moderationNote: null,
    moderatedBy: null,
    moderatedAt: null,
    publishedAt: null,
    archivedAt: null,
    deletedAt: null,
    viewCount: 0,
    createdAt: now,
    updatedAt: now,
    owner: {
      id: 'owner-1',
      email: 'owner@example.com',
      phone: '',
      phoneVerified: true,
      displayName: 'Owner',
      name: 'Owner',
      avatarUrl: null,
      photoUrl: null,
      status: UserStatus.ACTIVE,
      blockedAt: null,
      blockReason: null,
      lastLoginAt: null,
      createdAt: now,
      updatedAt: now,
      deletedAt: null,
      adminProfile: null,
    },
    photos,
    moderationRevisions: options?.moderationSnapshot
      ? [
          {
            snapshot: options.moderationSnapshot,
          },
        ]
      : [],
  };
}

function listingPhoto(id: string) {
  return {
    id,
    listingId: 'listing-1',
    storageBucket: 'local',
    storageKey: `listings/listing-1/${id}.jpg`,
    publicUrl: `https://cdn.example.com/${id}.jpg`,
    sortOrder: 0,
    sizeBytes: null,
    mimeType: 'image/jpeg',
    createdAt: new Date('2026-08-04T10:00:00.000Z'),
  };
}

function referralUser(overrides: Record<string, unknown>) {
  return {
    id: '',
    displayName: '',
    name: '',
    phone: null,
    avatarUrl: null,
    photoUrl: null,
    adminProfile: null,
    createdAt: new Date('2026-08-04T10:00:00.000Z'),
    updatedAt: new Date('2026-08-04T10:00:00.000Z'),
    ...overrides,
  };
}

function referralRecord(overrides: Record<string, unknown>) {
  const inviter = overrides.inviter as any;
  const invited = (overrides.invited as any | null) ?? null;
  return {
    id: '',
    inviter,
    invited,
    inviterUserId: inviter.id,
    invitedUserId: invited?.id ?? null,
    referralCode: buildReferralCode(inviter.id),
    openedAt: null,
    appOpenedAt: null,
    signupStartedAt: null,
    registeredAt: null,
    isNewUser: true,
    rewardStatus: ReferralRewardStatus.PENDING,
    rewardAmount: 0,
    rewardedAt: null,
    failureReason: null,
    walletTransactionId: null,
    createdAt: new Date('2026-08-04T10:00:00.000Z'),
    updatedAt: new Date('2026-08-04T10:00:00.000Z'),
    ...overrides,
  };
}

function matchesUserWhere(user: any, where: any) {
  const clauses = where?.OR ?? [];
  return clauses.some((clause: any) => {
    if (clause.id != null) return user.id === clause.id;
    if (clause.displayName?.contains != null) {
      return user.displayName.toLowerCase().includes(
        clause.displayName.contains.toLowerCase(),
      );
    }
    if (clause.name?.contains != null) {
      return user.name.toLowerCase().includes(clause.name.contains.toLowerCase());
    }
    if (clause.phone?.contains != null) {
      return (user.phone ?? '').includes(clause.phone.contains);
    }
    return false;
  });
}
