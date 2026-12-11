import { test } from 'node:test';
import assert from 'node:assert/strict';

import {
  DevicePlatform,
  NotificationScope,
  NotificationType,
  UserStatus,
} from '@prisma/client';

import { NotificationsService } from './notifications.service';

const baseDate = new Date('2026-06-30T10:00:00.000Z');

test('listInAppNotifications excludes chat message records', async () => {
  let capturedWhere: Record<string, unknown> | undefined;

  const service = new NotificationsService(
    {} as never,
    {
      userNotification: {
        count: async () => 2,
        findMany: async (args: Record<string, unknown>) => {
          capturedWhere = args['where'] as Record<string, unknown> | undefined;
          return [
            {
              id: 'notif-1',
              userId: 'user-1',
              scope: NotificationScope.PERSONAL,
              title: 'Поддержка',
              body: 'Ответ получен',
              isRead: false,
              createdAt: baseDate,
              type: NotificationType.SUPPORT,
              payload: {},
            },
          ];
        },
      },
      user: {
        findUnique: async () => ({
          lastNotificationsSeenAt: baseDate,
        }),
      },
    } as never,
    { emitNotificationNew: () => undefined } as never,
  );

  const result = await service.listInAppNotifications({
    userId: 'user-1',
    role: 'user',
  } as never);

  assert.deepEqual(capturedWhere, {
    OR: [
      { scope: NotificationScope.GLOBAL },
      { scope: NotificationScope.PERSONAL, userId: 'user-1' },
    ],
    type: {
      notIn: [NotificationType.CHAT_MESSAGE],
    },
  });
  assert.equal(result.items.length, 1);
  assert.equal(result.items[0].type, 'support');
});

test('markRead does not allow reading hidden chat notifications', async () => {
  let capturedWhere: Record<string, unknown> | undefined;

  const service = new NotificationsService(
    {} as never,
    {
      userNotification: {
        count: async () => 2,
        findFirst: async (args: Record<string, unknown>) => {
          capturedWhere = args['where'] as Record<string, unknown> | undefined;
          return null;
        },
      },
    } as never,
    { emitNotificationNew: () => undefined } as never,
  );

  await assert.rejects(
    () =>
      service.markRead(
        {
          userId: 'user-1',
          role: 'user',
        } as never,
        'chat-notif-1',
      ),
    /Notification not found/,
  );

  assert.deepEqual(capturedWhere, {
    id: 'chat-notif-1',
    OR: [
      { scope: NotificationScope.GLOBAL },
      { scope: NotificationScope.PERSONAL, userId: 'user-1' },
    ],
    type: {
      notIn: [NotificationType.CHAT_MESSAGE],
    },
  });
});

test('markAllSeen stores seen timestamp and returns updated counters', async () => {
  let userUpdateCalled = false;
  let updateManyCalled = false;
  let updateFilter: any;

  const service = new NotificationsService(
    {} as never,
    {
      $transaction: async (items: Array<Promise<unknown>>) => Promise.all(items),
      user: {
        update: async () => {
          userUpdateCalled = true;
          return { id: 'user-1' };
        },
      },
      userNotification: {
        count: async () => 2,
        updateMany: async (args: any) => {
          updateManyCalled = true;
          updateFilter = args.where;
          return { count: 2 };
        },
      },
    } as never,
    { emitNotificationNew: () => undefined } as never,
  );

  const result = await service.markAllSeen({
    userId: 'user-1',
    role: 'user',
  } as never);

  assert.equal(userUpdateCalled, true);
  assert.equal(updateManyCalled, true);
  assert.deepEqual(updateFilter.type.notIn, ['SAVED_SEARCH', 'FOLLOW']);
  assert.equal(result.updated_personal, 2);
  assert.ok(typeof result.global_seen_at === 'string');
});

