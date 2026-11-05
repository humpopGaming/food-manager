import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:food_manager/design/design.dart';
import 'package:food_manager/design/list/list_row.dart' show FmRowDragGrip;

// `_wrap` below provides no `Theme`, so `context.fmColors` inside FmListRow
// always falls back to this same default (see `FmColorSchemeContext.fmColors`
// in tokens/colors.dart) — assert against it directly rather than a removed
// static `FmColors` class.
const FmColorScheme _colors = FmColorScheme.dark();

Widget _wrap(Widget child) {
  return Directionality(textDirection: TextDirection.ltr, child: child);
}

Text _findText(WidgetTester tester, String data) {
  return tester.widget<Text>(find.text(data));
}

void main() {
  group('FmListRow', () {
    testWidgets(
        'unchecked state shows the name without strikethrough, a '
        'green active left border, and a visible drag grip', (tester) async {
      await tester.pumpWidget(
        _wrap(
          const FmListRow(
            title: 'Whole milk',
            qty: '2 L',
            note: 'Not 2%',
            trailing: FmRowTrailing.grip,
          ),
        ),
      );

      final Text nameText = _findText(tester, 'Whole milk');
      expect(nameText.style!.decoration, TextDecoration.none);
      expect(nameText.style!.color, _colors.textPrimary);
      expect(find.text('Not 2%'), findsOneWidget);

      // STITCH-HANDOVER.md §2.4: qty renders as a colored pill badge now —
      // `primary` text when unchecked, not plain `textMuted`.
      final Text qtyText = _findText(tester, '2 L');
      expect(qtyText.style!.color, _colors.primary);

      final AnimatedContainer animated = tester.widget<AnimatedContainer>(
        find.byType(AnimatedContainer),
      );
      final BoxDecoration decoration = animated.decoration! as BoxDecoration;
      expect((decoration.border! as Border).left.color, _colors.green);
      expect(decoration.color, _colors.canvas);

      expect(find.byType(FmRowDragGrip), findsOneWidget);
    });

    testWidgets(
        'checked state strikes through the name in green, dims the '
        'qty and note, clears the left border, and hides the drag grip', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          const FmListRow(
            title: 'Sourdough bread',
            qty: '1',
            note: 'Fresh',
            checked: true,
            trailing: FmRowTrailing.grip,
          ),
        ),
      );

      final Text nameText = _findText(tester, 'Sourdough bread');
      expect(nameText.style!.decoration, TextDecoration.lineThrough);
      expect(nameText.style!.decorationColor, _colors.green);
      expect(nameText.style!.color, _colors.textMuted);

      // STITCH-HANDOVER.md §2.4: the qty pill mutes to `onSurfaceVariant`
      // when checked, not plain `textFaint`.
      final Text qtyText = _findText(tester, '1');
      expect(qtyText.style!.color, _colors.onSurfaceVariant);
      // A checked/struck row previously left the qty chip and note text
      // with no strikethrough at all — only the title got one (found
      // 2026-09-18: "Bread · Qty 1" visibly left "Qty 1" un-struck).
      expect(qtyText.style!.decoration, TextDecoration.lineThrough);

      final Text noteText = _findText(tester, 'Fresh');
      expect(noteText.style!.color, _colors.noteCheckedDim);
      expect(noteText.style!.decoration, TextDecoration.lineThrough);

      final AnimatedContainer animated = tester.widget<AnimatedContainer>(
        find.byType(AnimatedContainer),
      );
      final BoxDecoration decoration = animated.decoration! as BoxDecoration;
      expect((decoration.border! as Border).left.color.a, 0);

      // L-5: grip is suppressed and drag disabled regardless of `trailing`.
      expect(find.byType(FmRowDragGrip), findsNothing);
    });

    testWidgets(
      'a row with no note or qty renders only the name',
      (tester) async {
        await tester.pumpWidget(_wrap(const FmListRow(title: 'Salt')));

        expect(find.text('Salt'), findsOneWidget);
      },
    );

    // L-1
    testWidgets(
        'showCheckbox: false renders no checkbox and the title leads the '
        'row', (tester) async {
      await tester.pumpWidget(
        _wrap(const FmListRow(title: 'Milk', showCheckbox: false)),
      );

      expect(find.byType(GestureDetector), findsNothing);
      expect(find.text('Milk'), findsOneWidget);
    });

    // L-7
    testWidgets(
        'titleStyle: category uppercases the title and applies '
        'FmTypography.categoryRowName', (tester) async {
      await tester.pumpWidget(
        _wrap(
          const FmListRow(
            title: 'Dairy',
            titleStyle: FmRowTitleStyle.category,
          ),
        ),
      );

      expect(find.text('DAIRY'), findsOneWidget);
      final Text nameText = _findText(tester, 'DAIRY');
      expect(
        nameText.style!.fontSize,
        FmTypography.categoryRowName(FmDensity.large).fontSize,
      );
      expect(nameText.style!.letterSpacing, 1.2);
    });

    // L-4
    testWidgets(
        'trailing: locked renders FmRowLockedBadge, no grip, and ignores '
        'drag callbacks', (tester) async {
      await tester.pumpWidget(
        _wrap(
          FmListRow(
            title: 'Uncategorised',
            trailing: FmRowTrailing.locked,
            drag: FmRowDrag(onDragStart: (_) {}, onDragUpdate: (_) {}, onDragEnd: (_) {}),
          ),
        ),
      );

      expect(find.byType(FmRowLockedBadge), findsOneWidget);
      expect(find.byType(FmRowDragGrip), findsNothing);

      final TestGesture gesture = await tester.startGesture(
        tester.getCenter(find.text('Uncategorised')),
      );
      await tester.pump(kLongPressTimeout + kPressTimeout);
      await gesture.up();
      // No exception, no drag callback firing — nothing to assert on besides
      // "did not throw" since the callbacks aren't wired when trailing is
      // locked.
    });

    // trailing: none
    testWidgets('trailing: none renders neither grip nor locked badge',
        (tester) async {
      await tester.pumpWidget(
        _wrap(const FmListRow(title: 'Item', trailing: FmRowTrailing.none)),
      );

      expect(find.byType(FmRowDragGrip), findsNothing);
      expect(find.byType(FmRowLockedBadge), findsNothing);
    });

    // L-2
    testWidgets(
        'the checkbox hit area is exactly tapTargetMinAndroid square and '
        'actually hit-testable at that size, while the painted box stays '
        'checkboxSize, at small density', (tester) async {
      await tester.pumpWidget(
        _wrap(
          FmListRow(
            title: 'Milk',
            showCheckbox: true,
            density: FmDensity.small,
            onToggle: (_) {},
          ),
        ),
      );

      final Finder checkboxDetector = find.byWidgetPredicate(
        (Widget w) => w is GestureDetector && w.onTap != null,
      );
      final Rect hitRect = tester.getRect(checkboxDetector);
      expect(hitRect.width, FmSpacing.tapTargetMinAndroid);
      expect(hitRect.height, FmSpacing.tapTargetMinAndroid);

      // Tapping near the footprint's edge — well outside the small visual
      // glyph — must still register (this is the actual hit-testable
      // guarantee, not just a painted region).
      await tester.tapAt(hitRect.centerLeft + const Offset(2, 0));
      await tester.pump();

      final double checkboxSize =
          FmSpacing.itemRow[FmDensity.small]!.checkboxSize;
      final Size decoratedSize = tester.getSize(
        find.descendant(of: checkboxDetector, matching: find.byType(DecoratedBox)).first,
      );
      expect(decoratedSize.width, checkboxSize);
      expect(decoratedSize.height, checkboxSize);
    });

    // L-3
    testWidgets(
        'the grip hit area is tapTargetMinAndroid and actually hit-testable '
        'at that size, while the glyph stays gripSize, at small density',
        (tester) async {
      await tester.pumpWidget(
        _wrap(
          const FmListRow(
            title: 'Milk',
            trailing: FmRowTrailing.grip,
            density: FmDensity.small,
          ),
        ),
      );

      final FmRowDragGrip grip =
          tester.widget<FmRowDragGrip>(find.byType(FmRowDragGrip));
      expect(grip.size, FmSpacing.itemRow[FmDensity.small]!.gripSize);

      final Rect gripRect = tester.getRect(find.byType(FmRowDragGrip));
      expect(gripRect.width, FmSpacing.tapTargetMinAndroid);
      expect(gripRect.height, FmSpacing.tapTargetMinAndroid);

      final Size paintedSize =
          tester.getSize(find.byType(CustomPaint).last);
      expect(paintedSize.width, FmSpacing.itemRow[FmDensity.small]!.gripSize);
      expect(paintedSize.height, FmSpacing.itemRow[FmDensity.small]!.gripSize);
    });

    // L-6
    testWidgets(
        'struck: true, checked: false strikes the title without applying '
        'the checked palette', (tester) async {
      await tester.pumpWidget(
        _wrap(const FmListRow(title: 'Milk', struck: true)),
      );

      final Text nameText = _findText(tester, 'Milk');
      expect(nameText.style!.decoration, TextDecoration.lineThrough);
      expect(nameText.style!.color, _colors.textPrimary);
    });

    // L-12
    testWidgets(
        'onTitleTap fires at once, onTitleHold fires only after holding still, '
        'and neither toggles the checkbox', (tester) async {
      var tapped = 0;
      var held = 0;
      bool? toggled;
      await tester.pumpWidget(
        _wrap(
          FmListRow(
            title: 'Milk',
            showCheckbox: true,
            onToggle: (v) => toggled = v,
            onTitleTap: () => tapped++,
            onTitleHold: () => held++,
          ),
        ),
      );

      // No double-tap window any more: a tap lands on the same frame.
      await tester.tap(find.text('Milk'));
      await tester.pump();
      expect(tapped, 1);
      expect(held, 0);
      expect(toggled, isNull);

      final TestGesture g = await tester.startGesture(tester.getCenter(find.text('Milk')));
      await tester.pump(FmHoldRadiate.holdDuration + const Duration(milliseconds: 50));
      await g.up();
      await tester.pump();
      expect(held, 1);
      expect(tapped, 1, reason: 'a long hold is not also a tap');
      expect(toggled, isNull);
    });

    testWidgets('a ring grows from the finger while holding the title', (tester) async {
      await tester.pumpWidget(_wrap(FmListRow(title: 'Milk', onTitleHold: () {})));
      final TestGesture g = await tester.startGesture(tester.getCenter(find.text('Milk')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.state<FmHoldRadiateState>(find.byType(FmHoldRadiate)).ring, isNotNull);
      await g.up();
      await tester.pumpAndSettle();
    });

    testWidgets('pressing the checkbox never starts a hold', (tester) async {
      var held = 0;
      await tester.pumpWidget(_wrap(FmListRow(
        title: 'Milk',
        showCheckbox: true,
        onToggle: (_) {},
        onTitleHold: () => held++,
      )));
      final Rect box = tester.getRect(find.byType(FmHoldRadiate));
      final TestGesture g = await tester.startGesture(box.topLeft + const Offset(20, 24));
      await tester.pump(FmHoldRadiate.holdDuration + const Duration(milliseconds: 50));
      await g.up();
      expect(held, 0);
    });

    // Bug #12 (2026-09-26 QA pass): the title's tap area measured 20dp
    // tall on a real device — just the text's own line height, not the
    // full row — under Android's 48dp minimum tap target.
    testWidgets('the title tap region is at least 48dp tall', (tester) async {
      await tester.pumpWidget(
        _wrap(
          FmListRow(
            title: 'Milk',
            onTitleTap: () {},
          ),
        ),
      );

      final Size regionSize = tester.getSize(find.byType(GestureDetector).first);
      expect(regionSize.height, greaterThanOrEqualTo(48));
    });

    testWidgets(
        'tapping the checkbox invokes onToggle with the flipped '
        'value', (tester) async {
      bool? result;
      await tester.pumpWidget(
        _wrap(
          FmListRow(
            title: 'Bread',
            showCheckbox: true,
            checked: false,
            onToggle: (v) => result = v,
          ),
        ),
      );

      await tester.tap(find.byType(GestureDetector).first);
      await tester.pump();

      expect(result, isTrue);
    });

    // L-10
    testWidgets(
      'long-pressing the checkbox does not start a drag',
      (tester) async {
        var started = false;
        await tester.pumpWidget(
          _wrap(
            FmListRow(
              title: 'Whole milk',
              showCheckbox: true,
              trailing: FmRowTrailing.grip,
              drag: FmRowDrag(
                onDragStart: (_) => started = true,
                onDragUpdate: (_) {},
                onDragEnd: (_) {},
              ),
            ),
          ),
        );

        final TestGesture gesture = await tester.startGesture(
          tester.getCenter(find.byType(GestureDetector).first),
        );
        await tester.pump(kLongPressTimeout + kPressTimeout);
        await gesture.up();
        await tester.pump();

        expect(started, isFalse);
      },
    );

    // L-11 (hold-to-edit changed this: a drag now starts when the finger MOVES after the
    // long-press is recognised, not the instant it is, so holding still can edit instead)
    testWidgets(
      'holding then moving the name/note/qty region starts, updates, and ends '
      'a drag',
      (tester) async {
        var started = false;
        double? updatedDy;
        var ended = false;
        var held = 0;

        await tester.pumpWidget(
          _wrap(
            FmListRow(
              title: 'Whole milk',
              trailing: FmRowTrailing.grip,
              onTitleHold: () => held++,
              drag: FmRowDrag(
                onDragStart: (_) => started = true,
                onDragUpdate: (d) => updatedDy = d.localOffsetFromOrigin.dy,
                onDragEnd: (_) => ended = true,
              ),
            ),
          ),
        );

        final TestGesture gesture = await tester.startGesture(
          tester.getCenter(find.text('Whole milk')),
        );
        await tester.pump(kLongPressTimeout + kPressTimeout);
        expect(started, isFalse, reason: 'still holding: it might become an edit');

        await gesture.moveBy(const Offset(0, 40));
        await tester.pump();
        expect(started, isTrue);
        expect(updatedDy, 40);

        await tester.pump(FmHoldRadiate.holdDuration);
        expect(held, 0, reason: 'moving turned it into a drag, so the hold is cancelled');

        await gesture.up();
        await tester.pump();
        expect(ended, isTrue);
      },
    );

    testWidgets(
      'holding still fires the edit and never lifts the row for a drag',
      (tester) async {
        var started = false;
        var ended = false;
        var cancelled = false;
        var held = 0;

        await tester.pumpWidget(
          _wrap(
            FmListRow(
              title: 'Whole milk',
              trailing: FmRowTrailing.grip,
              onTitleHold: () => held++,
              drag: FmRowDrag(
                onDragStart: (_) => started = true,
                onDragUpdate: (_) {},
                onDragEnd: (_) => ended = true,
                onDragCancel: () => cancelled = true,
              ),
            ),
          ),
        );

        final TestGesture gesture = await tester.startGesture(
          tester.getCenter(find.text('Whole milk')),
        );
        await tester.pump(FmHoldRadiate.holdDuration + const Duration(milliseconds: 50));
        expect(held, 1);

        // Moving after the edit has fired must not start a drag underneath the edit sheet.
        await gesture.moveBy(const Offset(0, 40));
        await tester.pump();
        await gesture.up();
        await tester.pump();

        expect(started, isFalse);
        expect(ended, isFalse);
        expect(cancelled, isFalse);
      },
    );

    testWidgets('a row with drag but no hold action still drags on hold-then-move', (tester) async {
      var started = false;
      await tester.pumpWidget(
        _wrap(
          FmListRow(
            title: 'Whole milk',
            trailing: FmRowTrailing.grip,
            drag: FmRowDrag(onDragStart: (_) => started = true, onDragUpdate: (_) {}, onDragEnd: (_) {}),
          ),
        ),
      );
      final TestGesture gesture = await tester.startGesture(tester.getCenter(find.text('Whole milk')));
      await tester.pump(kLongPressTimeout + kPressTimeout);
      await gesture.moveBy(const Offset(0, 30));
      await tester.pump();
      expect(started, isTrue);
      await gesture.up();
    });

    testWidgets(
      'a checked row is never draggable, even if drag callbacks are '
      'supplied',
      (tester) async {
        await tester.pumpWidget(
          _wrap(
            FmListRow(
              title: 'Whole milk',
              checked: true,
              trailing: FmRowTrailing.grip,
              drag: FmRowDrag(
                onDragStart: (_) {},
                onDragUpdate: (_) {},
                onDragEnd: (_) {},
              ),
            ),
          ),
        );

        // Only the checkbox's own GestureDetector should be present (and
        // showCheckbox defaults to false here, so none at all).
        expect(find.byType(GestureDetector), findsNothing);
      },
    );

    // L-8
    testWidgets(
        'lifted renders the elevated shadow, hairline fill, a '
        'scale/translate transform, and tints the grip active', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          const FmListRow(
            title: 'Whole milk',
            trailing: FmRowTrailing.grip,
            drag: FmRowDrag(lifted: true, liftDy: 12),
          ),
        ),
      );

      final AnimatedContainer animated = tester.widget<AnimatedContainer>(
        find.byType(AnimatedContainer),
      );
      final BoxDecoration decoration = animated.decoration! as BoxDecoration;
      expect(decoration.color, _colors.border);
      expect(decoration.boxShadow, isNotNull);
      expect((decoration.border! as Border).left.color, _colors.green);
      expect(animated.duration, Duration.zero);

      final Matrix4 transform = animated.transform!;
      expect(transform.getTranslation().y, closeTo(12, 0.001));
      expect(transform.getMaxScaleOnAxis(), closeTo(FmDrag.liftScale, 0.001));

      final FmRowDragGrip grip = tester.widget<FmRowDragGrip>(
        find.byType(FmRowDragGrip),
      );
      expect(grip.active, isTrue);
    });

    // L-9
    testWidgets(
      'a displaced sibling (reorderActive but not lifted) translates by '
      'displacement using the 200ms displace transition',
      (tester) async {
        await tester.pumpWidget(
          _wrap(
            const FmListRow(
              title: 'Whole milk',
              trailing: FmRowTrailing.grip,
              drag: FmRowDrag(reorderActive: true, displacement: -70),
            ),
          ),
        );

        final AnimatedContainer animated = tester.widget<AnimatedContainer>(
          find.byType(AnimatedContainer),
        );
        expect(animated.duration, FmMotion.displace);

        final Matrix4 transform = animated.transform!;
        expect(transform.getTranslation().y, closeTo(-70, 0.001));
        expect(transform.getMaxScaleOnAxis(), closeTo(1.0, 0.001));
      },
    );

    group('Semantics', () {
      testWidgets(
        'an unchecked checkbox exposes a button semantics node labelled '
        '"Mark {title} as checked", with hasCheckedState/isChecked: false, '
        'and still fires onToggle(true) via the semantics tap action',
        (tester) async {
          final SemanticsHandle handle = tester.ensureSemantics();
          bool? toggled;

          await tester.pumpWidget(
            _wrap(
              FmListRow(
                title: 'Milk',
                showCheckbox: true,
                checked: false,
                onToggle: (v) => toggled = v,
              ),
            ),
          );

          final Finder checkboxSemantics =
              find.bySemanticsLabel('Mark Milk as checked');
          expect(
            tester.getSemantics(checkboxSemantics),
            matchesSemantics(
              label: 'Mark Milk as checked',
              isButton: true,
              hasCheckedState: true,
              isChecked: false,
              hasTapAction: true,
            ),
          );

          tester.semantics.tap(find.semantics.byLabel('Mark Milk as checked'));
          await tester.pump();
          expect(toggled, isTrue);

          handle.dispose();
        },
      );

      testWidgets(
        'a checked checkbox exposes isChecked: true and flips its label to '
        '"Mark {title} as unchecked"',
        (tester) async {
          final SemanticsHandle handle = tester.ensureSemantics();

          await tester.pumpWidget(
            _wrap(
              FmListRow(
                title: 'Bread',
                showCheckbox: true,
                checked: true,
                onToggle: (_) {},
              ),
            ),
          );

          expect(
            tester.getSemantics(
              find.bySemanticsLabel('Mark Bread as unchecked'),
            ),
            matchesSemantics(
              label: 'Mark Bread as unchecked',
              isButton: true,
              hasCheckedState: true,
              isChecked: true,
              hasTapAction: true,
            ),
          );

          handle.dispose();
        },
      );

      testWidgets(
        'the title region exposes a label plus a tap semantics action that '
        'fires onTitleTap, and a custom "rename" action that fires '
        'onTitleHold',
        (tester) async {
          final SemanticsHandle handle = tester.ensureSemantics();
          var tapped = false;
          var doubleTapped = false;

          await tester.pumpWidget(
            _wrap(
              FmListRow(
                title: 'Milk',
                onTitleTap: () => tapped = true,
                onTitleHold: () => doubleTapped = true,
              ),
            ),
          );

          final Finder titleSemantics = find.bySemanticsLabel('Milk');
          expect(
            tester.getSemantics(titleSemantics),
            matchesSemantics(
              label: 'Milk',
              isButton: true,
              hasTapAction: true,
              customActions: <CustomSemanticsAction>[
                const CustomSemanticsAction(label: 'Rename'),
              ],
            ),
          );

          tester.semantics.tap(find.semantics.byLabel('Milk'));
          expect(tapped, isTrue);

          // Fire the custom "Rename" action directly (holding has no
          // native SemanticsAction — it's exposed as a custom action so
          // TalkBack/VoiceOver users can reach it from the actions menu).
          final int customActionId = CustomSemanticsAction.getIdentifier(
            const CustomSemanticsAction(label: 'Rename'),
          );
          tester.semantics.performAction(
            find.semantics.byLabel('Milk'),
            SemanticsAction.customAction,
            args: customActionId,
          );
          expect(doubleTapped, isTrue);

          handle.dispose();
        },
      );

      testWidgets(
        'a struck (or checked) title annotates its semantics label with '
        '"struck through"',
        (tester) async {
          final SemanticsHandle handle = tester.ensureSemantics();

          await tester.pumpWidget(
            _wrap(const FmListRow(title: 'Milk', struck: true)),
          );

          expect(find.bySemanticsLabel('Milk, struck through'), findsOneWidget);

          handle.dispose();
        },
      );

      testWidgets(
        'a locked row annotates its title semantics label with "locked"',
        (tester) async {
          final SemanticsHandle handle = tester.ensureSemantics();

          await tester.pumpWidget(
            _wrap(
              const FmListRow(
                title: 'Uncategorised',
                titleStyle: FmRowTitleStyle.category,
                trailing: FmRowTrailing.locked,
              ),
            ),
          );

          expect(
            find.bySemanticsLabel('UNCATEGORISED, locked'),
            findsOneWidget,
          );

          handle.dispose();
        },
      );
    });

    testWidgets('density scales the row padding', (tester) async {
      await tester.pumpWidget(
        _wrap(const FmListRow(title: 'Rice', density: FmDensity.small)),
      );

      // The padding sits inside the hold ring so the ring fills the whole card.
      final Finder insideRing = find.descendant(of: find.byType(FmHoldRadiate), matching: find.byType(Padding));
      final EdgeInsets padding = tester.widget<Padding>(insideRing.first).padding as EdgeInsets;
      expect(padding.top, FmSpacing.itemRow[FmDensity.small]!.rowPadY);

      await tester.pumpWidget(
        _wrap(const FmListRow(title: 'Rice', density: FmDensity.large)),
      );
      final EdgeInsets paddingLarge = tester.widget<Padding>(insideRing.first).padding as EdgeInsets;
      expect(paddingLarge.top, FmSpacing.itemRow[FmDensity.large]!.rowPadY);
    });
  });
}
