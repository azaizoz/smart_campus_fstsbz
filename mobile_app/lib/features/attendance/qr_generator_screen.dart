import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qr_flutter/qr_flutter.dart';
import '../../core/contracts/models.dart';
import '../../core/services/api_client.dart';
import '../../core/theme/app_theme.dart';
import '../auth/auth_provider.dart';
import 'attendance_service.dart';

/// Teacher QR generator (UC5, adapted from Amine's `QrGeneratorPage`),
/// redesigned to the validated « Présence » mockup (2026-12-16):
/// title + course/room, « Séance ouverte » chip, QR card with big
/// countdown and progress bar, validated students as OK rows.
///
/// Kept from Amine's UX: the QR itself, the `FACNA-XXXXXX` code underneath,
/// the 60 s countdown with a progress bar, and the live present count.
/// Changed: the code is NOT generated on the phone. The screen opens a
/// backend session (`POST /api/attendance/sessions`) and polls the backend
/// for the signed token (`GET /api/attendance/sessions/:id/qr`); the backend
/// rotates the code, signs it with `QR_MASTER_SECRET_V1`, and persists
/// every scan in Firestore. Closing the screen closes the session.
class QrGeneratorScreen extends ConsumerStatefulWidget {
  final TimetableEntry entry;

  const QrGeneratorScreen({super.key, required this.entry});

  @override
  ConsumerState<QrGeneratorScreen> createState() => _QrGeneratorScreenState();
}

class _QrGeneratorScreenState extends ConsumerState<QrGeneratorScreen> {
  AttendanceSession? _session;
  AttendanceQr? _qr;
  List<PresentStudent> _present = [];
  int _secondsLeft = 60;
  Timer? _timer;
  String? _error;
  bool _closing = false;

  bool get _isAr => ref.watch(localeProvider).languageCode == 'ar';

  @override
  void initState() {
    super.initState();
    _openSession();
  }

  AttendanceService get _service =>
      AttendanceService(ref.read(apiClientProvider));

  Future<void> _openSession() async {
    try {
      final session = await _service.createSession(widget.entry.id);
      if (!mounted) return;
      setState(() => _session = session);
      await _refreshQr();
      _timer = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
    } catch (err) {
      if (!mounted) return;
      setState(() => _error = friendlyErrorMessage(err, isAr: _isAr));
    }
  }

  Future<void> _refreshQr() async {
    final session = _session;
    if (session == null) return;
    try {
      final qr = await _service.fetchQr(session.id);
      final present = await _service.getPresent(session.id);
      if (!mounted) return;
      setState(() {
        _qr = qr;
        _secondsLeft = qr.secondsLeft;
        // Records now include absences too: list presents only.
        _present = present.where((p) => p.status == 'present').toList();
        _error = null;
      });
    } catch (err) {
      if (!mounted) return;
      setState(() => _error = friendlyErrorMessage(err, isAr: _isAr));
    }
  }

  void _tick() {
    if (_qr == null) return;
    final next = _secondsLeft - 1;
    if (next <= 0) {
      // Rotation happens on the backend; fetch the new signed token,
      // which also resets the countdown from its `secondsLeft`.
      _refreshQr();
    } else {
      setState(() => _secondsLeft = next);
    }
  }

