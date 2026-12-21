import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../auth/auth_provider.dart';
import '../../core/widgets/app_animations.dart';
import 'support_provider.dart';

class SupportScreen extends ConsumerStatefulWidget {
  const SupportScreen({super.key, this.highlightTicketId});

  /// Ticket to surface first + outline (from a notification tap).
  final String? highlightTicketId;

  @override
  ConsumerState<SupportScreen> createState() => _SupportScreenState();
}

class _SupportScreenState extends ConsumerState<SupportScreen> {
  final _subjectController = TextEditingController();
  final _messageController = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _subjectController.dispose();
    _messageController.dispose();
    super.dispose();
  }

  void _snack(String msg) {
    showAppToast(context, msg);
  }

  String _statusLabel(String status, bool isAr) {
    switch (status) {
      case 'in_progress':
        return isAr ? 'قيد المعالجة' : 'En cours';
      case 'closed':
        return isAr ? 'مغلقة' : 'Fermée';
      default:
        return isAr ? 'مفتوحة' : 'Ouverte';
    }
  }

  Color _statusColor(String status) {
    switch (status) {
      case 'in_progress':
        return Colors.amber.shade700;
      case 'closed':
        return Colors.green.shade700;
      default:
        return Colors.red.shade700;
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(supportProvider);
    final isAr = ref.watch(localeProvider).languageCode == 'ar';

    return Scaffold(
      appBar: AppBar(
        title: Text(isAr ? 'الدعم' : 'Support'),
      ),
      body: RefreshIndicator(
        onRefresh: () => ref.read(supportProvider.notifier).loadTickets(),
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
                          ref.read(supportProvider.notifier).loadTickets(),
                      child: Text(isAr ? 'إعادة المحاولة' : 'Réessayer'),
                    ),
                  ],
                ),
              ),
            TextField(
              controller: _subjectController,
              decoration: InputDecoration(
                labelText: isAr ? 'الموضوع' : 'Sujet',
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _messageController,
              maxLines: 4,
              decoration: InputDecoration(
                labelText: isAr ? 'اشرح المشكل...' : 'Décris ton problème...',
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            FilledButton(
              onPressed: _busy
                  ? null
                  : () async {
                      final subject = _subjectController.text.trim();
                      final message = _messageController.text.trim();
                      if (subject.isEmpty || message.isEmpty) {
                        _snack(isAr
                            ? 'عمر الموضوع والرسالة'
                            : 'Remplis le sujet et le message');
                        return;
                      }
                      setState(() => _busy = true);
                      final err = await ref
                          .read(supportProvider.notifier)
                          .createTicket(subject, message);
                      if (!mounted) return;
                      setState(() => _busy = false);
                      if (err == null) {
                        _subjectController.clear();
                        _messageController.clear();
                        _snack(isAr ? 'تم إرسال التذكرة' : 'Ticket envoyé');
                      } else if (err == 'queued') {
                        _subjectController.clear();
                        _messageController.clear();
                        _snack(isAr
                            ? 'تم الحفظ — سيتم الإرسال كي ترجع الـ connexion'
                            : 'Enregistré — sera envoyé au retour de la connexion');
                      } else {
                        _snack(err);
                      }
                    },
              child: Text(isAr ? 'أرسل التذكرة' : 'Envoyer le ticket'),
            ),
            const SizedBox(height: 16),
            Text(isAr ? 'تذاكري' : 'Mes tickets',
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            if (state.loading && state.tickets.isEmpty)
              const Center(child: CircularProgressIndicator()),
            if (state.tickets.isEmpty && !state.loading)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: Center(
                  child: Text(isAr ? 'لا توجد تذاكر' : 'Aucun ticket'),
                ),
              ),
            ...([...state.tickets]
                  ..sort((x, y) => x.id == widget.highlightTicketId
                      ? -1
                      : y.id == widget.highlightTicketId
                          ? 1
                          : 0))
                .map((t) {
              return Card(
                margin: const EdgeInsets.only(bottom: 8),
                shape: t.id == widget.highlightTicketId
                    ? RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: const BorderSide(
                            color: Color(0xFF1974A0), width: 2),
                      )
                    : null,
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text(t.subject,
                                style: Theme.of(context).textTheme.titleMedium),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(
                              color: _statusColor(t.status).withOpacity(0.1),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Text(
                              _statusLabel(t.status, isAr),
                              style: TextStyle(
                                  fontSize: 11, color: _statusColor(t.status)),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(t.message),
                      if (t.adminReply != null) ...[
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color:
                                Theme.of(context).brightness == Brightness.dark
                                    ? const Color(0xFF2A3548)
                                    : const Color(0xFFD9EAF5),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            '${isAr ? 'رد الأدمن: ' : 'Réponse admin : '}${t.adminReply!}',
                            style: TextStyle(
                              color: Theme.of(context).brightness ==
                                      Brightness.dark
                                  ? Colors.white
                                  : const Color(0xFF16141A),
                            ),
                          ),
                        ),
                      ],
                      if (t.createdAt != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(
                            t.createdAt!.length >= 10
                                ? t.createdAt!.substring(0, 10)
                                : t.createdAt!,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ),
                    ],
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
