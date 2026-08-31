import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/pages/alexa_troubleshooting_page.dart';

void main() {
  testWidgets('covers the skill name, same-Amazon-account, region and contact support (FR-021)', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: AlexaTroubleshootingPage()));

    expect(find.text('Check the skill name'), findsOneWidget);
    expect(find.textContaining('Food Manager'), findsWidgets);
    expect(find.text('Use the same Amazon account as your Echo'), findsOneWidget);
    expect(find.text('Check your region'), findsOneWidget);
    expect(find.textContaining('Contact support'), findsOneWidget);
  });
}
