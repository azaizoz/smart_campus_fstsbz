import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/contracts/models.dart';
import '../../core/services/api_client.dart';
import '../auth/auth_provider.dart';

class FreeRoomsState {
  final List<RoomInfo> freeRooms;
  final List<BusyRoom> busyRooms;
  final int totalCount;
  final bool loading;
  final String? error;
  final String? date;
  final String? start;
  final String? end;

  const FreeRoomsState({
    this.freeRooms = const [],
    this.busyRooms = const [],
    this.totalCount = 0,
    this.loading = false,
    this.error,
    this.date,
    this.start,
    this.end,
  });
}

class FreeRoomsNotifier extends StateNotifier<FreeRoomsState> {
  final Ref _ref;

  FreeRoomsNotifier(this._ref) : super(const FreeRoomsState(loading: true));

  Future<void> loadFreeRooms({
    required String date,
    required String start,
    required String end,
  }) async {
    state = FreeRoomsState(
      freeRooms: state.freeRooms,
      busyRooms: state.busyRooms,
      totalCount: state.totalCount,
      loading: true,
      date: date,
      start: start,
      end: end,
    );
    try {
      final api = _ref.read(apiClientProvider);
      final data =
          await api.getJson('/rooms/free?date=$date&start=$start&end=$end');
      final freeRaw = data['freeRooms'] as List<dynamic>? ?? [];
      final busyRaw = data['busyRooms'] as List<dynamic>? ?? [];
      state = FreeRoomsState(
        freeRooms: freeRaw
            .map((e) => RoomInfo.fromJson(e as Map<String, dynamic>))
            .toList(),
        busyRooms: busyRaw
            .map((e) => BusyRoom.fromJson(e as Map<String, dynamic>))
            .toList(),
        totalCount: data['totalCount'] as int? ?? 0,
        loading: false,
        date: date,
        start: start,
        end: end,
      );
    } catch (err) {
      state = FreeRoomsState(
        freeRooms: state.freeRooms,
        busyRooms: state.busyRooms,
        totalCount: state.totalCount,
        loading: false,
        error: friendlyErrorMessage(err,
            isAr: _ref.read(localeProvider).languageCode == 'ar'),
        date: date,
        start: start,
        end: end,
      );
    }
  }
}

final freeRoomsProvider =
    StateNotifierProvider<FreeRoomsNotifier, FreeRoomsState>(
  (ref) => FreeRoomsNotifier(ref),
);
