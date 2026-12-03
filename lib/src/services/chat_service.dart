import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:atta/src/models/chat.dart';
import 'package:atta/src/models/message.dart';
import 'package:atta/src/services/api/api_client.dart';
import 'package:atta/src/services/api/api_config.dart';
import 'package:atta/src/services/api/chats_api.dart';
import 'package:atta/src/services/api/media_api.dart';
import 'package:atta/src/services/auth/token_storage.dart';
import 'package:atta/src/services/chat_socket_service.dart';
import 'package:atta/src/services/image_preparation_service.dart';
import 'package:atta/src/utils/media_url.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

class ChatService {
  ChatService({
    ChatSocketService? socketService,
    ChatsApi? api,
    MediaApi? mediaApi,
    Duration socketReadyTimeout = const Duration(seconds: 8),
  })  : _socketService = socketService,
        _api = api ?? ChatsApi(ApiClient(tokenStorage: _tokenStorage)),
        _mediaApi =
            mediaApi ?? MediaApi(ApiClient(tokenStorage: _tokenStorage)),
        _imagePreparationService = ImagePreparationService(),
        _socketReadyTimeout = socketReadyTimeout {
    _socketSub = _socketService?.events.listen(_handleSocketEvent);
    _socketConnectionSub =
        _socketService?.connectionChanges.listen((connected) {
      if (!connected) {
        return;
      }
      final isFirstConnection = !_hasSeenSocketConnection;
      _hasSeenSocketConnection = true;
      if (isFirstConnection &&
          _lastSuccessfulChatsLoadAt != null &&
          DateTime.now().difference(_lastSuccessfulChatsLoadAt!) <
              _initialSocketSyncGrace) {
        unawaited(_syncAfterSocketReconnect(
          reason: 'socket.connected.initial',
          refreshInbox: false,
        ));
        return;
      }
      unawaited(_syncAfterSocketReconnect(reason: 'socket.connected'));
    });
  }
  final _uuid = const Uuid();
  final ChatSocketService? _socketService;

  static final TokenStorage _tokenStorage = TokenStorage();
  final ChatsApi _api;
  final MediaApi _mediaApi;
  final ImagePreparationService _imagePreparationService;
  final Duration _socketReadyTimeout;

  StreamSubscription<ChatSocketEvent>? _socketSub;
  StreamSubscription<bool>? _socketConnectionSub;
  String? _activeUserId;
  bool _loadedChats = false;
  final Set<String> _loadedChatIds = <String>{};
  final Set<String> _loadedMessageChatIds = <String>{};
  final _chatsController = StreamController<List<Chat>>.broadcast();
  final _unreadController = StreamController<int>.broadcast();
  final Map<String, Chat> _chatsById = {};
  final Map<String, StreamController<Chat?>> _chatControllers = {};
  final Map<String, List<ChatMessage>> _messagesByChat = {};
  final Map<String, StreamController<List<ChatMessage>>> _messageControllers =
      {};
  final Map<String, StreamController<bool>> _typingControllers = {};
  final Map<String, int> _messageOrderByKey = {};
  final Map<String, Future<void>> _chatRefreshInFlight = {};
  final Map<String, Future<void>> _messagesRefreshInFlight = {};
  final Map<String, Future<void>> _olderMessagesLoadInFlight = {};
  final Map<String, Future<void>> _markReadInFlight = {};
  final Map<String, Future<void>> _deliveredInFlight = {};
  final Set<String> _deliveredCompleted = <String>{};
  final Map<String, Future<void>> _messageSendInFlight = {};
  final Map<String, Future<void>> _imageSendInFlight = {};
  final Set<String> _restoredCacheUserIds = <String>{};
  Future<void>? _refreshChatsInFlight;
  Future<void>? _loadMoreChatsInFlight;
  Object? _lastChatsLoadError;
  String? _chatsNextCursor;
  bool _chatsHasMore = true;
  final Map<String, DateTime> _lastMarkReadAt = {};
  final Map<String, String?> _messagesNextCursor = {};
  final Map<String, bool> _messagesHasMore = {};
  DateTime? _lastAppResumeRefreshAt;
  final Set<String> _activeChatIds = <String>{};
  String? _foregroundChatId;
  int? _authoritativeUnreadTotal;
  int _stateRevision = 0;
  int _authoritativeUnreadRevision = 0;
  int _messageOrderSequence = 0;
  Future<void>? _ensureReadyInFlight;
  String? _ensureReadyUserId;
  bool _hasSeenSocketConnection = false;
  DateTime? _lastSuccessfulChatsLoadAt;

  static const Duration _markReadCooldown = Duration(seconds: 2);
  static const Duration _resumeRefreshCooldown = Duration(seconds: 5);
  static const Duration _initialSocketSyncGrace = Duration(seconds: 5);
  static const Duration _chatsFreshnessTtl = Duration(seconds: 30);
  static const Duration _sendRetryBackoff = Duration(milliseconds: 250);
  static const int _chatPageSize = 30;
  static const int _messagePageSize = 30;

  Object? get lastChatsLoadError => _lastChatsLoadError;
  bool get hasMoreChats => _chatsHasMore;
  int? peekUnreadTotal(String uid) {
    if (_activeUserId != null && _activeUserId != uid.trim()) return null;
    return _authoritativeUnreadTotal;
  }

  bool hasMoreMessages(String chatId) =>
      _messagesHasMore[chatId.trim()] ?? true;

  void _ensureSocketConnectedInBackground([String? uid]) {
    final normalizedUid = uid?.trim() ?? _activeUserId?.trim() ?? '';
    if (normalizedUid.isNotEmpty) {
      _activeUserId = normalizedUid;
    }
    final future = _socketService?.connect(reason: 'chat.backgroundReady');
    if (future != null) {
      unawaited(future.catchError((_) {}));
    }
  }

  void _ensureChatsRefreshStarted([String? uid]) {
    final normalizedUid = uid?.trim() ?? _activeUserId?.trim() ?? '';
    if (normalizedUid.isNotEmpty) {
      _activeUserId = normalizedUid;
    }
    if (_refreshChatsInFlight != null) {
      return;
    }
    if (_loadedChats && _chatsById.isNotEmpty) {
      return;
    }
    _loadedChats = true;
    unawaited(refreshChats());
  }

  int _sessionVersion = 0;

