import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'atta_bottom_nav_icon.dart';

double bannerToolbarHeight(BuildContext context) =>
    (AppBarTheme.of(context).toolbarHeight ?? kToolbarHeight) *
    (kIsWeb ? 1.10 : 1);

Widget bannerBellSurface(Color color, Widget child) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
        ),
        child: child,
      ),
    );

Widget bannerSearchButton(VoidCallback onPressed) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 4),
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF168DFA), Color(0xFF034CD1)],
          ),
          border: Border.all(color: const Color(0xFF97EBFF), width: 1.2),
          boxShadow: const [
            BoxShadow(color: Color(0x662CBEFF), blurRadius: 6),
          ],
          shape: BoxShape.circle,
        ),
        child: IconButton(
          tooltip: 'Поиск',
          onPressed: onPressed,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          icon: const AttaBottomNavIcon(
            glyph: AttaBottomNavGlyph.search,
            color: Colors.white,
            size: 27,
            strokeWidth: 2.7,
          ),
        ),
      ),
    );
