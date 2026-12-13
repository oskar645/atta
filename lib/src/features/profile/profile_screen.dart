import '../home/web_marketplace_layout.dart';
import 'dart:async';
import 'dart:io';

import 'package:atta/src/features/admin/admin_screen.dart';
import 'package:atta/src/features/profile/security_screen.dart';
import 'package:atta/src/features/profile/settings_screen.dart';
import 'package:atta/src/features/reviews/seller_reviews_screen.dart';
import 'package:atta/src/features/wallet/wallet_screen.dart';
import 'package:atta/src/models/wallet.dart';
import 'package:atta/src/services/admin_service.dart';
import 'package:atta/src/services/api/api_exception.dart';
import 'package:atta/src/services/auth_service.dart';
import 'package:atta/src/services/follow_service.dart';
import 'package:atta/src/services/profile_service.dart';
import 'package:atta/src/services/theme_service.dart';
import 'package:atta/src/utils/media_url.dart';
import 'package:atta/src/utils/ru_phone.dart';
import 'package:atta/src/utils/share_texts.dart';
import 'package:atta/src/services/wallet_service.dart';
import 'package:atta/src/theme/soft_shadows.dart';
import 'package:atta/src/widgets/remote_avatar.dart';
import 'package:atta/src/widgets/atta_cool_surface.dart';
import 'package:atta/src/widgets/seller_level_badge.dart';
import 'package:atta/src/widgets/skeletons.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

void _debugProfileLog(String message) {
  assert(() {
    debugPrint(message);
    return true;
  }());
}

const Color _profileDarkSurface = Color(0xFF000000);
const Color _profileDarkBackground = Color(0xFF080C12);
const Color _profileLightBackground = Color(0xFFF5F8FC);

