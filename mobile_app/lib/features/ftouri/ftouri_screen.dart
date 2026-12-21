import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../auth/auth_provider.dart';
import '../../core/widgets/app_animations.dart';
import 'ftouri_provider.dart';

class FtouriScreen extends ConsumerStatefulWidget {
  const FtouriScreen({super.key});

  @override
  ConsumerState<FtouriScreen> createState() => _FtouriScreenState();
}

class _FtouriScreenState extends ConsumerState<FtouriScreen> {
  final _toController = TextEditingController();
  final _qtyController = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _toController.dispose();
    _qtyController.dispose();
    super.dispose();
  }

  void _snack(String msg) {
    showAppToast(context, msg);
  }

  String _typeLabel(String type, bool isAr) {
    switch (type) {
      case 'purchase':
        return isAr ? 'شراء' : 'Achat';
      case 'gift':
        return isAr ? 'إهداء' : 'Don';
      case 'use':
        return isAr ? 'استعمال' : 'Utilisation';
      case 'validate':
        return isAr ? 'تفاليد' : 'Validation';
      default:
        return type;
    }
  }

  Future<void> _useTicket(bool isAr) async {
    setState(() => _busy = true);
    final code = await ref.read(ftouriProvider.notifier).useTicket();
    if (!mounted) return;
    setState(() => _busy = false);
    if (code == null) {
      _snack(isAr ? 'ما عندكش تذاكر كافية' : 'Solde insuffisant');
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(isAr ? 'كود التذكرة' : 'Code du ticket'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              code,
              style: const TextStyle(
                  fontSize: 28, fontWeight: FontWeight.bold, letterSpacing: 2),
              textDirection: TextDirection.ltr,
            ),
            const SizedBox(height: 12),
            Text(isAr
                ? 'وري الكود هذا للمطعم. تذكرة واحدة = وجبة واحدة.'
                : 'Montrez ce code à la cantine. 1 ticket = 1 repas.'),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(isAr ? 'حسنا' : 'OK'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(ftouriProvider);
    final isAr = ref.watch(localeProvider).languageCode == 'ar';

    return Scaffold(
      appBar: AppBar(
        title:
            Text(isAr ? 'Ftouri — تذاكر المطعم' : 'Ftouri — Tickets cantine'),
      ),
      body: RefreshIndicator(
        onRefresh: () => ref.read(ftouriProvider.notifier).loadAll(),
        child: Builder(
          builder: (context) {
            if (state.loading &&
                state.transactions.isEmpty &&
                state.balance == 0) {
              return const Center(child: CircularProgressIndicator());
            }
            return ListView(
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
                              ref.read(ftouriProvider.notifier).loadAll(),
                          child: Text(isAr ? 'إعادة المحاولة' : 'Réessayer'),
                        ),
                      ],
                    ),
                  ),
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.orange.shade50,
                    border: Border.all(color: Colors.orange.shade200),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        isAr ? 'رصيدي' : 'Mon solde',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      Text(
                        '${state.balance} 🎟️',
                        style: const TextStyle(
                            fontSize: 26,
                            fontWeight: FontWeight.bold,
                            color: Colors.deepOrange),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  isAr
                      ? '5 تذاكر = ${state.pricePer5} DT — الدفع كاش عند البائع'
                      : '5 tickets = ${state.pricePer5} DT — paiement en espèces',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 16),
                Text(isAr ? 'شراء تذاكر' : 'Acheter des tickets',
                    style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 8),
                Row(
                  children: [5, 10, 20].map((pack) {
                    final price = (pack ~/ 5) * state.pricePer5;
                    return Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: FilledButton(
                          onPressed: _busy
                              ? null
                              : () async {
                                  setState(() => _busy = true);
                                  final err = await ref
                                      .read(ftouriProvider.notifier)
                                      .purchase(pack);
                                  if (!mounted) return;
                                  setState(() => _busy = false);
                                  _snack(err ??
                                      (isAr
                                          ? 'تم الشراء — ادفع كاش عند البائع'
                                          : 'Acheté — payez en espèces'));
                                },
                          child: Text('$pack 🎟️\n$price DT',
                              textAlign: TextAlign.center),
                        ),
                      ),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: _busy || state.balance < 1
                      ? null
                      : () => _useTicket(isAr),
                  icon: const Icon(Icons.restaurant),
                  label: Text(isAr
                      ? 'استعمل تذكرة (وجبة)'
                      : 'Utiliser un ticket (repas)'),
                ),
                const SizedBox(height: 24),
                Text(isAr ? 'إهداء تذاكر لصديق' : 'Offrir des tickets',
                    style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 8),
                TextField(
                  controller: _toController,
                  decoration: InputDecoration(
                    labelText:
                        isAr ? 'إيميل أو كود الطالب' : 'Email ou code étudiant',
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _qtyController,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: isAr ? 'العدد' : 'Quantité',
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 8),
                OutlinedButton(
                  onPressed: _busy
                      ? null
                      : () async {
                          final to = _toController.text.trim();
                          final qty =
                              int.tryParse(_qtyController.text.trim()) ?? 0;
                          if (to.isEmpty || qty <= 0) {
                            _snack(isAr
                                ? 'اكتب الإيميل والعدد'
                                : 'Écris l’email et la quantité');
                            return;
                          }
                          setState(() => _busy = true);
                          final err = await ref
                              .read(ftouriProvider.notifier)
                              .gift(to, qty);
                          if (!mounted) return;
                          setState(() => _busy = false);
                          if (err == null) {
                            _toController.clear();
                            _qtyController.clear();
                            _snack(isAr ? 'تم الإهداء' : 'Tickets offerts');
                          } else {
                            _snack(err);
                          }
                        },
                  child: Text(isAr ? 'أهدي' : 'Offrir'),
                ),
                const SizedBox(height: 24),
                Text(isAr ? 'السجل' : 'Historique',
                    style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 8),
                if (state.transactions.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 24),
                    child: Center(
                      child: Text(
                          isAr ? 'لا توجد عمليات بعد' : 'Aucune transaction'),
                    ),
                  ),
                ...state.transactions.map((tx) {
                  return Card(
                    margin: const EdgeInsets.only(bottom: 8),
                    child: ListTile(
                      title: Text(_typeLabel(tx.type, isAr)),
                      subtitle: Text(
                        [
                          if (tx.fromName != null) tx.fromName!,
                          if (tx.toName != null) '→ ${tx.toName!}',
                          if (tx.code != null) '· ${tx.code!}',
                        ].join(' '),
                      ),
                      trailing: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                              '${tx.quantity} 🎟️${tx.amountDt != null ? ' · ${tx.amountDt} DT' : ''}'),
                          if (tx.createdAt != null)
                            Text(
                              tx.createdAt!.length >= 16
                                  ? tx.createdAt!
                                      .substring(0, 16)
                                      .replaceAll('T', ' ')
                                  : tx.createdAt!,
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                        ],
                      ),
                    ),
                  );
                }),
              ],
            );
          },
        ),
      ),
    );
  }
}
