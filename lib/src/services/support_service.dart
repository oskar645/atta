import 'dart:async';
import 'dart:io';
import 'dart:convert';

import 'package:atta/src/services/api/api_client.dart';
import 'package:atta/src/services/api/api_exception.dart';
import 'package:atta/src/services/api/support_api.dart';
import 'package:atta/src/services/auth/token_storage.dart';
import 'package:atta/src/services/chat_socket_service.dart';
import 'package:atta/src/services/network_resilience.dart';
import 'package:atta/src/utils/media_url.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

class SupportService {
  SupportService({
    SupportApi? api,
    ChatSocketService? socketService,
    Duration messagePollInterval = const Duration(seconds: 45),
    Duration adminPollInterval = const Duration(seconds: 45),
  })  : _api = api ?? SupportApi(_apiClient),
        _socketService = socketService,
        _messagePollInterval = messagePollInterval,
        _adminPollInterval = adminPollInterval {
    _socketSub = _socketService?.events.listen(_handleSocketEvent);
    _connectionSub =
        _socketService?.connectionChanges.listen(_handleConnectionChange);
  }

  final Uuid _uuid = const Uuid();
  final SupportApi _api;
  final ChatSocketService? _socketService;
  StreamSubscription<ChatSocketEvent>? _socketSub;
  StreamSubscription<bool>? _connectionSub;
  final Duration _messagePollInterval;
  final Duration _adminPollInterval;
  final Map<String, List<Map<String, dynamic>>> _messageCache =
      <String, List<Map<String, dynamic>>>{};
  final Map<String, StreamController<List<Map<String, dynamic>>>>
      _messageControllers =
      <String, StreamController<List<Map<String, dynamic>>>>{};
  final Map<String, int> _messageListenerCounts = <String, int>{};
  final Map<String, Timer> _messagePollers = <String, Timer>{};
  final Map<String, bool> _ticketUsesAdminEndpoint = <String, bool>{};
  final Map<String, Future<List<Map<String, dynamic>>>>
      _messageRefreshInFlight = <String, Future<List<Map<String, dynamic>>>>{};
  final Set<String> _missingTicketIds = <String>{};
  final Set<String> _readReceiptsInFlight = <String>{};
  List<Map<String, dynamic>> _adminTicketsCache =
      const <Map<String, dynamic>>[];
  StreamController<List<Map<String, dynamic>>>? _adminTicketsController;
  Timer? _adminTicketsPoller;
  bool _adminSessionActive = false;
  Future<List<Map<String, dynamic>>>? _adminTicketsInFlight;
  Future<List<Map<String, dynamic>>>? _adminTicketsLoadMoreInFlight;
  DateTime? _lastAdminTicketsRefreshAt;
  String? _adminTicketsNextCursor;
  bool _adminTicketsHasMore = true;
  int _sessionGeneration = 0;
  String? _activeUserUid;

  static final TokenStorage _tokenStorage = TokenStorage();
  static final ApiClient _apiClient = ApiClient(tokenStorage: _tokenStorage);
  static const Duration _adminTicketsCacheTtl = Duration(seconds: 20);
  static const String _hiddenAdminTicketsPrefsKeyPrefix =
      'support_hidden_admin_tickets_v1';
  Map<String, String> _hiddenAdminTickets = <String, String>{};
  String? _hiddenAdminTicketsOwnerUid;

  void activateUserSession(String uid) {
    final normalized = uid.trim();
    if (normalized.isEmpty) return;
    if (_activeUserUid != normalized) {
      resetSession();
      _activeUserUid = normalized;
    }
  }

  void activateAdminSession({required bool isAdmin}) {
    _adminSessionActive = isAdmin;
    if (!isAdmin) {
      _resetAdminState();
    }
  }

  void resetSession() {
    _sessionGeneration++;
    _activeUserUid = null;
    for (final poller in _messagePollers.values) {
      poller.cancel();
    }
    _messagePollers.clear();
    _messageListenerCounts.clear();
    _ticketUsesAdminEndpoint.clear();
    _messageCache.clear();
    _missingTicketIds.clear();
    _readReceiptsInFlight.clear();
    _messageRefreshInFlight.clear();
    _adminTicketsPoller?.cancel();
    _adminTicketsPoller = null;
    _resetAdminState();
    _adminSessionActive = false;
    _hiddenAdminTickets = <String, String>{};
    _hiddenAdminTicketsOwnerUid = null;
  }

  Future<void> dispose() async {
    await _socketSub?.cancel();
    await _connectionSub?.cancel();
    resetSession();
    for (final controller in _messageControllers.values) {
      await controller.close();
    }
    await _adminTicketsController?.close();
  }

  void _handleSocketEvent(ChatSocketEvent event) {
    if (event.name != 'support.changed') return;
    final ticketId = (event.payload['ticketId'] ?? '').toString().trim();
    if (ticketId.isEmpty) return;
    if (_messageCache.containsKey(ticketId) ||
        (_messageListenerCounts[ticketId] ?? 0) > 0) {
      unawaited(_refreshAfterRealtime(ticketId));
    }
    if (_adminSessionActive) {
      unawaited(_refreshAdminTicketsAfterRealtime());
    }
  }

