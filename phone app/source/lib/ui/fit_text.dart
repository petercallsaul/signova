import 'package:material_ui/material_ui.dart';

/// Text in the largest size that fits the space, so it can be read from far away.
/// If even the smallest size does not fit, the text can be scrolled.
class FitText extends StatelessWidget {
  const FitText(this.text, {super.key, required this.style, this.smallest = 22, this.largest = 64});

  final String text;
  final TextStyle style;
  final double smallest;
  final double largest;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, space) {
      var low = smallest;
      var high = largest;
      while (high - low > 0.5) {
        final middle = (low + high) / 2;
        _fits(context, middle, space) ? low = middle : high = middle;
      }
      final child = Text(
        text,
        style: style.copyWith(fontSize: low),
        textScaler: TextScaler.noScaling, // it already uses all the space
      );
      return _fits(context, low, space) ? child : SingleChildScrollView(child: child);
    },
  );

  bool _fits(BuildContext context, double size, BoxConstraints space) {
    final direction = Directionality.of(context);
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: style.copyWith(fontSize: size),
      ),
      textDirection: direction,
    )..layout(maxWidth: space.maxWidth);
    // A long word must not be broken in the middle either.
    final longestWord = text.split(' ').reduce((a, b) => a.length > b.length ? a : b);
    final word = TextPainter(
      text: TextSpan(
        text: longestWord,
        style: style.copyWith(fontSize: size),
      ),
      textDirection: direction,
    )..layout();
    final fits = painter.height <= space.maxHeight && word.width <= space.maxWidth;
    painter.dispose();
    word.dispose();
    return fits;
  }
}
