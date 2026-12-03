import 'dart:ui' show Tristate;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:health_buddy/widgets/common.dart';

Future<double> _scaleWhilePressed(WidgetTester tester) async {
  final gesture = await tester.startGesture(tester.getCenter(find.byType(PrimaryButton)));
  await tester.pump(const Duration(milliseconds: 50));
  final scale = tester.widget<AnimatedScale>(find.byType(AnimatedScale)).scale;
  await gesture.up();
  await tester.pumpAndSettle();
  return scale;
}

void main() {
  testWidgets('disabled PressScale is announced as disabled and does not shrink', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Center(child: PrimaryButton(label: 'Save to log', onTap: null)),
        ),
      ),
    );

    final data = tester.getSemantics(find.byType(PressScale)).getSemanticsData();
    expect(data.flagsCollection.isEnabled, Tristate.isFalse); // has an enabled state, and it is off
    expect(await _scaleWhilePressed(tester), 1);
    semantics.dispose();
  });

  testWidgets('enabled PressScale still shrinks on press', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: PrimaryButton(label: 'Save to log', onTap: () {}),
          ),
        ),
      ),
    );
    expect(await _scaleWhilePressed(tester), lessThan(1));
  });
}