  void _handleConnectionChange(bool connected) {
    if (!connected) return;
    for (final ticketId in _messageListenerCounts.keys.toList()) {
      unawaited(_refreshAfterRealtime(ticketId));
    }
    if (_adminSessionActive) {
      unawaited(_refreshAdminTicketsAfterRealtime());
    }
  }

  Future<void> _refreshAfterRealtime(String ticketId) async {
    try {
      await _refreshMessages(
        ticketId,
        useAdminEndpoint: _ticketUsesAdminEndpoint[ticketId] == true,
      );
    } catch (_) {}
  }

  Future<void> _refreshAdminTicketsAfterRealtime() async {
    try {
      await refreshAdminTickets(force: true);
    } catch (_) {}
  }

  List<Map<String, dynamic>> peekMessages(String ticketId) {
    return List<Map<String, dynamic>>.from(
      _messageCache[ticketId] ?? const <Map<String, dynamic>>[],
    );
  }

  List<Map<String, dynamic>> _extractItems(Map<String, dynamic> response) {
    final raw = response['items'];
    if (raw is! List) return const <Map<String, dynamic>>[];
    return raw.whereType<Map>().map(_normalizeMessageMap).toList();
  }

  void _debugSource(String message) {
    if (!kDebugMode ||
        message == 'Support source: Timeweb' ||
        message ==
            'Support source: Timeweb admin unauthorized, resetting state') {
      return;
    }
    debugPrint(message);
  }

  Future<String?> getOrCreateMyTicketId({required String uid}) async {
    _debugSource('Support source: Timeweb');
    final response = await _api.listMyTickets();
    final items = _extractItems(response);
    if (items.isEmpty) return null;
    return (items.first['id'] ?? '').toString();
  }

  Future<String> createTicketAndSendFirstMessage({
    required String uid,
    required String name,
    required String text,
    File? imageFile,
    String? operationId,
  }) async {
    final generation = _sessionGeneration;
    _debugSource('Support source: Timeweb');
    final optimisticImageUrl =
        imageFile == null ? '' : 'file://${imageFile.path}';
    final uploadedImageUrl = await _uploadImageIfNeeded(imageFile);
    final response = await _api.createTicket(
      name: name,
      text: text,
      imageUrl: uploadedImageUrl.isEmpty ? null : uploadedImageUrl,
      idempotencyKey:
          (operationId ?? '').trim().isEmpty ? _uuid.v4() : operationId!.trim(),
    );
    final rawTicket = response['ticket'];
    final ticketId =
        (rawTicket is Map ? rawTicket['id'] : null)?.toString() ?? '';
    if (ticketId.isNotEmpty && generation == _sessionGeneration) {
      final items = _extractItems(response);
      final seeded = items.isNotEmpty
          ? items
          : <Map<String, dynamic>>[
              _buildOptimisticMessage(
                ticketId: ticketId,
                text: text,
                sender: 'user',
                imageUrl: optimisticImageUrl,
              ),
            ];
      _publishMessages(ticketId, seeded);
    }
    return ticketId;
  }

  Future<String> createBlockAppeal({
    required String text,
  }) async {
    final generation = _sessionGeneration;
    _debugSource('Support source: Timeweb block appeal');
    final response = await _api.createBlockAppeal(text: text);
    final rawTicket = response['ticket'];
    final ticketId =
        (rawTicket is Map ? rawTicket['id'] : null)?.toString() ?? '';
    if (ticketId.isNotEmpty && generation == _sessionGeneration) {
      final items = _extractItems(response);
      if (items.isNotEmpty) {
        _publishMessages(ticketId, items);
      }
    }
    return ticketId;
  }

  Future<void> sendMessage({
    required String ticketId,
    required String text,
    File? imageFile,
    String? existingMessageId,
    String? operationId,
  }) async {
    final generation = _sessionGeneration;
    _debugSource('Support source: Timeweb');
    final localImageUrl = imageFile == null ? '' : 'file://${imageFile.path}';
    final localMessageId = (existingMessageId ?? '').trim();
    final stableOperationId =
        (operationId ?? '').trim().isEmpty ? _uuid.v4() : operationId!.trim();
    final optimistic = _buildOptimisticMessage(
      ticketId: ticketId,
      text: text,
      sender: 'user',
      imageUrl: localImageUrl,
      localImagePath: imageFile?.path,
      messageId: localMessageId.isEmpty ? null : localMessageId,
      operationId: stableOperationId,
    );
    final currentMessages =
        _messageCache[ticketId] ?? const <Map<String, dynamic>>[];
    _publishMessages(
      ticketId,
      localMessageId.isEmpty
          ? _mergeMessages(
              currentMessages,
              <Map<String, dynamic>>[optimistic],
            )
          : currentMessages
              .map((item) => (item['id'] ?? '').toString() == localMessageId
                  ? optimistic
                  : item)
              .toList(),
    );
    try {
      final uploadedImageUrl = await _uploadImageIfNeeded(
        imageFile,
        ticketId: ticketId,
      );
      final response = await _api.sendMessage(
        ticketId: ticketId,
        text: text,
        imageUrl: uploadedImageUrl.isEmpty ? null : uploadedImageUrl,
        idempotencyKey: stableOperationId,
      );
      if (generation != _sessionGeneration) return;
      final item = response['item'];
      if (item is Map) {
        _publishMessages(
          ticketId,
          _mergeMessages(
            _messageCache[ticketId] ?? const <Map<String, dynamic>>[],
            <Map<String, dynamic>>[
              _normalizeMessageMap(item),
            ],
            removedIds: <String>{optimistic['id'].toString(), localMessageId},
          ),
        );
      }
    } catch (error) {
      if (generation != _sessionGeneration) rethrow;
      _markMessageFailed(
        ticketId,
        optimistic['id'].toString(),
        _messageErrorText(error),
      );
      rethrow;
    }
  }

