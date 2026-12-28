// This is a basic Flutter widget test.
//
// To perform an interaction with a widget in your test, use the WidgetTester
// utility in the flutter_test package. For example, you can send tap and scroll
// gestures. You can also use WidgetTester to find child widgets in the widget
// tree, read text, and verify that the values of widget properties are correct.

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:eco_trade/main.dart';

void main() {
  testWidgets('App builds successfully smoke test', (WidgetTester tester) async {
    GoogleFonts.config.allowRuntimeFetching = false;
    // Build our app and trigger a frame.
    await tester.pumpWidget(const EcoTradeApp());

    // Verify that our app builds without errors.
    expect(find.byType(MaterialApp), findsOneWidget);
  });
}
