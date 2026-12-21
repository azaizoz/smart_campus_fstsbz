import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mon_campus/core/responsive.dart';

void main() {
  test('wide breakpoint at 1000', () {
    expect(isWideWidth(999), isFalse);
    expect(isWideWidth(1000), isTrue);
    expect(isWideWidth(1600), isTrue);
  });

  testWidgets('ResponsiveCards: 1 column narrow, 2 wide', (tester) async {
    tester.view.physicalSize = const Size(1800, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Future<double> cardWidth(double width) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: width,
            child: const ResponsiveCards(children: [
              SizedBox(key: Key('a'), height: 10),
              SizedBox(key: Key('b'), height: 10),
            ]),
          ),
        ),
      ));
      return tester.getSize(find.byKey(const Key('a'))).width;
    }

    expect(await cardWidth(400), 400);
    expect(await cardWidth(1200), closeTo((1200 - 14) / 2, 0.1));
    expect(await cardWidth(1600), closeTo((1600 - 28) / 3, 0.1));
  });
}
