import 'dart:convert';
import 'dart:async';

import 'package:atta/src/services/api/auth_api.dart';
import 'package:atta/src/services/api/admin_api.dart';
import 'package:atta/src/services/api/api_client.dart';
import 'package:atta/src/services/api/api_exception.dart';
import 'package:atta/src/services/auth/auth_models.dart';
import 'package:atta/src/services/auth/token_storage.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AdminSectionSnapshot {
  const AdminSectionSnapshot({
    required this.count,
    required this.marker,
  });

  final int count;
  final String marker;
}

class AdminService {
  AdminService({
    AdminApi? api,
    AuthApi? authApi,
  })  : _api = api ?? AdminApi(_apiClient),
        _authApi = authApi ?? AuthApi(_apiClient);

  static final TokenStorage _tokenStorage = TokenStorage();
  static final ApiClient _apiClient = ApiClient(tokenStorage: _tokenStorage);
  static const String moderationSection = 'moderation';
  static const String supportSection = 'support';
  static const String reportsSection = 'reports';
  static const String _seenPrefsKeyPrefix = 'atta.admin.section_seen';

  final AdminApi _api;
  final AuthApi _authApi;
  final Map<String, _AdminCacheEntry> _cache = <String, _AdminCacheEntry>{};
  final StreamController<int> _moderationBadgeController =
      StreamController<int>.broadcast();
  final StreamController<int> _reportsBadgeController =
      StreamController<int>.broadcast();
  final StreamController<int> _supportBadgeController =
      StreamController<int>.broadcast();
  final StreamController<bool> _needsAttentionController =
      StreamController<bool>.broadcast();
  AuthUser? _lastAdminResolvedUser;
  DateTime? _lastAdminResolvedAt;
  DateTime? _lastAttentionRefreshAt;
  String? _activeAdminUid;
  Map<String, String> _seenMarkers = <String, String>{};
  final Map<String, AdminSectionSnapshot> _sectionSnapshots =
      <String, AdminSectionSnapshot>{};
  Future<void>? _seenMarkersLoadInFlight;
  String? _seenMarkersLoadOwnerUid;
  int? _seenMarkersLoadGeneration;
  Future<void>? _attentionRefreshInFlight;
  bool _attentionForceRequested = false;
  int _stateGeneration = 0;
  DateTime? _lastAttentionNetworkFailureAt;

  static const Duration _defaultCacheTtl = Duration(seconds: 15);
  static const Duration _attentionErrorCooldown = Duration(seconds: 5);
  bool _sessionActive = true;

  void activateSession() {
    _sessionActive = true;
  }

  void bindAdminUser(String uid) {
    final normalized = uid.trim();
    if (normalized.isEmpty) {
      return;
    }
    if (_activeAdminUid == normalized && _seenMarkersLoadInFlight == null) {
      return;
    }
    if (_activeAdminUid != normalized) {
      _stateGeneration++;
    }
    _activeAdminUid = normalized;
    unawaited(_ensureSeenMarkersLoaded());
  }

  void resetSession() {
    _stateGeneration++;
    _sessionActive = false;
    _cache.clear();
    _lastAdminResolvedUser = null;
    _lastAdminResolvedAt = null;
    _lastAttentionRefreshAt = null;
    _attentionRefreshInFlight = null;
    _attentionForceRequested = false;
    _lastAttentionNetworkFailureAt = null;
    _activeAdminUid = null;
    _seenMarkersLoadInFlight = null;
    _seenMarkersLoadOwnerUid = null;
    _seenMarkersLoadGeneration = null;
    _seenMarkers = <String, String>{};
    _sectionSnapshots.clear();
    _emitSectionBadgeCounts();
  }

  Stream<bool> streamIsAdmin(String uid) {
    if (!_sessionActive) return Stream<bool>.value(false);
    final normalizedUid = uid.trim();
    if (normalizedUid.isEmpty) return Stream<bool>.value(false);
    return Stream<bool>.fromFuture(isAdminOnce(normalizedUid));
  }

  Future<bool> isAdminOnce(String uid) async {
    final currentUser = await _refreshAdminIdentity();
    if (currentUser == null) return false;
    return currentUser.uid == uid && currentUser.isAdmin;
  }

  Stream<int> streamPendingModerationCount() {
    if (!_sessionActive) {
      return Stream<int>.value(0);
    }
    return Stream<int>.multi((controller) {
      controller.add(_sectionSnapshots[moderationSection]?.count ?? 0);
      final sub = _moderationBadgeController.stream.listen(
        controller.add,
        onError: controller.addError,
      );
      controller.onCancel = () async {
        await sub.cancel();
      };
    }).distinct().asBroadcastStream();
  }

  Stream<int> streamOpenReportsCount() {
    if (!_sessionActive) {
      return Stream<int>.value(0);
    }
    return _streamSectionBadgeCount(
      reportsSection,
      _reportsBadgeController,
    );
  }

  Stream<int> streamUnreadSupportForAdminCount() {
    if (!_sessionActive) {
      return Stream<int>.value(0);
    }
    return _streamSectionBadgeCount(
      supportSection,
      _supportBadgeController,
    );
  }

  Stream<bool> streamNeedsAttention({bool refreshOnListen = false}) {
    if (!_sessionActive) {
      return Stream<bool>.value(false);
    }
    return Stream<bool>.multi((controller) {
      controller.add(_hasAttention);
      final sub = _needsAttentionController.stream.listen(
        controller.add,
        onError: controller.addError,
      );
      if (refreshOnListen) {
        unawaited(refreshAdminAttention(force: false));
      }
      controller.onCancel = () async {
        await sub.cancel();
      };
    }).distinct().asBroadcastStream();
  }

