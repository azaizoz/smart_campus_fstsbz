import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'calculator_engine.dart';

/// Casio-style scientific calculator, old Mon Campus design (v1.3.1).
/// SHIFT secondary functions, fraction, Ans, ENG, replay arrows,
/// AC/DEL/EXE, DEG/RAD. Fully offline, zero new packages.
class CalculatorScreen extends StatefulWidget {
  const CalculatorScreen({super.key});
  @override
  State<CalculatorScreen> createState() => _CalculatorScreenState();
}

class _Key {
  const _Key(this.label, this.insert,
      {this.shiftLabel, this.shiftInsert, this.kind = 'num'});
  final String label;
  final String insert;
  final String? shiftLabel;
  final String? shiftInsert;
  final String kind; // num | fn | op | ac | exe | shift | alpha
}

class _CalculatorScreenState extends State<CalculatorScreen> {
  String _expr = '';
  bool _degrees = true;
  bool _shift = false;
  bool _alpha = false;
  bool _eng = false;
  bool _justEquals = false;
  double _ans = 0;
  List<Map<String, Object>> _history = [];
  int _replay = -1;

  String get _uid => FirebaseAuth.instance.currentUser?.uid ?? 'guest';
  String get _histKey => 'calculator_history_$_uid';

  @override
  void initState() {
    super.initState();
    _loadHistory();
  }