Widget _profileTheme(BuildContext context, Widget child) {
  final theme = Theme.of(context);
  final isDark = theme.brightness == Brightness.dark;
  final scheme = theme.colorScheme;
  return Theme(
    data: isDark
        ? theme.copyWith(
            scaffoldBackgroundColor: _profileDarkBackground,
            appBarTheme: theme.appBarTheme.copyWith(
              backgroundColor: _profileDarkSurface,
              surfaceTintColor: Colors.transparent,
            ),
            colorScheme: scheme.copyWith(
              surface: _profileDarkSurface,
              surfaceContainerLowest: _profileDarkSurface,
              surfaceContainerLow: _profileDarkSurface,
              surfaceContainer: _profileDarkSurface,
              surfaceContainerHigh: _profileDarkSurface,
              surfaceContainerHighest: _profileDarkSurface,
            ),
          )
        : theme.copyWith(
            scaffoldBackgroundColor: _profileLightBackground,
            appBarTheme: theme.appBarTheme.copyWith(
              backgroundColor: Colors.white,
              surfaceTintColor: Colors.transparent,
            ),
          ),
    child: child,
  );
}

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({
    super.key,
    this.pickImage,
    this.precacheAvatar,
    this.inDialog = false,
  });

  final Future<XFile?> Function(ImageSource source)? pickImage;
  final bool inDialog;
  final Future<void> Function(BuildContext context, String imageUrl)?
      precacheAvatar;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen>
    with WidgetsBindingObserver {
  Uint8List? _avatarPreviewBytes;
  bool _isAvatarUploading = false;
  String? _avatarOverrideUrl;
  String? _profileStreamUid;
  Stream<Map<String, dynamic>>? _profileStream;
  StreamSubscription<AuthSessionEvent>? _authSub;
  DateTime? _lastResumeRefreshAt;

  static const Duration _resumeRefreshCooldown = Duration(seconds: 5);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _authSub = context.read<AuthService>().onAuthStateChange.listen((event) {
      if (event.type != AuthSessionEventType.userUpdated || !mounted) {
        return;
      }
      setState(() => _profileStream = null);
    });
  }

  @override
  void dispose() {
    _authSub?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    final lastRefreshAt = _lastResumeRefreshAt;
    if (lastRefreshAt != null &&
        DateTime.now().difference(lastRefreshAt) < _resumeRefreshCooldown) {
      return;
    }
    _lastResumeRefreshAt = DateTime.now();
    unawaited(_refreshProfileOnResume());
  }

  Future<void> _precacheAvatar(BuildContext context, String imageUrl) async {
    final customPrecache = widget.precacheAvatar;
    if (customPrecache != null) {
      await customPrecache(context, imageUrl);
      return;
    }
    await precacheImage(
      CachedNetworkImageProvider(imageUrl),
      context,
    );
  }

  String _currentAvatarUrl(
    ProfileService profile,
    AuthUser user,
    Map<String, dynamic> data,
  ) {
    final override = _avatarOverrideUrl?.trim() ?? '';
    if (override.isNotEmpty) {
      return override;
    }
    final cachedAvatar = profile.pickAvatarFromRow(data).trim();
    if (cachedAvatar.isNotEmpty) {
      return cachedAvatar;
    }
    return user.photoUrl?.trim() ?? '';
  }

  String _avatarUploadError(Object error) {
    if (error is ApiException) {
      if (error.statusCode == 413) {
        return 'Фото слишком большое. Выберите изображение меньшего размера.';
      }
      if (error.message.trim().isNotEmpty) {
        return error.message.trim();
      }
    }
    if (error.toString().contains('backend_empty_avatar_url')) {
      return 'Не удалось обновить фото профиля. Попробуйте ещё раз.';
    }
    final text = error.toString().toLowerCase();
    if (text.contains('413') || text.contains('too large')) {
      return 'Фото слишком большое. Выберите изображение меньшего размера.';
    }
    return 'Не удалось загрузить фото профиля. Попробуйте ещё раз.';
  }

  Map<String, dynamic> _profileSeed(AuthUser user) {
    return <String, dynamic>{
      if ((user.displayName?.trim().isNotEmpty ?? false))
        'display_name': user.displayName!.trim(),
      if ((user.email?.trim().isNotEmpty ?? false)) 'email': user.email!.trim(),
      if ((user.phone?.trim().isNotEmpty ?? false)) 'phone': user.phone!.trim(),
      'phoneVerified': user.phoneVerified,
      'phone_verified': user.phoneVerified,
      'emailVerified': user.emailVerified,
      'email_verified': user.emailVerified,
      if (user.createdAt != null)
        'created_at': user.createdAt!.toIso8601String(),
      if ((_avatarOverrideUrl?.trim().isNotEmpty ?? false))
        'avatar_url': _avatarOverrideUrl!.trim()
      else if ((user.photoUrl?.trim().isNotEmpty ?? false))
        'avatar_url': user.photoUrl!.trim(),
    };
  }

  String _memberSinceLabel(Map<String, dynamic> row) {
    final raw = (row['created_at'] ?? row['createdAt'] ?? '').toString().trim();
    final createdAt = DateTime.tryParse(raw)?.toLocal();
    if (createdAt == null) return '';
    const months = <String>[
      'января',
      'февраля',
      'марта',
      'апреля',
      'мая',
      'июня',
      'июля',
      'августа',
      'сентября',
      'октября',
      'ноября',
      'декабря',
    ];
    return 'На ATTA с ${months[createdAt.month - 1]} ${createdAt.year} года';
  }

  Stream<Map<String, dynamic>> _ensureProfileStream(
    ProfileService profile,
    AuthUser user,
  ) {
    if (_profileStream == null || _profileStreamUid != user.uid) {
      _debugProfileLog('Profile open');
      _debugProfileLog('auth ready user=${user.uid}');
      _debugProfileLog('Profile cached user shown user=${user.uid}');
      _profileStreamUid = user.uid;
      _profileStream = profile.streamProfile(
        user.uid,
        seed: _profileSeed(user),
      );
    }
    return _profileStream!;
  }

  Future<void> _refreshProfileOnResume() async {
    final auth = context.read<AuthService>();
    final profile = context.read<ProfileService>();
    final user = auth.currentUser;
    if (user == null) return;
    _debugProfileLog('Profile cached user shown user=${user.uid}');
    _debugProfileLog('auth me refresh start user=${user.uid}');
    try {
      await auth.restoreSessionOnResume(force: true);
      _debugProfileLog('auth me success user=${user.uid}');
    } catch (error) {
      _debugProfileLog('auth me error message=$error user=${user.uid}');
    } finally {
      _debugProfileLog('profile finally loading=false user=${user.uid}');
    }
    try {
      await profile.getProfile(user.uid, forceRefresh: true);
      if (mounted) {
        setState(() => _profileStream = null);
      }
    } catch (error) {
      _debugProfileLog('Profile load error message=$error user=${user.uid}');
    }
  }

  Future<void> _shareProfileInvite(
    BuildContext context, {
    required String referralCode,
    required String name,
  }) async {
    final shareText = buildInviteShareText(referralCode: referralCode);
    final message = shareText.text;
    if (message == null) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            shareText.errorMessage ?? appInstallUrlNotConfiguredMessage,
          ),
        ),
      );
      return;
    }

    try {
      await SharePlus.instance.share(
        ShareParams(
          text: message,
          subject: 'Приглашение в ATTA',
        ),
      );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content:
              Text('Не удалось открыть меню отправки. Попробуйте ещё раз.'),
        ),
      );
    }
  }

  Future<void> _editName(
      BuildContext context, String uid, String currentName) async {
    final ctrl = TextEditingController(text: currentName);
    final profile = context.read<ProfileService>();
    final auth = context.read<AuthService>();

    final res = await showDialog<String>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Имя'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          textInputAction: TextInputAction.done,
          decoration: const InputDecoration(hintText: 'Введите имя'),
          onSubmitted: (_) => Navigator.pop(context, ctrl.text),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Отмена')),
          FilledButton(
              onPressed: () => Navigator.pop(context, ctrl.text),
              child: const Text('Сохранить')),
        ],
      ),
    );

    final name = (res ?? '').trim();
    if (name.isEmpty) return;

    try {
      final updated = await profile
          .updateProfile(uid, {'display_name': name, 'name': name});
      await auth.syncCurrentUserFromProfile(uid, updated);

      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Имя сохранено')));
      }
    } catch (error) {
      if (context.mounted) {
        final message = error is ApiException && error.message.trim().isNotEmpty
            ? error.message.trim()
            : 'Не удалось сохранить имя. Попробуйте ещё раз.';
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(message)));
      }
    }
  }

