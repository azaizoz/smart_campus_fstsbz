import 'dart:math' as math;

enum CalcError { divZero, domain, overflow, incomplete }

class CalcResult {
  const CalcResult.ok(this.value) : error = null;
  const CalcResult.err(this.error) : value = null;
  final double? value;
  final CalcError? error;
  bool get isOk => value != null;
}

/// Pure-Dart Casio-style scientific calculator engine. No packages.
class CalculatorEngine {
  CalculatorEngine({this.degrees = true, this.ans = 0});
  bool degrees;
  double ans;

  CalcResult evaluate(String input) {
    var s = input.trim();
    if (s.isEmpty) return const CalcResult.err(CalcError.incomplete);
    // Drop trailing binary operators for live evaluation.
    while (s.isNotEmpty && '+-×÷^⁄'.contains(s[s.length - 1])) {
      s = s.substring(0, s.length - 1).trim();
    }
    if (s.isEmpty) return const CalcResult.err(CalcError.incomplete);
    // Auto-close parentheses.
    final open = '('.allMatches(s).length;
    final close = ')'.allMatches(s).length;
    if (close > open) return const CalcResult.err(CalcError.incomplete);
    s += ')' * (open - close);
    try {
      final p = _Parser(s, degrees: degrees, ans: ans);
      final v = p.parseExpression();
      if (!p.atEnd) return const CalcResult.err(CalcError.incomplete);
      if (v.isNaN) return const CalcResult.err(CalcError.domain);
      if (v.isInfinite || v.abs() > 1e308) {
        return const CalcResult.err(CalcError.overflow);
      }
      return CalcResult.ok(v == 0 ? 0 : v);
    } on _CalcException catch (e) {
      return CalcResult.err(e.error);
    } catch (_) {
      return const CalcResult.err(CalcError.incomplete);
    }
  }

  static String format(double v, {bool eng = false}) {
    if (v == 0) return '0';
    final a = v.abs();
    if (eng || a >= 1e12 || a < 1e-9) {
      var exp = (math.log(a) / math.ln10).floor();
      if (eng) exp = (exp ~/ 3) * 3;
      final m = v / math.pow(10, exp);
      return '${_trim(m.toStringAsFixed(6))}×10^$exp';
    }
    final r = (v * 1e10).round() / 1e10;
    return _trim(r.toStringAsFixed(10));
  }

  static String _trim(String s) =>
      s.contains('.') ? s.replaceAll(RegExp(r'0+$'), '').replaceAll(RegExp(r'\.$'), '') : s;

  static String plainValue(double v) {
    final f = format(v);
    return v < 0 ? '(-${f.substring(1)})' : f;
  }

  static String errorText(CalcError e, {required bool arabic}) {
    switch (e) {
      case CalcError.divZero:
        return arabic ? 'ما تنجمش تقسم على صفر' : 'Division par zéro impossible';
      case CalcError.domain:
        return arabic ? 'عملية غير ممكنة رياضياً' : 'Opération mathématiquement impossible';
      case CalcError.overflow:
        return arabic ? 'النتيجة كبيرة برشا' : 'Résultat trop grand';
      case CalcError.incomplete:
        return '…';
    }
  }
}

class _CalcException implements Exception {
  _CalcException(this.error);
  final CalcError error;
}

class _Parser {
  _Parser(this.s, {required this.degrees, required this.ans});
  final String s;
  final bool degrees;
  final double ans;
  int i = 0;
  bool get atEnd => i >= s.length;
  String get peek => atEnd ? '' : s[i];

  void _skip() { while (!atEnd && s[i] == ' ') i++; }

  double parseExpression() {
    var v = _term();
    while (true) {
      _skip();
      if (peek == '+') { i++; v += _term(); }
      else if (peek == '-' || peek == '−') { i++; v -= _term(); }
      else return v;
    }
  }

  double _term() {
    var v = _factor();
    while (true) {
      _skip();
      if (peek == '×' || peek == '*') { i++; v *= _factor(); }
      else if (peek == '÷' || peek == '/' || peek == '⁄') {
        i++;
        final d = _factor();
        if (d == 0) throw _CalcException(CalcError.divZero);
        v /= d;
      } else if (_startsPrimary()) {
        v *= _factor(); // implicit multiplication
      } else return v;
    }
  }

