import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/services/api_client.dart';
import '../../core/services/connectivity_service.dart';
import '../../core/services/outbox.dart';
import '../../core/theme/app_theme.dart';
import '../auth/auth_provider.dart';
import 'attendance_service.dart';

/// Manual presence-code entry card (`FACNA-123456` + Valider), the
/// desktop half of the merged Présence page: no camera/QR on PC, the
/// student types the code the professor displays in class.
///
/// Same flow as the manual fallback in QrScannerScreen (which stays
/// untouched on Android): the code goes to `POST /attendance/scan`,
/// the backend verifies it; offline it is queued in the outbox
/// (`qr_scan`) and checked on flush. Outcomes keep the scanner
/// vocabulary: `ok` / `deja` / `expire` / `invalide` / `queued`.
class AttendanceCodeEntry extends ConsumerStatefulWidget {
  const AttendanceCodeEntry({super.key, this.onValidated});

  /// Called after an `ok` (or `deja`: the session is already marked)
  /// so the parent can refresh the presence lists next to the card.
  final VoidCallback? onValidated;

  @override
  ConsumerState<AttendanceCodeEntry> createState() =>
      _AttendanceCodeEntryState();
}

class _AttendanceCodeEntryState extends ConsumerState<AttendanceCodeEntry> {
  bool _busy = false;
  String? _outcome; // ok / deja / expire / invalide / queued / error
  String _message = '';
  String? _courseLabel;
  DateTime? _validatedAt;
  final TextEditingController _codeController = TextEditingController();

  @override
  void dispose() {
    _codeController.dispose();
    super.dispose();
  }