test('sendToAll keeps media and link payload in serialized notification', async () => {
  const service = new NotificationsService(
    {} as never,
    {
      userNotification: {
        count: async () => 2,
        create: async ({ data }: Record<string, any>) => ({
          id: 'global-1',
          userId: null,
          scope: NotificationScope.GLOBAL,
          title: data.title,
          body: data.body,
          isRead: false,
          createdAt: baseDate,
          type: NotificationType.GENERIC,
          payload: data.payload,
        }),
      },
      chat: { aggregate: async () => ({ _sum: { unreadForBuyer: 3, unreadForSeller: 4 } }) },
      user: { findUnique: async () => ({ lastNotificationsSeenAt: baseDate }) },
      userDevice: {
        findMany: async () => [],
      },
    } as never,
    { emitNotificationNew: () => undefined } as never,
  );

  const result = await service.sendToAll({
    title: 'Новость',
    body: 'Текст',
    payload: {
      description: 'Подробности',
      imageUrl: 'https://cdn.example.com/misc/notification.jpg',
      actionUrl: 'https://t.me/atta_app',
    },
  });

  assert.equal(result.item.payload.description, 'Подробности');
  assert.equal(result.item.payload.actionUrl, 'https://t.me/atta_app');
  assert.equal(
    result.item.payload.imageUrl,
    'https://cdn.example.com/misc/notification.jpg',
  );
});

test('createSystemNotification emits personal realtime event for recipient only', async () => {
  const emitted: Array<{ notification: Record<string, unknown>; userId?: string }> = [];
  const service = new NotificationsService(
    {} as never,
    {
      userNotification: {
        count: async () => 2,
        create: async ({ data }: Record<string, any>) => ({
          id: 'personal-1',
          userId: data.userId,
          scope: NotificationScope.PERSONAL,
          title: data.title,
          body: data.body,
          isRead: false,
          createdAt: baseDate,
          type: NotificationType.SUPPORT,
          payload: data.payload,
        }),
      },
      chat: { aggregate: async () => ({ _sum: { unreadForBuyer: 3, unreadForSeller: 4 } }) },
      user: { findUnique: async () => ({ lastNotificationsSeenAt: baseDate }) },
      userDevice: {
        findMany: async () => [],
      },
    } as never,
    {
      emitNotificationNew: (
        notification: Record<string, unknown>,
        userId?: string,
      ) => {
        emitted.push({ notification, userId });
      },
    } as never,
  );

  const item = await service.createSystemNotification({
    userId: 'user-42',
    title: 'Ответ поддержки',
    body: 'Новое сообщение',
    type: NotificationType.SUPPORT,
    payload: {
      actionType: 'support_reply',
      ticketId: 'ticket-1',
    },
  });

  assert.equal(item.userId, 'user-42');
  assert.equal(emitted.length, 1);
  assert.equal(emitted[0].userId, 'user-42');
  assert.equal(emitted[0].notification['scope'], 'personal');
});

test('admin event notification targets only active admins and deduplicates by event key', async () => {
  const createdFor: string[] = [];
  const existingKeys = new Set<string>();
  let adminWhere: Record<string, unknown> | undefined;
  const userNotification = {
    findFirst: async ({ where }: Record<string, any>) =>
      existingKeys.has(`${where.userId}:${where.payload.equals}`)
        ? { id: 'existing' }
        : null,
    create: async ({ data }: Record<string, any>) => {
      const eventKey = data.payload.adminEventKey as string;
      existingKeys.add(`${data.userId}:${eventKey}`);
      createdFor.push(data.userId);
      return {
        id: `notification-${data.userId}`,
        userId: data.userId,
        scope: NotificationScope.PERSONAL,
        title: data.title,
        body: data.body,
        isRead: false,
        createdAt: baseDate,
        type: data.type,
        payload: data.payload,
      };
    },
  };
  const prisma = {
    user: {
      findMany: async ({ where }: Record<string, any>) => {
        adminWhere = where;
        return [{ id: 'admin-1' }, { id: 'admin-2' }];
      },
      findUnique: async () => ({ lastNotificationsSeenAt: baseDate }),
    },
    userNotification,
    userDevice: { findMany: async () => [] },
    chat: { aggregate: async () => ({ _sum: {} }) },
    $transaction: async (handler: (tx: unknown) => Promise<unknown>) =>
      handler({
        userNotification,
        userDevice: { findMany: async () => [] },
        adminPushDelivery: {
          createMany: async () => ({ count: 0 }),
          updateMany: async () => ({ count: 0 }),
        },
        $executeRaw: async () => 1,
        $queryRaw: async () => [],
      }),
  };
  const service = new NotificationsService(
    {} as never,
    prisma as never,
    { emitNotificationNew: () => undefined } as never,
  );
  const params = {
    eventKey: 'admin_moderation:listing-1:revision-1',
    title: 'ATTA — Модерация',
    body: 'Новое объявление ожидает проверки.',
    type: NotificationType.MODERATION,
    payload: {
      actionType: 'admin_moderation_new',
      listingId: 'listing-1',
    },
  };

  await service.createAdminEventNotifications(params);
  await service.createAdminEventNotifications(params);

  assert.deepEqual(createdFor, ['admin-1', 'admin-2']);
  assert.equal(adminWhere?.status, UserStatus.ACTIVE);
  assert.deepEqual(adminWhere?.adminProfile, { is: { isAdmin: true } });
});

