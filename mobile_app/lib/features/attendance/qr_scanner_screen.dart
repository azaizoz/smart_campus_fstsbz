import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import '../auth/auth_provider.dart';
import '../../core/services/connectivity_service.dart';
import '../../core/services/api_client.dart';
import '../../core/services/outbox.dart';
import '../../core/platform.dart';
import '../../core/theme/app_theme.dart';
import 'attendance_service.dart';

/// Student QR scanner (UC3 + UC4, adapted from Amine's `QrScannerPage`),
/// redesigned to the validated « Présence » mockup design language
/// (2026-12-16): title, camera card with scan frame, validated-presence
/// card, manual code entry.
///
/// Kept from Amine's UX: the live camera view, the outcome message, and
/// the manual code entry fallback (`FACNA-123456` + Valider).
/// Changed: nothing is decided on the phone. The scanned value is sent to
/// `POST /api/attendance/scan`; the backend verifies the signature, the
/// 60 s window and uniqueness, and persists the record in Firestore.
/// Outcomes keep Amine's vocabulary: `ok` / `deja` / `expire` / `invalide`.
class QrScannerScreen extends ConsumerStatefulWidget {
  const QrScannerScreen({super.key});

  @override
  ConsumerState<QrScannerScreen> createState() => _QrScannerScreenState();
}

class _QrScannerScreenState extends ConsumerState<QrScannerScreen> {
  bool _done = false;
  bool _busy = false;
  String? _outcome; // ok / deja / expire / invalide / queued / error
  String _message = '';
  String? _courseLabel;
  DateTime? _validatedAt;
  final TextEditingController _codeController = TextEditingController();

  bool get _isAr => ref.watch(localeProvider).languageCode == 'ar';

  @override
  void dispose() {
    _codeController.dispose();
    super.dispose();
  }

  Future<void> _register(String code) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      // Offline: queue the scan, the backend checks the 60 s token on flush.
      if (!ref.read(connectivityProvider)) {
        await ref.read(outboxProvider.notifier).enqueue('qr_scan', {
          'token': code,
          'scannedAt': DateTime.now().toIso8601String(),
        });
        if (!mounted) return;
        final isAr = ref.read(localeProvider).languageCode == 'ar';
        setState(() {
          _outcome = 'queued';
          _message = isAr
              ? 'تم حفظ المسح — سيتم الإرسال كي ترجع الـ connexion'
              : 'Scan enregistré — il sera envoyé au retour de la connexion';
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
            _done = true;
            _outcome = 'ok';
            _courseLabel =
                (isAr ? result.courseTitleAr : result.courseTitleFr) ??
                    result.courseCode;
            _validatedAt = DateTime.now();
            _message = isAr ? 'تم تسجيل الحضور!' : 'Présence enregistrée !';
          });
        case 'deja':
          setState(() {
            _outcome = 'deja';
            _message = isAr
                ? 'تم تسجيل الحضور لهذه الحصة من قبل.'
                : 'Présence déjà enregistrée pour cette séance.';
          });
        case 'expire':
          setState(() {
            _outcome = 'expire';
            _message = isAr
                ? 'انتهت صلاحية الرمز. امسح الرمز الجديد المعروض.'
                : 'QR expiré. Scannez le nouveau code affiché.';
          });
        default:
          setState(() {
            _outcome = 'invalide';
            _message = isAr ? 'رمز غير معروف.' : 'QR non reconnu.';
          });
      }
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _outcome = 'error';
        _message = friendlyErrorMessage(err, isAr: _isAr);
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _onDetect(BarcodeCapture capture) {
    if (_done || _busy) return;
    if (capture.barcodes.isEmpty) return;
    final code = capture.barcodes.first.rawValue;
    if (code == null || code.isEmpty) return;
    _register(code);
  }

  String _timeLabel(DateTime d) {
    final h = d.hour.toString().padLeft(2, '0');
    final m = d.minute.toString().padLeft(2, '0');
    return '$h:$m';
  }

