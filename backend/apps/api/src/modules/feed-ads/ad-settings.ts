import { z } from 'zod';

const unit = z.string().regex(/^(?:R-M-\d{1,15}-\d{1,12})?$/).default('');
const platform = z.object({
  enabled: z.boolean().default(false),
  top: unit, carousel: unit, home: unit, category: unit,
}).strict().default({});
const flag = z.boolean().default(false);
const range = (min: number, max: number, initial: number) =>
  z.number().int().min(min).max(max).default(initial);

export const settings = z.object({
  external: flag, yandex: flag, test: z.boolean().default(true),
  house: z.boolean().default(true), video: flag, loop: flag, rotate: flag,
  carouselEnabled: flag, houseShare: range(0, 100, 50),
  top: z.enum(['house', 'yandex', 'off']).default('house'),
  slides: z.array(z.enum(['house', 'video', 'yandex', 'off'])).length(3)
    .default(['house', 'house', 'house']),
  home: flag, category: flag, search: flag,
  ios: platform, android: platform,
  interval: range(5, 50, 5), perSession: range(1, 100, 10),
  perScreen: range(1, 2, 1), requests: range(1, 60, 10),
  rollout: range(0, 100, 0), minBuild: range(1, 10000000, 1),
  excluded: z.array(z.string().trim().min(1).max(100)).max(500).default([]),
  reviewedAt: z.string().datetime().nullable().default(null),
}).strict();

export const change = z.object({
  version: z.number().int().nonnegative(),
  config: settings,
  confirmReview: flag,
}).strict();

export function publicSettings(config: unknown, productionAllowed: boolean) {
  const { reviewedAt, ...value } = settings.parse(config);
  const external = value.external && value.yandex &&
    (value.test || (productionAllowed && !!reviewedAt && value.rollout > 0));
  return { ...value, external };
}