  Future<void> refreshAdminAttention({bool force = false}) async {
    final existing = _attentionRefreshInFlight;
    if (existing != null) {
      if (!force) return existing;
      _attentionForceRequested = true;
      await existing;
      if (!_attentionForceRequested) return;
      _attentionForceRequested = false;
      return refreshAdminAttention(force: true);
    }
    final future = _refreshAdminAttentionInternal(force: force);
    _attentionRefreshInFlight = future;
    try {
      await future;
    } finally {
      if (identical(_attentionRefreshInFlight, future)) {
        _attentionRefreshInFlight = null;
      }
    }
  }

  Future<void> _refreshAdminAttentionInternal({required bool force}) async {
    final stateGeneration = _stateGeneration;
    final sessionGeneration = _tokenStorage.sessionGeneration;
    if (!_sessionActive) {
      return;
    }
    final currentUser = await _tokenStorage.readCurrentUser();
    if (currentUser?.isAdmin != true) {
      _cache.clear();
      _lastAttentionRefreshAt = null;
      _sectionSnapshots.clear();
      _emitSectionBadgeCounts();
      return;
    }
    await _ensureSeenMarkersLoaded();
    final now = DateTime.now();
    if (_lastAttentionNetworkFailureAt != null &&
        now.difference(_lastAttentionNetworkFailureAt!) <
            _attentionErrorCooldown) {
      _emitSectionBadgeCounts();
      return;
    }
    if (!force &&
        _lastAttentionRefreshAt != null &&
        DateTime.now().difference(_lastAttentionRefreshAt!) <
            _defaultCacheTtl) {
      _emitSectionBadgeCounts();
      return;
    }
    try {
      final results = await Future.wait([
        listings(status: 'pending', forceRefresh: force),
        reports(forceRefresh: force),
        support(forceRefresh: force),
      ]);
      if (stateGeneration != _stateGeneration ||
          sessionGeneration != _tokenStorage.sessionGeneration ||
          !_sessionActive) {
        return;
      }
      _updateSnapshotFromResponse(moderationSection, results[0]);
      _updateSnapshotFromResponse(reportsSection, results[1]);
      _updateSnapshotFromResponse(supportSection, results[2]);
      _lastAttentionRefreshAt = DateTime.now();
      _lastAttentionNetworkFailureAt = null;
      _emitSectionBadgeCounts();
    } on ApiException catch (error) {
      if (error.isNetworkError ||
          error.isTimeout ||
          error.isServerUnavailable) {
        _lastAttentionNetworkFailureAt = DateTime.now();
      }
      _debugSource('Admin attention refresh skipped: $error');
      _emitSectionBadgeCounts();
    } catch (error) {
      _debugSource('Admin attention refresh skipped: $error');
      _emitSectionBadgeCounts();
    }
  }

  Future<void> markSectionSeen(String section) async {
    await _ensureSeenMarkersLoaded();
    final snapshot = _sectionSnapshots[section];
    if (snapshot == null) {
      return;
    }
    _seenMarkers[section] = snapshot.marker;
    await _saveSeenMarkers();
    _emitSectionBadgeCounts();
  }

  Future<Map<String, dynamic>> dashboardStats({bool forceRefresh = false}) =>
      _cached('dashboardStats', _api.dashboardStats,
          forceRefresh: forceRefresh);
  Future<Map<String, dynamic>> dashboardMetrics(Set<String> scopes) =>
      _api.dashboardMetrics(scopes);
  Future<Map<String, dynamic>> appDownloads({bool forceRefresh = false}) =>
      _cached('appDownloads', _api.appDownloads,
          forceRefresh: forceRefresh, ttl: const Duration(minutes: 5));
  Future<Map<String, dynamic>> serverStatus() => _api.serverStatus();
  Future<Map<String, dynamic>> zeroResultSearches(
          {String period = 'month',
          String search = '',
          int limit = 30,
          String? cursor}) =>
      _api.zeroResultSearches(
          period: period, search: search, limit: limit, cursor: cursor);
  Future<Map<String, dynamic>> allSearches(
          {String period = 'month',
          String search = '',
          int limit = 30,
          String? cursor}) =>
      _api.allSearches(
          period: period, search: search, limit: limit, cursor: cursor);
  Future<Map<String, dynamic>> searchOccurrences({
    required String normalizedQuery,
    required bool allSearches,
    required String period,
    String? cursor,
  }) =>
      _api.searchOccurrences(
        normalizedQuery: normalizedQuery,
        allSearches: allSearches,
        period: period,
        cursor: cursor,
      );
  Future<Map<String, dynamic>> repeatedMessages() => _api.repeatedMessages();
  Future<Map<String, dynamic>> popularCategories({String period = 'month'}) =>
      _api.popularCategories(period: period);
  Future<Map<String, dynamic>> zeroViewListings(
          {String period = 'all', String sort = 'oldest'}) =>
      _api.zeroViewListings(period: period, sort: sort);
  Future<int> pendingModerationCount({bool forceRefresh = false}) async {
    final stats = await dashboardStats(forceRefresh: forceRefresh);
    final nestedStats = stats['stats'];
    final raw = stats['pendingModeration'] ??
        stats['pending_moderation'] ??
        (nestedStats is Map
            ? nestedStats['pendingModeration'] ??
                nestedStats['pending_moderation']
            : null) ??
        0;
    return (raw as num?)?.toInt() ?? int.tryParse('$raw') ?? 0;
  }

  Future<Map<String, dynamic>> users({
    bool forceRefresh = false,
    int? limit,
    String? cursor,
    String? search,
  }) {
    if (limit != null ||
        (cursor != null && cursor.trim().isNotEmpty) ||
        (search != null && search.trim().isNotEmpty)) {
      return _api.users(limit: limit, cursor: cursor, search: search);
    }
    return _cached('users', _api.users, forceRefresh: forceRefresh);
  }