  Stream<List<Map<String, dynamic>>> streamMessages(String ticketId) {
    return _streamMessages(ticketId, useAdminEndpoint: false);
  }

  Stream<List<Map<String, dynamic>>> streamAdminMessages(String ticketId) {
    return _streamMessages(ticketId, useAdminEndpoint: true);
  }

  Stream<List<Map<String, dynamic>>> _streamMessages(
    String ticketId, {
    required bool useAdminEndpoint,
  }) {
    _debugSource('Support source: Timeweb');
    final normalizedTicketId = ticketId.trim();
    if (normalizedTicketId.isEmpty ||
        _missingTicketIds.contains(normalizedTicketId)) {
      return Stream<List<Map<String, dynamic>>>.value(
        List<Map<String, dynamic>>.from(
          _messageCache[normalizedTicketId] ?? const <Map<String, dynamic>>[],
        ),
      );
    }
    _ticketUsesAdminEndpoint[normalizedTicketId] = useAdminEndpoint;
    return Stream<List<Map<String, dynamic>>>.multi((streamController) {
      final controller = _messageControllerFor(normalizedTicketId);
      StreamSubscription<List<Map<String, dynamic>>>? sub;
      var disposed = false;

      void pushCached() {
        final cached = _messageCache[normalizedTicketId];
        if (cached != null && !disposed) {
          streamController.add(List<Map<String, dynamic>>.from(cached));
        }
      }

      Future<void> refreshInitial() async {
        try {
          final items = useAdminEndpoint
              ? await refreshAdminMessages(normalizedTicketId)
              : await refreshMessages(normalizedTicketId);
          if (!disposed) {
            streamController.add(List<Map<String, dynamic>>.from(items));
          }
        } catch (error) {
          if (!disposed) {
            streamController.addError(error);
          }
        }
      }

      _messageListenerCounts[normalizedTicketId] =
          (_messageListenerCounts[normalizedTicketId] ?? 0) + 1;
      _ensureMessagePolling(normalizedTicketId);
      pushCached();
      unawaited(refreshInitial());
      sub = controller.stream.listen(
        (items) {
          if (!disposed) {
            streamController.add(List<Map<String, dynamic>>.from(items));
          }
        },
        onError: streamController.addError,
      );

      streamController.onCancel = () async {
        disposed = true;
        final remaining = (_messageListenerCounts[normalizedTicketId] ?? 1) - 1;
        if (remaining <= 0) {
          _messageListenerCounts.remove(normalizedTicketId);
          _stopMessagePolling(normalizedTicketId);
        } else {
          _messageListenerCounts[normalizedTicketId] = remaining;
        }
        await sub?.cancel();
      };
    });
  }

  Stream<List<Map<String, dynamic>>> streamTicketsForAdmin() {
    if (!_adminSessionActive) {
      _resetAdminState();
      return Stream<List<Map<String, dynamic>>>.value(
        const <Map<String, dynamic>>[],
      );
    }
    final controller = _adminTicketsControllerFor();
    if (_adminTicketsCache.isEmpty || _isAdminTicketsRefreshStale()) {
      unawaited(refreshAdminTickets(force: _adminTicketsCache.isEmpty));
    }
    return Stream<List<Map<String, dynamic>>>.multi((streamController) {
      streamController.add(List<Map<String, dynamic>>.from(_adminTicketsCache));
      final sub = controller.stream.listen(
        streamController.add,
        onError: streamController.addError,
      );
      streamController.onCancel = () async {
        await sub.cancel();
      };
    });
  }

  Future<void> hideAdminTicket({
    required String ticketId,
    required String updatedAt,
  }) async {
    final normalizedTicketId = ticketId.trim();
    final normalizedUpdatedAt = updatedAt.trim();
    if (normalizedTicketId.isEmpty || normalizedUpdatedAt.isEmpty) {
      return;
    }

    await _loadHiddenAdminTickets();
    _hiddenAdminTickets[normalizedTicketId] = normalizedUpdatedAt;
    await _saveHiddenAdminTickets();

    _adminTicketsCache = _adminTicketsCache
        .where(
          (item) => (item['id'] ?? '').toString().trim() != normalizedTicketId,
        )
        .toList(growable: false);
    _lastAdminTicketsRefreshAt = DateTime.now();
    _adminTicketsControllerFor()
        .add(List<Map<String, dynamic>>.from(_adminTicketsCache));
  }

