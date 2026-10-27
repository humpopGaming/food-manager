import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/models/shopping_list.dart';
import 'package:food_manager/services/household_repository.dart';
import 'package:food_manager/services/voice_list_gap.dart';

VoiceLinkStatus _status({
  bool linked = true,
  bool signedIn = true,
  bool stale = false,
  String? household = 'h-old',
  String? name = 'Weekly shop',
}) =>
    VoiceLinkStatus(
      email: 'a@example.com',
      name: 'A',
      designatedHouseholdId: household,
      designatedListName: name,
      alexaLinked: linked,
      signedIn: signedIn,
      isStale: stale,
    );

ShoppingList _list(String id, {String? householdId}) => ShoppingList(
      id: id,
      name: id,
      displayOrder: 0,
      categoryOrder: <String>[],
      items: [],
      householdId: householdId,
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );

void main() {
  test('gap when the voice list is not on this phone, naming it', () {
    final VoiceListGap? gap = VoiceListGap.of(_status(), <ShoppingList>[_list('a'), _list('b', householdId: 'h-other')]);
    expect(gap, isNotNull);
    expect(gap!.listName, 'Weekly shop');
  });

  test('gap when the phone has no lists at all', () {
    expect(VoiceListGap.of(_status(), <ShoppingList>[]), isNotNull);
  });

  test('no gap when a local list is bound to the voice list', () {
    expect(VoiceListGap.of(_status(), <ShoppingList>[_list('a', householdId: 'h-old')]), isNull);
  });

  test('no gap when no voice list is chosen', () {
    expect(VoiceListGap.of(_status(household: null), <ShoppingList>[_list('a')]), isNull);
  });

  test('no gap when not signed in, not linked, or status unknown', () {
    expect(VoiceListGap.of(_status(signedIn: false), <ShoppingList>[]), isNull);
    expect(VoiceListGap.of(_status(linked: false), <ShoppingList>[]), isNull);
    expect(VoiceListGap.of(null, <ShoppingList>[]), isNull);
  });

  test('no gap on a stale status, which may be out of date', () {
    expect(VoiceListGap.of(_status(stale: true), <ShoppingList>[]), isNull);
  });

  test('falls back to a neutral name when the server sent none', () {
    expect(VoiceListGap.of(_status(name: null), <ShoppingList>[])!.listName, 'your Alexa list');
    expect(VoiceListGap.of(_status(name: '  '), <ShoppingList>[])!.listName, 'your Alexa list');
  });
}