  @override
  Widget build(BuildContext context) {
    final isAr = _isAr;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardColor = isDark ? AppColors.darkSurface : Colors.white;
    final borderColor =
        isDark ? const Color(0xFF3A3542) : const Color(0xFFE8DFC8);
    final textColor = isDark ? AppColors.cream : AppColors.ink;

    BoxDecoration cardDecoration() => BoxDecoration(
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
        );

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

    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                InkWell(
                  onTap: () => Navigator.of(context).pop(),
                  borderRadius: BorderRadius.circular(14),
                  child: Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: cardColor,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: borderColor),
                    ),
                    child: Icon(Icons.arrow_back, color: textColor, size: 20),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isAr ? 'الحضور' : 'Présence',
                        style: TextStyle(
                          color: textColor,
                          fontSize: 28,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        isAr
                            ? (isLinuxDesktop
                                ? 'ادخل الكود اللي يعرضو الأستاذ في القاعة'
                                : 'امسح رمز QR المعروض في القاعة')
                            : (isLinuxDesktop
                                ? 'Saisis le code affiché en classe'
                                : 'Scannez le QR affiché en classe'),
                        style: const TextStyle(
                            color: AppColors.muted, fontSize: 14),
                      ),
                    ],
                  ),
                ),
                if (_done)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                    decoration: BoxDecoration(
                      color: AppColors.lime,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      isAr ? 'تم التأكيد' : 'Validée',
                      style: const TextStyle(
                        color: AppColors.ink,
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 20),
            Container(
              decoration: cardDecoration(),
              padding: const EdgeInsets.all(14),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(20),
                child: SizedBox(
                  height: 330,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      // No camera scanner on Linux desktop: manual
                      // FACNA code entry below is the way in.
                      if (isLinuxDesktop)
                        Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.keyboard_outlined,
                                  size: 56, color: textColor),
                              const SizedBox(height: 12),
                              Padding(
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 24),
                                child: Text(
                                  isAr
                                      ? 'الكاميرا ما تخدمش على الـ PC — ادخل الكود بيدك لتحت'
                                      : "Pas de caméra sur PC : saisis le code ci-dessous",
                                  textAlign: TextAlign.center,
                                  style:
                                      TextStyle(color: textColor, fontSize: 15),
                                ),
                              ),
                            ],
                          ),
                        )
                      else
                        MobileScanner(onDetect: _onDetect),
                      Center(
                        child: Container(
                          width: 220,
                          height: 220,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(24),
                            border: Border.all(color: AppColors.lime, width: 3),
                          ),
                        ),
                      ),
                      if (_busy)
                        const Center(child: CircularProgressIndicator()),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 16),
            if (_outcome != null) ...[
              outcomeCard(),
              const SizedBox(height: 16),
            ],
            Container(
              padding: const EdgeInsets.all(16),
              decoration: cardDecoration(),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    isAr
                        ? 'أو أدخل الرمز يدوياً'
                        : 'Ou saisir le code manuellement',
                    style: TextStyle(
                      color: textColor,
                      fontWeight: FontWeight.bold,
                      fontSize: 15,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _codeController,
                          textDirection: TextDirection.ltr,
                          decoration: const InputDecoration(
                            hintText: 'FACNA-123456',
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      SizedBox(
                        height: 52,
                        child: FilledButton(
                          onPressed: _busy
                              ? null
                              : () {
                                  final code = _codeController.text.trim();
                                  if (code.isNotEmpty) _register(code);
                                },
                          style: FilledButton.styleFrom(
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          child: Text(isAr ? 'تأكيد' : 'Valider'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            if (_done) ...[
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                height: 56,
                child: FilledButton.icon(
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.check),
                  label: Text(
                    isAr ? 'تم' : 'Terminé',
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  style: FilledButton.styleFrom(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(18),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
