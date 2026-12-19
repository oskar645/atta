import 'dart:async';
import 'dart:io';

import 'package:atta/src/features/support/support_screen.dart';
import 'package:atta/src/services/auth_service.dart';
import 'package:atta/src/services/profile_service.dart';
import 'package:atta/src/services/support_service.dart';
import 'package:atta/src/widgets/skeletons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

void main() {
  testWidgets('opening support only acknowledges visible replies',
      (tester) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final support = _VisibleReplies();
    await tester.pumpWidget(MultiProvider(providers: [
      Provider<AuthService>.value(value: _FakeAuthService()),
      Provider<ProfileService>.value(value: _FakeProfileService()),
      Provider<SupportService>.value(value: support),
    ], child: const MaterialApp(home: SupportScreen())));
    await tester.pumpAndSettle();
    expect(support.seen, contains('0'));
    expect(support.seen, isNot(contains('59')));
    final before = support.seen.length;
    await tester.drag(find.byType(ListView), const Offset(0, 400));
    await tester.pumpAndSettle();
    expect(support.seen.length, greaterThan(before));
  });

  testWidgets('support screen shows skeleton while loading ticket',
      (tester) async {
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<AuthService>.value(value: _FakeAuthService()),
          Provider<ProfileService>.value(value: _FakeProfileService()),
          Provider<SupportService>.value(value: _DelayedSupportService()),
        ],
        child: const MaterialApp(home: SupportScreen()),
      ),
    );

    expect(find.byType(SkeletonMessageBubble), findsWidgets);

    await tester.pumpAndSettle();

    expect(find.text('Пока нет сообщений. Напишите нам, и мы поможем.'),
        findsOneWidget);
  });

  testWidgets('outgoing support text stays readable in dark theme',
      (tester) async {
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<AuthService>.value(value: _FakeAuthService()),
          Provider<ProfileService>.value(value: _FakeProfileService()),
          Provider<SupportService>.value(value: _LoadedSupportService()),
        ],
        child: MaterialApp(
          theme: ThemeData.light(),
          darkTheme: ThemeData.dark(),
          themeMode: ThemeMode.dark,
          home: const SupportScreen(),
        ),
      ),
    );

    await tester.pumpAndSettle();

    final textWidget = tester.widget<Text>(find.text('тест'));
    expect(textWidget.style?.color, const Color(0xFF17212F));
  });

  testWidgets('first message waits for slow initial ticket lookup',
      (tester) async {
    final support = _ControlledSupportService();
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<AuthService>.value(value: _FakeAuthService()),
          Provider<ProfileService>.value(value: _FakeProfileService()),
          Provider<SupportService>.value(value: support),
        ],
        child: const MaterialApp(home: SupportScreen()),
      ),
    );

    await tester.enterText(find.byType(TextField), 'Первое сообщение');
    final sendBeforeLoad =
        tester.widget<FilledButton>(find.byType(FilledButton));
    expect(sendBeforeLoad.onPressed, isNull);
    expect(support.createCalls, 0);

    support.lookup.complete(null);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(FilledButton));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(support.createCalls, 1);
    expect(support.lastText, 'Первое сообщение');
    expect(support.lastOperationId, isNotEmpty);
  });
}

class _FakeAuthService extends AuthService {
  @override
  AuthUser? get currentUser => const AuthUser(uid: 'user-1');
}

class _DelayedSupportService extends SupportService {
  @override
  Future<String?> getOrCreateMyTicketId({required String uid}) async {
    await Future<void>.delayed(const Duration(milliseconds: 120));
    return null;
  }
}

class _FakeProfileService extends ProfileService {
  @override
  Future<Map<String, dynamic>> getProfile(
    String uid, {
    bool forceRefresh = false,
  }) async =>
      <String, dynamic>{'displayName': 'Тест'};
}

class _ControlledSupportService extends SupportService {
  final Completer<String?> lookup = Completer<String?>();
  int createCalls = 0;
  String lastText = '';
  String lastOperationId = '';

  @override
  Future<String?> getOrCreateMyTicketId({required String uid}) => lookup.future;

  @override
  Future<String> createTicketAndSendFirstMessage({
    required String uid,
    required String name,
    required String text,
    File? imageFile,
    String? operationId,
  }) async {
    createCalls += 1;
    lastText = text;
    lastOperationId = operationId ?? '';
    return 'ticket-new';
  }

  @override
  Stream<List<Map<String, dynamic>>> streamMessages(String ticketId) async* {
    yield <Map<String, dynamic>>[];
  }
}

class _LoadedSupportService extends SupportService {
  @override
  Future<String?> getOrCreateMyTicketId({required String uid}) async {
    return 'ticket-1';
  }

  @override
  List<Map<String, dynamic>> peekMessages(String ticketId) {
    return <Map<String, dynamic>>[
      <String, dynamic>{
        'id': 'msg-1',
        'ticket_id': ticketId,
        'sender': 'user',
        'text': 'тест',
        'created_at': '2026-06-26T09:00:00.000Z',
      },
    ];
  }

  @override
  Stream<List<Map<String, dynamic>>> streamMessages(String ticketId) async* {
    yield peekMessages(ticketId);
  }
}

class _VisibleReplies extends _LoadedSupportService {
  final seen = <String>{};
  @override
  List<Map<String, dynamic>> peekMessages(String ticketId) => List.generate(
      60,
      (index) => {
            'id': '$index',
            'sender': 'admin',
            'text': 'Ответ $index',
            'created_at': '2026-06-26T09:00:00.000Z'
          });
  @override
  Future<void> markAdminMessagesRead(
      String ticketId, List<Map<String, dynamic>> messages) async {
    seen.addAll(messages.map((m) => m['id'] as String));
  }
}
