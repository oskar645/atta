import 'admin_ad_settings.dart';
import 'package:flutter/material.dart';
import 'admin_ads_tab.dart';
import 'admin_top_banners_tab.dart';

class AdminAdvertisingTab extends StatelessWidget {
  const AdminAdvertisingTab({super.key});
  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: 3,
        child: Column(children: [
          LayoutBuilder(builder: (context, constraints) {
            final fontSize = (constraints.maxWidth / 32).clamp(10.0, 14.0);
            return TabBar(
              labelPadding: const EdgeInsets.symmetric(horizontal: 2),
              labelStyle: TextStyle(fontSize: fontSize),
              unselectedLabelStyle: TextStyle(fontSize: fontSize),
              tabs: [
                for (final label in const [
                  'Верхние баннеры',
                  'Баннеры под поиском',
                  'Управление',
                ])
                  Tab(
                    child: Text(label, textAlign: TextAlign.center, maxLines: 2),
                  ),
              ],
            );
          }),
          const Expanded(
              child: TabBarView(children: [
            AdminTopBannersTab(),
            AdminAdsTab(),
            AdminAdSettings()
          ])),
        ]),
      );
}
