import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/contracts/models.dart';
import '../../core/services/api_client.dart';
import '../../core/services/connectivity_service.dart';
import '../../core/services/outbox.dart';
import '../auth/auth_provider.dart';

class SupportState {
  final List<SupportTicket> tickets;
  final bool loading;
  final String? error;

  const SupportState({
    this.tickets = const [],
    this.loading = false,
    this.error,
  });
}

class SupportNotifier extends StateNotifier<SupportState> {
  final Ref _ref;

  SupportNotifier(this._ref) : super(const SupportState(loading: true)) {
    loadTickets();
  }

  Future<void> loadTickets() async {
    state = SupportState(tickets: state.tickets, loading: true);
    try {
      final api = _ref.read(apiClientProvider);
      final data = await api.getJson('/support/tickets');
      final rawList = data['tickets'] as List<dynamic>? ?? [];
      state = SupportState(
        tickets: rawList
            .map((e) => SupportTicket.fromJson(e as Map<String, dynamic>))
            .toList(),
        loading: false,
      );
    } catch (err) {
      state = SupportState(
          tickets: state.tickets,
          loading: false,
          error: friendlyErrorMessage(err,
              isAr: _ref.read(localeProvider).languageCode == 'ar'));
    }
  }

  /// Returns null on success, 'queued' when saved offline to be sent
  /// later, or an error message on failure.
  Future<String?> createTicket(String subject, String message) async {
    final payload = <String, dynamic>{
      'subject': subject,
      'message': message,
    };
    if (!_ref.read(connectivityProvider)) {
      await _ref
          .read(outboxProvider.notifier)
          .enqueue('ticket_create', payload);
      return 'queued';
    }
    try {
      final api = _ref.read(apiClientProvider);
      await api.postJson('/support/tickets', payload);
      await loadTickets();
      return null;
    } catch (err) {
      return friendlyErrorMessage(err,
          isAr: _ref.read(localeProvider).languageCode == 'ar');
    }
  }
}

final supportProvider = StateNotifierProvider<SupportNotifier, SupportState>(
  (ref) => SupportNotifier(ref),
);
