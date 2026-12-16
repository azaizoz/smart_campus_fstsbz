import "dart:async";

import "package:connectivity_plus/connectivity_plus.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";

/// Thin wrapper over connectivity_plus: online means at least one
/// non-none interface (wifi / mobile / ethernet / vpn...).
/// Note: this only checks the network interface, not real internet
/// reachability — a failed send is re-marked offline by the outbox.
class ConnectivityService {
  final Connectivity _connectivity = Connectivity();

  Future<bool> isOnline() async {
    final results = await _connectivity.checkConnectivity();
    return results.any((r) => r != ConnectivityResult.none);
  }

  Stream<bool> get onStatusChanged =>
      _connectivity.onConnectivityChanged.map(
        (results) => results.any((r) => r != ConnectivityResult.none),
      );
}

class ConnectivityNotifier extends StateNotifier<bool> {
  final ConnectivityService _service = ConnectivityService();
  StreamSubscription<bool>? _sub;

  ConnectivityNotifier() : super(true) {
    _init();
  }

  Future<void> _init() async {
    state = await _service.isOnline();
    _sub = _service.onStatusChanged.listen((online) => state = online);
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }
}

final connectivityProvider =
    StateNotifierProvider<ConnectivityNotifier, bool>(
  (ref) => ConnectivityNotifier(),
);
