import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/contracts/models.dart';
import '../../core/services/api_client.dart';
import '../auth/auth_provider.dart';

class FtouriState {
  final int balance;
  final String category;
  final int pricePer5;
  final List<FtouriTransaction> transactions;
  final bool loading;
  final String? error;
  final String? lastCode;

  const FtouriState({
    this.balance = 0,
    this.category = 'student',
    this.pricePer5 = 1,
    this.transactions = const [],
    this.loading = false,
    this.error,
    this.lastCode,
  });

  FtouriState copyWith({
    int? balance,
    String? category,
    int? pricePer5,
    List<FtouriTransaction>? transactions,
    bool? loading,
    String? error,
    String? lastCode,
    bool clearCode = false,
  }) {
    return FtouriState(
      balance: balance ?? this.balance,
      category: category ?? this.category,
      pricePer5: pricePer5 ?? this.pricePer5,
      transactions: transactions ?? this.transactions,
      loading: loading ?? this.loading,
      error: error,
      lastCode: clearCode ? null : (lastCode ?? this.lastCode),
    );
  }
}

class FtouriNotifier extends StateNotifier<FtouriState> {
  final Ref _ref;

  FtouriNotifier(this._ref) : super(const FtouriState(loading: true)) {
    loadAll();
  }

  Future<void> loadAll() async {
    state = state.copyWith(loading: true, error: null);
    try {
      final api = _ref.read(apiClientProvider);
      final bal = await api.getJson('/ftouri/balance');
      final txData = await api.getJson('/ftouri/transactions');
      final rawList = txData['transactions'] as List<dynamic>? ?? [];
      state = state.copyWith(
        balance: (bal['balance'] as num?)?.toInt() ?? 0,
        category: bal['category'] as String? ?? 'student',
        pricePer5: (bal['pricePer5'] as num?)?.toInt() ?? 1,
        transactions: rawList
            .map((e) => FtouriTransaction.fromJson(e as Map<String, dynamic>))
            .toList(),
        loading: false,
      );
    } catch (err) {
      state = state.copyWith(
          loading: false,
          error: friendlyErrorMessage(err,
              isAr: _ref.read(localeProvider).languageCode == 'ar'));
    }
  }

  /// Returns null on success, error message otherwise.
  Future<String?> purchase(int packSize) async {
    try {
      final api = _ref.read(apiClientProvider);
      final res =
          await api.postJson('/ftouri/purchase', {'packSize': packSize});
      state = state.copyWith(
          balance: (res['balance'] as num?)?.toInt() ?? state.balance);
      await loadAll();
      return null;
    } catch (err) {
      return friendlyErrorMessage(err,
          isAr: _ref.read(localeProvider).languageCode == 'ar');
    }
  }

  /// Returns the TKT- code on success, null on failure (error in state).
  Future<String?> useTicket() async {
    try {
      final api = _ref.read(apiClientProvider);
      final res = await api.postJson('/ftouri/use', {});
      final code = res['code'] as String;
      state = state.copyWith(
        balance: (res['balance'] as num?)?.toInt() ?? state.balance,
        lastCode: code,
      );
      await loadAll();
      state = state.copyWith(lastCode: code);
      return code;
    } catch (err) {
      state = state.copyWith(
          error: friendlyErrorMessage(err,
              isAr: _ref.read(localeProvider).languageCode == 'ar'));
      return null;
    }
  }

  /// Returns null on success, error message otherwise.
  Future<String?> gift(String to, int quantity) async {
    try {
      final api = _ref.read(apiClientProvider);
      final res =
          await api.postJson('/ftouri/gift', {'to': to, 'quantity': quantity});
      state = state.copyWith(
          balance: (res['balance'] as num?)?.toInt() ?? state.balance);
      await loadAll();
      return null;
    } catch (err) {
      return friendlyErrorMessage(err,
          isAr: _ref.read(localeProvider).languageCode == 'ar');
    }
  }
}

final ftouriProvider = StateNotifierProvider<FtouriNotifier, FtouriState>(
  (ref) => FtouriNotifier(ref),
);
