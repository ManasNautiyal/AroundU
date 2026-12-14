import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:aroundu/main.dart';
import 'package:aroundu/features/auth/data/repositories/auth_repository.dart';

void main() {
  testWidgets('App launch smoke test', (WidgetTester tester) async {
    // Build our app under a ProviderScope and trigger a frame.
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authStateChangesProvider.overrideWith((ref) => Stream.value(null)),
        ],
        child: const MyApp(),
      ),
    );

    // Verify that the root MaterialApp is built successfully
    expect(find.byType(MaterialApp), findsOneWidget);
  });
}
