import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../features/auth/guest_auth_prompt.dart';
import '../models/listing.dart';
import '../services/auth_service.dart';
import '../services/favorites_service.dart';
import '../services/reviews_service.dart';
import '../theme/soft_shadows.dart';
import 'listing_price_row.dart';
import 'listing_promotion_badges.dart';
import 'media_preview_box.dart';

class ListingCard extends StatelessWidget {
  final Listing listing;
  final bool isFav;
  final bool isSeen;
  final VoidCallback onOpen;
  final ValueChanged<bool> onToggleFav;
  final ReviewsService reviews;
  final bool whiteSurfaceInLightTheme;
  final List<BoxShadow>? ordinaryCardShadows;
  final Color? mediaPlaceholderColor;
  final BorderSide ordinaryCardBorder;
  final Color? ordinaryCardColor;

  const ListingCard({
    super.key,
    required this.listing,
    required this.isFav,
    required this.isSeen,
    required this.onOpen,
    required this.onToggleFav,
    required this.reviews,
    this.whiteSurfaceInLightTheme = true,
    this.ordinaryCardShadows,
    this.mediaPlaceholderColor,
    this.ordinaryCardBorder = BorderSide.none,
    this.ordinaryCardColor,
  });

  @override
  Widget build(BuildContext context) {
    final photo = listing.firstPhotoUrl;
    final cityShort = listing.cityShort.trim();
    final hasVipPromotion = listing.hasVipPromotion;
    final hasBumpPromotion = listing.hasBumpPromotion;
    final compactTextScaler =
        MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.1);

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        boxShadow: hasVipPromotion
            ? attaSoftShadows(context)
            : ordinaryCardShadows ?? attaCoolSoftCardShadows(context),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Material(
          color: whiteSurfaceInLightTheme &&
                  Theme.of(context).brightness == Brightness.light
              ? ordinaryCardColor ?? Colors.white
              : Theme.of(context).colorScheme.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: hasVipPromotion
                ? BorderSide(
                    color: vipBorderColor(context),
                    width: 1.25,
                  )
                : ordinaryCardBorder,
          ),
          shadowColor: hasVipPromotion
              ? vipAccentColor(context).withValues(alpha: 0.20)
              : null,
          child: InkWell(
            onTap: onOpen,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ClipRRect(
                  borderRadius: const BorderRadius.only(
                    topLeft: Radius.circular(12),
                    topRight: Radius.circular(12),
                    bottomLeft: Radius.circular(6),
                    bottomRight: Radius.circular(6),
                  ),
                  child: AspectRatio(
                    aspectRatio: 4 / 3,
                    child: Stack(
                      children: [
                        Container(
                          width: double.infinity,
                          color: mediaPlaceholderColor ??
                              Theme.of(context)
                                  .colorScheme
                                  .surfaceContainerHighest,
                          child: photo == null || photo.isEmpty
                              ? MediaPreviewBox(
                                  imageUrl: '',
                                  categoryHint: 'listings',
                                  borderRadius: 0,
                                  backgroundColor: mediaPlaceholderColor,
                                  listingLoadingPlaceholder: true,
                                )
                              : MediaPreviewBox(
                                  imageUrl:
                                      listing.feedPreviewUrl?.isNotEmpty == true
                                          ? listing.feedPreviewUrl!
                                          : photo,
                                  fallbackUrl: photo,
                                  categoryHint: 'listings',
                                  borderRadius: 0,
                                  backgroundColor: mediaPlaceholderColor,
                                  listingLoadingPlaceholder: true,
                                ),
                        ),
                        if (isSeen)
                          Positioned(
                            right: 8,
                            top: 8,
                            child: Container(
                              key: const ValueKey(
                                  'listing_seen_badge_container'),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.72),
                                borderRadius: BorderRadius.circular(9),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.9),
                                ),
                                boxShadow: const <BoxShadow>[
                                  BoxShadow(
                                    color: Color(0x16000000),
                                    blurRadius: 6,
                                    offset: Offset(0, 1),
                                  ),
                                ],
                              ),
                              child: const Text(
                                'Просмотрено',
                                key: ValueKey('listing_seen_badge'),
                                style: TextStyle(
                                  fontSize: 9,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.black87,
                                  height: 1,
                                ),
                              ),
                            ),
                          ),
                        ListingPromotionBadges(
                          showVip: false,
                          showBump: hasBumpPromotion,
                        ),
                      ],
                    ),
                  ),
                ),
                Expanded(
                  child: MediaQuery(
                    data: MediaQuery.of(context)
                        .copyWith(textScaler: compactTextScaler),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(8, 3, 8, 6),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  listing.title,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    height: 1,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 4),
                              SizedBox(
                                width: 26,
                                height: 26,
                                child: IconButton(
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints.tightFor(
                                    width: 26,
                                    height: 26,
                                  ),
                                  onPressed: () => onToggleFav(!isFav),
                                  icon: Icon(
                                    isFav
                                        ? Icons.favorite
                                        : Icons.favorite_border,
                                    color: isFav
                                        ? Colors.red
                                        : Theme.of(context).colorScheme.outline,
                                    size: 20,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 2),
                          SizedBox(
                            width: double.infinity,
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(10),
                                  border: hasVipPromotion
                                      ? Border.all(
                                          color: vipBorderColor(context),
                                          width: 1.1,
                                        )
                                      : null,
                                  color: hasVipPromotion
                                      ? vipAccentColor(context)
                                          .withValues(alpha: 0.08)
                                      : Colors.transparent,
                                ),
                                child: Padding(
                                  padding: EdgeInsets.symmetric(
                                    horizontal: hasVipPromotion ? 7 : 0,
                                    vertical: hasVipPromotion ? 2 : 0,
                                  ),
                                  child: ListingPriceRow(
                                    listing: listing,
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w800,
                                      color: hasVipPromotion
                                          ? vipBorderColor(context)
                                          : null,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 2),
                          StreamBuilder<Map<String, dynamic>>(
                            key: ValueKey('seller_rating:${listing.ownerId}'),
                            stream: listing.sellerRatingCount == null
                                ? reviews.streamSellerRating(listing.ownerId)
                                : null,
                            initialData: listing.sellerRatingCount == null
                                ? null
                                : <String, dynamic>{
                                    'avg': listing.sellerRatingAverage ?? 0,
                                    'count': listing.sellerRatingCount,
                                  },
                            builder: (context, rSnap) {
                              final avg =
                                  (rSnap.data?['avg'] as num?)?.toDouble() ??
                                      0.0;
                              final cnt =
                                  (rSnap.data?['count'] as num?)?.toInt() ?? 0;
                              return FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(Icons.star,
                                        size: 14, color: Colors.amber),
                                    const SizedBox(width: 4),
                                    Text(
                                      avg.toStringAsFixed(1),
                                      style: const TextStyle(fontSize: 12),
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      '($cnt)',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: Theme.of(context)
                                            .colorScheme
                                            .outline,
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                          const Spacer(),
                          const SizedBox(height: 2),
                          Transform.translate(
                            offset: const Offset(0, -3),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    cityShort.isEmpty
                                        ? 'Город не указан'
                                        : cityShort,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12,
                                      color:
                                          Theme.of(context).colorScheme.outline,
                                    ),
                                  ),
                                ),
                                if (hasVipPromotion) ...[
                                  const SizedBox(width: 6),
                                  FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        borderRadius:
                                            BorderRadius.circular(999),
                                        color: vipAccentColor(context),
                                      ),
                                      child: const Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            Icons.workspace_premium_rounded,
                                            size: 10,
                                            color: Colors.white,
                                          ),
                                          SizedBox(width: 4),
                                          Text(
                                            'VIP',
                                            style: TextStyle(
                                              fontSize: 9,
                                              fontWeight: FontWeight.w800,
                                              color: Colors.white,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class FavoriteToggleButton extends StatelessWidget {
  const FavoriteToggleButton({
    super.key,
    required this.favoritesService,
    required this.userId,
    required this.listingId,
    this.activeColor = Colors.red,
    this.onError,
  });

  final FavoritesService favoritesService;
  final String userId;
  final String listingId;
  final Color activeColor;
  final ValueChanged<Object>? onError;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<bool>(
      stream: favoritesService.streamIsFavorite(userId, listingId),
      initialData: favoritesService.isFavorite(userId, listingId),
      builder: (context, snapshot) {
        final isFav = snapshot.data ?? false;
        return IconButton(
          onPressed: () async {
            if (userId.trim().isEmpty) {
              final authenticated = await promptGuestAuth(context);
              if (!authenticated || !context.mounted) return;
            }
            final resolvedUserId = userId.trim().isNotEmpty
                ? userId.trim()
                : context.read<AuthService>().currentUser?.uid.trim() ?? '';
            if (resolvedUserId.isEmpty) return;
            try {
              await favoritesService.toggleFavorite(
                uid: resolvedUserId,
                listingId: listingId,
                makeFavorite: !isFav,
              );
            } catch (error) {
              onError?.call(error);
            }
          },
          icon: Icon(
            isFav ? Icons.favorite : Icons.favorite_border,
            color: isFav ? activeColor : Theme.of(context).colorScheme.outline,
          ),
        );
      },
    );
  }
}

class FavoriteListingCard extends StatelessWidget {
  const FavoriteListingCard({
    super.key,
    required this.listing,
    required this.favoritesService,
    required this.userId,
    required this.isSeen,
    required this.reviews,
    required this.onOpen,
    this.onError,
    this.whiteSurfaceInLightTheme = true,
    this.ordinaryCardShadows,
    this.ordinaryCardBorder = BorderSide.none,
    this.ordinaryCardColor,
    this.mediaPlaceholderColor,
  });

  final Listing listing;
  final FavoritesService favoritesService;
  final String userId;
  final bool isSeen;
  final ReviewsService reviews;
  final VoidCallback onOpen;
  final ValueChanged<Object>? onError;
  final bool whiteSurfaceInLightTheme;
  final List<BoxShadow>? ordinaryCardShadows;
  final BorderSide ordinaryCardBorder;
  final Color? ordinaryCardColor;
  final Color? mediaPlaceholderColor;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<bool>(
      stream: favoritesService.streamIsFavorite(userId, listing.id),
      initialData: favoritesService.isFavorite(userId, listing.id),
      builder: (context, snapshot) {
        final isFav = snapshot.data ?? false;
        return ListingCard(
          listing: listing,
          isFav: isFav,
          isSeen: isSeen,
          reviews: reviews,
          whiteSurfaceInLightTheme: whiteSurfaceInLightTheme,
          ordinaryCardShadows: ordinaryCardShadows,
          ordinaryCardBorder: ordinaryCardBorder,
          ordinaryCardColor: ordinaryCardColor,
          mediaPlaceholderColor: mediaPlaceholderColor,
          onToggleFav: (makeFav) async {
            if (userId.trim().isEmpty) {
              final authenticated = await promptGuestAuth(context);
              if (!authenticated || !context.mounted) return;
            }
            final resolvedUserId = userId.trim().isNotEmpty
                ? userId.trim()
                : context.read<AuthService>().currentUser?.uid.trim() ?? '';
            if (resolvedUserId.isEmpty) return;
            try {
              await favoritesService.toggleFavorite(
                uid: resolvedUserId,
                listingId: listing.id,
                makeFavorite: makeFav,
              );
            } catch (error) {
              onError?.call(error);
            }
          },
          onOpen: onOpen,
        );
      },
    );
  }
}