  Future<Map<String, dynamic>> userRegistrationStats({
    int? year,
    String? from,
    String? to,
    bool forceRefresh = false,
  }) =>
      _cached(
        'userRegistrationStats:${year ?? 'current'}:${from ?? ''}:${to ?? ''}',
        () => _api.userRegistrationStats(year: year, from: from, to: to),
        forceRefresh: forceRefresh,
      );

  Future<Map<String, dynamic>> onlineUsers({bool forceRefresh = false}) =>
      _cached('onlineUsers', _api.onlineUsers, forceRefresh: forceRefresh);
  Future<Map<String, dynamic>> todayVisits({bool forceRefresh = false}) =>
      _cached('todayVisits', _api.todayVisits, forceRefresh: forceRefresh);
  Future<Map<String, dynamic>> userById(
    String userId, {
    bool forceRefresh = false,
  }) =>
      _cached(
        'user:$userId',
        () => _api.userById(userId),
        forceRefresh: forceRefresh,
      );
  Future<Map<String, dynamic>> deleteUser(String userId) async {
    final response = await _api.deleteUser(userId);
    if (response['deleted'] == true) {
      _removeItemFromCache('users', userId);
      _cache.remove('dashboardStats');
    }
    return response;
  }

  Future<Map<String, dynamic>> sendSupportMessageToUser({
    required String userId,
    required String message,
    required String idempotencyKey,
  }) async {
    final response = await _api.sendSupportMessageToUser(
      userId: userId,
      message: message,
      idempotencyKey: idempotencyKey,
    );
    _cache.remove('support');
    await refreshAdminAttention(force: true);
    return response;
  }

  Future<Map<String, dynamic>> listings({
    String? status,
    int? limit,
    String? cursor,
    bool forceRefresh = false,
  }) {
    if (limit != null || (cursor != null && cursor.trim().isNotEmpty)) {
      return _api.listings(status: status, limit: limit, cursor: cursor);
    }
    return _cached(
      'listings:${status ?? 'all'}',
      () => _api.listings(status: status),
      forceRefresh: forceRefresh,
    );
  }

  Future<Map<String, dynamic>> filteredListings({
    String? status,
    String? period,
    String? search,
    int? limit,
    String? cursor,
  }) =>
      _api.listingsFiltered(
        status: status,
        period: period,
        search: search,
        limit: limit,
        cursor: cursor,
      );

  Future<Map<String, dynamic>> deletedUsers({
    String? period,
    int? limit,
    String? cursor,
  }) =>
      _api.deletedUsers(period: period, limit: limit, cursor: cursor);

  Future<Map<String, dynamic>> reports({
    bool forceRefresh = false,
    int? limit,
    String? cursor,
  }) {
    if (limit != null || (cursor != null && cursor.trim().isNotEmpty)) {
      return _api.reports(limit: limit, cursor: cursor);
    }
    return _cached('reports', _api.reports, forceRefresh: forceRefresh);
  }

  Future<Map<String, dynamic>> support({bool forceRefresh = false}) =>
      _cached('support', _api.support, forceRefresh: forceRefresh);
  Future<Map<String, dynamic>> promotions({
    String? status,
    String? type,
    String? userId,
    String? listingId,
    int? limit,
    String? cursor,
    bool forceRefresh = false,
  }) =>
      _api.promotions(
        status: status,
        type: type,
        userId: userId,
        listingId: listingId,
        limit: limit,
        cursor: cursor,
      );
  Future<Map<String, dynamic>> promotionsSummary({bool forceRefresh = false}) =>
      _cached(
        'promotionsSummary',
        _api.promotionsSummary,
        forceRefresh: forceRefresh,
      );
  Future<Map<String, dynamic>> cancelPromotion(String promotionId) =>
      _api.cancelPromotion(promotionId);
  Future<Map<String, dynamic>> wallets({
    bool forceRefresh = false,
    int? limit,
    String? cursor,
  }) {
    if (limit != null || (cursor != null && cursor.trim().isNotEmpty)) {
      return _api.wallets(limit: limit, cursor: cursor);
    }
    return _cached('wallets', _api.wallets, forceRefresh: forceRefresh);
  }

  Future<Map<String, dynamic>> walletTransactions({
    String? type,
    String? reason,
    String? userId,
    int? limit,
    String? cursor,
    bool forceRefresh = false,
  }) {
    if (limit != null || (cursor != null && cursor.trim().isNotEmpty)) {
      return _api.walletTransactions(
        type: type,
        reason: reason,
        userId: userId,
        limit: limit,
        cursor: cursor,
      );
    }
    return _cached(
      'walletTransactions:${type ?? 'all'}:${reason ?? 'all'}:${userId ?? 'all'}',
      () => _api.walletTransactions(
        type: type,
        reason: reason,
        userId: userId,
      ),
      forceRefresh: forceRefresh,
    );
  }

  Future<Map<String, dynamic>> bonusAnalytics({
    String? period,
    String? from,
    String? to,
    bool forceRefresh = false,
  }) =>
      _cached(
        'bonusAnalytics:${period ?? 'default'}:${from ?? ''}:${to ?? ''}',
        () => _api.bonusAnalytics(period: period, from: from, to: to),
        forceRefresh: forceRefresh,
      );
  Future<Map<String, dynamic>> raffleSummary(
          {required String from,
          required String to,
          required String ticketPrice}) =>
      _api.raffleSummary(from: from, to: to, ticketPrice: ticketPrice);

  Future<Map<String, dynamic>> raffleRegistrations({
    String? from,
    String? to,
    String? asOf,
    int start = 1,
    int limit = 50,
  }) =>
      _api.raffleRegistrations(
          from: from, to: to, asOf: asOf, start: start, limit: limit);