  Future<void> adminReply({
    required String ticketId,
    required String text,
    String? operationId,
  }) async {
    final generation = _sessionGeneration;
    _debugSource('Support source: Timeweb');
    final stableOperationId =
        (operationId ?? '').trim().isEmpty ? _uuid.v4() : operationId!.trim();
    final optimistic = _buildOptimisticMessage(
      ticketId: ticketId,
      text: text,
      sender: 'admin',
      operationId: stableOperationId,
    );
    _publishMessages(
      ticketId,
      _mergeMessages(_messageCache[ticketId] ?? const <Map<String, dynamic>>[],
          <Map<String, dynamic>>[optimistic]),
    );
    try {
      final response = await _api.adminSendMessage(
        ticketId: ticketId,
        text: text,
        idempotencyKey: stableOperationId,
      );
      if (generation != _sessionGeneration) return;
      final item = response['item'];
      if (item is Map) {
        _publishMessages(
          ticketId,
          _mergeMessages(
            _messageCache[ticketId] ?? const <Map<String, dynamic>>[],
            <Map<String, dynamic>>[_normalizeMessageMap(item)],
            removedIds: <String>{optimistic['id'].toString()},
          ),
        );
      }
    } catch (error) {
      if (generation != _sessionGeneration) rethrow;
      _markMessageFailed(
        ticketId,
        optimistic['id'].toString(),
        _messageErrorText(error),
      );
      rethrow;
    }
  }

  Future<void> retryMessage({
    required String ticketId,
    required String messageId,
  }) async {
    final current = _messageCache[ticketId] ?? const <Map<String, dynamic>>[];
    final target = current.cast<Map<String, dynamic>>().firstWhere(
          (item) => (item['id'] ?? '').toString() == messageId,
          orElse: () => <String, dynamic>{},
        );
    final text = (target['text'] ?? '').toString().trim();
    final localImagePath = (target['local_image_path'] ?? '').toString().trim();
    final hasImage = (target['image_url'] ?? '').toString().trim().isNotEmpty ||
        localImagePath.isNotEmpty;
    if (text.isEmpty && !hasImage) return;
    final sender = (target['sender'] ?? 'user').toString();
    _publishMessages(
      ticketId,
      current
          .map((item) => (item['id'] ?? '').toString() == messageId
              ? <String, dynamic>{
                  ...item,
                  'local_status': 'pending',
                  'error_text': null,
                }
              : item)
          .toList(),
    );
    if (sender == 'admin') {
      await adminReply(
        ticketId: ticketId,
        text: text,
        operationId: (target['client_operation_id'] ?? '').toString(),
      );
      return;
    }
    await sendMessage(
      ticketId: ticketId,
      text: text,
      imageFile: localImagePath.isEmpty ? null : File(localImagePath),
      existingMessageId: messageId,
      operationId: (target['client_operation_id'] ?? '').toString(),
    );
  }

  Future<void> markReadByAdmin(String ticketId) async {
    final generation = _sessionGeneration;
    _debugSource('Support source: Timeweb');
    final normalizedTicketId = ticketId.trim();
    if (normalizedTicketId.isEmpty || !await _canUseAdminEndpoints()) return;
    final response = await _api.adminMarkRead(normalizedTicketId);
    if (generation != _sessionGeneration) return;
    final rawTicket = response['ticket'];
    final updatedTicket = rawTicket is Map
        ? rawTicket.map((key, value) => MapEntry(key.toString(), value))
        : null;
    _adminTicketsCache = _adminTicketsCache.map((item) {
      if ((item['id'] ?? '').toString() != normalizedTicketId) return item;
      return updatedTicket ??
          <String, dynamic>{...item, 'unread_for_admin': false};
    }).toList(growable: false);
    _lastAdminTicketsRefreshAt = DateTime.now();
    _adminTicketsControllerFor().add(
      List<Map<String, dynamic>>.from(_adminTicketsCache),
    );
  }

  Future<void> markAdminMessagesRead(
    String ticketId,
    List<Map<String, dynamic>> messages,
  ) async {
    final generation = _sessionGeneration;
    for (final message in messages) {
      if ((message['sender'] ?? '').toString() != 'admin' ||
          (message['read_at'] ?? '').toString().trim().isNotEmpty ||
          (message['deleted_at'] ?? '').toString().trim().isNotEmpty) {
        continue;
      }
      final messageId = (message['id'] ?? '').toString().trim();
      final receiptKey = '$ticketId:$messageId';
      if (messageId.isEmpty || !_readReceiptsInFlight.add(receiptKey)) continue;
      try {
        final response = await _api.markMessageRead(
          ticketId: ticketId,
          messageId: messageId,
        );
        if (generation != _sessionGeneration) return;
        final item = response['item'];
        if (item is Map) {
          _publishMessages(
            ticketId,
            _mergeMessages(
              _messageCache[ticketId] ?? const <Map<String, dynamic>>[],
              <Map<String, dynamic>>[_normalizeMessageMap(item)],
            ),
          );
        }
      } catch (_) {
        _readReceiptsInFlight.remove(receiptKey);
      }
    }
  }

