import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'calculator_engine.dart';

/// Casio-style scientific calculator (COMP), old Mon Campus design.
/// SHIFT secondary functions, ALPHA variables A-F/X/Y/M with STO/RCL
/// and M+/M-, stacked fraction templates (incl. mixed), DMS °′″ input
/// and conversion, Ans, ENG, REPLAY cursor/history, SHIFT+AC = OFF,
/// AC = ON, DEG/RAD. Fully offline, zero new packages. History and
/// variables are local and scoped per account (uid).
class CalculatorScreen extends StatefulWidget {
  const CalculatorScreen({super.key});
  @override
  State<CalculatorScreen> createState() => _CalculatorScreenState();
}

class _Key {
  const _Key(this.label, this.insert,
      {this.shiftLabel, this.shiftInsert, this.alphaVar, this.kind = 'num'});
  final String label;
  final String insert;
  final String? shiftLabel;
  final String? shiftInsert;
  final String? alphaVar; // red ALPHA letter printed on the key
  final String kind;
}

class _CalculatorScreenState extends State<CalculatorScreen> {
  String _expr = '';
  int _cursor = 0;
  bool _degrees = true;
  bool _shift = false;
  bool _alpha = false;
  bool _eng = false;
  bool _showDms = false;
  bool _justEquals = false;
  String? _status;
  final CalculatorSession _session = CalculatorSession();
  List<Map<String, Object>> _history = [];
  int _replay = -1;

