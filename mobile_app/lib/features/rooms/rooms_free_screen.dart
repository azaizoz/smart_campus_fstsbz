import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../auth/auth_provider.dart';
import 'rooms_provider.dart';
import '../../core/widgets/load_error_view.dart';

const _slots = [
  ('08:30', '10:00'),
  ('10:10', '11:40'),
  ('11:50', '13:20'),
  ('13:30', '15:00'),
  ('15:10', '16:40'),
  ('16:50', '18:20'),
];

class RoomsFreeScreen extends ConsumerStatefulWidget {
  const RoomsFreeScreen({super.key});

  @override
  ConsumerState<RoomsFreeScreen> createState() => _RoomsFreeScreenState();
}

class _RoomsFreeScreenState extends ConsumerState<RoomsFreeScreen> {
  DateTime _date = DateTime.now();
  int _slotIndex = 0;

  String get _dateStr {
    final d = _date;
    return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  }

  String get _dateLabel {
    final d = _date;
    return '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
  }

  @override
  void initState() {
    super.initState();
    _slotIndex = _defaultSlotIndex();
    Future.microtask(_search);
  }

  int _defaultSlotIndex() {
    final now = DateTime.now();
    final nowMin = now.hour * 60 + now.minute;
    for (var i = 0; i < _slots.length; i++) {
      final parts = _slots[i].$2.split(':');
      final endMin = int.parse(parts[0]) * 60 + int.parse(parts[1]);
      if (endMin > nowMin) return i;
    }
    return 0;
  }

  Future<void> _search() async {
    final slot = _slots[_slotIndex];
    await ref.read(freeRoomsProvider.notifier).loadFreeRooms(
          date: _dateStr,
          start: slot.$1,
          end: slot.$2,
        );
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime.now(),
      lastDate: DateTime.now().add(const Duration(days: 60)),
    );
    if (picked != null) {
      setState(() => _date = picked);
      await _search();
    }
  }

  IconData _typeIcon(String type) {
    switch (type) {
      case 'amphi':
        return Icons.groups_outlined;
      case 'labo':
        return Icons.science_outlined;
      case 'info':
        return Icons.computer_outlined;
      default:
        return Icons.meeting_room_outlined;
    }
  }

  String _typeLabel(String type, bool isAr) {
    switch (type) {
      case 'amphi':
        return isAr ? 'مدرج' : 'Amphi';
      case 'labo':
        return isAr ? 'مخبر' : 'Labo';
      case 'info':
        return isAr ? 'إعلامية' : 'Info';
      default:
        return isAr ? 'قاعة' : 'Salle';
    }
  }

  String _minutesLabel(int minutes) {
    final h = minutes ~/ 60;
    final m = minutes % 60;
    return '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(freeRoomsProvider);
    final isAr = ref.watch(localeProvider).languageCode == 'ar';

    return Scaffold(
      appBar: AppBar(
        title: Text(isAr ? 'قاعة فارغة' : 'Salle libre'),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _pickDate,
                        icon: const Icon(Icons.calendar_month_outlined),
                        label: Text(_dateLabel),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: DropdownButtonFormField<int>(
                        initialValue: _slotIndex,
                        decoration: InputDecoration(
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        ),
                        items: [
                          for (var i = 0; i < _slots.length; i++)
                            DropdownMenuItem(
                              value: i,
                              child: Text('${_slots[i].$1} - ${_slots[i].$2}'),
                            ),
                        ],
                        onChanged: (v) async {
                          if (v == null) return;
                          setState(() => _slotIndex = v);
                          await _search();
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _search,
                    icon: const Icon(Icons.search),
                    label: Text(isAr ? 'بحث' : 'Rechercher'),
                  ),
                ),
              ],
            ),
          ),
          if (state.loading)
            const Expanded(child: Center(child: CircularProgressIndicator()))
          else if (state.error != null &&
              state.freeRooms.isEmpty &&
              state.busyRooms.isEmpty)
            Expanded(
              child: LoadErrorView(
                onRetry: _search,
              ),
            )
          else
            Expanded(
              child: RefreshIndicator(
                onRefresh: _search,
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  children: [
                    Text(
                      isAr
                          ? '${state.freeRooms.length} قاعة فارغة من ${state.totalCount}'
                          : '${state.freeRooms.length} salles libres sur ${state.totalCount}',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    if (state.freeRooms.isEmpty)
                      Center(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 24),
                          child: Text(
                            isAr
                                ? 'لا توجد قاعات فارغة في هذا الوقت'
                                : 'Aucune salle libre à cet horaire',
                            textAlign: TextAlign.center,
                          ),
                        ),
                      ),
                    for (final room in state.freeRooms)
                      Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        child: ListTile(
                          leading: Icon(_typeIcon(room.type), color: Colors.green.shade700),
                          title: Text(room.code),
                          subtitle: Text('${room.nameFr} • ${_typeLabel(room.type, isAr)}'),
                          trailing: Icon(Icons.check_circle_outline, color: Colors.green.shade700),
                        ),
                      ),
                    if (state.busyRooms.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      ExpansionTile(
                        title: Text(isAr
                            ? 'القاعات المشغولة (${state.busyRooms.length})'
                            : 'Salles occupées (${state.busyRooms.length})'),
                        children: [
                          for (final b in state.busyRooms)
                            ListTile(
                              leading: Icon(_typeIcon(b.room.type)),
                              title: Text(b.room.code),
                              subtitle: Text(
                                '${b.courseCode} • ${_minutesLabel(b.startMinute)} - ${_minutesLabel(b.endMinute)}',
                              ),
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
