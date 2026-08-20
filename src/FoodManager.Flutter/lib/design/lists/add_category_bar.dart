// Source: Claude Design project containing the working prototype
// (766524e8-d2c7-4bfd-afa8-538a20382724), `Food Manager.dc.html`'s
// "ADD CATEGORY BAR" block (lines ~355-365) and its `onNewCatInput`/
// `onNewCatKey`/`addCat`/`titleCase` handlers (lines ~1294-1316), read
// 2026-08-15. Full extraction at `specs/008-design-system-component-
// library/extractions/CategoriesPage.md`.
//
// Translation decisions:
// - No floating "Name" label, unlike `FmAddListBar`/the shopping-list add
//   bar — confirmed by grep: the "ADD CATEGORY BAR" block has no label
//   `<div>` sibling to its `<input>`, unlike "ADD LIST BAR"'s. This is a
//   plain placeholder-only field.
// - Submit button is a `9999px` pill (`addCatBtnStyle.borderRadius`), not
//   `FmAddListBar`'s `10px`-radius square — a genuinely different shape,
//   so the button isn't reused, only the 120ms background-transition
//   token (`FmMotion.addButtonBg`/`addButtonBgCurve`) is.
// - Title-casing happens once, at submit time, via the exact same
//   `fmTitleCase` helper `FmAddListBar` already exports (`addCat()` calls
//   the prototype's own `titleCase(raw)`, identical function to
//   `addList()`'s) — reused here rather than reimplemented.
// - Placeholder copy is "New category…" (not "Add a category…", a real
//   gap in the pre-existing page's own ad-hoc add bar — see the
//   extraction spec §1 for the trace).
library;

import 'package:flutter/material.dart';

import '../tokens/colors.dart';
import '../tokens/shape.dart';
import '../tokens/spacing.dart';
import 'add_list_bar.dart' show fmTitleCase;

/// The Categories-management screen's add-category bar: a plain
/// placeholder-only field ("New category…") plus a round submit button,
/// Enter-to-submit, title-casing the name at submit time. See
/// `specs/008-design-system-component-library/extractions/
/// CategoriesPage.md` for the full anatomy/behavior extraction this
/// implements.
class FmAddCategoryBar extends StatefulWidget {
  const FmAddCategoryBar({required this.onSubmit, super.key});

  /// Invoked with the trimmed, title-cased category name (`addCat()`'s
  /// `titleCase(raw)`). Never invoked for an empty/whitespace-only field.
  final ValueChanged<String> onSubmit;

  @override
  State<FmAddCategoryBar> createState() => _FmAddCategoryBarState();
}

class _FmAddCategoryBarState extends State<FmAddCategoryBar> {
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
                height: 48,
                child: TextField(
                  key: const Key('fm-add-category-bar-input'),
                  controller: _controller,
                  onSubmitted: (_) => _submit(),
                  textInputAction: TextInputAction.done,
                  style: TextStyle(color: colors.textPrimary, fontSize: 15),
                  decoration: InputDecoration(
                    filled: true,
                    fillColor: colors.surfaceCard,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                    isDense: true,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.zero,
                      borderSide: BorderSide(color: colors.border),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.zero,
                      borderSide: BorderSide(color: colors.border),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.zero,
                      borderSide: BorderSide(color: colors.border),
                    ),
                    hintText: 'New category…',
                    hintStyle: TextStyle(color: colors.textFaint, fontSize: 15),
                  ),
                ),
              ),
            ),
            GestureDetector(
              key: const Key('fm-add-category-bar-submit'),
              onTap: canSubmit ? _submit : null,
              child: AnimatedContainer(
                duration: FmMotion.addButtonBg,
                curve: FmMotion.addButtonBgCurve,
                width: 56,
                height: 48,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: canSubmit ? colors.green : colors.greenMuted,
                  borderRadius: BorderRadius.circular(9999),
                ),
                child: CustomPaint(
                  // The prototype's "ADD CATEGORY BAR" `<svg>` hardcodes
                  // `stroke="#181a20"` with no conditional expression, but
                  // that literal is only legible against the prototype's
                  // one (dark-only) surface — `checkGlyph` is a
                  // theme-dependent token that flips to white in light
                  // theme, which read as a near-invisible white-on-pastel
                  // icon against `greenMuted`'s light-theme value (critic
                  // review, 2026-08-15). Contrast-aware instead, matching
                  // `FmAddListBar`'s already-correct equivalent icon.
                  size: const Size(22, 22),
                  painter: _PlusPainter(
                    color: canSubmit ? colors.checkGlyph : colors.textMuted,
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

/// `M12 5v14` + `M5 12h14`, 24x24 viewBox, `stroke-width:2.4` — matches
/// the pre-existing page's own `_PlusIconPainter` exactly.
class _PlusPainter extends CustomPainter {
  const _PlusPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4 * size.width / 22
      ..strokeCap = StrokeCap.round;
    final Offset center = Offset(size.width / 2, size.height / 2);
    canvas
      ..drawLine(Offset(center.dx, 0), Offset(center.dx, size.height), paint)
      ..drawLine(Offset(0, center.dy), Offset(size.width, center.dy), paint);
  }

  @override
  bool shouldRepaint(_PlusPainter oldDelegate) => oldDelegate.color != color;
}