  Future<Map<String, dynamic>> raffleParticipants(
          {required String from,
          required String to,
          required String ticketPrice,
          int limit = 30,
          String? cursor}) =>
      _api.raffleParticipants(
          from: from,
          to: to,
          ticketPrice: ticketPrice,
          limit: limit,
          cursor: cursor);

  Future<Map<String, dynamic>> raffleTickets(
          {required String from,
          required String to,
          required String ticketPrice,
          int limit = 50,
          String? cursor,
          String? search}) =>
      _api.raffleTickets(
          from: from,
          to: to,
          ticketPrice: ticketPrice,
          limit: limit,
          cursor: cursor,
          search: search);

  Future<Map<String, dynamic>> freezeRaffle({
    required String from,
    required String to,
    required String ticketPrice,
  }) =>
      _api.freezeRaffle(from: from, to: to, ticketPrice: ticketPrice);

  Future<Map<String, dynamic>> raffleSnapshotParticipants({
    required String snapshotId,
    int limit = 30,
    String? cursor,
  }) =>
      _api.raffleSnapshotParticipants(
          snapshotId: snapshotId, limit: limit, cursor: cursor);

  Future<Map<String, dynamic>> raffleSnapshotTickets({
    required String snapshotId,
    int limit = 50,
    String? cursor,
    String? search,
  }) =>
      _api.raffleSnapshotTickets(
          snapshotId: snapshotId, limit: limit, cursor: cursor, search: search);

  Future<String> raffleSnapshotExportToFile({
    required String snapshotId,
    required String format,
  }) =>
      _api.raffleSnapshotExportToFile(snapshotId: snapshotId, format: format);

  Future<Uint8List> raffleSnapshotExport({
    required String snapshotId,
    required String format,
  }) =>
      _api.raffleSnapshotExport(snapshotId: snapshotId, format: format);

  Future<String> raffleSnapshotPrintPdfToFile({required String snapshotId}) =>
      _api.raffleSnapshotPrintPdfToFile(snapshotId: snapshotId);

  Future<Uint8List> raffleSnapshotPrintPdf({required String snapshotId}) =>
      _api.raffleSnapshotPrintPdf(snapshotId: snapshotId);

  Future<Uint8List> rafflePrintPdfRange({
    required String from,
    required String to,
    required String ticketPrice,
    required String fromTicket,
    required String toTicket,
    String? snapshotId,
  }) =>
      _api.rafflePrintPdfRange(
          from: from,
          to: to,
          ticketPrice: ticketPrice,
          fromTicket: fromTicket,
          toTicket: toTicket,
          snapshotId: snapshotId);

  Future<String> rafflePrintPdfRangeToFile({
    required String from,
    required String to,
    required String ticketPrice,
    required String fromTicket,
    required String toTicket,
    String? snapshotId,
  }) =>
      _api.rafflePrintPdfRangeToFile(
          from: from,
          to: to,
          ticketPrice: ticketPrice,
          fromTicket: fromTicket,
          toTicket: toTicket,
          snapshotId: snapshotId);

  Future<Uint8List> raffleExport(
          {required String from,
          required String to,
          required String ticketPrice,
          required String format}) =>
      _api.raffleExport(
          from: from, to: to, ticketPrice: ticketPrice, format: format);

  Future<String> raffleExportToFile(
          {required String from,
          required String to,
          required String ticketPrice,
          required String format}) =>
      _api.raffleExportToFile(
          from: from, to: to, ticketPrice: ticketPrice, format: format);

  Future<Uint8List> rafflePrintPdf(
          {required String from,
          required String to,
          required String ticketPrice}) =>
      _api.rafflePrintPdf(from: from, to: to, ticketPrice: ticketPrice);

  Future<String> rafflePrintPdfToFile(
          {required String from,
          required String to,
          required String ticketPrice}) =>
      _api.rafflePrintPdfToFile(from: from, to: to, ticketPrice: ticketPrice);

  Future<Map<String, dynamic>> pointsPurchasesSummary({
    String? from,
    String? to,
    String? search,
    bool forceRefresh = false,
  }) =>
      _cached(
        'pointsPurchasesSummary:${from ?? ''}:${to ?? ''}:${search ?? ''}',
        () => _api.pointsPurchasesSummary(
          from: from,
          to: to,
          search: search,
        ),
        forceRefresh: forceRefresh,
      );
  Future<Map<String, dynamic>> pointsPurchases({
    String? from,
    String? to,
    String? search,
    int? limit,
    String? cursor,
    bool forceRefresh = false,
  }) =>
      _cached(
        'pointsPurchases:${from ?? ''}:${to ?? ''}:${search ?? ''}:${limit ?? ''}:${cursor ?? ''}',
        () => _api.pointsPurchases(
          from: from,
          to: to,
          search: search,
          limit: limit,
          cursor: cursor,
        ),
        forceRefresh: forceRefresh,
      );
  Future<Map<String, dynamic>> referralSummary({
    String? period,
    String? from,
    String? to,
    bool forceRefresh = false,
  }) =>
      _cached(
        'referralSummary:${period ?? 'default'}:${from ?? ''}:${to ?? ''}',
        () => _api.referralSummary(period: period, from: from, to: to),
        forceRefresh: forceRefresh,
      );
  Future<Map<String, dynamic>> referrals({
    String? period,
    String? from,
    String? to,
    String? search,
    String? userId,
    int? limit,
    String? cursor,
    bool forceRefresh = false,
  }) {
    if (limit != null || (cursor != null && cursor.trim().isNotEmpty)) {
      return _api.referrals(
        period: period,
        from: from,
        to: to,
        search: search,
        userId: userId,
        limit: limit,
        cursor: cursor,
      );
    }
    return _cached(
      'referrals:${period ?? 'default'}:${from ?? ''}:${to ?? ''}:${search ?? ''}:${userId ?? ''}',
      () => _api.referrals(
        period: period,
        from: from,
        to: to,
        search: search,
        userId: userId,
      ),
      forceRefresh: forceRefresh,
    );
  }