  Future<void> editAdminMessage({
    required String ticketId,
    required String messageId,
    required String text,
  }) async {
    final generation = _sessionGeneration;
    final response = await _api.adminEditMessage(
      ticketId: ticketId,
      messageId: messageId,
      text: text,
    );
    if (generation != _sessionGeneration) return;
    final item = response['item'];
    if (item is Map) {
      _publishMessages(
        ticketId,
        _mergeMessages(
          _messageCache[ticketId] ?? const <Map<String, dynamic>>[],
          <Map<String, dynamic>>[_normalizeMessageMap(item)],
        ),
      );
    }
  }

  Future<void> deleteAdminMessage({
    required String ticketId,
    required String messageId,
  }) async {
    final generation = _sessionGeneration;
    final response = await _api.adminDeleteMessage(
      ticketId: ticketId,
      messageId: messageId,
    );
    if (generation != _sessionGeneration) return;
    final item = response['item'];
    if (item is Map) {
      _publishMessages(
        ticketId,
        _mergeMessages(
          _messageCache[ticketId] ?? const <Map<String, dynamic>>[],
          <Map<String, dynamic>>[_normalizeMessageMap(item)],
        ),
      );
    }
  }

  Future<List<Map<String, dynamic>>> refreshMessages(String ticketId) async {
    return _refreshMessages(ticketId, useAdminEndpoint: false);
  }

  Future<List<Map<String, dynamic>>> refreshAdminMessages(
    String ticketId,
  ) async {
    return _refreshMessages(ticketId, useAdminEndpoint: true);
  }

  Future<List<Map<String, dynamic>>> _refreshMessages(
    String ticketId, {
    required bool useAdminEndpoint,
  }) async {
    final generation = _sessionGeneration;
    final normalizedTicketId = ticketId.trim();
    if (normalizedTicketId.isEmpty) return const <Map<String, dynamic>>[];
    if (_missingTicketIds.contains(normalizedTicketId)) {
      return List<Map<String, dynamic>>.from(
        _messageCache[normalizedTicketId] ?? const <Map<String, dynamic>>[],
      );
    }
    final existing = _messageRefreshInFlight[normalizedTicketId];
    if (existing != null) {
      return existing;
    }
    _ticketUsesAdminEndpoint[normalizedTicketId] = useAdminEndpoint;
    final future = () async {
      try {
        final response = useAdminEndpoint
            ? await _api.adminTicket(normalizedTicketId)
            : await _api.getTicket(normalizedTicketId);
        final items = _extractItems(response);
        if (generation != _sessionGeneration) {
          return const <Map<String, dynamic>>[];
        }
        _missingTicketIds.remove(normalizedTicketId);
        _ticketUsesAdminEndpoint[normalizedTicketId] = useAdminEndpoint;
        _publishMessages(
          normalizedTicketId,
          _mergeMessages(
            _messageCache[normalizedTicketId] ?? const <Map<String, dynamic>>[],
            items,
          ),
        );
        return List<Map<String, dynamic>>.from(
          _messageCache[normalizedTicketId] ?? items,
        );
      } catch (error) {
        if (generation != _sessionGeneration) {
          return const <Map<String, dynamic>>[];
        }
        if (error is ApiException && error.isNotFound) {
          _debugSource(
            'Support source: ticket $normalizedTicketId not found, stopping polling',
          );
          _missingTicketIds.add(normalizedTicketId);
          _stopMessagePolling(normalizedTicketId);
          return List<Map<String, dynamic>>.from(
            _messageCache[normalizedTicketId] ?? const <Map<String, dynamic>>[],
          );
        }
        rethrow;
      }
    }();
    _messageRefreshInFlight[normalizedTicketId] = future;
    try {
      return await future;
    } finally {
      if (identical(_messageRefreshInFlight[normalizedTicketId], future)) {
        _messageRefreshInFlight.remove(normalizedTicketId);
      }
    }
  }

  Future<List<Map<String, dynamic>>> refreshAdminTickets({
    bool force = false,
  }) async {
    final generation = _sessionGeneration;
    if (!await _canUseAdminEndpoints()) {
      _resetAdminState();
      return const <Map<String, dynamic>>[];
    }
    if (!force &&
        !_isAdminTicketsRefreshStale() &&
        _adminTicketsCache.isNotEmpty) {
      return List<Map<String, dynamic>>.from(_adminTicketsCache);
    }
    final existing = _adminTicketsInFlight;
    if (existing != null) {
      return existing;
    }

    final future = () async {
      final response = await _api.adminList(limit: 50);
      final items = await _filterHiddenAdminTickets(_extractItems(response));
      if (generation != _sessionGeneration) {
        return const <Map<String, dynamic>>[];
      }
      _adminTicketsCache = List<Map<String, dynamic>>.from(items);
      _adminTicketsNextCursor =
          (response['nextCursor'] ?? response['next_cursor'])
              ?.toString()
              .trim();
      if ((_adminTicketsNextCursor ?? '').isEmpty) {
        _adminTicketsNextCursor = null;
      }
      _adminTicketsHasMore =
          response['hasMore'] == true && _adminTicketsNextCursor != null;
      _lastAdminTicketsRefreshAt = DateTime.now();
      _adminTicketsControllerFor().add(List<Map<String, dynamic>>.from(items));
      return items;
    }();
    _adminTicketsInFlight = future;
    try {
      return await future;
    } catch (error) {
      if (error is ApiException && error.isUnauthorized) {
        _debugSource(
            'Support source: Timeweb admin unauthorized, resetting state');
        _resetAdminState();
        return const <Map<String, dynamic>>[];
      }
      rethrow;
    } finally {
      if (identical(_adminTicketsInFlight, future)) {
        _adminTicketsInFlight = null;
      }
    }
  }

