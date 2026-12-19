import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../l10n/app_localizations.dart';
import 'auth_provider.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _forgotEmailController = TextEditingController();

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _forgotEmailController.dispose();
    super.dispose();
  }

  Future<void> _showForgotPasswordDialog(BuildContext context) async {
    final isAr = ref.read(localeProvider).languageCode == 'ar';
    _forgotEmailController.text = _emailController.text;
    var sending = false;
    var message = '';
    var isError = false;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: Text(isAr ? 'نسيت كلمة السر؟' : 'Mot de passe oublié ?'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    isAr
                        ? 'أدخل الإيميل متاعك، نبعثولك رابط باش تبدل كلمة السر.'
                        : "Entre ton e-mail, on t'envoie un lien pour changer ton mot de passe.",
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _forgotEmailController,
                    keyboardType: TextInputType.emailAddress,
                    textDirection: TextDirection.ltr,
                    decoration: InputDecoration(
                      labelText: isAr ? 'الإيميل' : 'E-mail',
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  if (message.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Text(
                      message,
                      style: TextStyle(
                        color: isError ? Colors.red.shade700 : Colors.green.shade700,
                      ),
                    ),
                  ],
                ],
              ),
              actions: [
                TextButton(
                  onPressed: sending ? null : () => Navigator.of(dialogContext).pop(),
                  child: Text(isAr ? 'تراجع' : 'Annuler'),
                ),
                FilledButton(
                  onPressed: sending
                      ? null
                      : () async {
                          final email = _forgotEmailController.text.trim();
                          if (email.isEmpty || !email.contains('@')) {
                            setDialogState(() {
                              message = isAr ? 'أدخل إيميل صحيح' : 'Entre un e-mail valide';
                              isError = true;
                            });
                            return;
                          }
                          setDialogState(() {
                            sending = true;
                            message = '';
                          });
                          final err = await ref
                              .read(authProvider.notifier)
                              .sendPasswordReset(email);
                          if (!dialogContext.mounted) return;
                          setDialogState(() {
                            sending = false;
                            if (err == null) {
                              isError = false;
                              message = isAr
                                  ? 'بعثنا الرابط — ثبّت الإيميل متاعك'
                                  : 'Lien envoyé — vérifie ton e-mail';
                            } else if (err == 'invalid-email') {
                              isError = true;
                              message = isAr ? 'الإيميل موش صحيح' : 'E-mail invalide';
                            } else if (err == 'user-not-found') {
                              isError = true;
                              message = isAr
                                  ? 'ما فماش حساب بهذا الإيميل'
                                  : 'Aucun compte avec cet e-mail';
                            } else {
                              isError = true;
                              message = isAr
                                  ? 'صار خطأ — عاود المحاولة'
                                  : 'Une erreur est survenue — réessaie';
                            }
                          });
                        },
                  child: sending
                      ? const SizedBox(
                          height: 18,
                          width: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(isAr ? 'إرسال الرابط' : 'Envoyer le lien'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final authState = ref.watch(authProvider);
    final currentLocale = ref.watch(localeProvider);
    final isAr = currentLocale.languageCode == 'ar';

    String? errorMessage;
    if (authState.errorKey == 'studentOnlyError') {
      errorMessage = l10n.studentOnlyError;
    } else if (authState.errorKey == 'invalidCredentials') {
      errorMessage = l10n.invalidCredentials;
    }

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
                Center(
                  child: Image.asset(
                    'assets/logo-mark.png',
                    height: 120,
                cacheHeight: 360,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  l10n.appTitle,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
                const SizedBox(height: 4),
                Text(
                  l10n.campusSubtitle,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 24),
                if (errorMessage != null)
                  Container(
                    padding: const EdgeInsets.all(12),
                    margin: const EdgeInsets.only(bottom: 16),
                    decoration: BoxDecoration(
                      color: Colors.red.shade50,
                      border: Border.all(color: Colors.red.shade200),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      errorMessage,
                      style: TextStyle(color: Colors.red.shade800),
                    ),
                  ),
                TextField(
                  controller: _emailController,
                  keyboardType: TextInputType.emailAddress,
                  textDirection: TextDirection.ltr,
                  decoration: InputDecoration(
                    labelText: l10n.emailLabel,
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _passwordController,
                  obscureText: true,
                  textDirection: TextDirection.ltr,
                  decoration: InputDecoration(
                    labelText: l10n.passwordLabel,
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 20),
                FilledButton(
                  onPressed: authState.loading
                      ? null
                      : () => ref.read(authProvider.notifier).signIn(
                            _emailController.text,
                            _passwordController.text,
                          ),
                  child: authState.loading
                      ? const SizedBox(
                          height: 18,
                          width: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(l10n.signIn),
                ),
                const SizedBox(height: 8),
                TextButton(
                  onPressed: () => _showForgotPasswordDialog(context),
                  child: Text(isAr ? 'نسيت كلمة السر؟' : 'Mot de passe oublié ?'),
                ),
                TextButton(
                  onPressed: () => context.go('/register'),
                  child: Text(isAr ? 'ما عندكش حساب؟ أنشئ حساب' : "Pas de compte ? Créer un compte"),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
