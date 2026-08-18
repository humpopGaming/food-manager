// Source: Claude Design project containing the working prototype
// (766524e8-d2c7-4bfd-afa8-538a20382724), `Food Manager.dc.html`'s
// "ADD LIST BAR" block (lines ~367-380) and its `onNewListInput`/
// `onNewListKey`/`addList`/`titleCase` handlers (lines ~763-765,
// 1522-1529), read 2026-08-15. Full extraction at
// `specs/008-design-system-component-library/extractions/
// ListsHome.md`.
//
// No `components/` entry backs this element — derived directly from the
// prototype, same as `FmListRow`/`FmListsHomeEmptyState`. Please confirm
// this matches intent before it's treated as settled.
//
// Translation decisions:
// - Title-casing happens **once, at submit time only** (inside the
//   prototype's `addList()`, called from both Enter and the button tap) —
//   confirmed by grep: `onNewListInput` only ever stores the raw
//   keystroke, no live-as-you-type or blur-time transform exists anywhere
//   in the file. This widget applies the exact same `titleCase` transform
//   (trim, collapse internal whitespace, uppercase each word's first
//   letter) before invoking [onSubmit] — closing a real fidelity gap:
//   `lib/pages/lists_home_page.dart`'s pre-existing `_commitAdd()` passed
//   the raw trimmed string straight through with no title-casing at all.
//   `ListRepository.create` itself is untouched (FR-010) — this is
//   presentation-layer formatting of the string handed to it.
// - Submit-button background transition: the prototype's `addListBtnStyle`
//   object literal sets `transition` twice; the later key wins in a JS
//   object literal, so the effective value is `120ms ease`
//   (`FmMotion.addButtonBg`/`addButtonBgCurve`), not the first-glance
//   `150ms` — see `tokens/shape.dart`'s header for the full trace.
// - Submitting on an empty/whitespace-only field is a silent no-op
//   (`if (!raw) return`), matching the prototype; the submit button's
//   `onTap` is `null` in that state (no ripple), a small UX improvement
//   over the prototype's own always-bound-but-no-op `onClick` — same
//   choice `FmItemRow`'s checkbox and this bar's pre-existing page
//   implementation already made.
library;

import 'package:flutter/material.dart';

import '../tokens/colors.dart';
import '../tokens/shape.dart';
import '../tokens/spacing.dart';
import '../tokens/typography.dart';

/// `titleCase` ported verbatim from the prototype: trim, collapse internal
/// whitespace runs to a single space, then uppercase the first letter of
/// every word.
String fmTitleCase(String s) {
  final String trimmed = s.trim().replaceAll(RegExp(r'\s+'), ' ');
  return trimmed.replaceAllMapped(
    RegExp(r'\b\w'),
    (Match m) => m.group(0)!.toUpperCase(),
  );
}

/// The Lists Home add-list bar: a floating-label "Name" field (placeholder
/// "Add a list") plus a submit button, Enter-to-submit, title-casing the
/// name at submit time. See
/// `specs/008-design-system-component-library/extractions/ListsHome.md`
/// for the full anatomy/behavior extraction this implements.
class FmAddListBar extends StatefulWidget {
  const FmAddListBar({required this.onSubmit, super.key});

  /// Invoked with the trimmed, title-cased list name (`addList()`'s
  /// `titleCase(raw)`). Never invoked for an empty/whitespace-only field.
  final ValueChanged<String> onSubmit;

  @override
  State<FmAddListBar> createState() => _FmAddListBarState();
}

class _FmAddListBarState extends State<FmAddListBar> {
  final TextEditingController _controller = TextEditingController();

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onChanged);
  }

  @override
  void dispose() {
    _controller.removeListener(_onChanged);
    _controller.dispose();
    super.dispose();
  }

  void _onChanged() => setState(() {});

  bool get _canSubmit => _controller.text.trim().isNotEmpty;

  void _submit() {
    final String raw = _controller.text.trim();
    if (raw.isEmpty) {
      return;
    }
    _controller.clear();
    widget.onSubmit(fmTitleCase(raw));
  }

  @override
  Widget build(BuildContext context) {
    final FmColorScheme colors = context.fmColors;
    final bool canSubmit = _canSubmit;

    return ColoredBox(
      color: colors.canvas,
      child: Container(
        padding: const EdgeInsets.fromLTRB(
          FmSpacing.addBarPadX,
          FmSpacing.addBarPadTop,
          FmSpacing.addBarPadX,
          FmSpacing.addBarPadBottom,
        ),
        decoration: BoxDecoration(
          border: Border(
            top: BorderSide(color: colors.border, width: FmBorderWidth.divider),
          ),
        ),
        child: Row(
          spacing: FmSpacing.addBarGap,
          children: <Widget>[
            Expanded(
              child: SizedBox(
                height: FmSpacing.addBarFieldHeight,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: colors.border,
                    borderRadius:
                        BorderRadius.circular(FmSpacing.addBarFieldRadius),
                  ),
                  child: Stack(
                    children: <Widget>[
                      Positioned(
                        top: FmSpacing.addBarLabelTop,
                        left: FmSpacing.addBarLabelLeft,
                        child: IgnorePointer(
                          child: Text(
                            'Name',
                            style: FmTypography.addBarLabel
                                .copyWith(color: colors.textMuted),
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(
                          FmSpacing.addBarInputPadX,
                          FmSpacing.addBarInputPadTop,
                          FmSpacing.addBarInputPadX,
                          FmSpacing.addBarInputPadBottom,
                        ),
                        child: TextField(
                          key: const Key('fm-add-list-bar-input'),
                          controller: _controller,
                          onSubmitted: (_) => _submit(),
                          textInputAction: TextInputAction.done,
                          style: FmTypography.addBarInput
                              .copyWith(color: colors.textPrimary),
                          decoration: InputDecoration(
                            isDense: true,
                            isCollapsed: true,
                            border: InputBorder.none,
                            hintText: 'Add a list',
                            hintStyle: FmTypography.addBarInput
                                .copyWith(color: colors.textFaint),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            GestureDetector(
              key: const Key('fm-add-list-bar-submit'),
              onTap: canSubmit ? _submit : null,
              child: AnimatedContainer(
                duration: FmMotion.addButtonBg,
                curve: FmMotion.addButtonBgCurve,
                width: FmSpacing.addBarFieldHeight,
                height: FmSpacing.addBarFieldHeight,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: canSubmit ? colors.green : colors.border,
                  borderRadius:
                      BorderRadius.circular(FmSpacing.addBarFieldRadius),
                ),
                child: CustomPaint(
                  size: const Size(24, 24),
                  painter: _PlusPainter(
                    color: canSubmit ? colors.canvas : colors.textMuted,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// `M12 5v14` + `M5 12h14`, 24x24 viewBox, `stroke-width:2.6`.
class _PlusPainter extends CustomPainter {
  const _PlusPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.6 * size.width / 24
      ..strokeCap = StrokeCap.round;
    double x(double v) => size.width * (v / 24);
    double y(double v) => size.height * (v / 24);

    canvas
      ..drawLine(Offset(x(12), y(5)), Offset(x(12), y(19)), paint)
      ..drawLine(Offset(x(5), y(12)), Offset(x(19), y(12)), paint);
  }

  @override
  bool shouldRepaint(_PlusPainter oldDelegate) => oldDelegate.color != color;
}
