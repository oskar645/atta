import 'package:atta/src/features/admin/ad_dashboard.dart';
import 'package:atta/src/advertising/banner_slot.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('only short network creatives shrink the current width', () {
    final full = networkBannerHeight(410, null);
    expect(networkBannerHeight(410, (410, 64)), 64);
    expect(networkBannerHeight(410, (410, 128)), full);
    expect(networkBannerHeight(410, (410, 141)), full);
    expect(networkBannerHeight(410, (390, 64)), full);
  });

  test('daily network report excludes house slides and stale dates', () {
    const day = '2026-12-18';
    final rows = [
      for (final source in ['atta', 'yandex'])
        for (final date in [day, '2026-12-17'])
          {
            'day': date,
            'source': source,
            'placement': 'page',
            'platform': 'all',
            'metrics': {'shows': source == 'atta' ? 100 : 8, 'clicks': 2}
          }
    ];
    expect(networkTotals({'rows': rows}, day), 'Показы 8 · Клики 2');
    expect(
        networkTotals({'rows': rows}, '2026-12-16'), 'Нет отчёта за сегодня');
  });
}