  String get _uid => FirebaseAuth.instance.currentUser?.uid ?? 'guest';
  String get _histKey => 'calculator_history_$_uid';
  String get _varsKey => 'calculator_vars_$_uid';
  bool get _arabic => Localizations.localeOf(context).languageCode == 'ar';
  bool get _isOn => _session.isOn;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      try {
        final raw = prefs.getString(_histKey);
        if (raw != null) {
          _history = (jsonDecode(raw) as List)
              .map((e) => Map<String, Object>.from(e as Map))
              .toList();
        }
      } catch (_) {}
      try {
        final raw = prefs.getString(_varsKey);
        if (raw != null) {
          final map = jsonDecode(raw) as Map;
          for (final n in CalculatorEngine.variableNames) {
            final v = map[n];
            if (v is num) _session.variables[n] = v.toDouble();
          }
          final a = map['Ans'];
          if (a is num) _session.ans = a.toDouble();
        }
      } catch (_) {}
    });
  }

  Future<void> _saveHistory() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_histKey, jsonEncode(_history));
  }

  Future<void> _saveVars() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        _varsKey, jsonEncode({..._session.variables, 'Ans': _session.ans}));
  }

  CalcResult get _live => CalculatorEngine(
          degrees: _degrees, ans: _session.ans, variables: _session.variables)
      .evaluate(_expr);

  double get _currentValue => _live.isOk ? _live.value! : _session.ans;

  void _insertAtCursor(String text) {
    _expr = _expr.substring(0, _cursor) + text + _expr.substring(_cursor);
    _cursor += text.length;
  }

  void _insert(String text) {
    setState(() {
      _status = null;
      _showDms = false;
      if (_justEquals) {
        final continues = '+-×÷^%²!'.contains(text);
        _expr = continues ? 'Ans$text' : text;
        _cursor = _expr.length;
        _justEquals = false;
      } else {
        if ('×÷^+'.contains(text) &&
            _cursor > 0 &&
            '+-×÷^'.contains(_expr[_cursor - 1])) {
          _expr =
              _expr.substring(0, _cursor - 1) + text + _expr.substring(_cursor);
        } else {
          _insertAtCursor(text);
        }
      }
      _shift = false;
      _alpha = false;
      _replay = -1;
    });
  }

  void _insertFraction({required bool mixed}) {
    setState(() {
      _status = null;
      _showDms = false;
      if (_justEquals) {
        _expr = '';
        _cursor = 0;
        _justEquals = false;
      }
      final template = mixed
          ? '${CalculatorEngine.mixedStart}${CalculatorEngine.fracStart}'
              '${CalculatorEngine.fracSep}${CalculatorEngine.fracEnd}'
          : '${CalculatorEngine.fracStart}${CalculatorEngine.fracSep}'
              '${CalculatorEngine.fracEnd}';
      final at = _cursor;
      _insertAtCursor(template);
      // Cursor starts in the first field (whole part / numerator).
      _cursor = at + 1;
      _shift = false;
      _alpha = false;
      _status = _arabic
          ? 'اكتب، وبعد EXE باش تنزل للـ dénominateur'
          : 'Écris, puis EXE pour passer au dénominateur';
    });
  }

  /// EXE / SHIFT+▶ inside a fraction template moves to the next field
  /// (whole -> numerator -> denominator -> out). Returns true if moved.
  bool _advanceField() {
    for (var i = _cursor; i < _expr.length; i++) {
      final c = _expr[i];
      if (c == CalculatorEngine.fracStart ||
          c == CalculatorEngine.fracSep ||
          c == CalculatorEngine.fracEnd) {
        setState(() {
          _cursor = i + 1;
          _shift = false;
          _status = c == CalculatorEngine.fracEnd
              ? null
              : (_arabic
                  ? 'EXE مرة أخرى باش تخرج من الكسر'
                  : 'EXE encore pour sortir de la fraction');
        });
        return true;
      }
      // A binary operator before any template marker: not in a field
      // that still needs advancing from the cursor position.
      if ('+-×÷^'.contains(c) && i > _cursor) return false;
    }
    return false;
  }

  void _del() {
    setState(() {
      _justEquals = false;
      _status = null;
      if (_cursor == 0) return;
      final before = _expr.substring(0, _cursor);
      for (final tok in [
        'asin(',
        'acos(',
        'atan(',
        'sin(',
        'cos(',
        'tan(',
        'ln(',
        'log(',
        '√(',
        '∛(',
        'Ans'
      ]) {
        if (before.endsWith(tok)) {
          _expr = before.substring(0, before.length - tok.length) +
              _expr.substring(_cursor);
          _cursor -= tok.length;
          return;
        }
      }
      _expr = before.substring(0, before.length - 1) + _expr.substring(_cursor);
      _cursor--;
    });
  }

  void _equals() {
    if (_advanceField()) return;
    final r = _live;
    if (!r.isOk || _expr.isEmpty) {
      if (_expr.isNotEmpty) {
        setState(() =>
            _status = CalculatorEngine.errorText(r.error!, arabic: _arabic));
      }
      return;
    }
    setState(() {
      _session.ans = r.value!;
      _history.insert(0, {'expr': _expr, 'value': r.value!});
      if (_history.length > 50) _history = _history.sublist(0, 50);
      _justEquals = true;
      _replay = -1;
      _status = null;
    });
    _saveHistory();
    _saveVars();
  }

  void _chooseVariable(String name) {
    final action = _session.chooseVariable(name, _currentValue);
    if (action == 'stored') {
      setState(() {
        _status = '$name = ${CalculatorEngine.format(_session.recall(name))}';
        _alpha = false;
        _shift = false;
      });
      _saveVars();
    } else if (action == 'recalled') {
      _insert(name);
    }
  }

  void _dmsKey() {
    if (_shift) {
      setState(() {
        _eng = !_eng;
        _shift = false;
        _status = _eng ? 'ENG' : null;
      });
      return;
    }
    if (_justEquals) {
      // °′″ after EXE converts the result decimal <-> DMS (Casio).
      setState(() {
        _showDms = !_showDms;
        _status = _showDms ? 'DMS °′″' : null;
      });
      return;
    }
    // Insert the next DMS symbol for the current number: ° then ′ then ″.
    final before = _expr.substring(0, _cursor);
    final cut = before.lastIndexOf(RegExp(r'[+\-×÷^(]'));
    final segment = cut < 0 ? before : before.substring(cut + 1);
    final symbol = segment.contains('″')
        ? ''
        : segment.contains('′')
            ? '″'
            : segment.contains('°')
                ? '′'
                : '°';
    if (symbol.isNotEmpty) _insert(symbol);
  }

  void _replayMove(int dir) {
    if (_history.isEmpty) return;
    setState(() {
      _replay = (_replay + dir).clamp(0, _history.length - 1);
      _expr = _history[_replay]['expr'] as String;
      _cursor = _expr.length;
      _justEquals = false;
      _shift = false;
    });
  }

  void _showVariables() {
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
            Text(
                _session.pending == CalcPending.store
                    ? 'STO →'
                    : _session.pending == CalcPending.recall
                        ? 'RCL →'
                        : (_arabic ? 'المتغيّرات' : 'Variables'),
                style:
                    const TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
            const SizedBox(height: 10),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final n in CalculatorEngine.variableNames)
                  ActionChip(
                    label: Text(
                        '$n = ${CalculatorEngine.format(_session.recall(n))}'),
                    onPressed: () {
                      Navigator.pop(ctx);
                      if (_session.pending != CalcPending.none) {
                        _chooseVariable(n);
                      } else {
                        _insert(n);
                      }
                    },
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(_arabic
                ? 'يتخزنوا في التليفون برك، مربوطين بحسابك'
                : 'Stockées localement, liées à ton compte'),
          ]),
        ),
      ),
    );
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
                width: 52,
                height: 5,
                decoration: BoxDecoration(
                    color: Colors.grey,
                    borderRadius: BorderRadius.circular(99))),
            Row(children: [
              Text(_arabic ? 'الـ Historique' : 'Historique',
                  style: const TextStyle(
                      fontSize: 20, fontWeight: FontWeight.w900)),
              const Spacer(),
              if (_history.isNotEmpty)
                TextButton.icon(
                  onPressed: () {
                    setState(() => _history = []);
                    _saveHistory();
                    Navigator.pop(ctx);
                  },
                  icon: const Icon(Icons.delete_outline,
                      color: Color(0xFFE85A9E)),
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
                              color: dark
                                  ? const Color(0xFFFFF4E0)
                                  : const Color(0xFF16141A),
                              width: 2)),
                      title: Text(
                          CalculatorEngine.plainExpr(h['expr'] as String),
                          textDirection: TextDirection.ltr,
                          textAlign: TextAlign.right),
                      subtitle: Text(
                          '= ${CalculatorEngine.format(v, eng: _eng)}',
                          textDirection: TextDirection.ltr,
                          textAlign: TextAlign.right,
                          style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w900,
                              color: dark
                                  ? const Color(0xFF5FC3EA)
                                  : const Color(0xFF1974A0))),
                      onTap: () {
                        setState(() {
                          _expr = CalculatorEngine.plainValue(v);
                          _cursor = _expr.length;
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
          const _Key('◀', '', shiftLabel: 'HIST', kind: 'replayL'),
          const _Key('▶', '', shiftLabel: '▼', kind: 'replayR'),
          _Key(_degrees ? 'DEG' : 'RAD', '', kind: 'deg'),
        ],
        const [
          _Key('STO', '', kind: 'sto'),
          _Key('RCL', '', kind: 'rcl'),
          _Key('M+', '', kind: 'mplus'),
          _Key('M−', '', kind: 'mminus'),
          _Key('VAR', '', kind: 'var'),
        ],
        const [
          _Key('a⁄b', '', shiftLabel: 'd/c', kind: 'frac'),
          _Key('√', '√(', shiftLabel: '∛', shiftInsert: '∛(', kind: 'fn'),
          _Key('x²', '²', shiftLabel: 'x³', shiftInsert: '³', kind: 'fn'),
          _Key('x^y', '^', shiftLabel: 'x√y', shiftInsert: '^(1÷', kind: 'fn'),
          _Key('log', 'log(',
              shiftLabel: '10^x', shiftInsert: '10^(', kind: 'fn'),
        ],
        const [
          _Key('ln', 'ln(', shiftLabel: 'e^x', shiftInsert: 'e^(', kind: 'fn'),
          _Key('sin', 'sin(',
              shiftLabel: 'sin⁻¹',
              shiftInsert: 'asin(',
              alphaVar: 'D',
              kind: 'fn'),
          _Key('cos', 'cos(',
              shiftLabel: 'cos⁻¹',
              shiftInsert: 'acos(',
              alphaVar: 'E',
              kind: 'fn'),
          _Key('tan', 'tan(',
              shiftLabel: 'tan⁻¹',
              shiftInsert: 'atan(',
              alphaVar: 'F',
              kind: 'fn'),
          _Key('°′″', '°', shiftLabel: 'ENG', alphaVar: 'B', kind: 'dms'),
        ],
        const [
          _Key('(', '(',
              shiftLabel: 'π', shiftInsert: 'π', alphaVar: 'Y', kind: 'op'),
          _Key(')', ')',
              shiftLabel: 'e', shiftInsert: 'e', alphaVar: 'X', kind: 'op'),
          _Key('x⁻¹', '^(-1)',
              shiftLabel: 'x!', shiftInsert: '!', alphaVar: 'C', kind: 'fn'),
          _Key('DEL', '', kind: 'del'),
          _Key('AC', '', shiftLabel: 'OFF', kind: 'ac'),
        ],
        const [
          _Key('7', '7'),
          _Key('8', '8'),
          _Key('9', '9'),
          _Key('×', '×', kind: 'op'),
          _Key('÷', '÷', kind: 'op'),
        ],
        const [
          _Key('4', '4'),
          _Key('5', '5'),
          _Key('6', '6'),
          _Key('+', '+', kind: 'op'),
          _Key('−', '-', kind: 'op'),
        ],
        const [
          _Key('1', '1'),
          _Key('2', '2'),
          _Key('3', '3'),
          _Key('%', '%', kind: 'op'),
          _Key('Ans', 'Ans', alphaVar: 'M', kind: 'op'),
        ],
        const [
          _Key('0', '0'),
          _Key('.', '.'),
          _Key('EXP', 'E', kind: 'op'),
          _Key('(−)', '-', alphaVar: 'A', kind: 'op'),
          _Key('EXE', '', kind: 'exe'),
        ],
      ];

  void _press(_Key k) {
    if (!_isOn) {
      if (k.kind == 'ac') {
        setState(() {
          _session.wake();
          _expr = '';
          _cursor = 0;
          _justEquals = false;
          _shift = false;
          _alpha = false;
          _status = null;
        });
      }
      return;
    }
    // STO/RCL then the key bearing the red variable letter (Casio flow).
    if (_session.pending != CalcPending.none && k.alphaVar != null) {
      _chooseVariable(k.alphaVar!);
      return;
    }
    if (_alpha && k.alphaVar != null) {
      _insert(k.alphaVar!);
      return;
    }
    switch (k.kind) {
      case 'shift':
        setState(() {
          _shift = !_shift;
          _alpha = false;
        });
        return;
      case 'alpha':
        setState(() {
          _alpha = !_alpha;
          _shift = false;
        });
        return;
      case 'deg':
        setState(() => _degrees = !_degrees);
        return;
      case 'replayL':
        if (_shift) {
          _replayMove(1);
        } else {
          setState(() {
            if (_cursor > 0) _cursor--;
          });
        }
        return;
      case 'replayR':
        if (_shift) {
          if (!_advanceField()) setState(() => _shift = false);
        } else {
          setState(() {
            if (_cursor < _expr.length) _cursor++;
          });
        }
        return;
      case 'sto':
        setState(() {
          _session.beginStore();
          _shift = false;
          _alpha = false;
          _status = _arabic
              ? 'STO → اختار متغيّر A…M'
              : 'STO → choisis une variable A…M';
        });
        return;
      case 'rcl':
        setState(() {
          _session.beginRecall();
          _shift = false;
          _alpha = false;
          _status = _arabic
              ? 'RCL → اختار متغيّر A…M'
              : 'RCL → choisis une variable A…M';
        });
        return;
      case 'mplus':
      case 'mminus':
        setState(() {
          final v = k.kind == 'mplus'
              ? _session.mPlus(_currentValue)
              : _session.mMinus(_currentValue);
          _status = 'M = ${CalculatorEngine.format(v)}';
          _shift = false;
          _alpha = false;
        });
        _saveVars();
        return;
      case 'var':
        _showVariables();
        return;
      case 'frac':
        _insertFraction(mixed: _shift);
        return;
      case 'dms':
        _dmsKey();
        return;
      case 'del':
        _del();
        return;
      case 'ac':
        if (_shift) {
          // SHIFT+AC = OFF (Casio). AC/ON wakes it again.
          setState(() {
            _session.turnOff();
            _shift = false;
            _alpha = false;
            _status = null;
          });
        } else {
          setState(() {
            _expr = '';
            _cursor = 0;
            _justEquals = false;
            _shift = false;
            _alpha = false;
            _showDms = false;
            _status = null;
            _session.cancelPending();
          });
        }
        return;
      case 'exe':
        _equals();
        return;
      default:
        _session.cancelPending();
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
        case 'ac':
          return pink;
        case 'exe':
          return lime;
        case 'shift':
          return _shift
              ? yellow
              : (dark ? const Color(0xFF4A3D10) : const Color(0xFFFFF0BF));
        case 'alpha':
          return _alpha
              ? pink
              : (dark ? const Color(0xFF47253A) : const Color(0xFFF9DCEB));
        case 'fn':
        case 'frac':
          return dark ? const Color(0xFF17394A) : const Color(0xFFDCEFF6);
        case 'sto':
        case 'rcl':
        case 'mplus':
        case 'mminus':
        case 'var':
          return (_session.pending == CalcPending.store && k.kind == 'sto') ||
                  (_session.pending == CalcPending.recall && k.kind == 'rcl')
              ? pink
              : (dark ? const Color(0xFF47253A) : const Color(0xFFF9DCEB));
        case 'op':
        case 'del':
        case 'dms':
          return dark ? const Color(0xFF4A3D10) : const Color(0xFFFFF0BF);
        case 'deg':
        case 'replayL':
        case 'replayR':
          return teal;
        default:
          return card;
      }
    }

    Color keyFg(_Key k) =>
        (k.kind == 'deg' || k.kind == 'replayL' || k.kind == 'replayR')
            ? Colors.white
            : (k.kind == 'ac' || k.kind == 'exe' ? ink : fg);

    String keyLabel(_Key k) {
      if (k.kind == 'ac') return _isOn ? (_shift ? 'OFF' : 'AC') : 'ON';
      if (_shift && k.shiftLabel != null && k.kind == 'fn')
        return k.shiftLabel!;
      return k.label;
    }

    final resultText = !_isOn || _expr.isEmpty
        ? ''
        : live.isOk
            ? '= ${_showDms ? CalculatorEngine.formatDms(live.value!) : CalculatorEngine.format(live.value!, eng: _eng)}'
            : CalculatorEngine.errorText(live.error!, arabic: _arabic);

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
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Calculatrice',
                          style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w900,
                              color: fg)),
                      Text(
                          _arabic
                              ? 'علمية · offline'
                              : 'Scientifique · offline',
                          style: TextStyle(
                              color: dark
                                  ? const Color(0xFFB9B1C9)
                                  : const Color(0xFF6B6478))),
                    ]),
              ),
              FilledButton.icon(
                onPressed: _isOn ? _showHistory : null,
                style: FilledButton.styleFrom(
                    backgroundColor: yellow,
                    foregroundColor: ink,
                    side: const BorderSide(color: ink, width: 2),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(999))),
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
              color: !_isOn
                  ? const Color(0xFF100E14)
                  : (dark ? const Color(0xFF100E14) : card),
              border: Border.all(color: fg, width: 2.5),
              borderRadius: BorderRadius.circular(24),
              boxShadow: [
                BoxShadow(
                    color: dark ? Colors.black : ink,
                    offset: const Offset(4, 4))
              ],
            ),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(children: [
                    Chip(
                      label: Text(_degrees ? 'DEG' : 'RAD',
                          style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w800)),
                      backgroundColor: _isOn ? teal : Colors.grey,
                      side: const BorderSide(color: ink, width: 2),
                      visualDensity: VisualDensity.compact,
                    ),
                    if (_isOn && _shift)
                      const Padding(
                        padding: EdgeInsets.only(left: 6),
                        child: Chip(
                            label: Text('SHIFT'),
                            backgroundColor: yellow,
                            visualDensity: VisualDensity.compact),
                      ),
                    if (_isOn && _alpha)
                      const Padding(
                        padding: EdgeInsets.only(left: 6),
                        child: Chip(
                            label: Text('ALPHA'),
                            backgroundColor: pink,
                            visualDensity: VisualDensity.compact),
                      ),
                    if (_isOn && _session.pending != CalcPending.none)
                      Padding(
                        padding: const EdgeInsets.only(left: 6),
                        child: Chip(
                            label: Text(_session.pending == CalcPending.store
                                ? 'STO →'
                                : 'RCL →'),
                            backgroundColor: pink,
                            visualDensity: VisualDensity.compact),
                      ),
                    const Spacer(),
                    Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                            color: _isOn ? lime : Colors.grey,
                            shape: BoxShape.circle)),
                    const SizedBox(width: 5),
                    Text(_isOn ? 'offline' : 'OFF',
                        style: TextStyle(color: fg.withValues(alpha: .7))),
                  ]),
                  const SizedBox(height: 8),
                  if (!_isOn)
                    Text(
                      _arabic ? 'مطفية · اضغط ON' : 'Éteinte · appuie sur ON',
                      textAlign: TextAlign.right,
                      style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w700,
                          color: cream.withValues(alpha: .35)),
                    )
                  else if (_expr.isEmpty)
                    Text(
                      _arabic ? 'اكتب عملية…' : 'Écris une opération…',
                      textAlign: TextAlign.right,
                      style: TextStyle(
                          fontSize: 28,
                          fontWeight: FontWeight.w700,
                          color: fg.withValues(alpha: .5)),
                    )
                  else
                    Directionality(
                      textDirection: TextDirection.ltr,
                      child: RichText(
                        textAlign: TextAlign.right,
                        text: TextSpan(
                          style: TextStyle(
                              fontSize: 28,
                              fontWeight: FontWeight.w700,
                              color: fg),
                          children: _ExprRenderer(
                                  expr: _expr, cursor: _cursor, color: fg)
                              .render(),
                        ),
                      ),
                    ),
                  Text(
                    resultText,
                    textDirection: TextDirection.ltr,
                    textAlign: TextAlign.right,
                    style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        color: live.isOk
                            ? (dark ? const Color(0xFF5FC3EA) : teal)
                            : pink),
                  ),
                  if (_isOn && _status != null)
                    Text(_status!,
                        textAlign: TextAlign.right,
                        style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: pink)),
                ]),
          ),
          Expanded(
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
                child: Column(
                  children: [
                    for (var r = 0; r < _rows.length; r++)
                      Expanded(
                        flex: r == 1 ? 7 : 10,
                        child: Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Row(
                            children: _rows[r]
                                .map((k) => Expanded(
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 4),
                                        child: Opacity(
                                          opacity: !_isOn && k.kind != 'ac'
                                              ? .45
                                              : 1,
                                          child: Material(
                                            color: keyBg(k),
                                            borderRadius:
                                                BorderRadius.circular(16),
                                            child: InkWell(
                                              borderRadius:
                                                  BorderRadius.circular(16),
                                              onTap: () => _press(k),
                                              onLongPress: k.kind == 'replayL'
                                                  ? () => _replayMove(1)
                                                  : k.kind == 'replayR'
                                                      ? () => _replayMove(-1)
                                                      : null,
                                              child: Container(
                                                decoration: BoxDecoration(
                                                  border: Border.all(
                                                      color: fg, width: 2),
                                                  borderRadius:
                                                      BorderRadius.circular(16),
                                                ),
                                                child: Stack(children: [
                                                  if (k.shiftLabel != null)
                                                    Positioned(
                                                      top: 3,
                                                      left: 6,
                                                      child: Text(k.shiftLabel!,
                                                          style: TextStyle(
                                                              fontSize: 9,
                                                              fontWeight:
                                                                  FontWeight
                                                                      .w800,
                                                              color: _shift
                                                                  ? pink
                                                                  : const Color(
                                                                      0xFFB45309))),
                                                    ),
                                                  if (k.alphaVar != null)
                                                    Positioned(
                                                      top: 3,
                                                      right: 6,
                                                      child: Text(k.alphaVar!,
                                                          style: TextStyle(
                                                              fontSize: 10,
                                                              fontWeight:
                                                                  FontWeight
                                                                      .w900,
                                                              color: _alpha ||
                                                                      _session.pending !=
                                                                          CalcPending
                                                                              .none
                                                                  ? pink
                                                                  : const Color(
                                                                      0xFFC2185B))),
                                                    ),
                                                  Center(
                                                    child: Text(
                                                      keyLabel(k),
                                                      style: TextStyle(
                                                          fontSize:
                                                              k.kind == 'fn' ||
                                                                      k.kind ==
                                                                          'frac'
                                                                  ? 16
                                                                  : 18,
                                                          fontWeight:
                                                              FontWeight.w800,
                                                          color: keyFg(k)),
                                                    ),
                                                  ),
                                                ]),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ))
                                .toList(),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(
              _arabic
                  ? 'ALPHA + حرف · STO/RCL · SHIFT+AC = OFF · Historique محلي مربوط بحسابك'
                  : 'ALPHA + lettre · STO/RCL · SHIFT+AC = OFF · Historique local lié à ton compte',
              style: TextStyle(color: fg.withValues(alpha: .6), fontSize: 12),
            ),
          ),
        ]),
      ),
    );
  }
}

/// Renders the expression with stacked fraction templates:
/// numerator over a bar over denominator (mixed: whole + fraction),
/// with the editing cursor ▏ at its real position.
class _ExprRenderer {
  _ExprRenderer(
      {required this.expr, required this.cursor, required this.color});
  final String expr;
  final int cursor;
  final Color color;
  int _i = 0;
  bool _cursorShown = false;

  List<InlineSpan> render() => _sequence(const {});

  List<InlineSpan> _sequence(Set<String> stop) {
    final spans = <InlineSpan>[];
    final buf = StringBuffer();
    void flush() {
      if (buf.isNotEmpty) {
        spans.add(TextSpan(text: buf.toString()));
        buf.clear();
      }
    }

    void maybeCursor() {
      if (!_cursorShown && _i == cursor) {
        buf.write('▏');
        _cursorShown = true;
      }
    }

    while (_i < expr.length) {
      maybeCursor();
      final c = expr[_i];
      if (stop.contains(c)) break;
      if (c == CalculatorEngine.fracStart) {
        flush();
        _i++;
        spans.add(WidgetSpan(
            alignment: PlaceholderAlignment.middle, child: _fraction()));
      } else if (c == CalculatorEngine.mixedStart) {
        flush();
        _i++;
        final whole = _sequence({CalculatorEngine.fracStart});
        Widget frac = const SizedBox.shrink();
        if (_i < expr.length && expr[_i] == CalculatorEngine.fracStart) {
          _i++;
          frac = _fraction();
        }
        spans.add(WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              _rich(whole, 24),
              const SizedBox(width: 3),
              frac,
            ])));
      } else if (c == CalculatorEngine.fracSep ||
          c == CalculatorEngine.fracEnd) {
        break; // stray marker: stop this field
      } else {
        buf.write(c);
        _i++;
      }
    }
    maybeCursor();
    flush();
    return spans;
  }

  Widget _rich(List<InlineSpan> spans, double size) {
    final empty = spans.isEmpty ||
        (spans.length == 1 &&
            spans.first is TextSpan &&
            ((spans.first as TextSpan).text ?? '').isEmpty);
    return RichText(
      text: TextSpan(
        style: TextStyle(
            fontSize: size, fontWeight: FontWeight.w700, color: color),
        children: empty
            ? [
                TextSpan(
                    text: '□',
                    style: TextStyle(color: color.withValues(alpha: .4)))
              ]
            : spans,
      ),
    );
  }

  /// Cursor is just past fracStart: parse numerator, separator, denominator.
  Widget _fraction() {
    final num = _sequence({CalculatorEngine.fracSep, CalculatorEngine.fracEnd});
    var den = <InlineSpan>[];
    if (_i < expr.length && expr[_i] == CalculatorEngine.fracSep) {
      _i++;
      den = _sequence({CalculatorEngine.fracEnd});
    }
    if (_i < expr.length && expr[_i] == CalculatorEngine.fracEnd) _i++;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        _rich(num, 18),
        Container(width: 34, height: 2, color: color),
        _rich(den, 18),
      ]),
    );
  }
}
