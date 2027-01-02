import 'package:flutter/widgets.dart';

/// Bottom space for scrollables that end at the screen edge.
///
/// Uses the real height of the system navigation bar when it is taller than
/// [minimum], so the last item never sits under the bar.
class BottomPadding extends StatelessWidget {
  const BottomPadding({super.key});

  static double of(BuildContext context, {double minimum = 16}) {
    final double viewPadding = MediaQuery.viewPaddingOf(context).bottom;
    return viewPadding > minimum ? viewPadding : minimum;
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(height: of(context));
  }
}
