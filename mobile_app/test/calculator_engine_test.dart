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
    expect(eval('√(144)+3²'), 15);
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
}
