import 'package:flutter/widgets.dart';

/// Desktop/wide-window breakpoint. At or above this content width,
/// screens switch to multi-column layouts (sidebar already appears
/// at 820 in app.dart); below it the mobile layout is unchanged.
const double wideBreakpoint = 1000;

bool isWideWidth(double width) => width >= wideBreakpoint;

/// Cards in one column on narrow windows, two/three columns on wide
/// ones (content width, i.e. window minus the 240px sidebar:
/// a 1280px window already gets the wide layout). Children keep their own bottom margin; the wrap spacing
/// matches it so rows stay even.
class ResponsiveCards extends StatelessWidget {
  final List<Widget> children;
  const ResponsiveCards({super.key, required this.children});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        if (!isWideWidth(width) || children.length < 2) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
          );
        }
        final columns = width >= 1500 ? 3 : 2;
        final cardWidth = (width - 14 * (columns - 1)) / columns;
        return Wrap(
          spacing: 14,
          children: [
            for (final child in children)
              SizedBox(width: cardWidth, child: child),
          ],
        );
      },
    );
  }
}
