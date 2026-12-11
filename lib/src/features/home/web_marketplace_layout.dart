import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

abstract final class WebMarketplaceLayout {
  static const double desktopMinWidth = 900;
  static const double maxContentWidth = 1600;

  static bool supportsWide(Size viewport) =>
      viewport.width >= desktopMinWidth ||
      (viewport.width >= 560 &&
          viewport.height <= 520 &&
          viewport.width >= viewport.height * 1.3);

  static bool isWide(BuildContext context) =>
      kIsWeb && supportsWide(MediaQuery.sizeOf(context));

  static int homeColumns(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    if (width >= 1120) return 4;
    return width >= 740 ? 3 : 2;
  }

  static int showcaseColumns(BuildContext context) {
    if (!isWide(context)) return 2;
    final width = MediaQuery.sizeOf(context).width;
    if (width >= desktopMinWidth) return 4;
    return width >= 740 ? 3 : 2;
  }

  static SliverGridDelegate listingGrid(BuildContext context) => isWide(context)
      ? const SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 330,
          mainAxisSpacing: 12,
          crossAxisSpacing: 12,
          childAspectRatio: 0.94,
        )
      : const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          childAspectRatio: 0.72,
        );
}

class WebMarketplaceColumns extends StatelessWidget {
  const WebMarketplaceColumns({
    super.key,
    required this.primary,
    required this.secondary,
    this.secondaryWidth = 400,
  });

  final List<Widget> primary;
  final List<Widget> secondary;
  final double secondaryWidth;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      if (!WebMarketplaceLayout.isWide(context) || constraints.maxWidth < 860) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [...primary, ...secondary],
        );
      }
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: primary,
            ),
          ),
          const SizedBox(width: 24),
          SizedBox(
            width: secondaryWidth,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: secondary,
            ),
          ),
        ],
      );
    });
  }
}