  Future<void> resetSession() async {
    final previousUid = _activeUserId?.trim() ?? '';
    ++_sessionVersion;
    _activeUserId = null;
    _loadedChats = false;
    _loadedChatIds.clear();
    _loadedMessageChatIds.clear();
    _chatRefreshInFlight.clear();
    _messagesRefreshInFlight.clear();
    _olderMessagesLoadInFlight.clear();
    _markReadInFlight.clear();
    _deliveredInFlight.clear();
    _deliveredCompleted.clear();
    _messageSendInFlight.clear();
    _imageSendInFlight.clear();
    _restoredCacheUserIds.clear();
    _refreshChatsInFlight = null;
    _loadMoreChatsInFlight = null;
    _lastChatsLoadError = null;
    _chatsNextCursor = null;
    _chatsHasMore = true;
    _lastMarkReadAt.clear();
    _messagesNextCursor.clear();
    _messagesHasMore.clear();
    _activeChatIds.clear();
    _foregroundChatId = null;
    _authoritativeUnreadTotal = null;
    _stateRevision = 0;
    _authoritativeUnreadRevision = 0;
    _ensureReadyInFlight = null;
    _ensureReadyUserId = null;
    _hasSeenSocketConnection = false;
    _lastSuccessfulChatsLoadAt = null;
    _chatsById.clear();
    _messagesByChat.clear();
    _messageOrderByKey.clear();
    _messageOrderSequence = 0;
    _chatsController.add(const <Chat>[]);
    _unreadController.add(0);
    for (final controller in _chatControllers.values) {
      controller.add(null);
    }
    for (final controller in _messageControllers.values) {
      controller.add(const <ChatMessage>[]);
    }
    if (previousUid.isNotEmpty) {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.remove(_cacheKey(previousUid));
      } catch (_) {}
    }
    await _socketService?.resetSession();
  }

  void _debugSource(String message) {
    if (!kDebugMode ||
        message == 'Chat source: Timeweb' ||
        message.startsWith('Socket event:')) {
      return;
    }
    debugPrint(message);
  }

  Future<void> _ensureTimewebReady([String? uid]) async {
    _debugSource('Chat source: Timeweb');
    final normalizedUid = uid?.trim() ?? '';
    if (normalizedUid.isNotEmpty) {
      _activeUserId = normalizedUid;
    }
    final effectiveUid = _activeUserId?.trim() ?? '';
    final existing = _ensureReadyInFlight;
    if (existing != null && _ensureReadyUserId == effectiveUid) {
      _debugSource('Chats load skipped reason=in_flight user=$effectiveUid');
      return existing;
    }
    if ((_socketService?.isConnected == true) &&
        _ensureReadyUserId == effectiveUid) {
      _debugSource('Chats load skipped reason=cache_only user=$effectiveUid');
      return;
    }
    final future = () async {
      _debugSource('auth ready user=$effectiveUid');
      try {
        await _socketService
            ?.connect(reason: 'chat.ensureReady')
            .timeout(_socketReadyTimeout);
        if (!_loadedChats) {
          _loadedChats = true;
          unawaited(refreshChats());
        }
      } catch (error) {
        _debugSource('Chats load error message=$error user=$effectiveUid');
      } finally {
        _debugSource('Chats load finally loading=false user=$effectiveUid');
      }
    }();
    _ensureReadyUserId = effectiveUid;
    _ensureReadyInFlight = future;
    try {
      await future;
    } finally {
      if (identical(_ensureReadyInFlight, future)) {
        _ensureReadyInFlight = null;
        _debugSource('Chats inFlight cleared user=$effectiveUid');
      }
    }
  }

  Future<void> _ensureReadyAndJoinChat(String chatId) async {
    final normalizedChatId = chatId.trim();
    if (normalizedChatId.isEmpty) return;
    await _ensureTimewebReady();
    await _socketService?.joinChat(
      normalizedChatId,
      reason: 'chat.joinAfterEnsureReady',
    );
  }

  Future<void> _prepareTransportForTextSend({
    required String chatId,
    required String senderId,
  }) async {
    try {
      await _ensureTimewebReady(senderId);
      final socket = _socketService;
      if (socket == null) return;

      if (!socket.isConnected &&
          socket.isReconnecting &&
          !socket.isConnecting) {
        await socket
            .forceReconnect(reason: 'chat.send.reconnect')
            .timeout(_socketReadyTimeout);
      }
      if (!socket.isConnected && socket.isConnecting) {
        await socket.connect(reason: 'chat.send.waitConnecting').timeout(
              _socketReadyTimeout,
            );
      }
      await socket.joinChat(chatId, reason: 'chat.send.join').timeout(
            _socketReadyTimeout,
          );
    } catch (error) {
      _debugSource('Text send transport preparation skipped: $error');
    }
  }

  StreamController<Chat?> _chatControllerFor(String chatId) {
    return _chatControllers.putIfAbsent(
      chatId,
      () => StreamController<Chat?>.broadcast(),
    );
  }

  StreamController<List<ChatMessage>> _messageControllerFor(String chatId) {
    return _messageControllers.putIfAbsent(
      chatId,
      () => StreamController<List<ChatMessage>>.broadcast(),
    );
  }

  void _emitChats() {
    final items = _sortedChats();
    _chatsController.add(items);
    final unreadTotal = _authoritativeUnreadTotal;
    if (unreadTotal != null) _unreadController.add(unreadTotal);
    for (final chat in items) {
      _chatControllers[chat.id]?.add(chat);
    }
  }

  bool _applyAuthoritativeUnreadTotal(Map<String, dynamic> payload) {
    final raw = payload['unreadTotal'] ?? payload['unread_total'];
    final value =
        raw is num ? raw.toInt() : int.tryParse(raw?.toString() ?? '');
    if (value == null) return false;
    _authoritativeUnreadTotal = value < 0 ? 0 : value;
    _authoritativeUnreadRevision = ++_stateRevision;
    return true;
  }

  String _cacheKey(String uid) => 'atta.chat.cache.v1.${uid.trim()}';

  Future<void> _restoreCachedState(String uid) async {
    final version = _sessionVersion;
    final normalizedUid = uid.trim();
    if (normalizedUid.isEmpty || !_restoredCacheUserIds.add(normalizedUid)) {
      return;
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      if (version != _sessionVersion) return;
      final raw = prefs.getString(_cacheKey(normalizedUid));
      if (raw == null || raw.trim().isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      final cachedUnread = decoded['authoritativeUnreadTotal'];
      if (cachedUnread is num) {
        _authoritativeUnreadTotal = cachedUnread.toInt().clamp(0, 2147483647);
      }
      final chats = (decoded['chats'] as List? ?? const [])
          .whereType<Map>()
          .map((item) => Chat.fromMap(Map<String, dynamic>.from(item)))
          .where((chat) => chat.id.trim().isNotEmpty)
          .toList();
      for (final chat in chats) {
        _chatsById.putIfAbsent(chat.id, () => chat);
      }
      final messagesByChat = decoded['messagesByChat'];
      if (messagesByChat is Map) {
        for (final entry in messagesByChat.entries) {
          final chatId = entry.key.toString().trim();
          if (chatId.isEmpty || entry.value is! List) continue;
          final items = _messagesByChat.putIfAbsent(
            chatId,
            () => <ChatMessage>[],
          );
          for (final rawMessage in entry.value as List) {
            if (rawMessage is! Map) continue;
            final message = ChatMessage.fromMap(
              Map<String, dynamic>.from(rawMessage),
            );
            if (message.type != 'text' || message.hasImage) continue;
            _upsertMessageIntoList(items, message);
          }
        }
      }
      _emitChats();
      for (final chatId in _messagesByChat.keys.toList()) {
        _emitMessages(chatId);
      }
    } catch (error) {
      _debugSource('Chat cache restore skipped: $error');
    }
  }

  Future<void> _persistCachedState() async {
    final uid = _activeUserId?.trim() ?? '';
    if (uid.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final recentChats = _sortedChats().take(50).toList(growable: false);
      final recentChatIds = recentChats.map((chat) => chat.id).toSet();
      final payload = <String, dynamic>{
        'updatedAt': DateTime.now().toUtc().toIso8601String(),
        if (_authoritativeUnreadTotal != null)
          'authoritativeUnreadTotal': _authoritativeUnreadTotal,
        'chats': recentChats.map(_chatToCacheMap).toList(),
        'messagesByChat': Map<String, List<ChatMessage>>.fromEntries(
          _messagesByChat.entries.where(
            (entry) => recentChatIds.contains(entry.key),
          ),
        ).map(
          (chatId, messages) => MapEntry(
            chatId,
            messages
                .where(
                  (message) =>
                      message.type == 'text' &&
                      !message.hasImage &&
                      message.hasVisibleContent,
                )
                .map(_messageToCacheMap)
                .toList()
                .reversed
                .take(50)
                .toList()
                .reversed
                .toList(),
          ),
        ),
      };
      await prefs.setString(_cacheKey(uid), jsonEncode(payload));
    } catch (error) {
      _debugSource('Chat cache persist skipped: $error');
    }
  }

  Map<String, dynamic> _chatToCacheMap(Chat chat) {
    return <String, dynamic>{
      'id': chat.id,
      'listingId': chat.listingId,
      'listingTitle': chat.listingTitle,
      'buyerId': chat.buyerId,
      'sellerId': chat.sellerId,
      'buyerPreview': <String, dynamic>{'displayName': chat.buyerName},
      'sellerPreview': <String, dynamic>{'displayName': chat.sellerName},
      'listingPreview': <String, dynamic>{
        'id': chat.listingId,
        'title': chat.listingTitle,
      },
      'lastMessage': chat.lastMessage,
      'lastMessageAt': chat.lastMessageAt?.toUtc().toIso8601String(),
      'createdAt': chat.createdAt.toUtc().toIso8601String(),
      'updatedAt': chat.updatedAt.toUtc().toIso8601String(),
      'unreadCount': chat.unreadCount,
      'unread_for_buyer': chat.unreadForBuyer,
      'unread_for_seller': chat.unreadForSeller,
    };
  }

  Map<String, dynamic> _messageToCacheMap(ChatMessage message) {
    return <String, dynamic>{
      'id': message.id,
      'chatId': message.chatId,
      'senderId': message.senderId,
      'text': message.text,
      'type': 'text',
      'status': message.status,
      'createdAt': message.createdAt.toUtc().toIso8601String(),
      'updatedAt': message.updatedAt?.toUtc().toIso8601String(),
      'deliveredAt': message.deliveredAt?.toUtc().toIso8601String(),
      'readAt': message.readAt?.toUtc().toIso8601String(),
      'clientMessageId': message.clientMessageId,
    };
  }

  List<Chat> _sortedChats() {
    final items = _chatsById.values.toList()..sort(_compareChatsForList);
    return items;
  }

  int _compareChatsForList(Chat a, Chat b) {
    final aHasMessages = a.lastMessageAt != null;
    final bHasMessages = b.lastMessageAt != null;
    if (aHasMessages != bHasMessages) {
      return aHasMessages ? -1 : 1;
    }

    if (a.lastMessageAt != null && b.lastMessageAt != null) {
      final byLastMessage = b.lastMessageAt!.compareTo(a.lastMessageAt!);
      if (byLastMessage != 0) return byLastMessage;
    }

    final byCreatedAt = b.createdAt.compareTo(a.createdAt);
    if (byCreatedAt != 0) return byCreatedAt;
    return b.updatedAt.compareTo(a.updatedAt);
  }

  void _emitMessages(String chatId) {
    final items = List<ChatMessage>.from(_messagesByChat[chatId] ?? const [])
      ..sort(_compareMessagesNewestFirst);
    _messagesByChat[chatId] = items;
    _messageControllers[chatId]?.add(items);
  }

  void _upsertChat(Chat chat, {bool emit = true}) {
    _chatsById[chat.id] = chat;
    if (emit) _emitChats();
    unawaited(_persistCachedState());
  }

  void setForegroundChat(String? chatId) {
    final normalized = chatId?.trim();
    if (normalized == null || normalized.isEmpty) {
      _foregroundChatId = null;
      return;
    }
    _foregroundChatId = normalized;
  }

  void _upsertMessage(ChatMessage message) {
    _removeDuplicateMessageIds(message);
    final items =
        _messagesByChat.putIfAbsent(message.chatId, () => <ChatMessage>[]);
    _upsertMessageIntoList(items, message);
    _emitMessages(message.chatId);
    unawaited(_persistCachedState());
  }

  void _patchExistingMessage(ChatMessage message) {
    final messageId = message.id.trim();
    if (messageId.isEmpty) return;
    final chatId = message.chatId.trim();
    final entries = chatId.isNotEmpty
        ? <MapEntry<String, List<ChatMessage>>>[
            MapEntry(chatId, _messagesByChat[chatId] ?? <ChatMessage>[]),
          ]
        : _messagesByChat.entries;
    for (final entry in entries) {
      final items = entry.value;
      final index = items.indexWhere((item) => item.id.trim() == messageId);
      if (index == -1) continue;
      items[index] = _mergeMessages(items[index], message);
      _emitMessages(entry.key);
      unawaited(_persistCachedState());
      return;
    }
  }

  void _removeDuplicateMessageIds(ChatMessage message) {
    final messageId = message.id.trim();
    final chatId = message.chatId.trim();
    if (messageId.isEmpty) return;
    for (final entry in _messagesByChat.entries) {
      if (entry.key == chatId) continue;
      entry.value.removeWhere((item) => item.id.trim() == messageId);
    }
  }

  void _removeDuplicateMessageIdsFromList(
    List<ChatMessage> items,
    ChatMessage message,
    int keepIndex,
  ) {
    final messageId = message.id.trim();
    if (messageId.isEmpty) return;
    for (var index = items.length - 1; index >= 0; index -= 1) {
      if (index == keepIndex) continue;
      if (items[index].id.trim() == messageId) {
        items.removeAt(index);
      }
    }
  }

  void _removeMessage(String chatId, String messageId) {
    final items = _messagesByChat[chatId];
    if (items == null) return;
    items.removeWhere((entry) => entry.id == messageId);
    _messageOrderByKey.remove(messageId);
    _emitMessages(chatId);
    unawaited(_persistCachedState());
  }

  void _replaceLocalMessage(String chatId, ChatMessage message) {
    final items = _messagesByChat.putIfAbsent(chatId, () => <ChatMessage>[]);
    final index = items.indexWhere((entry) => entry.id == message.id);
    if (index == -1) {
      items.add(_normalizeMessage(message));
    } else {
      items[index] = _mergeMessages(items[index], message);
    }
    _emitMessages(chatId);
    unawaited(_persistCachedState());
  }

  ChatMessage _normalizeMessage(ChatMessage message) {
    final normalizedType = message.type.trim().toLowerCase();
    final type = normalizedType == 'image' || normalizedType == 'system'
        ? normalizedType
        : message.hasImage
            ? 'image'
            : 'text';
    return message.copyWith(
      type: type,
      status: _normalizeStatus(message.status),
      text: message.text.trim(),
      imageUrl: (message.imageUrl ?? '').trim().isEmpty
          ? null
          : message.imageUrl!.trim(),
    );
  }

  ChatMessage _mergeMessages(ChatMessage previous, ChatMessage incoming) {
    final normalizedIncoming = _normalizeMessage(incoming);
    final resolvedId = () {
      final incomingId = normalizedIncoming.id.trim();
      final previousId = previous.id.trim();
      if (incomingId.isEmpty) return previous.id;
      if (previousId.startsWith('temp-') && incomingId.isNotEmpty) {
        return normalizedIncoming.id;
      }
      return incomingId.isNotEmpty ? normalizedIncoming.id : previous.id;
    }();
    final resolvedChatId = normalizedIncoming.chatId.trim().isNotEmpty
        ? normalizedIncoming.chatId
        : previous.chatId;
    final resolvedSenderId = normalizedIncoming.senderId.trim().isNotEmpty
        ? normalizedIncoming.senderId
        : previous.senderId;
    final resolvedText = normalizedIncoming.text.trim().isNotEmpty
        ? normalizedIncoming.text.trim()
        : previous.text;
    final resolvedImage = (normalizedIncoming.imageUrl ?? '').trim().isNotEmpty
        ? normalizedIncoming.imageUrl!.trim()
        : previous.imageUrl;
    final merged = normalizedIncoming.copyWith(
      id: resolvedId,
      chatId: resolvedChatId,
      senderId: resolvedSenderId,
      text: resolvedText,
      imageUrl: resolvedImage,
      type: normalizedIncoming.type == 'text' &&
              resolvedText.trim().isEmpty &&
              previous.type.isNotEmpty
          ? previous.type
          : normalizedIncoming.type == 'text' &&
                  (resolvedImage ?? '').isNotEmpty &&
                  resolvedText.trim().isEmpty
              ? 'image'
              : normalizedIncoming.type,
      status: _mergeStatus(previous.status, normalizedIncoming.status),
      createdAt: previous.createdAt.isBefore(normalizedIncoming.createdAt)
          ? previous.createdAt
          : normalizedIncoming.createdAt,
      updatedAt: normalizedIncoming.updatedAt ?? previous.updatedAt,
      deliveredAt: normalizedIncoming.deliveredAt ?? previous.deliveredAt,
      readAt: normalizedIncoming.readAt ?? previous.readAt,
      clientMessageId:
          normalizedIncoming.clientMessageId ?? previous.clientMessageId,
    );
    if (!merged.hasVisibleContent && merged.status != 'pending') {
      _debugSource(
        'Chat warning: message ${merged.id} has no text or image after merge',
      );
    }
    return merged;
  }

  String _normalizeStatus(String status) {
    switch (status.trim().toLowerCase()) {
      case 'sending':
        return 'pending';
      case 'pending':
      case 'sent':
      case 'delivered':
      case 'read':
      case 'failed':
        return status.trim().toLowerCase();
      default:
        return 'sent';
    }
  }

  String _mergeStatus(String previous, String incoming) {
    final previousStatus = _normalizeStatus(previous);
    final incomingStatus = _normalizeStatus(incoming);
    if (incomingStatus == 'failed' && previousStatus == 'pending') {
      return 'failed';
    }
    if (incomingStatus == 'failed' && previousStatus != 'pending') {
      return previousStatus;
    }
    const rank = <String, int>{
      'failed': 0,
      'pending': 1,
      'sent': 2,
      'delivered': 3,
      'read': 4,
    };
    return (rank[incomingStatus] ?? 0) >= (rank[previousStatus] ?? 0)
        ? incomingStatus
        : previousStatus;
  }

  void _handleSocketEvent(ChatSocketEvent event) {
    final payload = event.payload;
    final chatMap = payload['chat'] is Map
        ? Map<String, dynamic>.from(payload['chat'] as Map)
        : null;
    final messageMap = payload['message'] is Map
        ? Map<String, dynamic>.from(payload['message'] as Map)
        : null;
    if (event.name == 'chat.updated' ||
        event.name == 'message.new' ||
        event.name == 'message.sent' ||
        event.name == 'unread.changed' ||
        event.name == 'message.deleted' ||
        event.name == 'message.updated' ||
        event.name == 'message.hidden' ||
        event.name == 'chat.deleted') {
      ++_stateRevision;
    }

    switch (event.name) {
      case 'chat.updated':
        if (chatMap != null) {
          final chat = Chat.fromMap(chatMap);
          _upsertChat(chat);
          _refreshHistoryForVisibleChatUpdate(chat);
        }
        break;
      case 'message.new':
      case 'message.sent':
        _debugSource('Socket event: ${event.name}');
        if (chatMap != null) _upsertChat(Chat.fromMap(chatMap), emit: false);
        if (messageMap != null) {
          final message = ChatMessage.fromMap(messageMap);
          _upsertMessage(message);
          if (message.senderId != (_activeUserId ?? '')) {
            _sendSocketDeliveredOnce(message.id);
          }
        } else if (chatMap != null) {
          final chatId = (chatMap['id'] ?? chatMap['chatId'] ?? '').toString();
          unawaited(_refreshMessages(chatId).catchError((_) {}));
        }
        _applyAuthoritativeUnreadTotal(payload);
        _emitChats();
        break;
      case 'message.delivered':
      case 'message.read':
        _debugSource('Socket event: ${event.name}');
        if (messageMap != null) {
          _patchExistingMessage(ChatMessage.fromMap(messageMap));
        }
        break;
      case 'message.updated':
        if (messageMap != null) _upsertMessage(ChatMessage.fromMap(messageMap));
        break;
      case 'message.hidden':
        final hiddenMessageId = (payload['messageId'] ?? '').toString();
        final hiddenChatId = (payload['chatId'] ?? '').toString();
        if (hiddenChatId.isNotEmpty && hiddenMessageId.isNotEmpty) {
          _removeMessage(hiddenChatId, hiddenMessageId);
        }
        break;
      case 'typing.changed':
        final typingChatId = (payload['chatId'] ?? '').toString();
        if (typingChatId.isNotEmpty) {
          _typingControllers[typingChatId]?.add(payload['isTyping'] == true);
        }
        break;
      case 'message.deleted':
        _debugSource('Socket event: message.deleted');
        final deletedMessageId = (payload['messageId'] ?? '').toString();
        final deletedChatId = (payload['chatId'] ?? '').toString();
        if (deletedChatId.isNotEmpty && deletedMessageId.isNotEmpty) {
          _removeMessage(deletedChatId, deletedMessageId);
          unawaited(_refreshChat(deletedChatId));
        }
        break;
      case 'chat.deleted':
        _debugSource('Socket event: chat.deleted');
        final deletedChatId = (payload['chatId'] ?? '').toString();
        if (deletedChatId.isNotEmpty) {
          _chatsById.remove(deletedChatId);
          _messagesByChat.remove(deletedChatId);
          _messageControllers[deletedChatId]?.add(const <ChatMessage>[]);
          _chatControllers[deletedChatId]?.add(null);
          _emitChats();
        }
        break;
      case 'unread.changed':
        _debugSource('Socket event: unread.changed');
        final chatId = (payload['chatId'] ?? '').toString();
        final unread = (payload['unreadCount'] as num?)?.toInt() ?? 0;
        final current = _chatsById[chatId];
        if (current != null) {
          final isBuyer = (_activeUserId ?? '') == current.buyerId;
          final isSeller = (_activeUserId ?? '') == current.sellerId;
          _upsertChat(
            Chat(
              id: current.id,
              listingId: current.listingId,
              listingTitle: current.listingTitle,
              listingPhotoUrl: current.listingPhotoUrl,
              buyerId: current.buyerId,
              sellerId: current.sellerId,
              buyerName: current.buyerName,
              sellerName: current.sellerName,
              buyerAvatar: current.buyerAvatar,
              sellerAvatar: current.sellerAvatar,
              lastMessage: current.lastMessage,
              lastMessageAt: current.lastMessageAt,
              createdAt: current.createdAt,
              updatedAt: current.updatedAt,
              unreadCount: unread,
              unreadForBuyer: isBuyer ? unread : current.unreadForBuyer,
              unreadForSeller: isSeller ? unread : current.unreadForSeller,
            ),
            emit: false,
          );
        }
        if (unread > 0 && _activeChatIds.contains(chatId)) {
          _refreshMessagesInBackground(chatId);
        }
        _applyAuthoritativeUnreadTotal(payload);
        _emitChats();
        break;
    }
  }

  void _sendSocketDeliveredOnce(String messageId) {
    final id = messageId.trim();
    if (id.isEmpty || _deliveredCompleted.contains(id)) return;
    _deliveredCompleted.add(id);
    _socketService?.sendDelivered(id);
  }

  void _refreshHistoryForVisibleChatUpdate(Chat chat) {
    final chatId = chat.id.trim();
    if (chatId.isEmpty || !_activeChatIds.contains(chatId)) {
      return;
    }
    final lastMessageAt = chat.lastMessageAt;
    if (lastMessageAt == null) {
      return;
    }
    final latestKnownMessageAt = (_messagesByChat[chatId] ?? const [])
        .where((message) => !message.id.trim().startsWith('temp-'))
        .map((message) => message.createdAt)
        .fold<DateTime?>(null, (latest, value) {
      if (latest == null || value.isAfter(latest)) return value;
      return latest;
    });
    if (latestKnownMessageAt == null ||
        lastMessageAt.isAfter(latestKnownMessageAt)) {
      _refreshMessagesInBackground(chatId);
    }
  }

  Future<void> refreshChats() async {
    final existing = _refreshChatsInFlight;
    if (existing != null) {
      _debugSource('Chats load skipped reason=in_flight');
      return existing;
    }
    final future = _refreshChatsInternal();
    _refreshChatsInFlight = future;
    try {
      await future;
    } finally {
      if (identical(_refreshChatsInFlight, future)) {
        _refreshChatsInFlight = null;
        _debugSource('Chats list inFlight cleared');
      }
    }
  }

  Future<void> _refreshChatsInternal() async {
    final version = _sessionVersion;
    final requestRevision = _stateRevision;
    final uid = _activeUserId?.trim() ?? '';
    _debugSource('Chats list load start user=$uid');
    try {
      await _restoreCachedState(uid);
      // REST inbox loading must not inherit a pre-send auth/socket timeout.
      if (version != _sessionVersion) return;
      final response = await _api.listChats(limit: _chatPageSize);
      if (version != _sessionVersion) return;
      final items = (response['items'] as List? ?? const [])
          .whereType<Map>()
          .map((item) => Chat.fromMap(Map<String, dynamic>.from(item)))
          .toList();
      if (requestRevision != _stateRevision) {
        _debugSource('Chats list stale response discarded');
        return;
      }
      _chatsById
        ..clear()
        ..addEntries(items.map((item) => MapEntry(item.id, item)));
      _chatsNextCursor =
          (response['nextCursor'] ?? response['next_cursor'])?.toString();
      if ((_chatsNextCursor ?? '').trim().isEmpty) _chatsNextCursor = null;
      _chatsHasMore = response['hasMore'] == true || _chatsNextCursor != null;
      final unreadTotal = response['unreadTotal'] ?? response['unread_total'];
      _authoritativeUnreadTotal = unreadTotal is num
          ? unreadTotal.toInt()
          : int.tryParse(unreadTotal?.toString() ?? '');
      if (_authoritativeUnreadTotal == null && !_chatsHasMore) {
        _authoritativeUnreadTotal = items.fold<int>(
          0,
          (sum, chat) => sum + chat.unreadFor(uid),
        );
      }
      if (_authoritativeUnreadTotal != null) {
        _authoritativeUnreadTotal =
            _authoritativeUnreadTotal!.clamp(0, 2147483647);
        _authoritativeUnreadRevision = ++_stateRevision;
      }
      _lastChatsLoadError = null;
      _lastSuccessfulChatsLoadAt = DateTime.now();
      _emitChats();
      unawaited(_persistCachedState());
      _debugSource(
        items.isEmpty
            ? 'Chats load empty'
            : 'Chats load success count=${items.length}',
      );
    } catch (error) {
      _lastChatsLoadError = error;
      _debugSource('Chats load error message=$error user=$uid');
    } finally {
      _debugSource('Chats load finally loading=false user=$uid');
    }
  }

  Future<void> loadMoreChats() async {
    if (!_chatsHasMore || _chatsNextCursor == null) return;
    final existing = _loadMoreChatsInFlight;
    if (existing != null) return existing;
    final future = () async {
      final response = await _api.listChats(
        limit: _chatPageSize,
        cursor: _chatsNextCursor,
      );
      final items = (response['items'] as List? ?? const [])
          .whereType<Map>()
          .map((item) => Chat.fromMap(Map<String, dynamic>.from(item)))
          .toList();
      for (final chat in items) {
        _chatsById[chat.id] = chat;
      }
      _chatsNextCursor =
          (response['nextCursor'] ?? response['next_cursor'])?.toString();
      if ((_chatsNextCursor ?? '').trim().isEmpty) _chatsNextCursor = null;
      _chatsHasMore = response['hasMore'] == true || _chatsNextCursor != null;
      _lastChatsLoadError = null;
      _emitChats();
      unawaited(_persistCachedState());
    }();
    _loadMoreChatsInFlight = future;
    try {
      await future;
    } finally {
      if (identical(_loadMoreChatsInFlight, future)) {
        _loadMoreChatsInFlight = null;
      }
    }
  }

  Future<void> _refreshChat(String chatId) async {
    final id = chatId.trim();
    if (id.isEmpty) return;
    final existing = _chatRefreshInFlight[id];
    if (existing != null) return existing;
    final future = _refreshChatInternal(id);
    _chatRefreshInFlight[id] = future;
    try {
      await future;
    } finally {
      if (identical(_chatRefreshInFlight[id], future)) {
        _chatRefreshInFlight.remove(id);
      }
    }
  }

  Future<void> _refreshChatInternal(String chatId) async {
    final response = await _api.getChat(chatId);
    final rawChat = response['chat'];
    if (rawChat is Map) {
      _upsertChat(Chat.fromMap(Map<String, dynamic>.from(rawChat)));
    }
    _loadedChatIds.add(chatId);
  }

  Future<void> _refreshMessages(String chatId) async {
    final id = chatId.trim();
    if (id.isEmpty) return;
    final existing = _messagesRefreshInFlight[id];
    if (existing != null) return existing;
    final future = _refreshMessagesInternal(id);
    _messagesRefreshInFlight[id] = future;
    try {
      await future;
    } finally {
      if (identical(_messagesRefreshInFlight[id], future)) {
        _messagesRefreshInFlight.remove(id);
      }
    }
  }

  void _refreshMessagesInBackground(String chatId) {
    unawaited(_refreshMessages(chatId).catchError((error) {
      _debugSource('Messages refresh skipped for $chatId: $error');
    }));
  }

  Future<void> _refreshMessagesInternal(String chatId) async {
    final response = await _api.listMessages(chatId, limit: _messagePageSize);
    final rawChat = response['chat'];
    if (rawChat is Map) {
      _upsertChat(Chat.fromMap(Map<String, dynamic>.from(rawChat)));
    }
    final incoming = (response['items'] as List? ?? const [])
        .whereType<Map>()
        .map((item) => ChatMessage.fromMap(Map<String, dynamic>.from(item)))
        .toList()
      ..sort(_compareMessagesNewestFirst);
    final mergedMessages = List<ChatMessage>.from(
      _messagesByChat[chatId] ?? const <ChatMessage>[],
    );
    for (final message in incoming) {
      _upsertMessageIntoList(mergedMessages, message);
    }
    _messagesNextCursor[chatId] =
        (response['nextCursor'] ?? response['next_cursor'])?.toString();
    if ((_messagesNextCursor[chatId] ?? '').trim().isEmpty) {
      _messagesNextCursor[chatId] = null;
    }
    _messagesHasMore[chatId] =
        response['hasMore'] == true || _messagesNextCursor[chatId] != null;
    _messagesByChat[chatId] = mergedMessages;
    for (final message in _messagesByChat[chatId] ?? const <ChatMessage>[]) {
      _messageOrderByKey.putIfAbsent(
        _messageMergeKey(message),
        () => ++_messageOrderSequence,
      );
    }
    _loadedMessageChatIds.add(chatId);
    _emitMessages(chatId);
    final uid = _activeUserId ?? '';
    for (final message in incoming) {
      if (message.senderId != uid && message.deliveredAt == null) {
        unawaited(_ackDeliveredMessage(message, uid));
      }
    }
    unawaited(_persistCachedState());
  }

  Future<void> loadOlderMessages(String chatId) async {
    final id = chatId.trim();
    if (id.isEmpty || !hasMoreMessages(id)) return;
    final cursor = _messagesNextCursor[id];
    if (cursor == null || cursor.trim().isEmpty) return;
    final existing = _olderMessagesLoadInFlight[id];
    if (existing != null) return existing;
    final future = () async {
      final response = await _api.listMessages(
        id,
        limit: _messagePageSize,
        cursor: cursor,
      );
      final incoming = (response['items'] as List? ?? const [])
          .whereType<Map>()
          .map((item) => ChatMessage.fromMap(Map<String, dynamic>.from(item)))
          .toList()
        ..sort(_compareMessagesNewestFirst);
      final mergedMessages = List<ChatMessage>.from(
        _messagesByChat[id] ?? const <ChatMessage>[],
      );
      for (final message in incoming) {
        _upsertMessageIntoList(mergedMessages, message);
      }
      _messagesByChat[id] = mergedMessages;
      _messagesNextCursor[id] =
          (response['nextCursor'] ?? response['next_cursor'])?.toString();
      if ((_messagesNextCursor[id] ?? '').trim().isEmpty) {
        _messagesNextCursor[id] = null;
      }
      _messagesHasMore[id] =
          response['hasMore'] == true || _messagesNextCursor[id] != null;
      _emitMessages(id);
      unawaited(_persistCachedState());
    }();
    _olderMessagesLoadInFlight[id] = future;
    try {
      await future;
    } finally {
      if (identical(_olderMessagesLoadInFlight[id], future)) {
        _olderMessagesLoadInFlight.remove(id);
      }
    }
  }

  Stream<List<Chat>> streamMyChats(String uid) {
    _activeUserId = uid.trim();
    unawaited(_restoreCachedState(uid));
    _ensureChatsRefreshStarted(uid);
    _ensureSocketConnectedInBackground(uid);
    return Stream<List<Chat>>.multi((controller) {
      controller.add(_sortedChats());
      final sub = _chatsController.stream.listen(
        controller.add,
        onError: controller.addError,
      );
      controller.onCancel = () async {
        await sub.cancel();
      };
    });
  }

  Stream<int> streamUnreadTotal(String uid) {
    _activeUserId = uid.trim();
    unawaited(_restoreCachedState(uid));
    _ensureChatsRefreshStarted(uid);
    _ensureSocketConnectedInBackground(uid);
    return Stream<int>.multi((controller) {
      final current = _authoritativeUnreadTotal;
      if (current != null) controller.add(current);
      final sub = _unreadController.stream.listen(
        controller.add,
        onError: controller.addError,
      );
      controller.onCancel = () async {
        await sub.cancel();
      };
    });
  }

  Stream<Chat?> streamChat(String chatId) {
    final uid = _activeUserId?.trim() ?? '';
    if (uid.isNotEmpty) {
      unawaited(_restoreCachedState(uid));
    }
    unawaited(_ensureTimewebReady());
    if (!_loadedChatIds.contains(chatId) &&
        !_chatRefreshInFlight.containsKey(chatId)) {
      unawaited(_refreshChat(chatId));
    }
    return Stream<Chat?>.multi((controller) {
      controller.add(_chatsById[chatId]);
      final sub = _chatControllerFor(chatId).stream.listen(
            controller.add,
            onError: controller.addError,
          );
      controller.onCancel = () async {
        await sub.cancel();
      };
    });
  }

  Future<void> preloadChat(String chatId, {String? uid}) async {
    final normalizedUid = uid?.trim() ?? _activeUserId?.trim() ?? '';
    if (normalizedUid.isNotEmpty) {
      _activeUserId = normalizedUid;
      await _restoreCachedState(normalizedUid);
    }
    await _ensureTimewebReady(uid);
    await _refreshChat(chatId);
  }

  Future<void> refreshInbox(String uid) async {
    _activeUserId = uid.trim();
    await _restoreCachedState(uid);
    _ensureSocketConnectedInBackground(uid);
    await refreshChats();
  }

  Future<void> ensureInboxSynced(String uid) async {
    _activeUserId = uid.trim();
    await _restoreCachedState(uid);
    _ensureSocketConnectedInBackground(uid);
    final loadedAt = _lastSuccessfulChatsLoadAt;
    if (loadedAt != null &&
        DateTime.now().difference(loadedAt) < _chatsFreshnessTtl) {
      return;
    }
    await refreshInbox(uid);
  }

  Future<void> _syncAfterSocketReconnect({
    required String reason,
    bool refreshInbox = true,
  }) async {
    final uid = _activeUserId?.trim() ?? '';
    if (uid.isEmpty) return;
    _debugSource('Chat socket sync start reason=$reason user=$uid');
    await _restoreCachedState(uid);
    if (refreshInbox) {
      await refreshChats();
    }
    for (final chatId in _activeChatIds.toList()) {
      await _socketService?.joinChat(chatId, reason: 'chat.rejoinAfterSocket');
      await _refreshChat(chatId);
      await _refreshMessages(chatId);
    }
    final foregroundChatId = _foregroundChatId;
    if (foregroundChatId != null && foregroundChatId.isNotEmpty) {
      await markChatRead(chatId: foregroundChatId, uid: uid);
    }
    await retryFailedTextMessages(senderId: uid);
  }

  Future<void> handleAppResumed(
    String uid, {
    bool recoverSocket = true,
  }) async {
    _activeUserId = uid.trim();
    if (recoverSocket) {
      final reconnectFuture = _socketService?.recoverAfterResume(
        reason: 'chat.handleAppResumed',
      );
      if (reconnectFuture != null) {
        await reconnectFuture.timeout(_socketReadyTimeout).catchError((_) {});
      }
    }
    final now = DateTime.now();
    final lastRefreshAt = _lastAppResumeRefreshAt;
    if (lastRefreshAt != null &&
        now.difference(lastRefreshAt) < _resumeRefreshCooldown) {
      for (final chatId in _activeChatIds.toList()) {
        await _socketService?.joinChat(
          chatId,
          reason: 'chat.rejoinAfterResume',
        );
      }
      final foregroundChatId = _foregroundChatId;
      if (foregroundChatId != null && foregroundChatId.isNotEmpty) {
        await markChatRead(chatId: foregroundChatId, uid: uid);
      }
      await retryFailedTextMessages(senderId: uid);
      return;
    }
    _lastAppResumeRefreshAt = now;
    await refreshChats();
    for (final chatId in _activeChatIds.toList()) {
      await _refreshChat(chatId);
      await _refreshMessages(chatId);
      await _socketService?.joinChat(
        chatId,
        reason: 'chat.rejoinAfterResume',
      );
    }
    final foregroundChatId = _foregroundChatId;
    if (foregroundChatId != null && foregroundChatId.isNotEmpty) {
      await markChatRead(chatId: foregroundChatId, uid: uid);
    }
    await retryFailedTextMessages(senderId: uid);
  }

  Future<void> handleNetworkChanged(String uid) async {
    _activeUserId = uid.trim();
    await _restoreCachedState(uid);
    final reconnect = _socketService?.forceReconnect(
      reason: 'chat.networkChanged',
    );
    if (reconnect != null) {
      await reconnect.timeout(_socketReadyTimeout).catchError((_) {});
    }
    await refreshChats();
    for (final chatId in _activeChatIds.toList()) {
      await _refreshChat(chatId);
      await _refreshMessages(chatId);
      await _socketService?.joinChat(
        chatId,
        reason: 'chat.rejoinAfterNetworkChange',
      );
    }
    final foregroundChatId = _foregroundChatId;
    if (foregroundChatId != null && foregroundChatId.isNotEmpty) {
      await markChatRead(chatId: foregroundChatId, uid: uid);
    }
    await retryFailedTextMessages(senderId: uid);
  }

  Stream<List<ChatMessage>> streamMessages(String chatId) {
    final uid = _activeUserId?.trim() ?? '';
    if (uid.isNotEmpty) {
      unawaited(_restoreCachedState(uid));
    }
    unawaited(_ensureReadyAndJoinChat(chatId));
    _activeChatIds.add(chatId);
    _refreshMessagesInBackground(chatId);
    return Stream<List<ChatMessage>>.multi((controller) {
      controller.add(
        List<ChatMessage>.from(_messagesByChat[chatId] ?? const []),
      );
      final sub = _messageControllerFor(chatId).stream.listen(
            controller.add,
            onError: controller.addError,
          );
      controller.onCancel = () async {
        _activeChatIds.remove(chatId);
        _socketService?.leaveChat(chatId);
        await sub.cancel();
      };
    });
  }

  Future<String> getOrCreateChat({
    required String listingId,
    required String listingTitle,
    required String buyerId,
    required String sellerId,
  }) async {
    _activeUserId = buyerId;
    await _ensureTimewebReady(buyerId);
    final response = await _api.createChat(
      listingId: listingId,
      sellerId: sellerId,
    );
    final rawChat = response['chat'];
    if (rawChat is! Map) {
      throw Exception('Чат не создан');
    }
    final chat = Chat.fromMap(Map<String, dynamic>.from(rawChat));
    _upsertChat(chat);
    return chat.id;
  }

  Future<void> markChatRead({
    required String chatId,
    required String uid,
  }) async {
    _activeUserId = uid;
    final trimmedChatId = chatId.trim();
    if (trimmedChatId.isEmpty) return;
    final unreadCount = _chatsById[trimmedChatId]?.unreadFor(uid) ?? 0;
    final hasUnreadIncomingMessages = (_messagesByChat[trimmedChatId] ??
            const <ChatMessage>[])
        .any((message) => message.senderId != uid && message.readAt == null);
    final now = DateTime.now();
    final lastMarkedAt = _lastMarkReadAt[trimmedChatId];
    if (unreadCount <= 0 &&
        !hasUnreadIncomingMessages &&
        lastMarkedAt == null) {
      return;
    }
    if (unreadCount <= 0 &&
        !hasUnreadIncomingMessages &&
        lastMarkedAt != null &&
        now.difference(lastMarkedAt) < _markReadCooldown) {
      return;
    }

    final existing = _markReadInFlight[trimmedChatId];
    if (existing != null) return existing;

    final future = () async {
      final unreadRevisionAtStart = _authoritativeUnreadRevision;
      final response = await _api.markChatRead(trimmedChatId);
      _lastMarkReadAt[trimmedChatId] = DateTime.now();
      final rawChat = response['chat'];
      if (rawChat is Map) {
        _upsertChat(
          Chat.fromMap(Map<String, dynamic>.from(rawChat)),
          emit: false,
        );
      }
      if (_authoritativeUnreadTotal != null &&
          _authoritativeUnreadRevision == unreadRevisionAtStart &&
          unreadCount > 0) {
        _authoritativeUnreadTotal =
            (_authoritativeUnreadTotal! - unreadCount).clamp(0, 2147483647);
        _authoritativeUnreadRevision = ++_stateRevision;
      }
      _emitChats();
      unawaited(_persistCachedState());
      final readAt = DateTime.tryParse((response['readAt'] ?? '').toString());
      final messageIds = (response['messageIds'] as List? ?? const [])
          .map((item) => item.toString())
          .toSet();
      if (messageIds.isNotEmpty) {
        final current =
            List<ChatMessage>.from(_messagesByChat[trimmedChatId] ?? const []);
        _messagesByChat[trimmedChatId] = current
            .map(
              (message) => messageIds.contains(message.id)
                  ? message.copyWith(
                      status: 'read',
                      deliveredAt: readAt ?? message.deliveredAt,
                      readAt: readAt ?? message.readAt,
                    )
                  : message,
            )
            .toList();
        _emitMessages(trimmedChatId);
      }
    }();
    _markReadInFlight[trimmedChatId] = future;
    try {
      await future;
    } finally {
      if (identical(_markReadInFlight[trimmedChatId], future)) {
        _markReadInFlight.remove(trimmedChatId);
      }
    }
  }

  Future<void> markChatDelivered({
    required String chatId,
    required String uid,
  }) async {
    try {
      _activeUserId = uid;
      await _ensureTimewebReady(uid);
      if (!_messagesByChat.containsKey(chatId)) {
        return;
      }
      final messages =
          List<ChatMessage>.from(_messagesByChat[chatId] ?? const []);
      for (final message in messages) {
        if (message.senderId == uid || message.deliveredAt != null) continue;
        await _ackDeliveredMessage(message, uid);
      }
    } catch (error) {
      _debugSource('markChatDelivered skipped for $chatId: $error');
    }
  }

  Future<void> _ackDeliveredMessage(ChatMessage message, String uid) async {
    final id = message.id.trim();
    if (id.isEmpty ||
        message.senderId == uid ||
        message.deliveredAt != null ||
        _deliveredCompleted.contains(id)) {
      return;
    }
    final existing = _deliveredInFlight[id];
    if (existing != null) return existing;
    final future = () async {
      try {
        final response = await _api.markMessageDelivered(id);
        _deliveredCompleted.add(id);
        final rawMessage = response['message'];
        if (rawMessage is Map) {
          _upsertMessage(
            ChatMessage.fromMap(Map<String, dynamic>.from(rawMessage)),
          );
        }
      } catch (error) {
        _debugSource('markMessageDelivered skipped for $id: $error');
      }
    }();
    _deliveredInFlight[id] = future;
    try {
      await future;
    } finally {
      if (identical(_deliveredInFlight[id], future)) {
        _deliveredInFlight.remove(id);
      }
    }
  }

  Future<void> markChatsDelivered({
    required Iterable<String> chatIds,
    required String uid,
  }) async {
    final ids = chatIds.map((e) => e.trim()).where((e) => e.isNotEmpty).toSet();
    for (final chatId in ids) {
      try {
        await markChatDelivered(chatId: chatId, uid: uid);
      } catch (error) {
        _debugSource('markChatsDelivered skipped for $chatId: $error');
      }
    }
  }

  Future<void> sendMessage({
    required String chatId,
    required String senderId,
    required String text,
    String? replyToMessageId,
  }) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return;
    _activeUserId = senderId;
    final localClientMessageId = _uuid.v4();
    final sendKey =
        'text|${chatId.trim()}|${senderId.trim()}|$localClientMessageId';

    final future = _sendMessageInternal(
      chatId: chatId,
      senderId: senderId,
      text: trimmed,
      clientMessageId: localClientMessageId,
      replyToMessageId: replyToMessageId,
    );
    _messageSendInFlight[sendKey] = future;
    try {
      await future;
    } finally {
      if (identical(_messageSendInFlight[sendKey], future)) {
        _messageSendInFlight.remove(sendKey);
      }
    }
  }

  Future<void> retryMessage({
    required String chatId,
    required String senderId,
    required ChatMessage message,
  }) async {
    if (message.status != 'failed') return;
    if (message.type != 'text' || message.hasImage) return;
    final trimmed = message.text.trim();
    if (trimmed.isEmpty) return;
    _activeUserId = senderId;
    final clientMessageId = message.clientMessageId?.trim().isNotEmpty == true
        ? message.clientMessageId!.trim()
        : message.id.trim().startsWith('temp-')
            ? message.id.trim().replaceFirst('temp-', '')
            : _uuid.v4();
    final sendKey =
        'retry|${chatId.trim()}|${senderId.trim()}|$clientMessageId';
    final existing = _messageSendInFlight[sendKey];
    if (existing != null) return existing;
    final future = _sendMessageInternal(
      chatId: chatId,
      senderId: senderId,
      text: trimmed,
      clientMessageId: clientMessageId,
      tempId: message.id,
      createdAt: message.createdAt,
    );
    _messageSendInFlight[sendKey] = future;
    try {
      await future;
    } finally {
      if (identical(_messageSendInFlight[sendKey], future)) {
        _messageSendInFlight.remove(sendKey);
      }
    }
  }

  Future<void> retryFailedTextMessages({required String senderId}) async {
    final failed = _messagesByChat.values
        .expand((messages) => messages)
        .where(
          (message) =>
              message.senderId == senderId &&
              message.status == 'failed' &&
              message.type == 'text' &&
              !message.hasImage &&
              message.text.trim().isNotEmpty,
        )
        .toList();
    for (final message in failed) {
      try {
        await retryMessage(
          chatId: message.chatId,
          senderId: senderId,
          message: message,
        );
      } catch (error) {
        _debugSource('retry failed message skipped for ${message.id}: $error');
      }
    }
  }

  Future<void> _sendMessageInternal({
    required String chatId,
    required String senderId,
    required String text,
    String? clientMessageId,
    String? tempId,
    DateTime? createdAt,
    String? replyToMessageId,
  }) async {
    await _prepareTransportForTextSend(chatId: chatId, senderId: senderId);
    final localClientMessageId = clientMessageId ?? _uuid.v4();
    final localTempId = tempId ?? 'temp-$localClientMessageId';
    final localCreatedAt = createdAt ?? DateTime.now();
    _upsertMessage(
      ChatMessage(
        id: localTempId,
        chatId: chatId,
        senderId: senderId,
        text: text,
        clientMessageId: localClientMessageId,
        status: 'pending',
        createdAt: localCreatedAt,
        replyToMessageId: replyToMessageId,
      ),
    );

    try {
      final response = await _sendTextViaRestWithRecovery(
        chatId: chatId,
        senderId: senderId,
        text: text,
        clientMessageId: localClientMessageId,
        replyToMessageId: replyToMessageId,
      );
      final rawChat = response['chat'];
      if (rawChat is Map) {
        _upsertChat(Chat.fromMap(Map<String, dynamic>.from(rawChat)));
      }
      final rawMessage = response['message'];
      if (rawMessage is Map) {
        final normalized = Map<String, dynamic>.from(rawMessage);
        if ((normalized['text'] ?? '').toString().trim().isEmpty) {
          normalized['text'] = text;
        }
        normalized['clientMessageId'] =
            normalized['clientMessageId'] ?? localClientMessageId;
        _upsertMessage(
          ChatMessage.fromMap(normalized),
        );
      }
    } catch (_) {
      _replaceLocalMessage(
        chatId,
        ChatMessage(
          id: localTempId,
          chatId: chatId,
          senderId: senderId,
          text: text,
          clientMessageId: localClientMessageId,
          status: 'failed',
          createdAt: localCreatedAt,
          replyToMessageId: replyToMessageId,
        ),
      );
      rethrow;
    }
  }

  Future<Map<String, dynamic>> _sendTextViaRestWithRecovery({
    required String chatId,
    required String senderId,
    required String text,
    required String clientMessageId,
    String? replyToMessageId,
  }) async {
    try {
      return await _api.sendMessage(
        chatId: chatId,
        text: text,
        clientMessageId: clientMessageId,
        replyToMessageId: replyToMessageId,
      );
    } catch (firstError) {
      _debugSource(
        'Text send first attempt failed; retrying clientMessageId=$clientMessageId error=$firstError',
      );
      try {
        await Future<void>.delayed(_sendRetryBackoff);
        await _prepareTransportForTextSend(chatId: chatId, senderId: senderId);
        return await _api.sendMessage(
          chatId: chatId,
          text: text,
          clientMessageId: clientMessageId,
          replyToMessageId: replyToMessageId,
        );
      } catch (_) {
        throw firstError;
      }
    }
  }

  Future<void> sendImage({
    required String chatId,
    required String senderId,
    required File file,
  }) async {
    _activeUserId = senderId;
    final fileKey = file.path.trim();
    final sendKey = 'image|${chatId.trim()}|${senderId.trim()}|$fileKey';
    final existing = _imageSendInFlight[sendKey];
    if (existing != null) return existing;

    final future = _sendImageInternal(
      chatId: chatId,
      senderId: senderId,
      file: file,
    );
    _imageSendInFlight[sendKey] = future;
    try {
      await future;
    } finally {
      if (identical(_imageSendInFlight[sendKey], future)) {
        _imageSendInFlight.remove(sendKey);
      }
    }
  }

  Future<void> _sendImageInternal({
    required String chatId,
    required String senderId,
    required File file,
  }) async {
    final tempId = 'temp-${_uuid.v4()}';
    final createdAt = DateTime.now();
    _upsertMessage(
      ChatMessage(
        id: tempId,
        chatId: chatId,
        senderId: senderId,
        text: '',
        imageUrl: 'file://${file.path}',
        clientMessageId: tempId,
        status: 'pending',
        createdAt: createdAt,
      ),
    );

    try {
      final prepared = await _imagePreparationService.prepareChatImage(file);
      final response = await _mediaApi.uploadChatImage(
        chatId: chatId,
        bytes: prepared.bytes,
        fileName: prepared.fileName,
        contentType: prepared.contentType,
      );
      if (kDebugMode) {
        final rawMessage = response['message'];
        final rawImageUrl = (rawMessage is Map
                ? (rawMessage['image_url'] ??
                    rawMessage['imageUrl'] ??
                    rawMessage['media_url'] ??
                    '')
                : '')
            .toString()
            .trim();
        final resolution = resolveMediaUrl(
          rawImageUrl,
          categoryHint: 'chats',
        );
        debugPrint(
          'Chat upload response imageUrl=$rawImageUrl resolved=${resolution.resolvedUrl} category=chat provider=${resolution.provider}',
        );
      }
      final rawChat = response['chat'];
      if (rawChat is Map) {
        _upsertChat(Chat.fromMap(Map<String, dynamic>.from(rawChat)));
      }
      final rawMessage = response['message'];
      if (rawMessage is Map) {
        final normalized = Map<String, dynamic>.from(rawMessage);
        normalized['clientMessageId'] = tempId;
        _upsertMessage(
          ChatMessage.fromMap(normalized),
        );
      }
      return;
    } catch (_) {
      _replaceLocalMessage(
        chatId,
        ChatMessage(
          id: tempId,
          chatId: chatId,
          senderId: senderId,
          text: '',
          type: 'image',
          imageUrl: 'file://${file.path}',
          clientMessageId: tempId,
          status: 'failed',
          createdAt: createdAt,
        ),
      );
      rethrow;
    }
  }

  void ingestMessageNotification({
    required String currentUserId,
    required Map<String, dynamic> notification,
  }) {
    final chatId = (notification['chatId'] ?? notification['chat_id'] ?? '')
        .toString()
        .trim();
    if (chatId.isEmpty) return;
    _activeUserId = currentUserId.trim();
    if (_activeUserId == null || _activeUserId!.isEmpty) return;
    if (_foregroundChatId == chatId) {
      unawaited(() async {
        await _refreshMessages(chatId);
        await markChatRead(chatId: chatId, uid: _activeUserId!);
      }());
      return;
    }
    unawaited(() async {
      await _refreshChat(chatId);
      await _refreshMessages(chatId);
    }());
  }

  Future<String> resolveMessageImageUrl(String rawValue) async {
    final value = rawValue.trim();
    if (value.isEmpty) return '';
    if (value.startsWith('file://')) return value;
    final token = await _tokenStorage.readAccessToken();
    final resolution = resolveMediaUrl(value, categoryHint: 'chats');
    final resolvedUrl = resolution.resolvedUrl.trim();
    if (resolvedUrl.isEmpty) {
      return '';
    }

    final uri = Uri.tryParse(resolvedUrl);
    if (uri == null) {
      return resolvedUrl;
    }

    final baseUri = Uri.parse(ApiConfig.baseUrl);
    final isBackendMedia = uri.host.isEmpty || uri.host == baseUri.host;
    final mediaPath = uri.host.isEmpty ? uri.path : uri.path;
    if (!isBackendMedia || !mediaPath.startsWith('/media/chats/')) {
      if (kDebugMode) {
        debugPrint(
          'Media resolve category=chat original=$value resolved=$resolvedUrl provider=${resolution.provider}',
        );
      }
      return resolvedUrl;
    }

    final effectiveUri = uri.host.isEmpty
        ? ApiConfig.uri(
            mediaPath,
            uri.queryParameters.isEmpty ? null : uri.queryParameters,
          )
        : uri;
    final withToken = token == null || token.isEmpty
        ? effectiveUri
        : effectiveUri.replace(
            queryParameters: <String, String>{
              ...effectiveUri.queryParameters,
              'token': token,
            },
          );
    if (kDebugMode) {
      debugPrint(
        'Media resolve category=chat original=$value resolved=${withToken.toString()} provider=proxy',
      );
    }
    return withToken.toString();
  }

  void removeLocalMessage({
    required String chatId,
    required String messageId,
  }) {
    _removeMessage(chatId, messageId);
  }

  Future<void> deleteChat({
    required String chatId,
    required String uid,
  }) async {
    _activeUserId = uid;
    await _api.deleteChat(chatId);
    _chatsById.remove(chatId);
    _messagesByChat.remove(chatId);
    _messageControllers[chatId]?.add(const <ChatMessage>[]);
    _chatControllers[chatId]?.add(null);
    _emitChats();
  }

  Future<void> hideChatForMe({
    required String chatId,
    required String uid,
  }) async {
    _activeUserId = uid;
    await _api.hideChatForMe(chatId);
    _chatsById.remove(chatId);
    _chatControllers[chatId]?.add(null);
    _emitChats();
  }

  Future<bool> peerBlockStatus(String chatId) async {
    final response = await _api.peerBlockStatus(chatId);
    return response['blocked'] == true;
  }

  Future<void> blockPeer(String chatId) async {
    await _api.blockPeer(chatId);
    await _refreshChat(chatId);
  }

  Future<void> unblockPeer(String chatId) async {
    await _api.unblockPeer(chatId);
    await _refreshChat(chatId);
  }

  Future<void> deleteMessage({
    required String chatId,
    required String messageId,
    required String uid,
  }) async {
    _activeUserId = uid;
    await _api.deleteMessage(messageId);
    _removeMessage(chatId, messageId);
    await _refreshChat(chatId);
  }

  Future<void> deleteMessageForEveryone({required String messageId}) async {
    final response = await _api.deleteMessageForEveryone(messageId);
    final raw = response['message'];
    if (raw is Map) {
      _upsertMessage(ChatMessage.fromMap(Map<String, dynamic>.from(raw)));
    }
  }

  Future<void> editMessage(
      {required String messageId, required String text}) async {
    final response = await _api.editMessage(messageId, text);
    final raw = response['message'];
    if (raw is Map) {
      _upsertMessage(ChatMessage.fromMap(Map<String, dynamic>.from(raw)));
    }
  }

  Stream<bool> streamTyping(String chatId) {
    final id = chatId.trim();
    return (_typingControllers[id] ??= StreamController<bool>.broadcast())
        .stream;
  }

  void setTyping(String chatId, bool isTyping) =>
      _socketService?.sendTyping(chatId, isTyping);

  Future<void> dispose() async {
    await _socketSub?.cancel();
    await _socketConnectionSub?.cancel();
    await _chatsController.close();
    await _unreadController.close();
    for (final controller in _chatControllers.values) {
      await controller.close();
    }
    for (final controller in _messageControllers.values) {
      await controller.close();
    }
    for (final controller in _typingControllers.values) {
      await controller.close();
    }
  }

  int _compareMessagesNewestFirst(ChatMessage left, ChatMessage right) {
    final byCreatedAt = right.createdAt.compareTo(left.createdAt);
    if (byCreatedAt != 0) return byCreatedAt;
    final leftOrder = _messageOrderByKey[_messageMergeKey(left)] ?? 0;
    final rightOrder = _messageOrderByKey[_messageMergeKey(right)] ?? 0;
    return rightOrder.compareTo(leftOrder);
  }

  String _messageMergeKey(ChatMessage message) {
    final clientMessageId = message.clientMessageId?.trim();
    if (clientMessageId != null && clientMessageId.isNotEmpty) {
      return clientMessageId;
    }
    final messageId = message.id.trim();
    if (messageId.isNotEmpty) {
      return messageId;
    }
    final imageUrl = (message.imageUrl ?? '').trim();
    final normalizedImage = imageUrl.startsWith('file://')
        ? imageUrl.replaceFirst('file://', '')
        : imageUrl;
    final text = message.text.trim();
    final createdAt = message.createdAt.toUtc().toIso8601String();
    return [
      message.chatId.trim(),
      message.senderId.trim(),
      createdAt,
      text,
      normalizedImage,
    ].join('|');
  }

  void _upsertMessageIntoList(
    List<ChatMessage> items,
    ChatMessage message,
  ) {
    final normalized = _normalizeMessage(message);
    final index = _findExistingMessageIndex(items, normalized);
    final mergeKey = _messageMergeKey(normalized);
    if (index == -1) {
      items.add(normalized);
      _messageOrderByKey.putIfAbsent(mergeKey, () => ++_messageOrderSequence);
      _removeDuplicateMessageIdsFromList(items, normalized, items.length - 1);
      return;
    }

    final previous = items[index];
    items[index] = _mergeMessages(previous, normalized);
    _removeDuplicateMessageIdsFromList(items, items[index], index);
  }

  int _findExistingMessageIndex(
    List<ChatMessage> items,
    ChatMessage message,
  ) {
    final messageId = message.id.trim();
    final clientMessageId = message.clientMessageId?.trim() ?? '';
    return items.indexWhere((entry) {
      if (messageId.isNotEmpty && entry.id == messageId) {
        return true;
      }
      if (clientMessageId.isNotEmpty &&
          (entry.clientMessageId?.trim() ?? '') == clientMessageId) {
        return true;
      }
      return _isLikelyOptimisticMatch(entry, message);
    });
  }

  bool _isLikelyOptimisticMatch(ChatMessage existing, ChatMessage incoming) {
    final existingClientId = existing.clientMessageId?.trim() ?? '';
    final incomingClientId = incoming.clientMessageId?.trim() ?? '';
    if (existingClientId.isNotEmpty &&
        incomingClientId.isNotEmpty &&
        existingClientId != incomingClientId) {
      return false;
    }
    final isLocalPending = existingClientId.isNotEmpty ||
        existing.id.trim().startsWith('temp-') ||
        existing.status == 'pending';
    if (!isLocalPending) {
      return false;
    }
    if (existing.chatId.trim() != incoming.chatId.trim() ||
        existing.senderId.trim() != incoming.senderId.trim()) {
      return false;
    }

    final ageDifference =
        existing.createdAt.difference(incoming.createdAt).abs();
    if (ageDifference > const Duration(seconds: 30)) {
      return false;
    }

    if (existing.hasImage || incoming.hasImage) {
      return existing.hasImage == incoming.hasImage &&
          existing.text.trim() == incoming.text.trim();
    }

    return existing.text.trim().isNotEmpty &&
        existing.text.trim() == incoming.text.trim();
  }
}
