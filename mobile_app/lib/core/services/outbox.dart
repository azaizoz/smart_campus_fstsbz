import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../features/auth/auth_provider.dart';
import 'api_client.dart';
import 'connectivity_service.dart';

/// One queued user action, waiting for connectivity.
/// [type] is one of: reminder_create, ticket_create, club_join,
/// club_leave, qr_scan. [status] is: pending, failed, expired.
/// Sent items are removed from the queue (a queue, not a history).
class OutboxItem {
  final String id;
  final String type;
  final Map<String, dynamic> payload;
  final String createdAt;
  final int attempts;
  final String status;

  const OutboxItem({
    required this.id,
    required this.type,
    required this.payload,
    required this.createdAt,
    required this.attempts,
    required this.status,
  });

  factory OutboxItem.fromJson(Map<String, dynamic> json) {
    return OutboxItem(
      id: json['id'] as String? ?? '',
      type: json['type'] as String? ?? '',
      payload: Map<String, dynamic>.from(
        json['payload'] as Map? ?? <String, dynamic>{},
      ),
      createdAt: json['createdAt'] as String? ?? '',
      attempts: (json['attempts'] as num?)?.toInt() ?? 0,
      status: json['status'] as String? ?? 'pending',
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'type': type,
        'payload': payload,
        'createdAt': createdAt,
        'attempts': attempts,
        'status': status,
      };

  OutboxItem copyWith({int? attempts, String? status}) {
    return OutboxItem(
      id: id,
      type: type,
      payload: payload,
      createdAt: createdAt,
      attempts: attempts ?? this.attempts,
      status: status ?? this.status,
    );
  }
}

/// Persistence for the outbox (SharedPreferences, JSON list per user).
class OutboxService {
  static String _key(String uid) => 'outbox_$uid';

  Future<List<OutboxItem>> load(String uid) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key(uid));
    if (raw == null || raw.isEmpty) return [];
    final list = jsonDecode(raw) as List<dynamic>;
    return list
        .map((e) => OutboxItem.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<void> save(String uid, List<OutboxItem> items) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _key(uid),
      jsonEncode(items.map((e) => e.toJson()).toList()),
    );
  }

  String newId() =>
      '${DateTime.now().millisecondsSinceEpoch}-${Random().nextInt(1 << 32)}';
}

class OutboxNotifier extends StateNotifier<List<OutboxItem>> {
  final Ref _ref;
  final OutboxService _service = OutboxService();
  bool _flushing = false;

  OutboxNotifier(this._ref) : super(const []) {
    _ref.listen<bool>(connectivityProvider, (previous, next) {
      if (next == true) {
        flush();
        // Reconnect: refresh the cached profile in the background.
        unawaited(_ref.read(authProvider.notifier).refreshProfile());
      }
    });
    _init();
  }

  String? get _uid => _ref.read(authProvider).profile?.uid;

  Future<void> _init() async {
    final uid = _uid;
    if (uid != null) {
      state = await _service.load(uid);
    }
  }

  Future<void> _persist() async {
    final uid = _uid;
    if (uid == null) return;
    await _service.save(uid, state);
  }

  Future<void> enqueue(String type, Map<String, dynamic> payload) async {
    final item = OutboxItem(
      id: _service.newId(),
      type: type,
      payload: payload,
      createdAt: DateTime.now().toIso8601String(),
      attempts: 0,
      status: 'pending',
    );
    state = [...state, item];
    await _persist();
    if (_ref.read(connectivityProvider)) {
      await flush();
    }
  }

  Future<void> removeItem(String id) async {
    state = state.where((e) => e.id != id).toList();
    await _persist();
  }

  Future<void> retryItem(String id) async {
    state = state
        .map((e) =>
            e.id == id ? e.copyWith(attempts: 0, status: 'pending') : e)
        .toList();
    await _persist();
    await flush();
  }

  /// Sends pending items oldest-first. Sent items are removed.
  Future<void> flush() async {
    if (_flushing) return;
    _flushing = true;
    try {
      final api = _ref.read(apiClientProvider);
      final doneIds = <String>{};
      final pending =
          state.where((e) => e.status == 'pending').toList();
      for (final item in pending) {
        if (await _send(api, item)) {
          doneIds.add(item.id);
        }
      }
      state = state.where((e) => !doneIds.contains(e.id)).toList();
      await _persist();
    } finally {
      _flushing = false;
    }
  }

  /// Returns true when the item is done and must be removed.
  Future<bool> _send(ApiClient api, OutboxItem item) async {
    try {
      switch (item.type) {
        case 'reminder_create':
          await api.postJson('/reminders', item.payload);
          return true;
        case 'ticket_create':
          await api.postJson('/support/tickets', item.payload);
          return true;
        case 'club_join':
          await api.postJson('/clubs/${item.payload['clubId']}/join', {});
          return true;
        case 'club_leave':
          await api.postJson('/clubs/${item.payload['clubId']}/leave', {});
          return true;
        case 'qr_scan':
          // QR tokens live 60s: never send a dead token.
          final scannedAtRaw = item.payload['scannedAt'] as String?;
          final scannedAt =
              scannedAtRaw == null ? null : DateTime.tryParse(scannedAtRaw);
          if (scannedAt != null &&
              DateTime.now().difference(scannedAt).inSeconds > 60) {
            _mark(item.id, status: 'expired');
            return false;
          }
          final data = await api.postJson(
            '/attendance/scan',
            {'token': item.payload['token']},
          );
          final result = data['result'] as String?;
          if (result == 'ok' || result == 'deja') return true;
          if (result == 'expire') {
            _mark(item.id, status: 'expired');
            return false;
          }
          _mark(item.id, status: 'failed');
          return false;
        default:
          return false;
      }
    } catch (_) {
      _mark(item.id, attempts: item.attempts + 1, status: 'failed');
      return false;
    }
  }

  void _mark(String id, {int? attempts, String? status}) {
    state = state
        .map((e) => e.id == id
            ? e.copyWith(attempts: attempts, status: status)
            : e)
        .toList();
  }
}

final outboxProvider =
    StateNotifierProvider<OutboxNotifier, List<OutboxItem>>(
  (ref) => OutboxNotifier(ref),
);
