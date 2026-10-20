import 'package:flutter/material.dart';

import '../design/design.dart';
import '../models/shopping_list.dart';
import '../services/app_services.dart';

/// The lists on this phone that can be made the Alexa voice list: the ones this device owns (a
/// list shared into this phone belongs to another device, which is the only one that can designate
/// it).
Future<List<ShoppingList>> ownedListsForVoice(AppServices services) async {
  final String deviceId = (await services.householdRepository.read()).deviceId;
  return (await services.listRepository.getAllOrdered()).where((ShoppingList l) => l.isOwnedByDevice(deviceId)).toList();
}

/// Bottom sheet asking which of [owned] Alexa should add to. Null when dismissed.
Future<ShoppingList?> showVoiceListPicker(BuildContext context, List<ShoppingList> owned) {
  // Same "outside the page's local Theme" pitfall as `_confirm` — wrap explicitly.
  final Brightness brightness = Theme.of(context).brightness;
  final FmColorScheme colors = FmColorScheme.resolve(brightness);
  return showModalBottomSheet<ShoppingList>(
    context: context,
    backgroundColor: colors.surfaceContainerLowest,
    builder: (BuildContext sheetContext) => Theme(
      data: FmAppTheme.of(brightness),
      child: SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text('Choose a list for Alexa',
                  style: TextStyle(color: colors.onSurface, fontWeight: FontWeight.w700)),
            ),
            for (final ShoppingList l in owned)
              ListTile(
                title: Text(l.name, style: TextStyle(color: colors.onSurface)),
                onTap: () => Navigator.of(sheetContext).pop(l),
              ),
          ],
        ),
      ),
    ),
  );
}
