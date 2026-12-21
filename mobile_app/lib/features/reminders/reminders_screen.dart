import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../auth/auth_provider.dart';
import '../../core/widgets/app_animations.dart';
import 'reminders_provider.dart';

class RemindersScreen extends ConsumerStatefulWidget {
  const RemindersScreen({super.key});

  @override
  ConsumerState<RemindersScreen> createState() => _RemindersScreenState();
}

class _RemindersScreenState extends ConsumerState<RemindersScreen> {
  final _titleController = TextEditingController();
  final _notesController = TextEditingController();
  final _dueController = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _titleController.dispose();
    _notesController.dispose();
    _dueController.dispose();
    super.dispose();
  }

  void _snack(String msg) {
    showAppToast(context, msg);
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(remindersProvider);
    final isAr = ref.watch(localeProvider).languageCode == 'ar';

    return Scaffold(
      appBar: AppBar(
        title: Text(isAr ? 'التذكيرات' : 'Rappels'),
      ),
      body: RefreshIndicator(
        onRefresh: () => ref.read(remindersProvider.notifier).loadReminders(),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (state.error != null)
              Container(
                padding: const EdgeInsets.all(12),
                margin: const EdgeInsets.only(bottom: 12),
                decoration: BoxDecoration(
                  color: Colors.red.shade50,
                  border: Border.all(color: Colors.red.shade200),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(state.error!,
                          style: const TextStyle(color: Colors.red)),
                    ),
                    TextButton(
                      onPressed: () =>
                          ref.read(remindersProvider.notifier).loadReminders(),
                      child: Text(isAr ? 'إعادة المحاولة' : 'Réessayer'),
                    ),
                  ],
                ),
              ),
            TextField(
              controller: _titleController,
              decoration: InputDecoration(
                labelText: isAr ? 'تذكير جديد' : 'Nouveau rappel',
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _notesController,
              decoration: InputDecoration(
                labelText: isAr ? 'ملاحظة (اختياري)' : 'Note (optionnel)',
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _dueController,
              keyboardType: TextInputType.datetime,
              decoration: const InputDecoration(
                labelText: 'Date (AAAA-MM-JJ)',
                hintText: '2026-12-07',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            FilledButton(
              onPressed: _busy
                  ? null
                  : () async {
                      final title = _titleController.text.trim();
                      if (title.isEmpty) {
                        _snack(isAr ? 'اكتب عنوان التذكير' : 'Écris le titre');
                        return;
                      }
                      setState(() => _busy = true);
                      final err = await ref
                          .read(remindersProvider.notifier)
                          .addReminder(
                            title,
                            _notesController.text.trim(),
                            _dueController.text.trim(),
                          );
                      if (!mounted) return;
                      setState(() => _busy = false);
                      if (err == null) {
                        _titleController.clear();
                        _notesController.clear();
                        _dueController.clear();
                      } else if (err == 'queued') {
                        _titleController.clear();
                        _notesController.clear();
                        _dueController.clear();
                        _snack(isAr
                            ? 'تم الحفظ — سيتم الإرسال كي ترجع الـ connexion'
                            : 'Enregistré — sera envoyé au retour de la connexion');
                      } else {
                        _snack(err);
                      }
                    },
              child: Text(isAr ? 'زيد التذكير' : 'Ajouter'),
            ),
            const SizedBox(height: 16),
            if (state.loading && state.reminders.isEmpty)
              const Center(child: CircularProgressIndicator()),
            if (state.reminders.isEmpty && !state.loading)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: Center(
                  child: Text(isAr ? 'لا توجد تذكيرات' : 'Aucun rappel'),
                ),
              ),
            ...state.reminders.map((r) {
              return Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  leading: Checkbox(
                    value: r.done,
                    onChanged: (_) =>
                        ref.read(remindersProvider.notifier).toggleDone(r),
                  ),
                  title: Text(
                    r.title,
                    style: r.done
                        ? const TextStyle(
                            decoration: TextDecoration.lineThrough,
                            color: Colors.grey)
                        : null,
                  ),
                  subtitle: Text(
                    [
                      if (r.notes != null && r.notes!.isNotEmpty) r.notes!,
                      if (r.dueDate != null) '📅 ${r.dueDate!}',
                    ].join(' · '),
                  ),
                  trailing: IconButton(
                    icon: const Icon(Icons.delete_outline, color: Colors.red),
                    onPressed: () => ref
                        .read(remindersProvider.notifier)
                        .deleteReminder(r.id),
                  ),
                ),
              );
            }),
          ],
        ),
      ),
    );
  }
}
