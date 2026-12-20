import 'package:flutter_test/flutter_test.dart';
import 'package:mon_campus/features/calculator/calculator_engine.dart';

void main() {
  double eval(String s, {bool deg = true, double ans = 0}) =>
      CalculatorEngine(degrees: deg, ans: ans).evaluate(s).value!;

  test('precedence and parentheses', () {
    expect(eval('2+3×4'), 14);
    expect(eval('(2+3)×4'), 20);
    expect(eval('2^3^2'), 512);
    expect(eval('2^-2'), 0.25);
  });
  test('casio functions DEG', () {
    expect(eval('sin(30)'), closeTo(0.5, 1e-9));
    expect(eval('cos(60)'), closeTo(0.5, 1e-9));
    expect(eval('asin(0.5)'), closeTo(30, 1e-9));
    expect(eval('√(144)+3²'), 21);
    expect(eval('log(1000)'), closeTo(3, 1e-9));
    expect(eval('ln(e²)'), closeTo(2, 1e-9));
    expect(eval('5!'), 120);
    expect(eval('1⁄2+1⁄4'), 0.75);
    expect(eval('45×20%'), 9);
    expect(eval('2π'), closeTo(6.283185307, 1e-9));
    expect(eval('Ans×2', ans: 21), 42);
    expect(eval('1.5E3'), 1500);
  });
  test('RAD mode', () {
    expect(eval('sin(π÷2)', deg: false), closeTo(1, 1e-9));
  });
  test('errors friendly codes', () {
    expect(CalculatorEngine().evaluate('1÷0').error, CalcError.divZero);
    expect(CalculatorEngine().evaluate('√(-1)').error, CalcError.domain);
    expect(CalculatorEngine().evaluate('ln(0)').error, CalcError.domain);
    expect(CalculatorEngine().evaluate('').error, CalcError.incomplete);
  });
  test('format ENG', () {
    expect(CalculatorEngine.format(1234567, eng: true), contains('×10^6'));
    expect(CalculatorEngine.format(0.5), '0.5');
  });
  casioCompletionTests();
}

// --- Casio completion: ALPHA/STO/RCL, fraction templates, DMS, OFF ---
void casioCompletionTests() {
  double evalVars(String s, Map<String, double> vars) =>
      CalculatorEngine(variables: vars).evaluate(s).value!;

  test('ALPHA variables A-F X Y M evaluate + implicit multiplication', () {
    final vars = {
      'A': 3.0,
      'B': 4.0,
      'C': 5.0,
      'D': 6.0,
      'E': 7.0,
      'F': 8.0,
      'X': 9.0,
      'Y': 10.0,
      'M': 11.0
    };
    expect(evalVars('A+B+C+D+E+F+X+Y+M', vars), 63);
    expect(evalVars('2A', vars), 6);
    expect(evalVars('E+1', vars), 8); // E variable, not EXP notation
    expect(evalVars('1.5E3', vars), 1500); // EXP still works after a number
    expect(evalVars('A²+M', vars), 20);
  });

  test('STO/RCL flow, M+/M-, variables persist in session map', () {
    final s = CalculatorSession();
    s.beginStore();
    expect(s.chooseVariable('A', 42), 'stored');
    expect(s.recall('A'), 42);
    expect(s.pending, CalcPending.none);
    s.beginRecall();
    expect(s.chooseVariable('A', 0), 'recalled');
    expect(evalVars('A×2', s.variables), 84);
    expect(s.mPlus(8), 8);
    expect(s.mPlus(2), 10);
    expect(s.mMinus(3), 7);
    expect(evalVars('M+1', s.variables), 8);
    // Round-trip like the per-account local JSON store.
    final restored = CalculatorSession(variables: Map.of(s.variables));
    expect(restored.recall('A'), 42);
    expect(restored.recall('M'), 7);
  });

  test('fraction template evaluation, mixed and nested', () {
    const f = CalculatorEngine.fracStart;
    const sep = CalculatorEngine.fracSep;
    const e = CalculatorEngine.fracEnd;
    const mix = CalculatorEngine.mixedStart;
    double eval(String s) => CalculatorEngine().evaluate(s).value!;
    expect(eval('${f}1${sep}2$e+${f}1${sep}4$e'), 0.75);
    expect(eval('${f}1+2${sep}3$e'), 1); // expression numerator
    expect(eval('2×${f}3${sep}4$e'), 1.5);
    expect(eval('$mix${1}$f${1}$sep${2}$e'), 1.5); // mixed 1 1/2
    expect(eval('$mix${2}$f${3}$sep${4}$e+1'), 3.75);
    // Nested: (1/2)/(1/4) = 2
    expect(eval('$f${f}1${sep}2$e$sep${f}1${sep}4$e$e'), 2);
    expect(CalculatorEngine().evaluate('$f${1}$sep${0}$e').error,
        CalcError.divZero);
    expect(CalculatorEngine.plainExpr('$f${1}$sep${2}$e'), '(1⁄2)');
  });

  test('DMS input to decimal and result back to DMS', () {
    double eval(String s) => CalculatorEngine().evaluate(s).value!;
    expect(eval('30°30′'), 30.5);
    expect(eval('1°30′36″'), closeTo(1.51, 1e-9));
    expect(eval('45°'), 45);
    expect(eval('30°30′+30°30′'), 61);
    expect(eval('sin(30°30′)'), closeTo(0.507538, 1e-6));
    expect(CalculatorEngine.dmsToDecimal(30, 30), 30.5);
    expect(CalculatorEngine.formatDms(30.5), '30°30′0″');
    expect(CalculatorEngine.formatDms(1.51), '1°30′36″');
    expect(CalculatorEngine.formatDms(-2.25), '-2°15′0″');
    // Round trip decimal -> DMS text -> decimal.
    expect(eval(CalculatorEngine.formatDms(12.3456)), closeTo(12.3456, 1e-4));
  });

  test('OFF state: SHIFT+AC off, AC wakes, STO blocked while off', () {
    final s = CalculatorSession();
    expect(s.isOn, isTrue);
    s.turnOff();
    expect(s.isOn, isFalse);
    s.beginStore();
    expect(s.pending, CalcPending.none);
    expect(s.chooseVariable('A', 5), isNull);
    s.wake();
    expect(s.isOn, isTrue);
    s.beginStore();
    expect(s.chooseVariable('B', 5), 'stored');
  });
}
