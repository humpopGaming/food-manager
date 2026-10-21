import 'package:flutter/material.dart';

import '../design/design.dart';

/// A choice chip in the app's look (a green pill when chosen, white when not), the same as the filter
/// chips elsewhere. Returns the [FilterChip] itself so its key and state can be found.
FilterChip fmFilterChip(
  BuildContext context, {
  required Key key,
  required String label,
  required bool selected,
  required ValueChanged<bool> onSelected,
}) {
  final FmColorScheme colors = context.fmColors;
  return FilterChip(
    key: key,
    label: Text(label),
    selected: selected,
    onSelected: onSelected,
    showCheckmark: true,
    checkmarkColor: colors.onPrimary,
    selectedColor: colors.primary,
    backgroundColor: colors.surfaceContainerLowest,
    side: BorderSide(color: selected ? colors.primary : colors.surfaceContainer),
    shape: const StadiumBorder(),
    labelStyle: TextStyle(
      fontSize: 13,
      fontWeight: FontWeight.w600,
      color: selected ? colors.onPrimary : colors.onSurfaceVariant,
    ),
  );
}