  Future<void> _loadHistory() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_histKey);
    if (raw == null || !mounted) return;
    try {
      final list = (jsonDecode(raw) as List)
          .map((e) => Map<String, Object>.from(e as Map))
          .toList();
      setState(() => _history = list);
    } catch (_) {}
  }

  Future<void> _saveHistory() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_histKey, jsonEncode(_history));
  }

  CalcResult get _live =>
      CalculatorEngine(degrees: _degrees, ans: _ans).evaluate(_expr);

  bool get _arabic => Localizations.localeOf(context).languageCode == 'ar';

  void _insert(String text) {
    setState(() {
      if (_justEquals) {
        final continues = '+-×÷^%²!'.contains(text);
        _expr = continues ? 'Ans$text' : text;
        _justEquals = false;
      } else {
        // Replace trailing binary operator (except unary minus).
        if ('×÷^+'.contains(text) &&
            _expr.isNotEmpty &&
            '+-×÷^'.contains(_expr[_expr.length - 1])) {
          _expr = _expr.substring(0, _expr.length - 1) + text;
        } else {
          _expr += text;
        }
      }
      _shift = false;
      _alpha = false;
      _replay = -1;
    });
  }

  void _del() {
    setState(() {
      _justEquals = false;
      for (final tok in ['asin(', 'acos(', 'atan(', 'sin(', 'cos(', 'tan(', 'ln(', 'log(', '√(', '∛(', 'Ans']) {
        if (_expr.endsWith(tok)) {
          _expr = _expr.substring(0, _expr.length - tok.length);
          return;
        }
      }
      if (_expr.isNotEmpty) _expr = _expr.substring(0, _expr.length - 1);
    });
  }

  void _equals() {
    final r = _live;
    if (!r.isOk || _expr.isEmpty) return;
    setState(() {
      _ans = r.value!;
      _history.insert(0, {'expr': _expr, 'value': r.value!});
      if (_history.length > 50) _history = _history.sublist(0, 50);
      _justEquals = true;
      _replay = -1;
    });
    _saveHistory();
  }

  void _replayMove(int dir) {
    if (_history.isEmpty) return;
    setState(() {
      _replay = (_replay + dir).clamp(0, _history.length - 1);
      _expr = _history[_replay]['expr'] as String;
      _justEquals = false;
    });
  }

  void _showHistory() {
    final dark = Theme.of(context).brightness == Brightness.dark;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: dark ? const Color(0xFF262231) : const Color(0xFFFFFDF7),
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 22),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
                width: 52, height: 5,
                decoration: BoxDecoration(
                    color: Colors.grey, borderRadius: BorderRadius.circular(99))),
            Row(children: [
              Text(_arabic ? 'الـ Historique' : 'Historique',
                  style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
              const Spacer(),
              if (_history.isNotEmpty)
                TextButton.icon(
                  onPressed: () {
                    setState(() => _history = []);
                    _saveHistory();
                    Navigator.pop(ctx);
                  },
                  icon: const Icon(Icons.delete_outline, color: Color(0xFFE85A9E)),
                  label: Text(_arabic ? 'امسح الكل' : 'Tout effacer',
                      style: const TextStyle(color: Color(0xFFE85A9E))),
                ),
            ]),
            if (_history.isEmpty)
              Padding(
                padding: const EdgeInsets.all(24),
                child: Text(_arabic
                    ? 'الـ Historique فارغ توا. احسب عملية واضغط EXE باش تتسجّل هنا.'
                    : 'Historique vide. Calcule puis appuie sur EXE.'),
              )
            else
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: _history.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (_, idx) {
                    final h = _history[idx];
                    final v = (h['value'] as num).toDouble();
                    return ListTile(
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                          side: BorderSide(
                              color: dark ? const Color(0xFFFFF4E0) : const Color(0xFF16141A),
                              width: 2)),
                      title: Text(h['expr'] as String,
                          textDirection: TextDirection.ltr,
                          textAlign: TextAlign.right),
                      subtitle: Text('= ${CalculatorEngine.format(v, eng: _eng)}',
                          textDirection: TextDirection.ltr,
                          textAlign: TextAlign.right,
                          style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w900,
                              color: dark ? const Color(0xFF5FC3EA) : const Color(0xFF1974A0))),
                      onTap: () {
                        setState(() {
                          _expr = CalculatorEngine.plainValue(v);
                          _justEquals = false;
                        });
                        Navigator.pop(ctx);
                      },
                    );
                  },
                ),
              ),
          ]),
        ),
      ),
    );
  }

  List<List<_Key>> get _rows => [
        [
          const _Key('SHIFT', '', kind: 'shift'),
          const _Key('ALPHA', '', kind: 'alpha'),
          const _Key('◀', '', kind: 'replayL'),
          const _Key('▶', '', kind: 'replayR'),
          _Key(_degrees ? 'DEG' : 'RAD', '', kind: 'deg'),
        ],
        const [
          _Key('a⁄b', '⁄', shiftLabel: 'd/c', shiftInsert: '⁄', kind: 'fn'),
          _Key('√', '√(', shiftLabel: '∛', shiftInsert: '∛(', kind: 'fn'),
          _Key('x²', '²', shiftLabel: 'x³', shiftInsert: '³', kind: 'fn'),
          _Key('x^y', '^', shiftLabel: 'x√y', shiftInsert: '^(1÷', kind: 'fn'),
          _Key('log', 'log(', shiftLabel: '10^x', shiftInsert: '10^(', kind: 'fn'),
        ],
        const [
          _Key('ln', 'ln(', shiftLabel: 'e^x', shiftInsert: 'e^(', kind: 'fn'),
          _Key('sin', 'sin(', shiftLabel: 'sin⁻¹', shiftInsert: 'asin(', kind: 'fn'),
          _Key('cos', 'cos(', shiftLabel: 'cos⁻¹', shiftInsert: 'acos(', kind: 'fn'),
          _Key('tan', 'tan(', shiftLabel: 'tan⁻¹', shiftInsert: 'atan(', kind: 'fn'),
          _Key('°\'"', '°', shiftLabel: 'ENG', shiftInsert: '', kind: 'eng'),
        ],
        const [
          _Key('(', '(', shiftLabel: 'π', shiftInsert: 'π', kind: 'op'),
          _Key(')', ')', shiftLabel: 'e', shiftInsert: 'e', kind: 'op'),
          _Key('x⁻¹', '^(-1)', shiftLabel: 'x!', shiftInsert: '!', kind: 'fn'),
          _Key('DEL', '', kind: 'del'),
          _Key('AC', '', kind: 'ac'),
        ],
        const [
          _Key('7', '7'), _Key('8', '8'), _Key('9', '9'),
          _Key('×', '×', kind: 'op'), _Key('÷', '÷', kind: 'op'),
        ],
        const [
          _Key('4', '4'), _Key('5', '5'), _Key('6', '6'),
          _Key('+', '+', kind: 'op'), _Key('−', '-', kind: 'op'),
        ],
        const [
          _Key('1', '1'), _Key('2', '2'), _Key('3', '3'),
          _Key('%', '%', kind: 'op'), _Key('Ans', 'Ans', kind: 'op'),
        ],
        const [
          _Key('0', '0'), _Key('.', '.'), _Key('EXP', 'E', kind: 'op'),
          _Key('(−)', '-', kind: 'op'), _Key('EXE', '', kind: 'exe'),
        ],
      ];

  void _press(_Key k) {
    switch (k.kind) {
      case 'shift': setState(() { _shift = !_shift; _alpha = false; }); return;
      case 'alpha': setState(() { _alpha = !_alpha; _shift = false; }); return;
      case 'deg': setState(() => _degrees = !_degrees); return;
      case 'replayL': _replayMove(1); return;
      case 'replayR': _replayMove(-1); return;
      case 'del': _del(); return;
      case 'ac': setState(() { _expr = ''; _justEquals = false; _shift = false; }); return;
      case 'exe': _equals(); return;
      case 'eng':
        if (_shift) { setState(() { _eng = !_eng; _shift = false; }); }
        else _insert(k.insert);
        return;
      default:
        _insert(_shift && k.shiftInsert != null ? k.shiftInsert! : k.insert);
    }
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    const cream = Color(0xFFFFF4E0);
    const ink = Color(0xFF16141A);
    const teal = Color(0xFF1974A0);
    const lime = Color(0xFFC6F432);
    const yellow = Color(0xFFFFD23F);
    const pink = Color(0xFFE85A9E);
    final bg = dark ? ink : cream;
    final card = dark ? const Color(0xFF262231) : const Color(0xFFFFFDF7);
    final fg = dark ? cream : ink;
    final live = _live;

    Color keyBg(_Key k) {
      switch (k.kind) {
        case 'ac': return pink;
        case 'exe': return lime;
        case 'shift': return _shift ? yellow : (dark ? const Color(0xFF4A3D10) : const Color(0xFFFFF0BF));
        case 'alpha': return _alpha ? pink : (dark ? const Color(0xFF47253A) : const Color(0xFFF9DCEB));
        case 'fn': return dark ? const Color(0xFF17394A) : const Color(0xFFDCEFF6);
        case 'op': case 'del': case 'eng':
          return dark ? const Color(0xFF4A3D10) : const Color(0xFFFFF0BF);
        case 'deg': case 'replayL': case 'replayR': return teal;
        default: return card;
      }
    }

    Color keyFg(_Key k) =>
        (k.kind == 'deg' || k.kind == 'replayL' || k.kind == 'replayR')
            ? Colors.white
            : (k.kind == 'ac' || k.kind == 'exe' ? ink : fg);

    return Scaffold(
      backgroundColor: bg,
      body: SafeArea(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
            child: Row(children: [
              IconButton(
                onPressed: () => Navigator.maybePop(context),
                icon: Icon(Icons.arrow_back, color: fg),
                style: IconButton.styleFrom(
                    backgroundColor: card,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(13),
                        side: BorderSide(color: fg, width: 2))),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(_arabic ? 'Calculatrice' : 'Calculatrice',
                      style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: fg)),
                  Text(_arabic ? 'علمية · offline' : 'Scientifique · offline',
                      style: TextStyle(color: dark ? const Color(0xFFB9B1C9) : const Color(0xFF6B6478))),
                ]),
              ),
              FilledButton.icon(
                onPressed: _showHistory,
                style: FilledButton.styleFrom(
                    backgroundColor: yellow, foregroundColor: ink,
                    side: const BorderSide(color: ink, width: 2),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999))),
                icon: const Icon(Icons.history, size: 18),
                label: Text('Historique ${_history.length}'),
              ),
            ]),
          ),
          Container(
            margin: const EdgeInsets.fromLTRB(16, 14, 16, 6),
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 13),
            constraints: const BoxConstraints(minHeight: 118),
            decoration: BoxDecoration(
              color: dark ? const Color(0xFF100E14) : card,
              border: Border.all(color: fg, width: 2.5),
              borderRadius: BorderRadius.circular(24),
              boxShadow: [BoxShadow(color: dark ? Colors.black : ink, offset: const Offset(4, 4))],
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Chip(
                  label: Text(_degrees ? 'DEG' : 'RAD',
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
                  backgroundColor: teal,
                  side: const BorderSide(color: ink, width: 2),
                  visualDensity: VisualDensity.compact,
                ),
                if (_shift)
                  const Padding(
                    padding: EdgeInsets.only(left: 6),
                    child: Chip(label: Text('SHIFT'), backgroundColor: yellow,
                        visualDensity: VisualDensity.compact),
                  ),
                if (_alpha)
                  const Padding(
                    padding: EdgeInsets.only(left: 6),
                    child: Chip(label: Text('ALPHA'), backgroundColor: pink,
                        visualDensity: VisualDensity.compact),
                  ),
                const Spacer(),
                Container(width: 8, height: 8,
                    decoration: const BoxDecoration(color: lime, shape: BoxShape.circle)),
                const SizedBox(width: 5),
                Text('offline', style: TextStyle(color: fg.withValues(alpha: .7))),
              ]),
              const SizedBox(height: 8),
              Text(
                _expr.isEmpty ? (_arabic ? 'اكتب عملية…' : 'Écris une opération…') : _expr,
                textDirection: _expr.isEmpty ? null : TextDirection.ltr,
                textAlign: TextAlign.right,
                style: TextStyle(
                    fontSize: 28, fontWeight: FontWeight.w700,
                    color: _expr.isEmpty ? fg.withValues(alpha: .5) : fg),
              ),
              Text(
                _expr.isEmpty
                    ? ''
                    : live.isOk
                        ? '= ${CalculatorEngine.format(live.value!, eng: _eng)}'
                        : CalculatorEngine.errorText(live.error!, arabic: _arabic),
                textDirection: TextDirection.ltr,
                textAlign: TextAlign.right,
                style: TextStyle(
                    fontSize: 20, fontWeight: FontWeight.w800,
                    color: live.isOk
                        ? (dark ? const Color(0xFF5FC3EA) : teal)
                        : pink),
              ),
            ]),
          ),
          Expanded(
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
                child: Column(
                  children: _rows.map((row) => Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Row(
                        children: row.map((k) => Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: Material(
                              color: keyBg(k),
                              borderRadius: BorderRadius.circular(16),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(16),
                                onTap: () => _press(k),
                                child: Container(
                                  decoration: BoxDecoration(
                                    border: Border.all(color: fg, width: 2),
                                    borderRadius: BorderRadius.circular(16),
                                  ),
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      if (k.shiftLabel != null)
                                        Text(k.shiftLabel!,
                                            style: TextStyle(
                                                fontSize: 10,
                                                fontWeight: FontWeight.w800,
                                                color: _shift ? pink : const Color(0xFFB45309))),
                                      Text(
                                        _shift && k.shiftLabel != null && k.kind == 'fn'
                                            ? k.shiftLabel!
                                            : k.label,
                                        style: TextStyle(
                                            fontSize: k.kind == 'fn' ? 16 : 19,
                                            fontWeight: FontWeight.w800,
                                            color: keyFg(k)),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        )).toList(),
                      ),
                    ),
                  )).toList(),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(
              _arabic
                  ? 'الـ Historique يتخزن في التليفون برك، مربوط بحسابك'
                  : 'Historique local, lié à ton compte',
              style: TextStyle(color: fg.withValues(alpha: .6), fontSize: 13),
            ),
          ),
        ]),
      ),
    );
  }
}
