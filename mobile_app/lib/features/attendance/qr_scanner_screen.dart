import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import '../auth/auth_provider.dart';
import '../../core/services/connectivity_service.dart';
import '../../core/services/outbox.dart';
import 'attendance_service.dart';

/// Student QR scanner (UC3 + UC4, adapted from Amine's `QrScannerPage`).
///
/// Kept from Amine's UX: the live camera view, the message line whose colour
/// depends on the outcome, and the manual code entry fallback
/// (`FACNA-123456` + Valider).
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
  String _message = 'Scannez le QR affiché en classe';
  Color _messageColor = Colors.grey;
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
          _message = isAr
              ? 'تم حفظ المسح — سيتم الإرسال كي ترجع الـ connexion'
              : 'Scan enregistré — il sera envoyé au retour de la connexion';
          _messageColor = Colors.orange;
        });
        return;
      }
      final result = await AttendanceService(ref.read(apiClientProvider)).scan(code);
      if (!mounted) return;
      // ref.read (not watch): this runs in an async callback, after build.
      final isAr = ref.read(localeProvider).languageCode == 'ar';
      switch (result.result) {
        case 'ok':
          setState(() {
            _done = true;
            _message = isAr
                ? 'تم تسجيل الحضور! ${result.courseTitleAr ?? result.courseCode ?? ''}'
                : 'Présence enregistrée ! ${result.courseTitleFr ?? result.courseCode ?? ''}';
            _messageColor = Colors.green;
          });
        case 'deja':
          setState(() {
            _message = isAr
                ? 'تم تسجيل الحضور لهذه الحصة من قبل.'
                : 'Présence déjà enregistrée pour cette séance.';
            _messageColor = Colors.orange;
          });
        case 'expire':
          setState(() {
            _message = isAr
                ? 'انتهت صلاحية الرمز. امسح الرمز الجديد المعروض.'
                : 'QR expiré. Scannez le nouveau code affiché.';
            _messageColor = Colors.orange;
          });
        default:
          setState(() {
            _message = isAr ? 'رمز غير معروف.' : 'QR non reconnu.';
            _messageColor = Colors.red;
          });
      }
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _message = err.toString();
        _messageColor = Colors.red;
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

  @override
  Widget build(BuildContext context) {
    final isAr = _isAr;
    return Scaffold(
      appBar: AppBar(title: Text(isAr ? 'مسح رمز QR' : 'Scanner le QR')),
      body: Column(
        children: [
          Expanded(
            flex: 3,
            child: MobileScanner(onDetect: _onDetect),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                Text(
                  _message,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: _messageColor,
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _codeController,
                        textDirection: TextDirection.ltr,
                        decoration: InputDecoration(
                          labelText: isAr
                              ? 'أو أدخل الرمز (مثال: FACNA-123456)'
                              : 'ou saisir le code (ex : FACNA-123456)',
                          border: const OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    ElevatedButton(
                      onPressed: _busy
                          ? null
                          : () {
                              final code = _codeController.text.trim();
                              if (code.isNotEmpty) _register(code);
                            },
                      child: Text(isAr ? 'تأكيد' : 'Valider'),
                    ),
                  ],
                ),
                if (_done) ...[
                  const SizedBox(height: 12),
                  ElevatedButton.icon(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.check),
                    label: Text(isAr ? 'تم' : 'Terminé'),
                    style: ElevatedButton.styleFrom(backgroundColor: Colors.teal),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
