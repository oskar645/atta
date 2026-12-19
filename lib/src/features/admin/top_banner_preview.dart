import 'package:flutter/material.dart';
import '../../widgets/banner_header_controls.dart';
import '../home/web_marketplace_layout.dart';

class HomeBannerPreview extends StatelessWidget {
  const HomeBannerPreview({required this.child, super.key});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final wide = WebMarketplaceLayout.isWide(context);
    final screen = MediaQuery.sizeOf(context);
    final width = wide
        ? screen.width
            .clamp(0.0, WebMarketplaceLayout.maxContentWidth)
            .toDouble()
        : screen.width;
    final insets = MediaQueryData.fromView(View.of(context)).padding;
    final height = bannerToolbarHeight(context) + (wide ? 0 : insets.top);
    return SizedBox(
        width: double.infinity,
        child: FittedBox(
          fit: BoxFit.fitWidth,
          child: SizedBox(width: width, height: height, child: child),
        ));
  }
}

class TopBannerSafeZoneOverlay extends StatelessWidget {
  const TopBannerSafeZoneOverlay({super.key});

  @override
  Widget build(BuildContext context) {
    final wide = WebMarketplaceLayout.isWide(context);
    final padding = MediaQueryData.fromView(View.of(context)).padding;
    final top = wide ? 0.0 : padding.top;
    return IgnorePointer(
        child: Stack(children: [
      if (top > 0)
        Positioned(
            left: 16,
            right: 12,
            top: 0,
            height: top,
            child: const Row(children: [
              Text('9:41'),
              Spacer(),
              Icon(Icons.wifi, size: 14),
              Icon(Icons.battery_full, size: 16)
            ])),
      Positioned.fill(
          top: top,
          left: padding.left,
          right: padding.right,
          child: AppBar(
            primary: false,
            automaticallyImplyLeading: false,
            toolbarHeight: bannerToolbarHeight(context),
            elevation: 0,
            backgroundColor: Colors.transparent,
            surfaceTintColor: Colors.transparent,
            actions: [
              bannerBellSurface(
                  Colors.white,
                  IconButton(
                      onPressed: () {},
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      constraints:
                          const BoxConstraints(minWidth: 40, minHeight: 40),
                      icon: const Icon(Icons.notifications_outlined))),
              if (!wide) bannerSearchButton(() {}),
            ],
          )),
    ]));
  }
}