  bool get canLoadMoreAdminTickets =>
      _adminTicketsHasMore && _adminTicketsNextCursor != null;

  Future<List<Map<String, dynamic>>> loadMoreAdminTickets() async {
    final generation = _sessionGeneration;
    final cursor = _adminTicketsNextCursor;
    if (!_adminTicketsHasMore || cursor == null) {
      return List<Map<String, dynamic>>.from(_adminTicketsCache);
    }
    final existing = _adminTicketsLoadMoreInFlight;
    if (existing != null) return existing;
    final future = () async {
      final response = await _api.adminList(limit: 50, cursor: cursor);
      final incoming = await _filterHiddenAdminTickets(_extractItems(response));
      if (generation != _sessionGeneration) {
        return const <Map<String, dynamic>>[];
      }
      final byId = <String, Map<String, dynamic>>{
        for (final item in _adminTicketsCache)
          (item['id'] ?? '').toString(): item,
      };
      for (final item in incoming) {
        final id = (item['id'] ?? '').toString();
        if (id.isNotEmpty) byId[id] = item;
      }
      _adminTicketsCache = byId.values.toList(growable: false);
      _adminTicketsNextCursor =
          (response['nextCursor'] ?? response['next_cursor'])
              ?.toString()
              .trim();
      if ((_adminTicketsNextCursor ?? '').isEmpty) {
        _adminTicketsNextCursor = null;
      }
      _adminTicketsHasMore =
          response['hasMore'] == true && _adminTicketsNextCursor != null;
      _lastAdminTicketsRefreshAt = DateTime.now();
      _adminTicketsControllerFor()
          .add(List<Map<String, dynamic>>.from(_adminTicketsCache));
      return List<Map<String, dynamic>>.from(_adminTicketsCache);
    }();
    _adminTicketsLoadMoreInFlight = future;
    try {
      return await future;
    } finally {
      if (identical(_adminTicketsLoadMoreInFlight, future)) {
        _adminTicketsLoadMoreInFlight = null;
      }
    }
  }

  StreamController<List<Map<String, dynamic>>> _messageControllerFor(
    String ticketId,
  ) {
    return _messageControllers.putIfAbsent(
      ticketId,
      () => StreamController<List<Map<String, dynamic>>>.broadcast(),
    );
  }

  StreamController<List<Map<String, dynamic>>> _adminTicketsControllerFor() {
    return _adminTicketsController ??=
        StreamController<List<Map<String, dynamic>>>.broadcast();
  }

  void _ensureMessagePolling(String ticketId) {
    final normalizedTicketId = ticketId.trim();
    if (normalizedTicketId.isEmpty ||
        _missingTicketIds.contains(normalizedTicketId) ||
        _messagePollers.containsKey(normalizedTicketId) ||
        (_messageListenerCounts[normalizedTicketId] ?? 0) <= 0) {
      return;
    }
    final pollInterval = _ticketUsesAdminEndpoint[normalizedTicketId] == true
        ? _adminPollInterval
        : _messagePollInterval;
    _messagePollers[normalizedTicketId] = Timer.periodic(
      pollInterval,
      (_) async {
        try {
          await _refreshMessages(
            normalizedTicketId,
            useAdminEndpoint:
                _ticketUsesAdminEndpoint[normalizedTicketId] == true,
          );
        } catch (_) {}
      },
    );
  }

  void _stopMessagePolling(String ticketId) {
    _messagePollers.remove(ticketId)?.cancel();
  }

  Future<bool> _canUseAdminEndpoints() async {
    if (!_adminSessionActive) return false;
    final accessToken = await _tokenStorage.readAccessToken();
    if (accessToken == null || accessToken.trim().isEmpty) {
      return false;
    }
    final currentUser = await _tokenStorage.readCurrentUser();
    return currentUser?.isAdmin == true;
  }

  void _resetAdminState() {
    _adminTicketsPoller?.cancel();
    _adminTicketsPoller = null;
    _adminTicketsCache = const <Map<String, dynamic>>[];
    _adminTicketsInFlight = null;
    _adminTicketsLoadMoreInFlight = null;
    _adminTicketsNextCursor = null;
    _adminTicketsHasMore = true;
    _lastAdminTicketsRefreshAt = null;
    _adminTicketsController?.add(const <Map<String, dynamic>>[]);
  }