test('chat message push sends absolute APNs badge count', async () => {
  const pushes: Array<Record<string, unknown>> = [];
  const service = new NotificationsService(
    {
      send: async (push: Record<string, unknown>) => {
        pushes.push(push);
        return { sent: true, status: 200 };
      },
    } as never,
    {
      userNotification: { count: async () => 2 },
      chat: { aggregate: async () => ({ _sum: { unreadForBuyer: 3, unreadForSeller: 4 } }) },
      user: { findUnique: async () => ({ lastNotificationsSeenAt: baseDate }) },
      userDevice: {
        findMany: async () => [
          {
            userId: 'user-1',
            deviceToken: 'ios-token-1',
          },
          {
            userId: 'user-1',
            deviceToken: 'ios-token-2',
          },
        ],
      },
    } as never,
    { emitNotificationNew: () => undefined } as never,
  );

  await service.sendChatMessagePush({
    recipientId: 'user-1',
    message: {
      id: 'message-1',
      chatId: 'chat-1',
      senderId: 'user-2',
      text: 'Привет',
      createdAt: baseDate.toISOString(),
    },
    chat: {
      id: 'chat-1',
    },
    unreadTotal: 7,
  });

  assert.equal(pushes.length, 2);
  assert.deepEqual(
    pushes.map((push) => push['badge']),
    [9, 9],
  );
});

test('badge update sends the same canonical zero badge to every active iOS device', async () => {
  const pushes: Array<Record<string, unknown>> = [];
  const service = new NotificationsService(
    {
      sendBadge: async (push: Record<string, unknown>) => {
        pushes.push(push);
        return { sent: true, status: 200 };
      },
    } as never,
    {
      chat: { aggregate: async () => ({ _sum: { unreadForBuyer: 0, unreadForSeller: 0 } }) },
      user: { findUnique: async () => ({ lastNotificationsSeenAt: baseDate }) },
      userNotification: { count: async () => 0 },
      userDevice: { findMany: async () => [
        { userId: 'user-1', deviceToken: 'ios-a', platform: 'IOS' },
        { userId: 'user-1', deviceToken: 'ios-b', platform: 'IOS' },
      ] },
    } as never,
    {} as never,
  );

  await service.sendBadgeUpdate('user-1');

  assert.deepEqual(pushes, [
    { token: 'ios-a', badge: 0 },
    { token: 'ios-b', badge: 0 },
  ]);
});

test('badge update contains APNs failures and preserves the completed read flow', async () => {
  const warnings: string[] = [];
  const service = new NotificationsService(
    { sendBadge: async () => { throw new Error('APNs unavailable'); } } as never,
    {
      chat: { aggregate: async () => ({ _sum: { unreadForBuyer: 1, unreadForSeller: 0 } }) },
      user: { findUnique: async () => ({ lastNotificationsSeenAt: baseDate }) },
      userNotification: { count: async () => 0 },
      userDevice: { findMany: async () => [
        { userId: 'user-1', deviceToken: 'secret-token', platform: 'IOS' },
      ] },
    } as never,
    {} as never,
  );
  (service as any).logger = { warn: (message: string) => warnings.push(message) };

  await assert.doesNotReject(() => service.sendBadgeUpdate('user-1'));
  assert.equal(warnings.length, 1);
  assert.doesNotMatch(warnings[0], /secret-token/);
});

