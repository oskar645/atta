import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';
import '../services/api/api_client.dart';

class AdEvents {
  AdEvents(this.api);
  final ApiClient api;
  final queue = <Map<String, String>>[];
  Timer? timer;
  bool closed = false, sending = false;
  void add(String unit, String kind) {
    if (!kReleaseMode || kIsWeb || closed || queue.length >= 40) return;
    if (![TargetPlatform.android, TargetPlatform.iOS]
        .contains(defaultTargetPlatform)) {
      return;
    }
    queue.add({'unit': unit, 'kind': kind, 'id': const Uuid().v4()});
    timer ??= Timer(const Duration(seconds: 5), flush);
  }

  Future<void> flush() async {
    timer?.cancel();
    timer = null;
    if (closed || sending || queue.isEmpty) return;
    sending = true;
    final batch = queue.take(10).toList();
    try {
      for (var attempt = 0; attempt < 2 && !closed; attempt++) {
        try {
          await api.post('/advertising/events', body: {
            'items': batch,
            'platform':
                defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android'
          }).timeout(const Duration(seconds: 8));
          break;
        } catch (_) {
          if (attempt == 0) {
            await Future<void>.delayed(const Duration(seconds: 5));
          }
        }
      }
    } finally {
      queue.removeRange(0, batch.length);
      sending = false;
      if (queue.isNotEmpty && !closed) {
        timer ??= Timer(const Duration(seconds: 5), flush);
      }
    }
  }

  void dispose() {
    closed = true;
    timer?.cancel();
  }
}