  bool _startsPrimary() {
    _skip();
    if (atEnd) return false;
    final c = peek;
    return c == '(' || c == 'π' || c == '√' || RegExp(r'[0-9.]').hasMatch(c) ||
        s.startsWith('sin', i) || s.startsWith('cos', i) || s.startsWith('tan', i) ||
        s.startsWith('asin', i) || s.startsWith('acos', i) || s.startsWith('atan', i) ||
        s.startsWith('ln', i) || s.startsWith('log', i) || s.startsWith('Ans', i) ||
        (c == 'e' && !s.startsWith('exp', i));
  }

  double _factor() {
    _skip();
    if (peek == '-' || peek == '−') { i++; return -_factor(); }
    if (peek == '+') { i++; return _factor(); }
    var v = _postfix();
    _skip();
    if (peek == '^') {
      i++;
      final e = _factor(); // right-associative, negative exponent allowed
      final r = math.pow(v, e).toDouble();
      if (r.isNaN) throw _CalcException(CalcError.domain);
      v = r;
    }
    return v;
  }

  double _postfix() {
    var v = _primary();
    while (true) {
      _skip();
      if (peek == '%') { i++; v /= 100; }
      else if (peek == '²') { i++; v = v * v; }
      else if (peek == '³') { i++; v = v * v * v; }
      else if (peek == '!') {
        i++;
        if (v < 0 || v != v.roundToDouble() || v > 170) {
          throw _CalcException(CalcError.domain);
        }
        var f = 1.0;
        for (var k = 2; k <= v; k++) f *= k;
        v = f;
      } else if (peek == '°') { i++; /* degrees marker, value unchanged */ }
      else return v;
    }
  }

  double _arg() {
    _skip();
    if (peek != '(') throw _CalcException(CalcError.incomplete);
    i++;
    final v = parseExpression();
    _skip();
    if (peek == ')') i++;
    return v;
  }

  double _toRad(double x) => degrees ? x * math.pi / 180 : x;
  double _fromRad(double x) => degrees ? x * 180 / math.pi : x;

  double _primary() {
    _skip();
    if (atEnd) throw _CalcException(CalcError.incomplete);
    for (final fn in ['asin', 'acos', 'atan', 'sin', 'cos', 'tan', 'ln', 'log']) {
      if (s.startsWith(fn, i)) {
        i += fn.length;
        final x = _arg();
        switch (fn) {
          case 'sin': return math.sin(_toRad(x));
          case 'cos': return math.cos(_toRad(x));
          case 'tan':
            if (math.cos(_toRad(x)).abs() < 1e-12) {
              throw _CalcException(CalcError.domain);
            }
            return math.tan(_toRad(x));
          case 'asin':
            if (x < -1 || x > 1) throw _CalcException(CalcError.domain);
            return _fromRad(math.asin(x));
          case 'acos':
            if (x < -1 || x > 1) throw _CalcException(CalcError.domain);
            return _fromRad(math.acos(x));
          case 'atan': return _fromRad(math.atan(x));
          case 'ln':
            if (x <= 0) throw _CalcException(CalcError.domain);
            return math.log(x);
          case 'log':
            if (x <= 0) throw _CalcException(CalcError.domain);
            return math.log(x) / math.ln10;
        }
      }
    }
    if (s.startsWith('Ans', i)) { i += 3; return ans; }
    if (s.startsWith('∛', i)) {
      i++;
      final x = _arg();
      return x < 0 ? -math.pow(-x, 1 / 3).toDouble() : math.pow(x, 1 / 3).toDouble();
    }
    if (peek == '√') {
      i++;
      final x = _arg();
      if (x < 0) throw _CalcException(CalcError.domain);
      return math.sqrt(x);
    }
    if (peek == 'π') { i++; return math.pi; }
    if (peek == 'e') { i++; return math.e; }
    if (peek == '(') {
      i++;
      final v = parseExpression();
      _skip();
      if (peek == ')') i++;
      return v;
    }
    final m = RegExp(r'\d*\.?\d+').matchAsPrefix(s, i);
    if (m != null) {
      i = m.end;
      // EXP notation: 1.5E3 / 1.5×10^3 handled by ×; bare E supported.
      var v = double.parse(m.group(0)!);
      if (!atEnd && (peek == 'E')) {
        final em = RegExp(r'E[+-]?\d+').matchAsPrefix(s, i);
        if (em != null) { i = em.end; v = double.parse('${m.group(0)}${em.group(0)}'); }
      }
      return v;
    }
    throw _CalcException(CalcError.incomplete);
  }
}