  Future<Map<String, dynamic>> userReferrals(
    String userId, {
    String? period,
    String? from,
    String? to,
    bool forceRefresh = false,
  }) =>
      _cached(
        'userReferrals:$userId:${period ?? 'default'}:${from ?? ''}:${to ?? ''}',
        () => _api.userReferrals(
          userId,
          period: period,
          from: from,
          to: to,
        ),
        forceRefresh: forceRefresh,
      );
  Future<Map<String, dynamic>> approveListing(
    String listingId, {
    bool wasPending = false,
  }) =>
      _mutateListing(
        () => _api.approveListing(listingId),
        listingId: listingId,
        fallbackStatus: 'approved',
        wasPending: wasPending,
      );

  Future<Map<String, dynamic>> blocks({
    String? status,
    int? limit,
    String? cursor,
    bool forceRefresh = false,
  }) {
    if (limit != null || (cursor != null && cursor.trim().isNotEmpty)) {
      return _api.blocks(status: status, limit: limit, cursor: cursor);
    }
    return _cached(
      'blocks:${status ?? 'active'}',
      () => _api.blocks(status: status),
      forceRefresh: forceRefresh,
    );
  }

  Future<Map<String, dynamic>> blockUser(
    String userId, {
    required String duration,
    required String reason,
    String? internalNote,
    String? listingId,
    String? endsAt,
    bool banPhoneIdentity = false,
  }) async {
    final response = await _api.blockUser(
      userId,
      duration: duration,
      reason: reason,
      internalNote: internalNote,
      listingId: listingId,
      endsAt: endsAt,
      banPhoneIdentity: banPhoneIdentity,
    );
    if (listingId != null && listingId.trim().isNotEmpty) {
      _removeItemFromCache('listings:pending', listingId.trim());
    }
    _cache.remove('blocks:active');
    _cache.remove('blocks:temporary');
    _cache.remove('blocks:permanent');
    _cache.remove('blocks:history');
    return response;
  }

  Future<Map<String, dynamic>> unblock(
    String blockId, {
    String? reason,
  }) async {
    final response = await _api.unblock(blockId, reason: reason);
    _cache.remove('blocks:active');
    _cache.remove('blocks:temporary');
    _cache.remove('blocks:permanent');
    _cache.remove('blocks:finished');
    _cache.remove('blocks:history');
    return response;
  }

  Future<Map<String, dynamic>> updateBlock(
    String blockId, {
    String? endsAt,
    bool? permanent,
    String? internalNote,
    String? reason,
  }) async {
    final response = await _api.updateBlock(
      blockId,
      endsAt: endsAt,
      permanent: permanent,
      internalNote: internalNote,
      reason: reason,
    );
    _cache.remove('blocks:active');
    _cache.remove('blocks:temporary');
    _cache.remove('blocks:permanent');
    _cache.remove('blocks:finished');
    _cache.remove('blocks:appeals');
    _cache.remove('blocks:history');
    return response;
  }

  Future<Map<String, dynamic>> rejectListing(
    String listingId, {
    String? reason,
    String? moderationNote,
    bool wasPending = false,
  }) =>
      _mutateListing(
        () => _api.rejectListing(
          listingId,
          reason: reason,
          moderationNote: moderationNote,
        ),
        listingId: listingId,
        fallbackStatus: 'rejected',
        wasPending: wasPending,
      );
  Future<Map<String, dynamic>> archiveListing(
    String listingId, {
    String? status,
    String? note,
  }) =>
      _mutateListing(
        () => _api.archiveListing(
          listingId,
          status: status,
          note: note,
        ),
        listingId: listingId,
        fallbackStatus:
            status?.trim().isNotEmpty == true ? status!.trim() : 'archived',
      );
  Future<Map<String, dynamic>> deleteListing(
    String listingId, {
    String? reason,
    String? moderationNote,
    bool wasPending = false,
  }) =>
      _mutateListing(
        () => _api.deleteListing(
          listingId,
          reason: reason,
          moderationNote: moderationNote,
        ),
        listingId: listingId,
        fallbackStatus: 'deleted',
        wasPending: wasPending,
      );

  Future<Map<String, dynamic>> permanentlyDeleteListing(
    String listingId,
  ) async {
    final response = await _api.permanentlyDeleteListing(listingId);
    if (response['deleted'] == true) {
      _stateGeneration++;
      for (final key in <String>[
        'listings:all',
        'listings:approved',
        'listings:pending',
        'listings:rejected',
        'listings:sold',
        'listings:archived',
        'listings:deleted',
      ]) {
        _removeItemFromCache(key, listingId);
      }
      _updatePendingSnapshotFromCache();
      _cache.remove('dashboardStats');
    }
    return response;
  }

  List<Map<String, dynamic>> _extractItems(Map<String, dynamic> response) {
    final raw = response['items'];
    if (raw is! List) return const <Map<String, dynamic>>[];
    return raw
        .whereType<Map>()
        .map(
            (item) => item.map((key, value) => MapEntry(key.toString(), value)))
        .toList();
  }

  List<Map<String, dynamic>>? _pendingItemsFromCache() {
    final entry = _cache['listings:pending'];
    if (entry == null) return null;
    if (DateTime.now().difference(entry.updatedAt) >= _defaultCacheTtl) {
      return null;
    }
    final value = entry.value;
    if (value == null) return null;
    return _extractItems(value);
  }