test('createSystemNotification keeps in-app notification when APNs send throws', async () => {
  const warnings: string[] = [];
  let notificationCreated = false;
  const emitted: Array<{ notification: Record<string, unknown>; userId?: string }> = [];
  const service = new NotificationsService(
    {
      send: async () => {
        throw new Error('APNs unavailable');
      },
    } as never,
    {
      userNotification: {
        count: async () => 2,
        create: async ({ data }: Record<string, any>) => {
          notificationCreated = true;
          return {
            id: 'personal-apns-fail-1',
            userId: data.userId,
            scope: NotificationScope.PERSONAL,
            title: data.title,
            body: data.body,
            isRead: false,
            createdAt: baseDate,
            type: data.type,
            payload: data.payload,
          };
        },
      },
      chat: { aggregate: async () => ({ _sum: { unreadForBuyer: 3, unreadForSeller: 4 } }) },
      user: { findUnique: async () => ({ lastNotificationsSeenAt: baseDate }) },
      userDevice: {
        findMany: async () => [
          {
            userId: 'user-1',
            deviceToken: 'secret-device-token',
          },
        ],
      },
    } as never,
    {
      emitNotificationNew: (
        notification: Record<string, unknown>,
        userId?: string,
      ) => {
        emitted.push({ notification, userId });
      },
    } as never,
  );
  (service as unknown as { logger: { warn: (message: string) => void } }).logger = {
    warn: (message: string) => warnings.push(message),
  };

  const item = await service.createSystemNotification({
    userId: 'user-1',
    title: 'Модерация',
    body: 'Объявление одобрено',
    type: NotificationType.MODERATION,
    payload: {
      actionType: 'listing_approved',
      listingId: 'listing-1',
    },
  });

  assert.equal(notificationCreated, true);
  assert.equal(item.id, 'personal-apns-fail-1');
  assert.equal(emitted.length, 1);
  assert.equal(warnings.length, 1);
  assert.match(warnings[0], /unexpected send failure/);
  assert.doesNotMatch(warnings[0], /secret-device-token/);
});

test('sendToAll returns success when APNs send throws', async () => {
  const warnings: string[] = [];
  const service = new NotificationsService(
    {
      send: async () => {
        throw new Error('APNs unavailable');
      },
    } as never,
    {
      userNotification: {
        count: async () => 2,
        create: async ({ data }: Record<string, any>) => ({
          id: 'global-apns-fail-1',
          userId: null,
          scope: NotificationScope.GLOBAL,
          title: data.title,
          body: data.body,
          isRead: false,
          createdAt: baseDate,
          type: NotificationType.GENERIC,
          payload: data.payload,
        }),
      },
      chat: { aggregate: async () => ({ _sum: { unreadForBuyer: 3, unreadForSeller: 4 } }) },
      user: { findUnique: async () => ({ lastNotificationsSeenAt: baseDate }) },
      userDevice: {
        findMany: async () => [
          {
            userId: 'user-1',
            deviceToken: 'secret-device-token-1',
          },
          {
            userId: 'user-2',
            deviceToken: 'secret-device-token-2',
          },
        ],
      },
    } as never,
    { emitNotificationNew: () => undefined } as never,
  );
  (service as unknown as { logger: { warn: (message: string) => void } }).logger = {
    warn: (message: string) => warnings.push(message),
  };

  const result = await service.sendToAll({
    title: 'Новость',
    body: 'Глобальное уведомление',
  });

  assert.equal(result.item.id, 'global-apns-fail-1');
  assert.equal(warnings.length, 1);
  assert.doesNotMatch(warnings[0], /secret-device-token/);
});

test('chat message push returns when APNs send throws', async () => {
  const warnings: string[] = [];
  const service = new NotificationsService(
    {
      send: async () => {
        throw new Error('APNs unavailable');
      },
    } as never,
    {
      userNotification: { count: async () => 2 },
      chat: { aggregate: async () => ({ _sum: { unreadForBuyer: 3, unreadForSeller: 4 } }) },
      user: { findUnique: async () => ({ lastNotificationsSeenAt: baseDate }) },
      userDevice: {
        findMany: async () => [
          {
            userId: 'user-1',
            deviceToken: 'secret-device-token',
          },
        ],
      },
    } as never,
    { emitNotificationNew: () => undefined } as never,
  );
  (service as unknown as { logger: { warn: (message: string) => void } }).logger = {
    warn: (message: string) => warnings.push(message),
  };

  await service.sendChatMessagePush({
    recipientId: 'user-1',
    message: {
      id: 'message-1',
      chatId: 'chat-1',
      senderId: 'user-2',
      text: 'Привет',
      createdAt: baseDate.toISOString(),
    },
    chat: {
      id: 'chat-1',
    },
    unreadTotal: 2,
  });

  assert.equal(warnings.length, 1);
  assert.match(warnings[0], /unexpected send failure/);
  assert.doesNotMatch(warnings[0], /secret-device-token/);
});