  Future<void> _register(String code) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      // Offline: queue the code, the backend checks the token on flush.
      if (!ref.read(connectivityProvider)) {
        await ref.read(outboxProvider.notifier).enqueue('qr_scan', {
          'token': code,
          'scannedAt': DateTime.now().toIso8601String(),
        });
        if (!mounted) return;
        final isAr = ref.read(localeProvider).languageCode == 'ar';
        setState(() {
          _outcome = 'queued';
          _courseLabel = null;
          _validatedAt = null;
          _message = isAr
              ? 'تم حفظ الكود — سيتم الإرسال كي ترجع الـ connexion'
              : 'Code enregistré — il sera envoyé au retour de la connexion';
        });
        return;
      }
      final result =
          await AttendanceService(ref.read(apiClientProvider)).scan(code);
      if (!mounted) return;
      // ref.read (not watch): this runs in an async callback, after build.
      final isAr = ref.read(localeProvider).languageCode == 'ar';
      switch (result.result) {
        case 'ok':
          setState(() {
            _outcome = 'ok';
            _courseLabel =
                (isAr ? result.courseTitleAr : result.courseTitleFr) ??
                    result.courseCode;
            _validatedAt = DateTime.now();
            _message = isAr ? 'تم تسجيل الحضور!' : 'Présence enregistrée !';
          });
          _codeController.clear();
          widget.onValidated?.call();
        case 'deja':
          setState(() {
            _outcome = 'deja';
            _courseLabel = null;
            _validatedAt = null;
            _message = isAr
                ? 'تم تسجيل الحضور لهذه الحصة من قبل.'
                : 'Présence déjà enregistrée pour cette séance.';
          });
          widget.onValidated?.call();
        case 'expire':
          setState(() {
            _outcome = 'expire';
            _courseLabel = null;
            _validatedAt = null;
            _message = isAr
                ? 'انتهت صلاحية الرمز. ادخل الرمز الجديد المعروض.'
                : 'Code expiré. Saisis le nouveau code affiché.';
          });
        default:
          setState(() {
            _outcome = 'invalide';
            _courseLabel = null;
            _validatedAt = null;
            _message = isAr ? 'رمز غير معروف.' : 'Code non reconnu.';
          });
      }
    } catch (err) {
      if (!mounted) return;
      final isAr = ref.read(localeProvider).languageCode == 'ar';
      setState(() {
        _outcome = 'error';
        _courseLabel = null;
        _validatedAt = null;
        _message = friendlyErrorMessage(err, isAr: isAr);
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _submit() {
    final code = _codeController.text.trim();
    if (code.isNotEmpty) _register(code);
  }

  String _timeLabel(DateTime d) {
    final h = d.hour.toString().padLeft(2, '0');
    final m = d.minute.toString().padLeft(2, '0');
    return '$h:$m';
  }

  @override
  Widget build(BuildContext context) {
    final isAr = ref.watch(localeProvider).languageCode == 'ar';
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardColor = isDark ? AppColors.darkSurface : Colors.white;
    final borderColor =
        isDark ? const Color(0xFF3A3542) : const Color(0xFFE8DFC8);
    final textColor = isDark ? AppColors.cream : AppColors.ink;

    Widget outcomeCard() {
      if (_outcome == 'ok') {
        return Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: cardColor,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: borderColor),
          ),
          child: Row(
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: isDark ? AppColors.lime : const Color(0xFFE7F6C9),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Icon(Icons.check, color: AppColors.ink, size: 26),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isAr ? 'تم تأكيد الحضور' : 'Présence validée',
                      style: TextStyle(
                        color: textColor,
                        fontWeight: FontWeight.bold,
                        fontSize: 15,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      [
                        if (_courseLabel != null && _courseLabel!.isNotEmpty)
                          _courseLabel!,
                        if (_validatedAt != null)
                          isAr
                              ? 'اليوم ${_timeLabel(_validatedAt!)}'
                              : "aujourd'hui ${_timeLabel(_validatedAt!)}",
                      ].join(' — '),
                      style:
                          const TextStyle(color: AppColors.muted, fontSize: 13),
                    ),
                  ],
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                decoration: BoxDecoration(
                  color: AppColors.lime,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: const Text(
                  'OK',
                  style: TextStyle(
                    color: AppColors.ink,
                    fontWeight: FontWeight.bold,
                    fontSize: 12,
                  ),
                ),
              ),
            ],
          ),
        );
      }
      final isWarning =
          _outcome == 'deja' || _outcome == 'expire' || _outcome == 'queued';
      return Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: cardColor,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: borderColor),
        ),
        child: Row(
          children: [
            Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                color: isWarning
                    ? (isDark ? AppColors.yellow : const Color(0xFFFFEFC2))
                    : (isDark ? AppColors.pink : const Color(0xFFF9DCEB)),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(
                isWarning ? Icons.schedule_outlined : Icons.close,
                color: AppColors.ink,
                size: 26,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                _message,
                style: TextStyle(
                  color: textColor,
                  fontWeight: FontWeight.w600,
                  fontSize: 14,
                ),
              ),
            ),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: cardColor,
            borderRadius: BorderRadius.circular(28),
            border: Border.all(color: borderColor),
            boxShadow: isDark
                ? null
                : const [
                    BoxShadow(
                      color: Color(0x0F000000),
                      blurRadius: 12,
                      offset: Offset(0, 4),
                    ),
                  ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.keyboard_outlined, color: textColor, size: 22),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      isAr ? 'ادخل كود الحصة' : 'Saisis le code de la séance',
                      style: TextStyle(
                        color: textColor,
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                isAr
                    ? 'الكود اللي يعرضو الأستاذ في القاعة، كيف FACNA-123456'
                    : 'Le code affiché en classe par le professeur, '
                        'ex. FACNA-123456',
                style: const TextStyle(color: AppColors.muted, fontSize: 13),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _codeController,
                autofocus: true,
                textDirection: TextDirection.ltr,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _submit(),
                decoration: const InputDecoration(
                  hintText: 'FACNA-123456',
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                height: 52,
                child: FilledButton(
                  onPressed: _busy ? null : _submit,
                  style: FilledButton.styleFrom(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: _busy
                      ? const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(strokeWidth: 2.5),
                        )
                      : Text(
                          isAr ? 'تأكيد الحضور' : 'Valider ma présence',
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                ),
              ),
            ],
          ),
        ),
        if (_outcome != null) ...[
          const SizedBox(height: 16),
          outcomeCard(),
        ],
      ],
    );
  }
}
