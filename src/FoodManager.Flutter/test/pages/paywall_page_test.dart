import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/pages/paywall_page.dart';
import 'package:food_manager/services/entitlement_service.dart';
import 'package:food_manager/services/settings_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Provider implements PurchaseProvider {
  DateTime? purchase;
  DateTime? restoreResult;
  bool fail = false;

  @override
  Future<DateTime?> purchaseAnnual() async {
    if (fail) throw StateError('offline');
    return purchase;
  }

  @override
  Future<DateTime?> restore() async {
    if (fail) throw StateError('offline');
    return restoreResult;
  }
}

void main() {
  late _Provider provider;
  late EntitlementService entitlement;

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    provider = _Provider();
    entitlement = EntitlementService(provider: provider, settings: SettingsService());
  });

  Future<void> open(WidgetTester tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (BuildContext context) => Scaffold(
          body: TextButton(
            onPressed: () => Navigator.of(context).push<bool>(
              MaterialPageRoute<bool>(builder: (_) => PaywallPage(entitlement: entitlement)),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('lists what premium unlocks', (WidgetTester tester) async {
    await open(tester);
    for (final Feature f in Feature.values) {
      expect(find.text(f.label), findsOneWidget, reason: '$f');
    }
    expect(find.text('Subscribe'), findsOneWidget);
    expect(find.text('Restore purchase'), findsOneWidget);
  });

  testWidgets('a successful purchase closes the paywall and unlocks premium', (WidgetTester tester) async {
    provider.purchase = DateTime.now().add(const Duration(days: 365));
    await open(tester);

    await tester.tap(find.text('Subscribe'));
    await tester.pumpAndSettle();

    expect(find.byType(PaywallPage), findsNothing);
    expect(entitlement.isPremium, isTrue);
  });

  testWidgets('a failed purchase stays open with a plain message to try again', (WidgetTester tester) async {
    provider.fail = true;
    await open(tester);

    await tester.tap(find.text('Subscribe'));
    await tester.pumpAndSettle();

    expect(find.byType(PaywallPage), findsOneWidget);
    expect(find.textContaining("couldn't reach the store"), findsOneWidget);
    expect(entitlement.isPremium, isFalse);
  });

  testWidgets('restore with nothing to restore says so', (WidgetTester tester) async {
    await open(tester);

    await tester.tap(find.text('Restore purchase'));
    await tester.pumpAndSettle();

    expect(find.byType(PaywallPage), findsOneWidget);
    expect(find.textContaining('No previous purchase'), findsOneWidget);
  });
}