test('canonical badge sums chat counters and non-chat unread notifications with per-user global cutoff', async () => {
  let where: any;
  const service = new NotificationsService({} as never, {
    chat: { aggregate: async ({ where }: any) => ({ _sum: where.buyerId ? { unreadForBuyer: 2 } : { unreadForSeller: 3 } }) },
    user: { findUnique: async () => ({ lastNotificationsSeenAt: baseDate }) },
    userNotification: { count: async (args: any) => { where = args.where; return 4; } },
  } as never, {} as never);
  assert.equal(await service.canonicalBadgeCount('A'), 9);
  assert.deepEqual(where.type, { notIn: [NotificationType.CHAT_MESSAGE] });
  assert.deepEqual(where.OR[0], { userId: 'A', scope: NotificationScope.PERSONAL, isRead: false });
  assert.equal(where.OR[1].createdAt.gt, baseDate);
});

test('token registration reassigns same device to B session; late A delete cannot deactivate B', async () => {
  let device: any;
  const prisma: any = {
    $queryRaw: async () => [],
    user: { findUnique: async () => ({ pushNotificationsEnabled: true }) },
    userSession: { findFirst: async ({ where }: any) => ({ id: where.id, createdAt: new Date(where.id === 'session-A' ? '2026-01-01' : '2026-02-01') }) },
    userDevice: {
      findUnique: async () => device ? { ...device, session: { createdAt: new Date(device.sessionId === 'session-A' ? '2026-01-01' : '2026-02-01') } } : null,
      upsert: async ({ update }: any) => { device = { ...update, id: 'd' }; return device; },
      updateMany: async ({ where, data }: any) => {
        if (device.userId !== where.userId) return { count: 0 };
        Object.assign(device, data); return { count: 1 };
      },
    },
  };
  prisma.$transaction = async (fn: any) => fn(prisma);
  const service = new NotificationsService({} as never, prisma, {} as never);
  await service.registerDevice({ userId: 'A', sessionId: 'session-A' } as never, { token: 'same', platform: 'ios' });
  assert.equal(device.sessionId, 'session-A');
  await service.registerDevice({ userId: 'B', sessionId: 'session-B' } as never, { token: 'same', platform: 'ios' });
  await service.unregisterDevice({ userId: 'A' } as never, 'same');
  await assert.rejects(() => service.registerDevice({ userId: 'A', sessionId: 'session-A' } as never, { token: 'same', platform: 'ios' }), /newer session/);
  assert.equal(device.userId, 'B'); assert.equal(device.sessionId, 'session-B'); assert.equal(device.isActive, true);
});

test('switching push off persists the choice and deactivates existing device tokens', async () => {
  let enabled = true;
  let deactivatedFor: string | null = null;
  const prisma: any = {
    user: {
      findUnique: async () => ({ pushNotificationsEnabled: enabled }),
      update: async ({ data }: any) => {
        enabled = data.pushNotificationsEnabled;
        return { pushNotificationsEnabled: enabled };
      },
    },
    userDevice: {
      updateMany: async ({ where }: any) => {
        deactivatedFor = where.userId;
        return { count: 1 };
      },
    },
  };
  const service = new NotificationsService({} as never, prisma, {} as never);
  const user = { userId: 'user-A' } as never;
  assert.deepEqual(await service.getPushPreference(user, 'user-A'), { enabled: true });
  assert.deepEqual(await service.setPushPreference(user, false, 'user-A'), { enabled: false });
  assert.equal(deactivatedFor, 'user-A');
  assert.deepEqual(await service.getPushPreference(user, 'user-A'), { enabled: false });
  await assert.rejects(() => service.setPushPreference(user, true, 'user-B'), /another user/);
  assert.equal(enabled, false);
});

test('chat push only selects devices whose owner has push enabled', async () => {
  let capturedWhere: any;
  const prisma: any = {
    userDevice: {
      findMany: async ({ where }: any) => {
        capturedWhere = where;
        return [];
      },
    },
  };
  const service = new NotificationsService({} as never, prisma, {} as never);
  await service.sendChatMessagePush({
    recipientId: 'recipient-A',
    message: { id: 'message-A', text: 'test' },
    chat: { id: 'chat-A' },
  });
  assert.equal(capturedWhere.userId, 'recipient-A');
  assert.deepEqual(capturedWhere.user, { pushNotificationsEnabled: true });
});