  Future<void> _loadHiddenAdminTickets() async {
    final currentUser = await _tokenStorage.readCurrentUser();
    final uid = currentUser?.uid.trim() ?? '';
    if (_hiddenAdminTicketsOwnerUid == uid) {
      return;
    }
    _hiddenAdminTicketsOwnerUid = uid;
    _hiddenAdminTickets = <String, String>{};
    if (uid.isEmpty) {
      return;
    }
    final prefs = await SharedPreferences.getInstance();
    final raw =
        prefs.getString('$_hiddenAdminTicketsPrefsKeyPrefix:$uid')?.trim();
    if (raw == null || raw.isEmpty) {
      return;
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        _hiddenAdminTickets = decoded.map(
          (key, value) => MapEntry(
            key.toString().trim(),
            value?.toString().trim() ?? '',
          ),
        )..removeWhere((key, value) => key.isEmpty || value.isEmpty);
      }
    } catch (_) {
      _hiddenAdminTickets = <String, String>{};
    }
  }

  Future<void> _saveHiddenAdminTickets() async {
    final uid = _hiddenAdminTicketsOwnerUid?.trim() ?? '';
    if (uid.isEmpty) {
      return;
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      '$_hiddenAdminTicketsPrefsKeyPrefix:$uid',
      jsonEncode(_hiddenAdminTickets),
    );
  }

  Future<List<Map<String, dynamic>>> _filterHiddenAdminTickets(
    List<Map<String, dynamic>> items,
  ) async {
    await _loadHiddenAdminTickets();
    if (_hiddenAdminTickets.isEmpty) {
      return items;
    }

    final visible = <Map<String, dynamic>>[];
    var mutated = false;
    for (final item in items) {
      final id = (item['id'] ?? '').toString().trim();
      if (id.isEmpty) {
        visible.add(item);
        continue;
      }
      final hiddenUpdatedAt = _hiddenAdminTickets[id]?.trim() ?? '';
      if (hiddenUpdatedAt.isEmpty) {
        visible.add(item);
        continue;
      }
      final itemUpdatedAt = (item['updated_at'] ?? '').toString().trim();
      final itemUpdatedAtDt = DateTime.tryParse(itemUpdatedAt);
      final hiddenUpdatedAtDt = DateTime.tryParse(hiddenUpdatedAt);
      final shouldStayHidden = itemUpdatedAtDt != null &&
          hiddenUpdatedAtDt != null &&
          !itemUpdatedAtDt.isAfter(hiddenUpdatedAtDt);
      if (shouldStayHidden) {
        continue;
      }
      _hiddenAdminTickets.remove(id);
      mutated = true;
      visible.add(item);
    }

    if (mutated) {
      await _saveHiddenAdminTickets();
    }

    return visible;
  }

  bool _isAdminTicketsRefreshStale() {
    final lastRefreshAt = _lastAdminTicketsRefreshAt;
    if (lastRefreshAt == null) return true;
    return DateTime.now().difference(lastRefreshAt) >= _adminTicketsCacheTtl;
  }

  @visibleForTesting
  int get activeMessagePollerCount => _messagePollers.length;

  void _publishMessages(String ticketId, List<Map<String, dynamic>> items) {
    final normalized = _mergeMessages(const [], items);
    _messageCache[ticketId] = normalized;
    _messageControllerFor(ticketId)
        .add(List<Map<String, dynamic>>.from(normalized));
  }

  void _markMessageFailed(
    String ticketId,
    String messageId, [
    String? errorText,
  ]) {
    final current = _messageCache[ticketId] ?? const <Map<String, dynamic>>[];
    _publishMessages(
      ticketId,
      current
          .map((item) => (item['id'] ?? '').toString() == messageId
              ? <String, dynamic>{
                  ...item,
                  'local_status': 'failed',
                  'error_text': (errorText ?? '').trim().isNotEmpty
                      ? errorText!.trim()
                      : kNetworkVpnHintMessage,
                }
              : item)
          .toList(),
    );
  }

  Map<String, dynamic> _buildOptimisticMessage({
    required String ticketId,
    required String text,
    required String sender,
    String imageUrl = '',
    String? localImagePath,
    String? messageId,
    String? operationId,
  }) {
    return <String, dynamic>{
      'id': (messageId ?? '').trim().isNotEmpty
          ? messageId!.trim()
          : 'local-${_uuid.v4()}',
      'ticket_id': ticketId,
      'sender': sender,
      'text': text,
      'image_url': imageUrl,
      if ((localImagePath ?? '').trim().isNotEmpty)
        'local_image_path': localImagePath,
      'created_at': DateTime.now().toUtc().toIso8601String(),
      'is_local_only': true,
      'local_status': 'pending',
      'client_operation_id':
          (operationId ?? '').trim().isEmpty ? _uuid.v4() : operationId!.trim(),
    };
  }

  Map<String, dynamic> _normalizeMessageMap(Map<dynamic, dynamic> raw) {
    final map = raw.map((key, value) => MapEntry(key.toString(), value));
    final normalizedText = _pickMessageText(map);
    final normalizedImageUrl = _pickImageUrl(map);
    return <String, dynamic>{
      ...map,
      'text': normalizedText,
      'body': normalizedText,
      'message': normalizedText,
      'content': normalizedText,
      'caption': normalizedText,
      'image_url': normalizedImageUrl,
      'created_at': _pickCreatedAt(map),
      'auto_reply': map['auto_reply'] == true ||
          (map['sender'] == 'admin' &&
              map['sender_user_id'] == null &&
              normalizedText.startsWith(
                  'Здравствуйте! Мы получили ваше обращение и уже передали его модераторам.')),
      'sender': (map['sender'] ?? '').toString().trim().toLowerCase(),
    };
  }

  String _pickMessageText(Map<String, dynamic> map) {
    final candidates = <dynamic>[
      map['text'],
      map['body'],
      map['message'],
      map['content'],
      map['caption'],
    ];
    for (final candidate in candidates) {
      final value = candidate?.toString().trim() ?? '';
      if (value.isNotEmpty) {
        return value;
      }
    }
    return '';
  }

  String _pickImageUrl(Map<String, dynamic> map) {
    final candidates = <dynamic>[
      map['image_url'],
      map['imageUrl'],
      map['photo_url'],
      map['photoUrl'],
    ];
    for (final candidate in candidates) {
      final value = candidate?.toString().trim() ?? '';
      if (value.isNotEmpty) {
        return value;
      }
    }
    return '';
  }

  String _pickCreatedAt(Map<String, dynamic> map) {
    final candidates = <dynamic>[
      map['created_at'],
      map['createdAt'],
      map['updated_at'],
      map['updatedAt'],
    ];
    for (final candidate in candidates) {
      final value = candidate?.toString().trim() ?? '';
      if (value.isNotEmpty) {
        return value;
      }
    }
    return DateTime.now().toUtc().toIso8601String();
  }

  Future<String> _uploadImageIfNeeded(
    File? imageFile, {
    String? ticketId,
  }) async {
    if (imageFile == null) return '';
    final bytes = await imageFile.readAsBytes();
    final fileName = imageFile.uri.pathSegments.isEmpty
        ? 'support-image.jpg'
        : imageFile.uri.pathSegments.last;
    final response = await _api.uploadImage(
      bytes: Uint8List.fromList(bytes),
      fileName: fileName,
      contentType: _guessContentType(fileName),
      ticketId: ticketId,
    );
    if (kDebugMode) {
      final rawUrl = (response['url'] ?? '').toString().trim();
      final resolution = resolveMediaUrl(
        rawUrl,
        categoryHint: 'support',
      );
      debugPrint(
        'Support upload response imageUrl=$rawUrl resolved=${resolution.resolvedUrl} category=support provider=${resolution.provider}',
      );
    }
    return (response['url'] ?? '').toString().trim();
  }

  String _guessContentType(String fileName) {
    final lower = fileName.toLowerCase();
    if (lower.endsWith('.png')) return 'image/png';
    if (lower.endsWith('.webp')) return 'image/webp';
    return 'image/jpeg';
  }

  String _messageErrorText(Object error) {
    if (error is ApiException) {
      if (error.statusCode == 413 || error.code == 'payload_too_large') {
        return 'Файл слишком большой. Выберите другое фото.';
      }
      if (error.isTimeout || error.isNetworkError) {
        return kNetworkVpnHintMessage;
      }
      final message = error.message.trim();
      if (message.isNotEmpty) {
        return message;
      }
    }
    return kNetworkVpnHintMessage;
  }

  List<Map<String, dynamic>> _mergeMessages(
    List<Map<String, dynamic>> current,
    List<Map<String, dynamic>> incoming, {
    Set<String> removedIds = const <String>{},
  }) {
    final byId = <String, Map<String, dynamic>>{};
    final localIdByOperation = <String, String>{};

    void upsert(Map<String, dynamic> item) {
      final normalized = Map<String, dynamic>.from(item);
      final id = (normalized['id'] ?? '').toString();
      if (id.isEmpty || removedIds.contains(id)) return;

      final operationId =
          (normalized['client_operation_id'] ?? '').toString().trim();
      if (normalized['is_local_only'] == true && operationId.isNotEmpty) {
        localIdByOperation[operationId] = id;
      } else if (operationId.isNotEmpty) {
        final localId = localIdByOperation.remove(operationId);
        if (localId != null && localId != id) byId.remove(localId);
      }
      final existing = byId[id];
      byId[id] = existing == null
          ? normalized
          : <String, dynamic>{...existing, ...normalized};
    }

    for (final item in current) {
      upsert(item);
    }
    for (final item in incoming) {
      upsert(item);
    }

    final merged = byId.values.toList()
      ..sort((a, b) {
        final left = DateTime.tryParse((a['created_at'] ?? '').toString()) ??
            DateTime.fromMillisecondsSinceEpoch(0);
        final right = DateTime.tryParse((b['created_at'] ?? '').toString()) ??
            DateTime.fromMillisecondsSinceEpoch(0);
        final byTime = right.compareTo(left);
        if (byTime != 0) return byTime;
        // Newest first for the reversed list. Legacy greetings can share
        // the transaction timestamp with the first question.
        if ((a['auto_reply'] == true) != (b['auto_reply'] == true)) {
          return a['auto_reply'] == true ? -1 : 1;
        }
        return (b['id'] ?? '').toString().compareTo(
              (a['id'] ?? '').toString(),
            );
      });
    return merged;
  }
}
