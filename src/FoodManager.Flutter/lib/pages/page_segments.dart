import 'package:flutter/material.dart';

import '../design/design.dart';

/// One half of a two-way switch at the top of a tab (My recipes / Browse, Planner / Plans): a 48dp-tall
/// target, the selected one lifted on white.
class PageSegment extends StatelessWidget {
  const PageSegment({required this.label, required this.selected, required this.onTap, this.icon, super.key});

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final FmColorScheme colors = context.fmColors;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: selected ? colors.surfaceContainerLowest : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        elevation: selected ? 1 : 0,
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Center(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  if (icon != null) ...<Widget>[
                    Icon(icon, size: 18, color: selected ? colors.primary : colors.onSurfaceVariant),
                    const SizedBox(width: 6),
                  ],
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: selected ? colors.primary : colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The rounded tray the segments sit in.
class PageSegments extends StatelessWidget {
  const PageSegments({required this.children, super.key});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final FmColorScheme colors = context.fmColors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(color: colors.surfaceContainerLow, borderRadius: BorderRadius.circular(12)),
        child: Row(children: <Widget>[for (final Widget c in children) Expanded(child: c)]),
      ),
    );
  }
}
