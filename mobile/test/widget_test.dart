import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:safe_road/widgets/common.dart';

void main() {
  testWidgets('Tezlik belgisi qiymatni ko\'rsatadi', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: Center(child: SpeedSign(value: 60)))));
    expect(find.text('60'), findsOneWidget);

    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: Center(child: SpeedSign(value: null)))));
    expect(find.text('–'), findsOneWidget);
  });
}