  Future<Map<String, dynamic>> _mutateListing(
    Future<Map<String, dynamic>> Function() action, {
    required String listingId,
    required String fallbackStatus,
    bool wasPending = false,
  }) async {
    final response = await action();
    final listing = _extractListing(response);
    _applyListingMutation(
      listingId: listingId,
      fallbackStatus: fallbackStatus,
      listing: listing,
      wasPending: wasPending,
    );
    return response;
  }

  Map<String, dynamic>? _extractListing(Map<String, dynamic> response) {
    final raw = response['listing'];
    if (raw is! Map) return null;
    return raw.map((key, value) => MapEntry(key.toString(), value));
  }

  void _applyListingMutation({
    required String listingId,
    required String fallbackStatus,
    Map<String, dynamic>? listing,
    bool wasPending = false,
  }) {
    _stateGeneration++;
    final normalized = <String, dynamic>{
      'id': listingId,
      'status': fallbackStatus,
      ...?listing,
    };
    _replaceItemInCache('listings:all', normalized);
    _removeItemFromCache('listings:pending', listingId);
    if (fallbackStatus == 'deleted') {
      _removeItemFromCache('listings:approved', listingId);
      _removeItemFromCache('listings:rejected', listingId);
      _removeItemFromCache('listings:archived', listingId);
    } else {
      _replaceItemInCache('listings:$fallbackStatus', normalized);
    }
    if (wasPending) {
      final snapshot = _sectionSnapshots[moderationSection];
      if (snapshot != null && snapshot.count > 0) {
        final nextCount = snapshot.count - 1;
        _sectionSnapshots[moderationSection] = AdminSectionSnapshot(
          count: nextCount,
          marker: nextCount == 0 ? '' : snapshot.marker,
        );
        _emitSectionBadgeCounts();
      } else {
        _updatePendingSnapshotFromCache();
      }
    } else {
      _updatePendingSnapshotFromCache();
    }
    _cache.remove('dashboardStats');
  }

  void _replaceItemInCache(String key, Map<String, dynamic> item) {
    final entry = _cache[key];
    final currentValue = entry?.value;
    if (currentValue == null) return;
    final nextItems = _extractItems(currentValue)
        .where((existing) => (existing['id'] ?? '').toString() != item['id'])
        .toList();
    nextItems.add(Map<String, dynamic>.from(item));
    _cache[key] = _AdminCacheEntry(
      updatedAt: DateTime.now(),
      value: <String, dynamic>{
        ...currentValue,
        'items': nextItems,
      },
    );
  }

  void _removeItemFromCache(String key, String listingId) {
    final entry = _cache[key];
    final currentValue = entry?.value;
    if (currentValue == null) return;
    _cache[key] = _AdminCacheEntry(
      updatedAt: DateTime.now(),
      value: <String, dynamic>{
        ...currentValue,
        'items': _extractItems(currentValue)
            .where(
              (item) => (item['id'] ?? '').toString() != listingId,
            )
            .toList(),
      },
    );
  }

  void _debugSource(String message) {
    if (!kDebugMode) return;
    debugPrint(message);
  }

  Stream<int> _streamSectionBadgeCount(
      String section, StreamController<int> source,
      {bool refreshOnListen = false}) {
    return Stream<int>.multi((controller) {
      controller.add(_unreadCountFor(section));
      final sub = source.stream.listen(
        controller.add,
        onError: controller.addError,
      );
      if (refreshOnListen) {
        unawaited(refreshAdminAttention(force: false));
      }
      controller.onCancel = () async {
        await sub.cancel();
      };
    }).distinct().asBroadcastStream();
  }

  Future<void> _ensureSeenMarkersLoaded() async {
    final uid = _activeAdminUid?.trim() ?? '';
    final generation = _stateGeneration;
    final existing = _seenMarkersLoadInFlight;
    if (existing != null &&
        _seenMarkersLoadOwnerUid == uid &&
        _seenMarkersLoadGeneration == generation) {
      return existing;
    }
    final future = _loadSeenMarkers(uid, generation);
    _seenMarkersLoadInFlight = future;
    _seenMarkersLoadOwnerUid = uid;
    _seenMarkersLoadGeneration = generation;
    try {
      await future;
    } finally {
      if (identical(_seenMarkersLoadInFlight, future)) {
        _seenMarkersLoadInFlight = null;
        _seenMarkersLoadOwnerUid = null;
        _seenMarkersLoadGeneration = null;
      }
    }
  }