// ✅ UNIVERSAL: pick -> readAsBytes -> uploadBinary
  Future<void> _pickAndUploadAvatar(BuildContext context, String uid) async {
    final picker = ImagePicker();
    final profile = context.read<ProfileService>();
    final auth = context.read<AuthService>();

    Future<void> doPick(ImageSource src) async {
      final x = await (widget.pickImage?.call(src) ??
          picker.pickImage(source: src, imageQuality: 85));
      if (x == null) return;
      final previousAvatarUrl = _currentAvatarUrl(
        profile,
        auth.currentUser!,
        profile.getCachedProfile(uid),
      );

      try {
        final Uint8List bytes = await x.readAsBytes();
        final fileName = x.name.trim().isNotEmpty
            ? x.name.trim()
            : File(x.path).uri.pathSegments.last;
        if (mounted) {
          setState(() {
            _avatarPreviewBytes = bytes;
            _isAvatarUploading = true;
          });
        }
        final result = await profile.uploadAvatar(
          uid: uid,
          bytes: bytes,
          fileName: fileName,
          contentType: 'image/jpeg',
        );
        final uploadedAvatarUrl = result.avatarUrl.trim();
        final avatarResolution = resolveMediaUrl(
          uploadedAvatarUrl,
          categoryHint: 'avatars',
        );
        if (kDebugMode) {
          debugPrint(
            'Avatar flow uploadResponse.avatarUrl=$uploadedAvatarUrl originalAvatarUrl=${avatarResolution.originalUrl} resolvedAvatarUrl=${avatarResolution.resolvedUrl}',
          );
        }
        if (uploadedAvatarUrl.isEmpty ||
            avatarResolution.resolvedUrl.trim().isEmpty) {
          throw Exception('backend_empty_avatar_url');
        }
        if (!context.mounted) return;
        await _precacheAvatar(context, avatarResolution.resolvedUrl.trim());
        if (!mounted) return;
        setState(() {
          _avatarOverrideUrl = uploadedAvatarUrl;
          _avatarPreviewBytes = null;
          _isAvatarUploading = false;
        });
        await WidgetsBinding.instance.endOfFrame;
        if (context.mounted &&
            !_isAvatarUploading &&
            _avatarPreviewBytes == null &&
            result.avatarUrl.trim().isNotEmpty) {
          ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Фото профиля обновлено')));
        }
      } catch (e) {
        if (mounted) {
          setState(() {
            _avatarOverrideUrl = _avatarOverrideUrl?.trim().isNotEmpty == true
                ? _avatarOverrideUrl
                : (previousAvatarUrl.isEmpty ? null : previousAvatarUrl);
            _avatarPreviewBytes = null;
            _isAvatarUploading = false;
          });
        }
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(_avatarUploadError(e))),
          );
        }
      }
    }

    if (!context.mounted) return;
    if (widget.pickImage != null) {
      await doPick(ImageSource.gallery);
      return;
    }

    await showModalBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Выбрать из галереи'),
              onTap: () async {
                Navigator.pop(ctx);
                await doPick(ImageSource.gallery);
              },
            ),
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('Сделать фото'),
              onTap: () async {
                Navigator.pop(ctx);
                await doPick(ImageSource.camera);
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _confirmLogout(BuildContext context) async {
    final auth = context.read<AuthService>();

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AttaCoolConfirmationDialog(
        title: const Text('Выйти из аккаунта?'),
        content: const Text('Вы уверены, что хотите выйти?'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Нет')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Да')),
        ],
      ),
    );

    if (ok == true) {
      if (widget.inDialog && context.mounted) {
        Navigator.of(context, rootNavigator: true).pop();
      }
      await auth.signOut();
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.read<AuthService>();
    final profile = context.read<ProfileService>();
    final admin = context.read<AdminService>();
    final follows = context.read<FollowService>();

    final user = auth.currentUser;
    if (user == null) {
      return const Scaffold(body: Center(child: Text('Нужно войти')));
    }
    admin.bindAdminUser(user.uid);

    final scaffold = Scaffold(
      appBar: AppBar(
        title: const Text('Профиль'),
        centerTitle: false,
        actions: [
          if (widget.inDialog)
            IconButton(
              tooltip: 'Закрыть',
              onPressed: () => Navigator.of(context, rootNavigator: true).pop(),
              icon: const Icon(Icons.close),
            ),
        ],
      ),
      body: StreamBuilder<Map<String, dynamic>>(
        key: ValueKey('profile-stream-${user.uid}'),
        initialData: (() {
          final cached = profile.getCachedProfile(user.uid);
          final merged = <String, dynamic>{
            if ((user.displayName?.trim().isNotEmpty ?? false))
              'display_name': user.displayName!.trim(),
            if ((user.email?.trim().isNotEmpty ?? false))
              'email': user.email!.trim(),
            if ((user.phone?.trim().isNotEmpty ?? false))
              'phone': user.phone!.trim(),
            'phoneVerified': user.phoneVerified,
            'phone_verified': user.phoneVerified,
            'emailVerified': user.emailVerified,
            'email_verified': user.emailVerified,
            if (user.createdAt != null)
              'created_at': user.createdAt!.toIso8601String(),
            if ((_avatarOverrideUrl?.trim().isNotEmpty ?? false))
              'avatar_url': _avatarOverrideUrl!.trim()
            else if ((user.photoUrl?.trim().isNotEmpty ?? false))
              'avatar_url': user.photoUrl!.trim(),
            ...cached,
          };
          return merged.isEmpty ? null : merged;
        })(),
        stream: _ensureProfileStream(profile, user),
        builder: (context, snap) {
          if (!snap.hasData) {
            return RepaintBoundary(
              child: ListView(
                children: const [
                  SkeletonProfileHeader(),
                  Padding(
                    padding: EdgeInsets.all(16),
                    child: SkeletonWalletCard(),
                  ),
                ],
              ),
            );
          }
          final data = snap.data ?? const <String, dynamic>{};
          if (data.isNotEmpty) {
            profile.seedProfile(user.uid, data);
          }

          final authFallbackName =
              (user.displayName?.trim().isNotEmpty ?? false)
                  ? user.displayName!.trim()
                  : ((user.email?.trim().isNotEmpty ?? false)
                      ? user.email!.trim()
                      : 'Профиль');
          final name =
              profile.pickNameFromRow(data, fallback: authFallbackName);
          final phone = (data['phone'] ?? '').toString().trim();
          final phoneDisplay = phone.isEmpty ? '' : formatRussianPhone(phone);
          final phoneVerified = data['phoneVerified'] == true ||
              data['phone_verified'] == true ||
              user.phoneVerified;
          final email = (data['email'] ?? user.email ?? '').toString().trim();
          final hasVisibleEmail = email.isNotEmpty &&
              !email.toLowerCase().endsWith('@phone.atta.local');
          final emailVerified = data['emailVerified'] == true ||
              data['email_verified'] == true ||
              user.emailVerified;
          final memberSince = _memberSinceLabel(data);
          final sellerLevel = SellerLevelBadge.levelFromRow(data);

          final avatar = _currentAvatarUrl(profile, user, data);

          return ListView(
            key: ValueKey(
              'profile-layout-${snap.connectionState.name}',
            ),
            children: [
              WebMarketplaceColumns(
                secondaryWidth: 440,
                primary: [
                  Container(
                    padding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
                    decoration: BoxDecoration(
                      color: Theme.of(context).brightness == Brightness.light
                          ? Colors.white
                          : Theme.of(context)
                              .colorScheme
                              .surfaceContainerHighest,
                      boxShadow: attaHomeSoftCardShadows(context),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: 84,
                          height: 84,
                          child: Stack(
                            children: [
                              _Avatar(
                                photoUrl: avatar,
                                fallbackText: name,
                                previewBytes: _avatarPreviewBytes,
                                isLoading: _isAvatarUploading,
                              ),
                              Positioned(
                                right: 0,
                                bottom: 0,
                                child: IconButton.filledTonal(
                                  key: const Key('profile_avatar_tap_target'),
                                  tooltip: 'Изменить фото профиля',
                                  style: IconButton.styleFrom(
                                    backgroundColor: const Color(0xFF176BCE),
                                    foregroundColor: Colors.white,
                                    fixedSize: const Size(34, 34),
                                    minimumSize: const Size(34, 34),
                                    padding: EdgeInsets.zero,
                                    tapTargetSize:
                                        MaterialTapTargetSize.shrinkWrap,
                                  ),
                                  icon: const Icon(Icons.camera_alt, size: 18),
                                  onPressed: _isAvatarUploading
                                      ? null
                                      : () => _pickAndUploadAvatar(
                                          context, user.uid),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              InkWell(
                                borderRadius: BorderRadius.circular(10),
                                onTap: () => _editName(context, user.uid, name),
                                child: Padding(
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 2),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          name,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                              fontSize: 22,
                                              fontWeight: FontWeight.w800),
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      Icon(Icons.edit,
                                          size: 18,
                                          color: Theme.of(context)
                                              .colorScheme
                                              .outline),
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(height: 6),
                              Padding(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 2),
                                child: Wrap(
                                  spacing: 10,
                                  runSpacing: 6,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Text(
                                      phoneDisplay.isEmpty
                                          ? 'Телефон не указан'
                                          : phoneDisplay,
                                      key: const ValueKey(
                                        'profile-phone-display',
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                          color: Theme.of(context)
                                              .colorScheme
                                              .outline),
                                    ),
                                    if (sellerLevel != null)
                                      SellerLevelBadge(
                                        level: sellerLevel,
                                        size: SellerLevelBadgeSize.large,
                                      ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 5),
                              if (!(phoneVerified &&
                                  hasVisibleEmail &&
                                  emailVerified))
                                _ProfileVerificationStatus(
                                  verified: false,
                                  label: hasVisibleEmail && emailVerified
                                      ? 'Подтвердите номер телефона'
                                      : 'Подтвердите электронную почту',
                                  onTap: () async {
                                    await Navigator.of(context).push(
                                      MaterialPageRoute(
                                        builder: (_) => const SecurityScreen(),
                                      ),
                                    );
                                    if (mounted) {
                                      await _refreshProfileOnResume();
                                    }
                                  },
                                ),
                              if (memberSince.isNotEmpty) ...[
                                const SizedBox(height: 5),
                                Text(
                                  memberSince,
                                  key: const ValueKey('profile-member-since'),
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    color: Theme.of(context)
                                        .colorScheme
                                        .onSurfaceVariant,
                                  ),
                                ),
                              ],
                              const SizedBox(height: 14),
                              _CompactStatsRow(
                                initialRating:
                                    profile.peekMyReviewStats(user.uid)?.$1,
                                initialReviewsCount:
                                    profile.peekMyReviewStats(user.uid)?.$2,
                                ratingAvgStream:
                                    profile.streamMyRatingAvg(user.uid),
                                reviewsCountStream:
                                    profile.streamMyReviewsCount(user.uid),
                                listingsStream:
                                    profile.streamMyListingsCount(user.uid),
                                followersStream:
                                    follows.streamFollowersCount(user.uid),
                                onOpenReviews: () {
                                  Navigator.of(context).push(
                                    MaterialPageRoute(
                                      builder: (_) => SellerReviewsScreen(
                                        sellerId: user.uid,
                                        sellerName: name,
                                        listingId: '',
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                ],
                secondary: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Column(
                      children: [
                        const _ProfileWalletTile(),
                        const SizedBox(height: 10),
                        _ProfileActionSurface(
                          leading: const Icon(Icons.settings_rounded,
                              color: Color(0xFF5289CF)),
                          title: const Text('Настройки'),
                          onTap: () {
                            Navigator.of(context).push(
                              MaterialPageRoute(
                                  builder: (_) => const SettingsScreen()),
                            );
                          },
                        ),
                        const SizedBox(height: 10),
                        _ProfileActionSurface(
                          leading: const Icon(Icons.person_add_alt_1_rounded,
                              color: Color(0xFF279579)),
                          title: const Text('Пригласить друга'),
                          subtitle:
                              const Text('Поделиться ссылкой на мой профиль'),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => _shareProfileInvite(
                            context,
                            referralCode: user.referralCode ?? '',
                            name: name,
                          ),
                        ),
                        const SizedBox(height: 10),
                        _ProfileActionSurface(
                          leading: const Icon(Icons.dark_mode_rounded,
                              color: Color(0xFF9376CE)),
                          title: const Text('Тёмная тема'),
                          trailing: AttaIosSwitchTheme(
                            child: Switch(
                              value: context.watch<ThemeService>().mode ==
                                  ThemeMode.dark,
                              onChanged: (v) =>
                                  context.read<ThemeService>().toggle(v),
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        if (user.isAdmin && !widget.inDialog) ...[
                          StreamBuilder<bool>(
                            stream: admin.streamNeedsAttention(),
                            initialData: false,
                            builder: (context, attSnap) {
                              final hasAlert = attSnap.data == true;

                              return _ProfileActionSurface(
                                leading: Stack(
                                  clipBehavior: Clip.none,
                                  children: [
                                    const Icon(
                                        Icons.admin_panel_settings_rounded,
                                        color: Color(0xFFC67D37)),
                                    if (hasAlert)
                                      const Positioned(
                                        right: -2,
                                        top: -2,
                                        child: Icon(Icons.brightness_1,
                                            size: 10, color: Colors.red),
                                      ),
                                  ],
                                ),
                                title: Row(
                                  children: [
                                    const Expanded(
                                      child: Text(
                                        'Админ-панель',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    if (hasAlert) ...[
                                      const SizedBox(width: 6),
                                      const Icon(Icons.brightness_1,
                                          size: 8, color: Colors.red),
                                    ],
                                  ],
                                ),
                                subtitle: Text(
                                  hasAlert
                                      ? 'Есть новые задачи: проверьте разделы'
                                      : 'Управление приложением',
                                ),
                                trailing: const Icon(Icons.chevron_right),
                                onTap: () {
                                  Navigator.of(context).push(
                                    MaterialPageRoute(
                                        builder: (_) => const AdminScreen()),
                                  );
                                },
                              );
                            },
                          ),
                          const SizedBox(height: 10),
                        ],
                        _ProfileActionSurface(
                          leading: const Icon(Icons.logout, color: Colors.red),
                          title: const Text('Выйти',
                              style: TextStyle(color: Colors.red)),
                          onTap: () => _confirmLogout(context),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
    return _profileTheme(context, scaffold);
  }
}

class _ProfileActionSurface extends StatelessWidget {
  const _ProfileActionSurface({
    required this.leading,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
  });

  final Widget leading;
  final Widget title;
  final Widget? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final radius = BorderRadius.circular(14);
    final color = theme.brightness == Brightness.light
        ? Colors.white
        : theme.colorScheme.surfaceContainerHighest;

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: attaHomeSoftCardShadows(context),
      ),
      child: Material(
        color: color,
        borderRadius: radius,
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          leading: leading,
          title: title,
          subtitle: subtitle,
          trailing: trailing,
          onTap: onTap,
        ),
      ),
    );
  }
}

class _Avatar extends StatelessWidget {
  final String? photoUrl;
  final String fallbackText;
  final Uint8List? previewBytes;
  final bool isLoading;

  const _Avatar({
    this.photoUrl,
    required this.fallbackText,
    this.previewBytes,
    this.isLoading = false,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 78,
      height: 78,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Theme.of(context).colorScheme.surface,
      ),
      child: RemoteAvatar(
        imageUrl: previewBytes == null ? (photoUrl ?? '') : '',
        fallbackText: fallbackText,
        radius: 39,
        imageProvider: previewBytes == null ? null : MemoryImage(previewBytes!),
        isLoading: isLoading,
      ),
    );
  }
}

// ignore: unused_element
class _StatsRow extends StatelessWidget {
  final Stream<double> ratingAvgStream;
  final Stream<int> reviewsCountStream;
  final Stream<int> listingsStream;
  final Stream<int> followersStream;
  final VoidCallback onOpenReviews;

  const _StatsRow({
    required this.ratingAvgStream,
    required this.reviewsCountStream,
    required this.listingsStream,
    required this.followersStream,
    required this.onOpenReviews,
  });

  Widget _stat(BuildContext context, String value, String label) {
    return Column(
      children: [
        FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(value,
                style: const TextStyle(
                    fontSize: 18, fontWeight: FontWeight.w800))),
        const SizedBox(height: 4),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(label,
              maxLines: 1,
              style: TextStyle(
                  fontSize: 12, color: Theme.of(context).colorScheme.outline)),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: StreamBuilder<double>(
            stream: ratingAvgStream,
            builder: (_, s) =>
                _stat(context, (s.data ?? 0.0).toStringAsFixed(1), 'Рейтинг'),
          ),
        ),
        Expanded(
          child: StreamBuilder<int>(
            stream: reviewsCountStream,
            builder: (_, s) => GestureDetector(
              onTap: onOpenReviews,
              child: _stat(context, (s.data ?? 0).toString(), 'Отзывы'),
            ),
          ),
        ),
        Expanded(
          child: StreamBuilder<int>(
            stream: listingsStream,
            builder: (_, s) =>
                _stat(context, (s.data ?? 0).toString(), 'Объявления'),
          ),
        ),
        Expanded(
          child: StreamBuilder<int>(
            stream: followersStream,
            builder: (_, s) =>
                _stat(context, (s.data ?? 0).toString(), 'Подписчики'),
          ),
        ),
      ],
    );
  }
}

class _CompactStatsRow extends StatelessWidget {
  final double? initialRating;
  final int? initialReviewsCount;
  final Stream<double> ratingAvgStream;
  final Stream<int> reviewsCountStream;
  final Stream<int> listingsStream;
  final Stream<int> followersStream;
  final VoidCallback onOpenReviews;

  const _CompactStatsRow({
    this.initialRating,
    this.initialReviewsCount,
    required this.ratingAvgStream,
    required this.reviewsCountStream,
    required this.listingsStream,
    required this.followersStream,
    required this.onOpenReviews,
  });

  Widget _stat(BuildContext context, String value, String label) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            value,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
          ),
        ),
        const SizedBox(height: 4),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            label,
            maxLines: 1,
            style: TextStyle(
              fontSize: 12,
              color: Theme.of(context).colorScheme.outline,
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.start,
      children: [
        Expanded(
          child: StreamBuilder<double>(
            stream: ratingAvgStream,
            initialData: initialRating,
            builder: (_, s) =>
                _stat(context, (s.data ?? 0.0).toStringAsFixed(1), 'Рейтинг'),
          ),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: StreamBuilder<int>(
            stream: reviewsCountStream,
            initialData: initialReviewsCount,
            builder: (_, s) => GestureDetector(
              onTap: onOpenReviews,
              child: _stat(context, (s.data ?? 0).toString(), 'Отзывы'),
            ),
          ),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: StreamBuilder<int>(
            stream: listingsStream,
            builder: (_, s) =>
                _stat(context, (s.data ?? 0).toString(), 'Объявления'),
          ),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: StreamBuilder<int>(
            stream: followersStream,
            builder: (_, s) =>
                _stat(context, (s.data ?? 0).toString(), 'Подписчики'),
          ),
        ),
      ],
    );
  }
}

class _ProfileWalletTile extends StatefulWidget {
  const _ProfileWalletTile();

  @override
  State<_ProfileWalletTile> createState() => _ProfileWalletTileState();
}

class _ProfileWalletTileState extends State<_ProfileWalletTile>
    with WidgetsBindingObserver {
  static const Duration _resumeRefreshCooldown = Duration(minutes: 2);
  late Future<Wallet?> _future;
  String? _lastWalletErrorText;
  DateTime? _lastRefreshAt;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _future = context.read<WalletService>().maybeCheckAccrualOncePerSession();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    unawaited(_refreshAfterResume());
  }

  void _retry() {
    final walletService = context.read<WalletService>();
    setState(() {
      _lastWalletErrorText = null;
      _future = walletService.checkAccrual(forceRefresh: true);
    });
    _lastRefreshAt = DateTime.now();
  }

  Future<bool> _checkPendingTopUpStatus() async {
    try {
      final result =
          await context.read<WalletService>().checkPendingTopUpStatus();
      if (!mounted || result == null) {
        return false;
      }
      if (result.status == WalletTopUpStatus.succeeded) {
        _retry();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Оплата прошла. Начислено ${result.pointsAmount} баллов',
            ),
          ),
        );
        return true;
      }
      if (result.status == WalletTopUpStatus.canceled) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Оплата не завершена')),
        );
      }
      return false;
    } catch (_) {
      return false;
    }
  }

  Future<void> _refreshAfterResume() async {
    final refreshedFromTopUp = await _checkPendingTopUpStatus();
    if (refreshedFromTopUp || !mounted) return;
    final lastRefreshAt = _lastRefreshAt;
    if (lastRefreshAt != null &&
        DateTime.now().difference(lastRefreshAt) < _resumeRefreshCooldown) {
      return;
    }
    _retry();
  }

  Future<void> _openTopUpSheet() async {
    await showWalletTopUpSheet(
      context,
      onPaymentStarted: () {
        unawaited(_checkPendingTopUpStatus());
      },
    );
  }

  String _walletErrorText(Object error) {
    if (error is ApiException && error.isUnauthorized) {
      return 'Не удалось обновить кошелёк. Попробуйте позже.';
    }
    return 'Не удалось обновить кошелёк. Попробуйте позже.';
  }

  void _showWalletErrorIfNeeded(Object error) {
    final text = _walletErrorText(error);
    if (_lastWalletErrorText == text) {
      return;
    }
    _lastWalletErrorText = text;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(text)),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final walletService = context.read<WalletService>();
    return FutureBuilder<Wallet?>(
      future: _future,
      initialData: walletService.cachedWallet,
      builder: (context, snapshot) {
        final wallet = snapshot.data ?? walletService.cachedWallet;
        final refreshing = snapshot.connectionState != ConnectionState.done;
        final hasError = snapshot.hasError;
        if (!refreshing) {
          _lastRefreshAt = DateTime.now();
        }
        if (hasError) {
          _showWalletErrorIfNeeded(snapshot.error!);
        } else {
          _lastWalletErrorText = null;
        }
        return _ProfileWalletCard(
          wallet: wallet,
          refreshing: refreshing,
          onRefresh: _retry,
          onTopUp: _openTopUpSheet,
        );
      },
    );
  }
}

class _ProfileWalletCard extends StatelessWidget {
  const _ProfileWalletCard({
    required this.wallet,
    required this.refreshing,
    required this.onRefresh,
    required this.onTopUp,
  });

  final Wallet? wallet;
  final bool refreshing;
  final VoidCallback onRefresh;
  final VoidCallback onTopUp;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    const accent = Color(0xFF2196F3);
    final isDark = theme.brightness == Brightness.dark;
    final cardColor = isDark ? _profileDarkSurface : const Color(0xFFF0F8FF);
    final borderColor =
        isDark ? accent.withValues(alpha: 0.42) : const Color(0xFFB9DFFF);
    final radius = BorderRadius.circular(14);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: isDark ? attaHomeSoftCardShadows(context) : null,
      ),
      child: Material(
        elevation: isDark ? 0 : 0.75,
        shadowColor: attaSoftShadowColor(context),
        color: cardColor,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: isDark ? BorderSide.none : BorderSide(color: borderColor),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: const Key('profile-wallet-card'),
          borderRadius: BorderRadius.circular(14),
          onTap: () {
            Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => const WalletScreen(),
              ),
            );
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final topUpLabel = TextPainter(
                  text: TextSpan(
                    text: 'Пополнить',
                    style: theme.textTheme.labelLarge,
                  ),
                  textDirection: Directionality.of(context),
                  textScaler: MediaQuery.textScalerOf(context),
                )..layout();
                // Icon, gaps, refresh area and the unchanged button padding.
                // The info column can shrink because all its text uses ellipsis.
                final minimumRowWidth = 24 +
                    16 +
                    10 +
                    40 +
                    8 +
                    28 +
                    topUpLabel.width.ceilToDouble();
                topUpLabel.dispose();
                final narrow = constraints.maxWidth < minimumRowWidth;
                final info = _ProfileWalletInfo(
                  wallet: wallet,
                  showBalance: !narrow,
                );
                final refresh = _ProfileWalletRefreshButton(
                  refreshing: refreshing,
                  onRefresh: onRefresh,
                );
                final button = _ProfileWalletTopUpButton(onPressed: onTopUp);

                if (narrow) {
                  return ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 94),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(
                              Icons.wallet_rounded,
                              color: accent,
                            ),
                            const SizedBox(width: 16),
                            Expanded(child: info),
                            const SizedBox(width: 8),
                            refresh,
                          ],
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: _ProfileWalletBalance(wallet: wallet),
                            ),
                            const SizedBox(width: 10),
                            button,
                          ],
                        ),
                      ],
                    ),
                  );
                }

                return ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 64),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.wallet_rounded,
                        color: accent,
                      ),
                      const SizedBox(width: 16),
                      Expanded(child: info),
                      const SizedBox(width: 10),
                      refresh,
                      const SizedBox(width: 8),
                      button,
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _ProfileWalletInfo extends StatelessWidget {
  const _ProfileWalletInfo({
    required this.wallet,
    required this.showBalance,
  });

  final Wallet? wallet;
  final bool showBalance;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text(
          'ATTA Кошелёк',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 2),
        Text(
          'Бонусы для продвижения',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                fontSize: 12,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
        ),
        if (showBalance && wallet != null) ...[
          const SizedBox(height: 4),
          _ProfileWalletBalance(wallet: wallet),
        ],
      ],
    );
  }
}

