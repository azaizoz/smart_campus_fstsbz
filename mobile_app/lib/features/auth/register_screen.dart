import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/services/api_client.dart';
import 'auth_provider.dart';

/// Student self-registration — Hackathon PDF p5/p7/p9.
/// NO admin approval, NO Gemini, NO face, NO photo upload in v1.
/// POST /api/auth/register (PUBLIC) — 201 then signIn with same credentials.
class _Department {
  final String id;
  final String code;
  final String nameFr;
  final String nameAr;
  const _Department(
      {required this.id,
      required this.code,
      required this.nameFr,
      required this.nameAr});
}

class _Group {
  final String id;
  final String departmentId;
  final String code;
  const _Group(
      {required this.id, required this.departmentId, required this.code});
}

/// TEMPORARY fallback — the 9 seeded groups, used only when
/// GET /auth/reference is unavailable (404/401). Delete once the
/// backend public reference endpoint lands.
const _fallbackDepartments = [
  _Department(
      id: 'dept-math-info',
      code: 'MI',
      nameFr: 'Mathématiques et Informatique',
      nameAr: 'الرياضيات والإعلامية'),
];
const _fallbackGroups = [
  _Group(id: 'grp-si1-g1', departmentId: 'dept-math-info', code: 'SI1-Gr1'),
  _Group(id: 'grp-si1-g2', departmentId: 'dept-math-info', code: 'SI1-Gr2'),
  _Group(id: 'grp-si1-g3', departmentId: 'dept-math-info', code: 'SI1-Gr3'),
  _Group(id: 'grp-si1-g4', departmentId: 'dept-math-info', code: 'SI1-Gr4'),
  _Group(id: 'grp-si1-g5', departmentId: 'dept-math-info', code: 'SI1-Gr5'),
  _Group(id: 'grp-tic1-g1', departmentId: 'dept-math-info', code: 'TIC1-Gr1'),
  _Group(id: 'grp-tic1-g2', departmentId: 'dept-math-info', code: 'TIC1-Gr2'),
  _Group(id: 'grp-tic1-g3', departmentId: 'dept-math-info', code: 'TIC1-Gr3'),
  _Group(id: 'grp-tic2-g1', departmentId: 'dept-math-info', code: 'TIC2-Gr1'),
];

class RegisterScreen extends ConsumerStatefulWidget {
  const RegisterScreen({super.key});

  @override
  ConsumerState<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends ConsumerState<RegisterScreen> {
  final _firstNameController = TextEditingController();
  final _lastNameController = TextEditingController();
  final _fullNameArController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmController = TextEditingController();
  final _studentCodeController = TextEditingController();
  final _websiteController = TextEditingController(); // honeypot, invisible
  final DateTime _openedAt = DateTime.now();

  List<_Department> _departments = [];
  List<_Group> _groups = [];
  String? _departmentId;
  String? _groupId;
  bool _refLoading = true;
  bool _obscurePassword = true;
  bool _obscureConfirm = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    Future.microtask(_loadReference);
  }

  @override
  void dispose() {
    _firstNameController.dispose();
    _lastNameController.dispose();
    _fullNameArController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _confirmController.dispose();
    _studentCodeController.dispose();
    _websiteController.dispose();
    super.dispose();
  }

  Future<void> _loadReference() async {
    try {
      final api = ref.read(apiClientProvider);
      final data = await api.publicGetJson('/auth/reference');
      final departments = (data['departments'] as List<dynamic>? ?? [])
          .map((d) => d as Map<String, dynamic>)
          .map((d) => _Department(
                id: d['id'] as String,
                code: d['code'] as String? ?? '',
                nameFr: d['nameFr'] as String? ?? '',
                nameAr: d['nameAr'] as String? ?? '',
              ))
          .toList();
      final groups = (data['groups'] as List<dynamic>? ?? [])
          .map((g) => g as Map<String, dynamic>)
          .map((g) => _Group(
                id: g['id'] as String,
                departmentId: g['departmentId'] as String? ?? '',
                code: g['code'] as String? ?? '',
              ))
          .toList();
      if (!mounted || departments.isEmpty || groups.isEmpty) {
        _useFallback();
        return;
      }
      setState(() {
        _departments = departments;
        _groups = groups;
        _departmentId = departments.first.id;
        _groupId = _firstGroupFor(departments.first.id)?.id;
        _refLoading = false;
      });
    } catch (_) {
      if (mounted) _useFallback();
    }
  }

  void _useFallback() {
    setState(() {
      _departments = _fallbackDepartments;
      _groups = _fallbackGroups;
      _departmentId = _fallbackDepartments.first.id;
      _groupId = _firstGroupFor(_fallbackDepartments.first.id)?.id;
      _refLoading = false;
    });
  }

  _Group? _firstGroupFor(String departmentId) {
    for (final g in _groups) {
      if (g.departmentId == departmentId) return g;
    }
    return _groups.isNotEmpty ? _groups.first : null;
  }

