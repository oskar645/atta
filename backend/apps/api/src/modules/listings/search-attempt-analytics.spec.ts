import assert from 'node:assert/strict';
import { test } from 'node:test';

import { ListingsService } from './listings.service';

const attempt = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';

function serviceWithStore() {
  const rows = new Map<string, any>();
  const allRows = new Map<string, any>();
  const prisma = {
    searchAttempt: {
      deleteMany: async ({ where }: any) => ({ count: allRows.delete(where.attemptId) ? 1 : 0 }),
      upsert: async ({ where, create, update }: any) => {
        allRows.set(where.attemptId, { ...(allRows.get(where.attemptId) ?? create), ...update });
      },
    },
    zeroResultSearch: {
      deleteMany: async ({ where }: any) => ({ count: rows.delete(where.attemptId) ? 1 : 0 }),
      upsert: async ({ where, create, update }: any) => {
        rows.set(where.attemptId, { ...(rows.get(where.attemptId) ?? create), ...update });
      },
    },
  };
  return {
    rows,
    allRows,
    service: new ListingsService(prisma as any, {} as any, {} as any, {} as any),
  };
}

test('one attempt supersedes an intermediate zero with its final normalized query', async () => {
  const { service, rows } = serviceWithStore();
  await service.recordSearchAttempt({ attemptId: attempt, query: 'арматур', resultCount: 0, hasRestrictiveFilters: false });
  await service.recordSearchAttempt({ attemptId: attempt, query: ' АРМАТУРА!!! ', resultCount: 0, hasRestrictiveFilters: false });
  assert.equal(rows.size, 1);
  assert.equal(rows.get(attempt).normalizedQuery, 'арматура');
});

test('a final result or restrictive filter removes an earlier zero', async () => {
  const { service, rows, allRows } = serviceWithStore();
  await service.recordSearchAttempt({ attemptId: attempt, query: 'арматур', resultCount: 0, hasRestrictiveFilters: false });
  await service.recordSearchAttempt({ attemptId: attempt, query: 'арматура', resultCount: 1, hasRestrictiveFilters: false });
  assert.equal(rows.size, 0);
  assert.equal(allRows.get(attempt).resultCount, 1);
  await service.recordSearchAttempt({ attemptId: attempt, query: 'арматура', resultCount: 0, hasRestrictiveFilters: true });
  assert.equal(rows.size, 0);
  assert.equal(allRows.size, 1);
});

test('independent attempts remain independently countable', async () => {
  const { service, rows } = serviceWithStore();
  await service.recordSearchAttempt({ attemptId: attempt, query: 'Арматура', resultCount: 0, hasRestrictiveFilters: false });
  await service.recordSearchAttempt({ attemptId: 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb', query: 'арматура.', resultCount: 0, hasRestrictiveFilters: false });
  assert.equal(rows.size, 2);
  assert.deepEqual([...rows.values()].map((x) => x.normalizedQuery), ['арматура', 'арматура']);
});

test('a signed-in search records the account id in both search tables', async () => {
  const { service, rows, allRows } = serviceWithStore();
  const userId = 'cccccccc-cccc-4ccc-8ccc-cccccccccccc';
  await service.recordSearchAttempt(
    { attemptId: attempt, query: 'Номер телефона', resultCount: 0, hasRestrictiveFilters: false },
    userId,
  );
  assert.equal(rows.get(attempt).userId, userId);
  assert.equal(allRows.get(attempt).userId, userId);
  assert.equal(rows.get(attempt).identityRecorded, true);
});

test('a new-client search without an account is explicitly marked as identity checked', async () => {
  const { service, rows } = serviceWithStore();
  await service.recordSearchAttempt({ attemptId: attempt, query: 'Номер телефона', resultCount: 0, hasRestrictiveFilters: false, identityContextKnown: true });
  assert.equal(rows.get(attempt).userId, undefined);
  assert.equal(rows.get(attempt).identityRecorded, true);
});

test('old clients without identity context remain explicitly unknown', async () => {
  const { service, rows } = serviceWithStore();
  await service.recordSearchAttempt({ attemptId: attempt, query: 'Номер телефона', resultCount: 0, hasRestrictiveFilters: false });
  assert.equal(rows.get(attempt).identityRecorded, false);
});