test('Android chat push uses FCM and preserves the notification payload for tap navigation', async () => {
  const fcmCalls: any[] = [];
  const prisma: any = {
    userDevice: {
      findMany: async () => [{
        userId: 'recipient-A',
        deviceToken: 'android-fcm-token',
        platform: DevicePlatform.ANDROID,
      }],
    },
  };
  const service = new NotificationsService(
    { send: async () => { throw new Error('APNs must not be used for Android'); } } as never,
    prisma,
    {} as never,
    {
      send: async (push: any) => {
        fcmCalls.push(push);
        return { sent: true, status: 200 };
      },
    } as never,
  );
  (service as any).canonicalBadgeCount = async () => 0;

  await service.sendChatMessagePush({
    recipientId: 'recipient-A',
    message: {
      id: 'message-A',
      chatId: 'chat-A',
      senderId: 'sender-A',
      text: 'Новое сообщение',
      createdAt: baseDate.toISOString(),
    },
    chat: { id: 'chat-A' },
    unreadTotal: 1,
  });

  assert.equal(fcmCalls.length, 1);
  assert.equal(fcmCalls[0].token, 'android-fcm-token');
  assert.equal(fcmCalls[0].recipientId, 'recipient-A');
  assert.equal(fcmCalls[0].notification.payload.chatId, 'chat-A');
});

test('durable admin push retries a transient failure and then marks delivery complete', async () => {
  let claims = 0;
  let sends = 0;
  const updates: any[] = [];
  const notification = {
    id: 'notification-1',
    userId: 'admin-1',
    scope: NotificationScope.PERSONAL,
    title: 'ATTA',
    body: 'Новое обращение',
    isRead: false,
    createdAt: baseDate,
    type: NotificationType.SUPPORT,
    payload: { actionType: 'admin_support_new' },
  };
  const device = {
    id: 'device-1',
    userId: 'admin-1',
    deviceToken: 'android-1',
    platform: DevicePlatform.ANDROID,
    supportsAndroidDataOnlyPush: true,
  };
  const tx = {
    $queryRaw: async () => (claims++ < 2 ? [{ id: 'delivery-1' }] : []),
    adminPushDelivery: { updateMany: async () => ({ count: 1 }) },
  };
  const prisma: any = {
    $transaction: async (callback: (value: typeof tx) => Promise<unknown>) =>
      callback(tx),
    adminPushDelivery: {
      findFirst: async () => ({
        id: 'delivery-1',
        userId: 'admin-1',
        attempts: sends + 1,
        notification,
        device,
      }),
      update: async ({ data }: any) => {
        updates.push(data);
        return {};
      },
      updateMany: async () => ({ count: 1 }),
    },
  };
  const service = new NotificationsService(
    {} as never,
    prisma,
    {} as never,
    {
      send: async () => {
        sends += 1;
        return sends === 1
          ? { sent: false, status: 503, reason: 'UNAVAILABLE' }
          : { sent: true, status: 200 };
      },
    } as never,
  );
  (service as any).canonicalBadgeCount = async () => 0;

  await service.drainAdminPushDeliveries();
  await service.drainAdminPushDeliveries();

  assert.equal(sends, 2);
  assert.equal(updates[0].status, 'pending');
  assert.equal(updates[1].status, 'delivered');
});

test('durable admin push cancels a delivery when admin or session was revoked', async () => {
  let sends = 0;
  const cancellations: any[] = [];
  const tx = {
    $queryRaw: async () => [{ id: 'delivery-revoked' }],
    adminPushDelivery: { updateMany: async () => ({ count: 1 }) },
  };
  const prisma: any = {
    $transaction: async (callback: (value: typeof tx) => Promise<unknown>) =>
      callback(tx),
    adminPushDelivery: {
      findFirst: async () => null,
      updateMany: async ({ data }: any) => {
        cancellations.push(data);
        return { count: 1 };
      },
    },
  };
  const service = new NotificationsService(
    {} as never,
    prisma,
    {} as never,
    { send: async () => { sends += 1; return { sent: true, status: 200 }; } } as never,
  );

  await service.drainAdminPushDeliveries();

  assert.equal(sends, 0);
  assert.equal(cancellations[0].status, 'cancelled');
});