  List<_Group> get _groupsForDept =>
      _groups.where((g) => g.departmentId == _departmentId).toList();

  Future<void> _submit() async {
    final isAr = ref.read(localeProvider).languageCode == 'ar';
    final firstName = _firstNameController.text.trim();
    final lastName = _lastNameController.text.trim();
    final email = _emailController.text.trim();
    final password = _passwordController.text;
    final confirm = _confirmController.text;
    final studentCode = _studentCodeController.text.trim();
    final fullNameAr = _fullNameArController.text.trim();

    String? localError;
    if (firstName.length < 2 || lastName.length < 2) {
      localError = isAr ? 'اكتب الاسم واللقب' : 'Saisissez le prénom et le nom';
    } else if (!email.contains('@') || email.length < 5) {
      localError = isAr ? 'الإيميل غير صحيح' : 'Adresse e-mail invalide';
    } else if (password.length < 8) {
      localError = isAr
          ? 'كلمة السر لازم تكون 8 حروف على الأقل'
          : 'Le mot de passe doit contenir au moins 8 caractères';
    } else if (password != confirm) {
      localError = isAr
          ? 'كلمتا السر موش متطابقين'
          : 'Les mots de passe ne correspondent pas';
    } else if (studentCode.length < 2) {
      localError =
          isAr ? 'اكتب رقم التسجيل' : 'Saisissez le matricule étudiant';
    } else if (_departmentId == null || _groupId == null) {
      localError = isAr ? 'اختار القسم والفوج' : 'Choisissez le département et le groupe';
    }
    if (localError != null) {
      setState(() => _error = localError);
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final api = ref.read(apiClientProvider);
      final body = <String, dynamic>{
        'firstName': firstName,
        'lastName': lastName,
        'email': email.toLowerCase(),
        'password': password,
        'groupId': _groupId,
        'departmentId': _departmentId,
        'studentCode': studentCode,
        'website': _websiteController.text,
        'formElapsedMs': DateTime.now().difference(_openedAt).inMilliseconds,
      };
      if (fullNameAr.isNotEmpty) body['fullNameAr'] = fullNameAr;
      await api.publicPostJson('/auth/register', body);

      await ref.read(authProvider.notifier).signIn(email, password);
      if (!mounted) return;
      if (ref.read(authProvider).isAuthenticated) {
        context.go('/timetable');
      } else {
        context.go('/login');
      }
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = _registerErrorText(e, isAr);
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = isAr
            ? 'مشكلة في الاتصال بالسيرفر — عاود المحاولة'
            : 'Impossible de joindre le serveur — réessaie';
      });
    }
  }

  String _registerErrorText(ApiException e, bool isAr) {
    final msg = e.message.toLowerCase();
    if (e.statusCode == 409) {
      if (msg.contains('student_code') || msg.contains('matricule')) {
        return isAr
            ? 'رقم التسجيل هذا مستعمل من قبل'
            : 'Ce matricule est déjà utilisé';
      }
      return isAr
          ? 'الإيميل هذا عندو حساب من قبل — جرّب تدخل بيه'
          : 'Cet e-mail a déjà un compte — connectez-vous avec';
    }
    if (e.statusCode == 400) {
      if (msg.contains('invalid_group') || msg.contains('group')) {
        return isAr
            ? 'الفوج موش صحيح — عاود اختارو'
            : 'Groupe invalide — choisissez-en un autre';
      }
      return isAr
          ? 'المعلومات موش كاملة ولا غير صحيحة — ثبّت الحقول'
          : 'Informations incomplètes ou invalides — vérifiez les champs';
    }
    if (e.statusCode == 429) {
      return isAr
          ? 'برشا محاولات، استنى شوية وعاود'
          : 'Trop de demandes, réessaie dans quelques minutes';
    }
    if (msg.contains('disposable')) {
      return isAr ? 'استعمل إيميل دائم' : 'Utilise une adresse e-mail permanente';
    }
    if (msg.contains('weak_password')) {
      return isAr
          ? 'كلمة السر: 8 حروف على الأقل، فيهم حروف وأرقام'
          : 'Mot de passe : 8 caractères minimum, avec lettres et chiffres';
    }
    if (e.statusCode == 404) {
      return isAr
          ? 'التسجيل موش مفعّل بعد على السيرفر — عاود بعد ما يتعاود تشغيل الـ backend'
          : "L'inscription n'est pas encore activée sur le serveur";
    }
    return isAr
        ? 'صار خطأ (${e.statusCode}) — عاود المحاولة'
        : 'Une erreur est survenue (${e.statusCode}) — réessaie';
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authProvider);
    final currentLocale = ref.watch(localeProvider);
    final isAr = currentLocale.languageCode == 'ar';

    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        actions: [
          TextButton.icon(
            onPressed: () {
              final next = currentLocale.languageCode == 'fr' ? 'ar' : 'fr';
              ref.read(localeProvider.notifier).state = Locale(next);
            },
            icon: const Icon(Icons.language),
            label: Text(currentLocale.languageCode == 'fr' ? 'العربية' : 'FR'),
          ),
        ],
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
              Offstage(child: TextField(controller: _websiteController)),
                Center(
                  child: Image.asset(
                    'assets/logo-mark.png',
                    height: 120,
                cacheHeight: 360,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  isAr ? 'إنشاء حساب' : 'Créer un compte',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
                const SizedBox(height: 4),
                Text(
                  isAr
                      ? 'سجّل واختار الفوج متاعك'
                      : 'Inscris-toi et choisis ton groupe',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 24),
                if (_error != null)
                  Container(
                    padding: const EdgeInsets.all(12),
                    margin: const EdgeInsets.only(bottom: 16),
                    decoration: BoxDecoration(
                      color: Colors.red.shade50,
                      border: Border.all(color: Colors.red.shade200),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      _error!,
                      style: TextStyle(color: Colors.red.shade800),
                    ),
                  ),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _firstNameController,
                        textDirection: TextDirection.ltr,
                        decoration: InputDecoration(
                          labelText: isAr ? 'الاسم' : 'Prénom',
                          border: const OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextField(
                        controller: _lastNameController,
                        textDirection: TextDirection.ltr,
                        decoration: InputDecoration(
                          labelText: isAr ? 'اللقب' : 'Nom',
                          border: const OutlineInputBorder(),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _fullNameArController,
                  textDirection: TextDirection.rtl,
                  decoration: InputDecoration(
                    labelText: isAr
                        ? 'الاسم الكامل بالعربية (اختياري)'
                        : 'Nom complet en arabe (facultatif)',
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _emailController,
                  keyboardType: TextInputType.emailAddress,
                  textDirection: TextDirection.ltr,
                  decoration: InputDecoration(
                    labelText: isAr ? 'الإيميل' : 'E-mail',
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _passwordController,
                  obscureText: _obscurePassword,
                  textDirection: TextDirection.ltr,
                  decoration: InputDecoration(
                    labelText: isAr ? 'كلمة السر (8 حروف على الأقل)' : 'Mot de passe (8 caractères min.)',
                    border: const OutlineInputBorder(),
                    suffixIcon: IconButton(
                      onPressed: () => setState(
                          () => _obscurePassword = !_obscurePassword),
                      icon: Icon(_obscurePassword
                          ? Icons.visibility
                          : Icons.visibility_off),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _confirmController,
                  obscureText: _obscureConfirm,
                  textDirection: TextDirection.ltr,
                  decoration: InputDecoration(
                    labelText: isAr ? 'عاود كلمة السر' : 'Confirmer le mot de passe',
                    border: const OutlineInputBorder(),
                    suffixIcon: IconButton(
                      onPressed: () => setState(
                          () => _obscureConfirm = !_obscureConfirm),
                      icon: Icon(_obscureConfirm
                          ? Icons.visibility
                          : Icons.visibility_off),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _studentCodeController,
                  textDirection: TextDirection.ltr,
                  decoration: InputDecoration(
                    labelText: isAr ? 'رقم التسجيل' : 'Matricule étudiant',
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 14),
                if (_refLoading)
                  const Center(child: CircularProgressIndicator())
                else ...[
                  DropdownButtonFormField<String>(
                    initialValue: _departmentId,
                    decoration: InputDecoration(
                      labelText: isAr ? 'القسم' : 'Département',
                      border: const OutlineInputBorder(),
                    ),
                    items: _departments
                        .map((d) => DropdownMenuItem<String>(
                              value: d.id,
                              child: Text(
                                  '${d.code} — ${isAr ? d.nameAr : d.nameFr}'),
                            ))
                        .toList(),
                    onChanged: (next) {
                      if (next == null) return;
                      setState(() {
                        _departmentId = next;
                        _groupId = _firstGroupFor(next)?.id;
                      });
                    },
                  ),
                  const SizedBox(height: 14),
                  DropdownButtonFormField<String>(
                    initialValue: _groupId,
                    decoration: InputDecoration(
                      labelText: isAr ? 'الفوج' : 'Groupe',
                      border: const OutlineInputBorder(),
                    ),
                    items: _groupsForDept
                        .map((g) => DropdownMenuItem<String>(
                              value: g.id,
                              child: Text(g.code),
                            ))
                        .toList(),
                    onChanged: (next) => setState(() => _groupId = next),
                  ),
                ],
                const SizedBox(height: 20),
                FilledButton(
                  onPressed: _busy || authState.loading ? null : _submit,
                  child: _busy
                      ? const SizedBox(
                          height: 18,
                          width: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(isAr ? 'أنشئ حسابي' : 'Créer mon compte'),
                ),
                const SizedBox(height: 8),
                TextButton(
                  onPressed: () => context.go('/login'),
                  child: Text(isAr
                      ? 'عندك حساب؟ ادخل'
                      : 'Déjà un compte ? Se connecter'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