class _ProfileWalletBalance extends StatelessWidget {
  const _ProfileWalletBalance({required this.wallet});

  final Wallet? wallet;

  @override
  Widget build(BuildContext context) {
    final wallet = this.wallet;
    if (wallet == null) {
      return const SizedBox.shrink();
    }
    return Text(
      '${wallet.balance} бонусов',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(fontWeight: FontWeight.w800),
    );
  }
}

class _ProfileWalletRefreshButton extends StatelessWidget {
  const _ProfileWalletRefreshButton({
    required this.refreshing,
    required this.onRefresh,
  });

  final bool refreshing;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    if (refreshing) {
      return const SizedBox(
        width: 40,
        height: 40,
        child: Center(
          child: SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(strokeWidth: 2.2),
          ),
        ),
      );
    }
    return SizedBox(
      width: 40,
      height: 40,
      child: IconButton(
        padding: EdgeInsets.zero,
        splashRadius: 18,
        tooltip: 'Обновить кошелёк',
        onPressed: onRefresh,
        icon: const Icon(
          Icons.refresh_rounded,
          size: 20,
        ),
      ),
    );
  }
}

class _ProfileWalletTopUpButton extends StatelessWidget {
  const _ProfileWalletTopUpButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return FilledButton(
      key: const Key('profile-wallet-top-up-button'),
      onPressed: onPressed,
      style: FilledButton.styleFrom(
        backgroundColor: const Color(0xFF2196F3),
        foregroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        minimumSize: const Size(0, 40),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
      ),
      child: const Text('Пополнить'),
    );
  }
}

class _ProfileVerificationStatus extends StatelessWidget {
  const _ProfileVerificationStatus({
    required this.verified,
    required this.label,
    required this.onTap,
  });

  final bool verified;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = verified ? const Color(0xFF20A55A) : Colors.orange.shade700;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: const ValueKey('profile-email-status'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(
            children: [
              Container(
                width: 14,
                height: 14,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                alignment: Alignment.center,
                child: Icon(
                  verified ? Icons.check_rounded : Icons.mail_outline_rounded,
                  size: verified ? 10 : 9,
                  color: Colors.white,
                ),
              ),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: color,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Icon(Icons.chevron_right_rounded, size: 16, color: color),
            ],
          ),
        ),
      ),
    );
  }
}