  Future<void> _closeSession() async {
    final session = _session;
    if (session == null || _closing) return;
    setState(() => _closing = true);
    try {
      await _service.closeSession(session.id);
    } catch (_) {
      // Closing is best-effort: the session can also be closed later.
    }
    if (mounted) Navigator.of(context).pop();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  String _timeLabel(int ms) {
    if (ms <= 0) return '';
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    final h = d.hour.toString().padLeft(2, '0');
    final m = d.minute.toString().padLeft(2, '0');
    return '$h:$m';
  }

  @override
  Widget build(BuildContext context) {
    final isAr = _isAr;
    final entry = widget.entry;
    final qr = _qr;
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
                        '${isAr ? entry.courseTitleAr : entry.courseTitleFr} — ${entry.roomLabel}',
                        style: const TextStyle(
                            color: AppColors.muted, fontSize: 14),
                      ),
                    ],
                  ),
                ),
                if (_session != null)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                    decoration: BoxDecoration(
                      color: AppColors.lime,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      isAr ? 'الحصة مفتوحة' : 'Séance ouverte',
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
            if (_session == null)
              Container(
                padding: const EdgeInsets.all(32),
                decoration: cardDecoration(),
                child: _error != null
                    ? Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(_error!, textAlign: TextAlign.center),
                          const SizedBox(height: 12),
                          FilledButton(
                            onPressed: () {
                              setState(() => _error = null);
                              _openSession();
                            },
                            child: Text(isAr ? 'حاول مرة أخرى' : 'Réessayer'),
                          ),
                        ],
                      )
                    : const Center(child: CircularProgressIndicator()),
              )
            else ...[
              Container(
                padding: const EdgeInsets.fromLTRB(24, 28, 24, 24),
                decoration: cardDecoration(),
                child: Column(
                  children: [
                    if (qr != null)
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(24),
                          border: Border.all(color: const Color(0xFFE8DFC8)),
                        ),
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            QrImageView(
                              data: qr.token,
                              version: QrVersions.auto,
                              size: 240,
                              errorCorrectionLevel: QrErrorCorrectLevel.Q,
                              eyeStyle: const QrEyeStyle(
                                eyeShape: QrEyeShape.square,
                                color: AppColors.teal,
                              ),
                              dataModuleStyle: const QrDataModuleStyle(
                                dataModuleShape: QrDataModuleShape.square,
                                color: AppColors.ink,
                              ),
                            ),
                            Container(
                              width: 46,
                              height: 46,
                              decoration: BoxDecoration(
                                color: AppColors.pink,
                                borderRadius: BorderRadius.circular(13),
                                border:
                                    Border.all(color: Colors.white, width: 3),
                              ),
                              child: const Icon(
                                Icons.keyboard_arrow_up,
                                color: Colors.white,
                                size: 30,
                              ),
                            ),
                          ],
                        ),
                      ),
                    if (qr != null) ...[
                      const SizedBox(height: 16),
                      Text(
                        qr.code,
                        textDirection: TextDirection.ltr,
                        style: TextStyle(
                          color: textColor,
                          fontSize: 17,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 2,
                        ),
                      ),
                    ],
                    const SizedBox(height: 14),
                    Text(
                      '${_secondsLeft}s',
                      textDirection: TextDirection.ltr,
                      style: TextStyle(
                        color: textColor,
                        fontSize: 36,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 12),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(999),
                      child: LinearProgressIndicator(
                        value: _secondsLeft / 60,
                        minHeight: 7,
                        backgroundColor: isDark
                            ? const Color(0xFF3A3542)
                            : const Color(0xFFDCE9F2),
                        valueColor:
                            const AlwaysStoppedAnimation<Color>(AppColors.lime),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      isAr
                          ? 'الطلبة يمسحون هذا الرمز. يتبدل كل 60 ثانية.'
                          : 'Les étudiants scannent ce code. Il se renouvelle toutes les 60 secondes.',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                          color: AppColors.muted, fontSize: 14, height: 1.4),
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: 10),
                      Text(_error!, style: const TextStyle(color: Colors.red)),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 20),
              Text(
                isAr
                    ? 'الحاضرون (${_present.length})'
                    : 'Présents (${_present.length})',
                style: TextStyle(
                  color: textColor,
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 12),
              if (_present.isEmpty)
                Text(
                  isAr
                      ? 'لم يمسح أي طالب بعد.'
                      : 'Aucun étudiant n’a encore scanné.',
                  style: const TextStyle(color: AppColors.muted),
                )
              else
                for (final p in _present)
                  Container(
                    margin: const EdgeInsets.only(bottom: 12),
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
                            color: isDark
                                ? AppColors.lime
                                : const Color(0xFFE7F6C9),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: const Icon(Icons.check,
                              color: AppColors.ink, size: 26),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                p.studentFullNameFr,
                                style: TextStyle(
                                  color: textColor,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 15,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                [
                                  if (p.studentCode != null &&
                                      p.studentCode!.isNotEmpty)
                                    p.studentCode!,
                                  if (_timeLabel(p.scannedAtMs).isNotEmpty)
                                    _timeLabel(p.scannedAtMs),
                                ].join(' · '),
                                style: const TextStyle(
                                    color: AppColors.muted, fontSize: 13),
                              ),
                            ],
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 7),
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
                  ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                height: 56,
                child: FilledButton(
                  onPressed: _closing ? null : _closeSession,
                  style: FilledButton.styleFrom(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(18),
                    ),
                  ),
                  child: Text(
                    isAr ? 'إنهاء الحصة' : 'Terminer la séance',
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.bold),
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