  Future<void> _loadSeenMarkers(String uid, int generation) async {
    if (uid.isEmpty) {
      if (_activeAdminUid == null && generation == _stateGeneration) {
        _seenMarkers = <String, String>{};
      }
      return;
    }
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('$_seenPrefsKeyPrefix:$uid')?.trim() ?? '';
    if (generation != _stateGeneration || _activeAdminUid != uid) return;
    if (raw.isEmpty) {
      _seenMarkers = <String, String>{};
      return;
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        _seenMarkers = decoded.map(
          (key, value) => MapEntry(key.toString(), value?.toString() ?? ''),
        );
      } else {
        _seenMarkers = <String, String>{};
      }
    } catch (_) {
      _seenMarkers = <String, String>{};
    }
  }

  Future<void> _saveSeenMarkers() async {
    final uid = _activeAdminUid?.trim() ?? '';
    final generation = _stateGeneration;
    if (uid.isEmpty) {
      return;
    }
    final encoded = jsonEncode(_seenMarkers);
    final prefs = await SharedPreferences.getInstance();
    if (generation != _stateGeneration || _activeAdminUid != uid) return;
    await prefs.setString(
      '$_seenPrefsKeyPrefix:$uid',
      encoded,
    );
  }

  void _updatePendingSnapshotFromCache() {
    final pending = _pendingItemsFromCache();
    if (pending == null) {
      return;
    }
    _sectionSnapshots[moderationSection] =
        _buildSectionSnapshot(pending, (item) => true);
    _emitSectionBadgeCounts();
  }

  void _updateSnapshotFromResponse(String section, Map<String, dynamic> value) {
    final items = _extractItems(value);
    switch (section) {
      case moderationSection:
        final rawCount = value['pendingModeration'] ??
            value['pending_moderation'] ??
            value['total'];
        _sectionSnapshots[section] = _buildSectionSnapshot(
          items,
          (item) => true,
          countOverride: _nonNegativeInt(rawCount),
        );
        break;
      case reportsSection:
        _sectionSnapshots[section] = _buildSectionSnapshot(
          items,
          (item) =>
              (item['status'] ?? '').toString().trim().toLowerCase() == 'open',
        );
        break;
      case supportSection:
        final rawCount = value['unreadForAdmin'] ?? value['unread_for_admin'];
        _sectionSnapshots[section] = _buildSectionSnapshot(
          items,
          (item) => item['unread_for_admin'] == true,
          countOverride: _nonNegativeInt(rawCount),
        );
        break;
    }
  }

  AdminSectionSnapshot _buildSectionSnapshot(
    List<Map<String, dynamic>> items,
    bool Function(Map<String, dynamic> item) include, {
    int? countOverride,
  }) {
    final filtered = items.where(include).toList(growable: false);
    final count = countOverride ?? filtered.length;
    if (count <= 0) {
      return const AdminSectionSnapshot(count: 0, marker: '');
    }
    var latestMarker = '';
    for (final item in filtered) {
      final itemMarker = [
        (item['updated_at'] ?? item['created_at'] ?? '').toString().trim(),
        (item['id'] ?? '').toString().trim(),
      ].join('|');
      if (itemMarker.compareTo(latestMarker) > 0) {
        latestMarker = itemMarker;
      }
    }
    return AdminSectionSnapshot(
      count: count,
      marker: latestMarker,
    );
  }

  int? _nonNegativeInt(dynamic raw) {
    if (raw == null) return null;
    final value = raw is num ? raw.toInt() : int.tryParse(raw.toString());
    if (value == null) return null;
    return value < 0 ? 0 : value;
  }

  int _unreadCountFor(String section) {
    final snapshot = _sectionSnapshots[section];
    if (snapshot == null || snapshot.count <= 0) {
      return 0;
    }
    final seenMarker = _seenMarkers[section]?.trim() ?? '';
    final normalizedSeenMarker = _normalizeSeenMarker(seenMarker);
    if (normalizedSeenMarker.isNotEmpty &&
        snapshot.marker.isNotEmpty &&
        snapshot.marker.compareTo(normalizedSeenMarker) <= 0) {
      return 0;
    }
    return snapshot.count;
  }

  String _normalizeSeenMarker(String marker) {
    final pieces = marker.split('|');
    if (pieces.length >= 3 && int.tryParse(pieces.first) != null) {
      return pieces.skip(1).join('|');
    }
    return marker;
  }

  bool get _hasAttention =>
      _unreadCountFor(moderationSection) > 0 ||
      _unreadCountFor(reportsSection) > 0 ||
      _unreadCountFor(supportSection) > 0;

  void _emitSectionBadgeCounts() {
    final moderationCount = _unreadCountFor(moderationSection);
    final pendingModerationCount =
        _sectionSnapshots[moderationSection]?.count ?? 0;
    final reportsCount = _unreadCountFor(reportsSection);
    final supportCount = _unreadCountFor(supportSection);
    if (!_moderationBadgeController.isClosed) {
      _moderationBadgeController.add(pendingModerationCount);
    }
    if (!_reportsBadgeController.isClosed) {
      _reportsBadgeController.add(reportsCount);
    }
    if (!_supportBadgeController.isClosed) {
      _supportBadgeController.add(supportCount);
    }
    if (!_needsAttentionController.isClosed) {
      _needsAttentionController.add(
        moderationCount > 0 || reportsCount > 0 || supportCount > 0,
      );
    }
  }

  Future<Map<String, dynamic>> _cached(
    String key,
    Future<Map<String, dynamic>> Function() loader, {
    bool forceRefresh = false,
    Duration ttl = _defaultCacheTtl,
  }) async {
    final stateGeneration = _stateGeneration;
    final sessionGeneration = _tokenStorage.sessionGeneration;
    if (!_sessionActive) {
      throw const ApiException(
        'Требуется авторизация',
        statusCode: 401,
        code: 'local_unauthorized',
      );
    }
    final now = DateTime.now();
    final entry = _cache[key];
    if (entry?.inFlight != null) {
      return entry!.inFlight!;
    }
    if (!forceRefresh && entry != null) {
      if (entry.value != null && now.difference(entry.updatedAt) < ttl) {
        return entry.value!;
      }
    }

    final future = loader();
    _cache[key] = _AdminCacheEntry(
      updatedAt: entry?.updatedAt ?? now,
      value: entry?.value,
      inFlight: future,
    );
    try {
      final value = await future;
      if (stateGeneration != _stateGeneration ||
          sessionGeneration != _tokenStorage.sessionGeneration ||
          !_sessionActive) {
        return value;
      }
      _cache[key] = _AdminCacheEntry(
        updatedAt: DateTime.now(),
        value: value,
      );
      if (key == 'listings:pending') {
        _updateSnapshotFromResponse(moderationSection, value);
        _emitSectionBadgeCounts();
      } else if (key == 'reports') {
        _updateSnapshotFromResponse(reportsSection, value);
        _emitSectionBadgeCounts();
      } else if (key == 'support') {
        _updateSnapshotFromResponse(supportSection, value);
        _emitSectionBadgeCounts();
      }
      return value;
    } on ApiException catch (error) {
      if (stateGeneration != _stateGeneration ||
          sessionGeneration != _tokenStorage.sessionGeneration) {
        rethrow;
      }
      if (error.statusCode == 403) {
        await _handleAdminForbidden(endpoint: key, error: error);
        throw const ApiException(
          'Доступ к админ-разделу запрещён. Войдите заново под администратором.',
          statusCode: 403,
          code: 'admin_forbidden',
        );
      }
      if (entry != null) {
        _cache[key] = entry;
      } else {
        _cache.remove(key);
      }
      rethrow;
    } catch (_) {
      if (stateGeneration != _stateGeneration ||
          sessionGeneration != _tokenStorage.sessionGeneration) {
        rethrow;
      }
      if (entry != null) {
        _cache[key] = entry;
      } else {
        _cache.remove(key);
      }
      rethrow;
    }
  }

  Future<void> _handleAdminForbidden({
    required String endpoint,
    required ApiException error,
  }) async {
    final user = await _refreshAdminIdentity(forceRefresh: true);
    _debugSource(
      'Admin 403 endpoint=$endpoint status=${error.statusCode} '
      'phone=${_normalizePhoneForLog(user?.phone)} isAdmin=${user?.isAdmin == true}',
    );
    _cache.clear();
    _lastAttentionRefreshAt = null;
  }

  Future<AuthUser?> _refreshAdminIdentity({
    bool forceRefresh = false,
  }) async {
    final generation = _tokenStorage.sessionGeneration;
    final now = DateTime.now();
    if (!forceRefresh &&
        _lastAdminResolvedAt != null &&
        now.difference(_lastAdminResolvedAt!) < _defaultCacheTtl) {
      return _lastAdminResolvedUser;
    }

    final cachedUser = await _tokenStorage.readCurrentUser();
    if (!forceRefresh) {
      _lastAdminResolvedUser = cachedUser;
      _lastAdminResolvedAt = now;
      return cachedUser;
    }

    final accessToken = await _tokenStorage.readAccessToken();
    final refreshToken = await _tokenStorage.readRefreshToken();
    if (accessToken == null ||
        accessToken.trim().isEmpty ||
        refreshToken == null ||
        refreshToken.trim().isEmpty) {
      _lastAdminResolvedUser = cachedUser;
      _lastAdminResolvedAt = now;
      return cachedUser;
    }

    try {
      final response = await _authApi.me();
      final rawUser = response['user'];
      final normalizedMap = rawUser is Map
          ? rawUser.map((key, value) => MapEntry(key.toString(), value))
          : <String, dynamic>{};
      final hydratedUser = AuthUser.fromJson(<String, dynamic>{
        ...normalizedMap,
        'isAdmin': response['isAdmin'] ?? response['is_admin'],
        'is_admin': response['is_admin'] ?? response['isAdmin'],
        'role': normalizedMap['role'] ?? response['role'],
      });
      final nextUser = _mergeUsers(cachedUser, hydratedUser);
      await _tokenStorage.mutateSession(
        generation,
        () => _tokenStorage.saveSession(
          accessToken: accessToken,
          refreshToken: refreshToken,
          currentUser: nextUser,
        ),
      );
      if (generation != _tokenStorage.sessionGeneration) return null;
      _lastAdminResolvedUser = nextUser;
      _lastAdminResolvedAt = now;
      return nextUser;
    } on ApiException catch (error) {
      if (error.isUnauthorized) {
        _lastAdminResolvedUser = cachedUser;
        _lastAdminResolvedAt = now;
        throw const ApiException(
          'Войдите снова',
          statusCode: 401,
          code: 'session_expired',
        );
      }
      _lastAdminResolvedUser = cachedUser;
      _lastAdminResolvedAt = now;
      return cachedUser;
    }
  }

  AuthUser _mergeUsers(AuthUser? previous, AuthUser next) {
    if (previous == null) {
      return next;
    }
    return AuthUser(
      uid: next.uid.isNotEmpty ? next.uid : previous.uid,
      email: _pickText(next.email, previous.email),
      displayName: _pickText(next.displayName, previous.displayName),
      phone: _pickText(next.phone, previous.phone),
      phoneVerified: next.phoneVerified || previous.phoneVerified,
      createdAt: next.createdAt ??
          (next.uid == previous.uid ? previous.createdAt : null),
      photoUrl: _pickText(next.photoUrl, previous.photoUrl),
      referralCode: _pickText(next.referralCode, previous.referralCode),
      isAdmin: next.isAdmin,
    );
  }

  String? _pickText(String? primary, String? fallback) {
    final normalizedPrimary = primary?.trim();
    if (normalizedPrimary != null && normalizedPrimary.isNotEmpty) {
      return normalizedPrimary;
    }
    final normalizedFallback = fallback?.trim();
    if (normalizedFallback != null && normalizedFallback.isNotEmpty) {
      return normalizedFallback;
    }
    return null;
  }

  String _normalizePhoneForLog(String? phone) {
    final digits = (phone ?? '').replaceAll(RegExp(r'\D'), '');
    if (digits.isEmpty) {
      return 'unknown';
    }
    if (digits.length == 11 && digits.startsWith('8')) {
      return '7${digits.substring(1)}';
    }
    if (digits.length == 10) {
      return '7$digits';
    }
    return digits;
  }
}

class _AdminCacheEntry {
  const _AdminCacheEntry({
    required this.updatedAt,
    this.value,
    this.inFlight,
  });

  final DateTime updatedAt;
  final Map<String, dynamic>? value;
  final Future<Map<String, dynamic>>? inFlight;
}
