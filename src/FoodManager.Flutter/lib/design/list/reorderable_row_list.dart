// Source: Claude Design project containing the working prototype
// (766524e8-d2c7-4bfd-afa8-538a20382724), `Food Manager.dc.html`'s
// `rowDown`/`rowMove`/`rowUp`/`rowCancel` drag engine, read 2026-08-09,
// per spec 010-unify-list-row-component.
//
// Translation decisions (see specs/010-unify-list-row-component/research.md
// for the full rationale — R1-R7):
// - Drop resolution is geometric (hit-testing the pointer against the live
//   `RenderBox` bounds of currently laid-out rows), in the page's flat row
//   index space — NOT the prototype's uniform-`rowH` index arithmetic. The
//   prototype's own math only holds for uniform-height rows within a single
//   category; this app's shopping list is heterogeneous (headers, notices,
//   a footer spacer interleaved with item rows), so geometry is used
//   instead. This is also what makes cross-category drop (FR-008) and
//   auto-scroll (FR-011) fall out for free — see research.md R1.
// - Auto-scroll (`FmDrag.autoScrollEdge`/`autoScrollMaxVelocity`) has NO
//   prototype source (confirmed absent — see tokens/shape.dart's header)
//   and is a mandated Android addition for FR-011.
// - `(oldIndex, newIndex)` is emitted in `ReorderableListView`'s own
//   index convention (contract C-1) specifically so both pages' existing
//   `_handleReorder` methods work unchanged — this is the single most
//   important contract in the feature; see research.md R1 and the
//   contract file's C-1 row.
library;

import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../tokens/shape.dart';

/// The per-row drag state [FmReorderableRowList] hands to its `itemBuilder`,
/// bundling both the visual state and the gesture callbacks so a page
/// forwards one object rather than eight props.
class FmRowDrag {
  const FmRowDrag({
    this.lifted = false,
    this.liftDy = 0,
    this.tiltDegrees = 0,
    this.reorderActive = false,
    this.displacement = 0,
    this.onDragStart,
    this.onDragUpdate,
    this.onDragEnd,
    this.onDragCancel,
  });

  /// This row is the one currently being long-press-dragged.
  final bool lifted;

  /// Live vertical offset of the lifted row from its resting position
  /// (includes any auto-scroll compensation). 0 unless [lifted].
  final double liftDy;

  /// Live rotation, in degrees, for the lifted row — see
  /// `FmDrag.maxTiltDegrees`'s doc comment. 0 unless [lifted].
  final double tiltDegrees;

  /// True while any drag is in flight in this list — selects the
  /// [FmMotion.displace] transition over `Duration.zero`.
  final bool reorderActive;

  /// Vertical shift for this row to open the gap: `±draggedRowHeight`, or 0.
  /// Ignored while [lifted].
  final double displacement;

  /// Null when this row cannot start a drag (`canDrag(index) == false`,
  /// checked, or locked).
  final GestureLongPressStartCallback? onDragStart;
  final GestureLongPressMoveUpdateCallback? onDragUpdate;
  final GestureLongPressEndCallback? onDragEnd;
  final VoidCallback? onDragCancel;

  /// All flags false/0, all callbacks null — for rows that never
  /// participate in reordering (headers, notices, the footer spacer).
  static const FmRowDrag disabled = FmRowDrag();
}

/// The long-press + pan reorder engine (spec 010). Replaces
/// `ReorderableListView` on both `ShoppingListPage` and
/// `CategoryManagementPage`.
///
/// Owns its own [ScrollController] so it is self-contained and directly
/// testable (research.md R2). Resolves the drop target geometrically every
/// pointer update by hit-testing against the live `RenderBox` bounds of the
/// currently laid-out rows (research.md R1), and emits `onReorder` using
/// `ReorderableListView`'s own `(oldIndex, newIndex)` convention (contract
/// C-1) so `ShoppingListPage._handleReorder`/`_applyReorder` and
/// `CategoryManagementPage._handleReorder` work completely unchanged.
class FmReorderableRowList extends StatefulWidget {
  const FmReorderableRowList({
    required this.itemCount,
    required this.itemBuilder,
    required this.onReorder,
    this.canDrag,
    this.canDropAt,
    this.onDragStarted,
    this.onDragEnded,
    this.padding,
    super.key,
  });

  final int itemCount;

  /// Builds row [index]; [FmRowDrag] carries that row's current drag
  /// visuals + gesture callbacks (or [FmRowDrag.disabled]).
  final Widget Function(BuildContext context, int index, FmRowDrag drag)
      itemBuilder;

  /// `newIndex` is counted against the pre-removal list — identical to
  /// what `ReorderableListView.onReorderItem` would have passed (contract
  /// C-1).
  final void Function(int oldIndex, int newIndex) onReorder;

  /// May row [index] start a drag? `null` => every row is draggable.
  final bool Function(int index)? canDrag;

  /// May a drag settle at row [index]? Defaults to [canDrag].
  final bool Function(int index)? canDropAt;

  /// Fired once per drag, at lift, with the origin index (e.g.
  /// `HapticFeedback.lightImpact()`).
  final ValueChanged<int>? onDragStarted;

  /// Fired once per drag, at release/settle, with the origin index (e.g.
  /// a lighter `HapticFeedback.selectionClick()` bookend to
  /// [onDragStarted] — MOTION-HAPTICS-SOUND-AUDIT.md §1). Fires whether or
  /// not the drop actually changed the row's position.
  final ValueChanged<int>? onDragEnded;

  final EdgeInsets? padding;

  @override
  State<FmReorderableRowList> createState() => _FmReorderableRowListState();
}

/// Mutable state for one live drag session (data-model.md §4). Only one
/// session can exist at a time.
class _DragSession {
  _DragSession({
    required this.originIndex,
    required this.rowHeight,
    required this.pressGlobalY,
  }) : pointerGlobalY = pressGlobalY;

  final int originIndex;
  final double rowHeight;
  final double pressGlobalY;

  double pointerGlobalY;
  int? targetIndex;

  /// Sum of auto-scroll jumps since press, so the lifted row tracks the
  /// finger while the list moves beneath it.
  double accumulatedScrollDelta = 0;

  double get liftDy =>
      (pointerGlobalY - pressGlobalY) + accumulatedScrollDelta;

  /// Wall-clock time of the last `onDragUpdate`, for computing pointer
  /// velocity between discrete gesture callbacks. Null until the first
  /// update after press.
  DateTime? lastMoveTime;

  /// Live tilt angle in degrees — see `FmDrag.maxTiltDegrees`.
  double tiltDegrees = 0;
}

// `TickerProviderStateMixin`, not `SingleTickerProviderStateMixin`: the
// latter only tolerates one `createTicker()` call for this State's entire
// lifetime — even after a ticker is fully stopped and disposed, calling
// `createTicker()` again throws "multiple tickers were created" (confirmed
// against a real device crash, 2026-09-26 QA pass). Auto-scroll creates and
// disposes a ticker every time a drag enters/leaves the edge band, which
// happens repeatedly over the widget's life, so it needs the multi-ticker
// variant.
class _FmReorderableRowListState extends State<FmReorderableRowList>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  final ScrollController _controller = ScrollController();
  final Map<int, GlobalKey> _rowKeys = <int, GlobalKey>{};

  _DragSession? _session;
  Ticker? _autoScrollTicker;
  Duration? _lastTick;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cancelDrag();
    _controller.dispose();
    super.dispose();
  }

  @override
  void didChangeMetrics() {
    // Rotation / resize / keyboard mid-drag: cancel cleanly (D7, FR-013).
    if (_session != null) {
      setState(_cancelDrag);
    }
  }

  bool _canDrag(int index) => widget.canDrag?.call(index) ?? true;

  bool _canDropAt(int index) =>
      widget.canDropAt?.call(index) ?? _canDrag(index);

  GlobalKey _keyFor(int index) =>
      _rowKeys.putIfAbsent(index, () => GlobalKey());

  RenderBox? _renderBoxFor(int index) {
    final GlobalKey? key = _rowKeys[index];
    final BuildContext? context = key?.currentContext;
    if (context == null || !context.mounted) {
      return null;
    }
    final RenderObject? renderObject = context.findRenderObject();
    if (renderObject is! RenderBox || !renderObject.attached) {
      return null;
    }
    return renderObject;
  }

  void _onDragStart(int index, LongPressStartDetails details) {
    if (_session != null || !_canDrag(index)) {
      return;
    }
    final RenderBox? box = _renderBoxFor(index);
    final double height = box?.size.height ?? 0;
    setState(() {
      _session = _DragSession(
        originIndex: index,
        rowHeight: height,
        pressGlobalY: details.globalPosition.dy,
      )..targetIndex = index;
    });
    widget.onDragStarted?.call(index);
  }

  void _onDragUpdate(LongPressMoveUpdateDetails details) {
    final _DragSession? session = _session;
    if (session == null) {
      return;
    }
    final double previousY = session.pointerGlobalY;
    final DateTime now = DateTime.now();
    final DateTime? lastMoveTime = session.lastMoveTime;
    setState(() {
      session.pointerGlobalY = details.globalPosition.dy;
      _resolveTarget(session);
      _updateAutoScroll(session);
      _updateTilt(session, previousY: previousY, now: now, lastMoveTime: lastMoveTime);
      session.lastMoveTime = now;
    });
    _scheduleTiltSettle();
  }

  /// Pointer velocity between this update and the last one, mapped to a
  /// clamped tilt angle (`FmDrag.maxTiltDegrees`/`tiltVelocityForMaxDegrees`
  /// — see that doc comment for the "card dragged across a table" intent).
  /// A no-op on the very first update after press (no prior timestamp to
  /// diff against) or a same-frame duplicate callback (zero elapsed time).
  void _updateTilt(
    _DragSession session, {
    required double previousY,
    required DateTime now,
    required DateTime? lastMoveTime,
  }) {
    if (lastMoveTime == null) {
      return;
    }
    final int elapsedMicros = now.difference(lastMoveTime).inMicroseconds;
    if (elapsedMicros <= 0) {
      return;
    }
    final double deltaY = session.pointerGlobalY - previousY;
    final double velocityPxPerSec = deltaY / (elapsedMicros / Duration.microsecondsPerSecond);
    final double target =
        (velocityPxPerSec / FmDrag.tiltVelocityForMaxDegrees) * FmDrag.maxTiltDegrees;
    session.tiltDegrees = target.clamp(-FmDrag.maxTiltDegrees, FmDrag.maxTiltDegrees);
  }

  /// Restarted on every `onDragUpdate`; fires only once the pointer has
  /// sat still for `FmDrag.tiltSettleDelay`, easing the tilt back to flat
  /// (a drag has no velocity *between* pointer events, only *at* them, so
  /// nothing else would ever bring the row level again while paused).
  void _scheduleTiltSettle() {
    _tiltSettleTimer?.cancel();
    _tiltSettleTimer = Timer(FmDrag.tiltSettleDelay, () {
      final _DragSession? session = _session;
      if (session == null || session.tiltDegrees == 0) {
        return;
      }
      setState(() => session.tiltDegrees = 0);
    });
  }

  Timer? _tiltSettleTimer;

  void _resolveTarget(_DragSession session) {
    final double pointerY = session.pointerGlobalY;
    int? found;
    for (int i = 0; i < widget.itemCount; i++) {
      final RenderBox? box = _renderBoxFor(i);
      if (box == null) {
        continue;
      }
      final Offset topLeft = box.localToGlobal(Offset.zero);
      final double top = topLeft.dy;
      final double bottom = top + box.size.height;
      if (pointerY >= top && pointerY < bottom) {
        found = i;
        break;
      }
    }
    if (found == null) {
      session.targetIndex = null;
      return;
    }
    session.targetIndex = _canDropAt(found) ? found : null;
  }

  void _onDragEnd(LongPressEndDetails details) {
    final _DragSession? session = _session;
    if (session == null) {
      return;
    }
    final int origin = session.originIndex;
    final int? target = session.targetIndex;
    _stopAutoScroll();
    _stopTiltSettleTimer();
    setState(() => _session = null);
    widget.onDragEnded?.call(origin);
    if (target == null || target == origin) {
      return;
    }
    // `newIndex` is the direct post-removal insertion index the pages'
    // `_handleReorder` methods expect (both build a `remaining`/post-removal
    // list and insert directly at this index — the `onReorderItem` pre-
    // adjusted convention this app's original ReorderableListView usage was
    // already written against, not the deprecated `onReorder` raw
    // convention). Dropping onto a row at original index `target` means
    // "insert immediately after that row": if `target > origin`, the target
    // row's own post-removal index is `target - 1` (everything after the
    // removed origin shifts down by one), so inserting after it means
    // `target`; if `target < origin`, the target row's post-removal index is
    // unchanged (`target`), so inserting after it means `target + 1`.
    widget.onReorder(origin, target > origin ? target : target + 1);
  }

  void _cancelDrag() {
    _stopAutoScroll();
    _stopTiltSettleTimer();
    _session = null;
  }

  void _stopTiltSettleTimer() {
    _tiltSettleTimer?.cancel();
    _tiltSettleTimer = null;
  }

  void _updateAutoScroll(_DragSession session) {
    if (!_controller.hasClients) {
      _stopAutoScroll();
      return;
    }
    final RenderBox? viewportBox = context.findRenderObject() as RenderBox?;
    if (viewportBox == null) {
      _stopAutoScroll();
      return;
    }
    final double viewportTop = viewportBox.localToGlobal(Offset.zero).dy;
    final double viewportHeight = viewportBox.size.height;
    final double viewportBottom = viewportTop + viewportHeight;
    final double pointerY = session.pointerGlobalY;

    final double distanceFromTop = pointerY - viewportTop;
    final double distanceFromBottom = viewportBottom - pointerY;

    double direction = 0;
    double proximity = 0;
    if (distanceFromTop >= 0 && distanceFromTop < FmDrag.autoScrollEdge) {
      direction = -1;
      proximity = 1 - (distanceFromTop / FmDrag.autoScrollEdge);
    } else if (distanceFromBottom >= 0 &&
        distanceFromBottom < FmDrag.autoScrollEdge) {
      direction = 1;
      proximity = 1 - (distanceFromBottom / FmDrag.autoScrollEdge);
    }

    if (direction == 0) {
      _stopAutoScroll();
      return;
    }
    _startAutoScroll(session, direction, proximity.clamp(0, 1));
  }

  void _startAutoScroll(_DragSession session, double direction, double proximity) {
    _autoScrollDirection = direction;
    _autoScrollProximity = proximity;
    if (_autoScrollTicker != null) {
      return;
    }
    _lastTick = null;
    _autoScrollTicker = createTicker(_onAutoScrollTick)..start();
  }

  double _autoScrollDirection = 0;
  double _autoScrollProximity = 0;

  void _onAutoScrollTick(Duration elapsed) {
    final _DragSession? session = _session;
    if (session == null || !_controller.hasClients) {
      _stopAutoScroll();
      return;
    }
    final Duration? previousTick = _lastTick;
    _lastTick = elapsed;
    if (previousTick == null) {
      // First tick since the ticker (re)started: no elapsed interval yet.
      return;
    }
    final Duration delta = elapsed - previousTick;
    if (delta == Duration.zero) {
      return;
    }
    final double dtSeconds = delta.inMicroseconds / Duration.microsecondsPerSecond;
    final double velocity = FmDrag.autoScrollMaxVelocity * _autoScrollProximity;
    final double scrollDelta = velocity * dtSeconds * _autoScrollDirection;
    final double current = _controller.offset;
    final double next = (current + scrollDelta).clamp(
      _controller.position.minScrollExtent,
      _controller.position.maxScrollExtent,
    );
    final double applied = next - current;
    if (applied == 0) {
      return;
    }
    _controller.jumpTo(next);
    setState(() {
      session.accumulatedScrollDelta += applied;
      _resolveTarget(session);
    });
  }

  void _stopAutoScroll() {
    _autoScrollTicker?.stop();
    _autoScrollTicker?.dispose();
    _autoScrollTicker = null;
    _lastTick = null;
  }

  FmRowDrag _dragFor(int index) {
    final _DragSession? session = _session;
    if (session == null) {
      return FmRowDrag(
        onDragStart: _canDrag(index)
            ? (LongPressStartDetails d) => _onDragStart(index, d)
            : null,
        onDragUpdate: _canDrag(index) ? _onDragUpdate : null,
        onDragEnd: _canDrag(index) ? _onDragEnd : null,
        onDragCancel: _canDrag(index) ? _cancelDragCallback : null,
      );
    }

    final bool isLifted = index == session.originIndex;
    if (isLifted) {
      return FmRowDrag(
        lifted: true,
        liftDy: session.liftDy,
        tiltDegrees: session.tiltDegrees,
        reorderActive: true,
        onDragStart: (LongPressStartDetails d) => _onDragStart(index, d),
        onDragUpdate: _onDragUpdate,
        onDragEnd: _onDragEnd,
        onDragCancel: _cancelDragCallback,
      );
    }

    final int origin = session.originIndex;
    final int? target = session.targetIndex;
    double displacement = 0;
    // Deliberately NOT gated by `_canDrag(index)`: whether a row can itself
    // START a drag is orthogonal to whether it should slide out of the way
    // while a SIBLING is being dragged past it. Every in-flow row between
    // origin and target — draggable or not (category headers, section
    // notices, the footer spacer) — needs the same displacement so it stays
    // in lockstep with the rows animating around it. Gating this on
    // `_canDrag` left non-draggable rows frozen at their original screen
    // position for the whole drag: visually a blank gap where a header
    // should have slid away, or (worse, moving the other direction) an item
    // sliding toward a frozen header's position and landing on the wrong
    // side of it in paint order, since paint order follows tree/index order
    // rather than "who is currently animating." See this fix's bug report
    // and shopping_list_page.dart's `_buildRowWidget`/`FmRowDisplacement`
    // for the other half: headers/notices must also actually consume this
    // value with the same `FmMotion.displace` timing `FmListRow` uses, or
    // gating it here alone would do nothing visually.
    if (target != null) {
      if (target > origin && index > origin && index <= target) {
        displacement = -session.rowHeight;
      } else if (target < origin && index > target && index < origin) {
        // Excludes `target` itself: `_onDragEnd` computes newIndex as
        // "insert after target" for both directions (target > origin ?
        // target : target + 1), so the visual gap must open right after
        // the target row, not at it — matching the downward branch above,
        // which likewise displaces only origin < index <= target, leaving
        // target's own slot as the landing gap's far edge. Found in review
        // round 3: the previous `index >= target` here shifted the target
        // row itself, opening the gap BEFORE target while the drop-index
        // formula assumed AFTER — a mismatch no test caught since no
        // upward-drag test exercised both the displacement preview and the
        // final onReorder value together.
        displacement = session.rowHeight;
      }
    }

    return FmRowDrag(
      reorderActive: true,
      displacement: displacement,
      onDragStart: _canDrag(index)
          ? (LongPressStartDetails d) => _onDragStart(index, d)
          : null,
      onDragUpdate: _canDrag(index) ? _onDragUpdate : null,
      onDragEnd: _canDrag(index) ? _onDragEnd : null,
      onDragCancel: _canDrag(index) ? _cancelDragCallback : null,
    );
  }

  void _cancelDragCallback() {
    setState(_cancelDrag);
  }

  /// Stack-local key so the floating proxy (below) can convert the origin
  /// row's global `RenderBox` position into this `Stack`'s own coordinate
  /// space via `globalToLocal`.
  final GlobalKey _stackKey = GlobalKey();

  /// The genuine floating-above-everything visual for the lifted row (see
  /// this file's header comment / the bug report this fixes): a second,
  /// independent copy of the origin row's content, positioned every frame
  /// from its live `RenderBox` + [_DragSession.liftDy], painted in a
  /// [Stack] layer on top of the `ListView` so paint order can no longer
  /// bury it under rows it passes over. The in-list slot for this same
  /// index is made invisible (see `build`'s `Opacity`) so only one copy is
  /// ever visible at a time — this widget is IgnorePointer'd since the
  /// live gesture callbacks stay wired to the (invisible) in-list copy,
  /// which keeps receiving the long-press/pan exactly as before.
  ///
  /// Returns null whenever there's no active session or the necessary
  /// `RenderBox`es aren't laid out yet (e.g. the first frame after
  /// `_onDragStart`, before this frame's build has run).
  Widget? _buildFloatingProxy(BuildContext context) {
    final _DragSession? session = _session;
    if (session == null) {
      return null;
    }
    final RenderBox? originBox = _renderBoxFor(session.originIndex);
    final RenderObject? stackObject = _stackKey.currentContext?.findRenderObject();
    if (originBox == null || stackObject is! RenderBox || !stackObject.attached) {
      return null;
    }

    // `originBox.localToGlobal` reflects the origin row's live (possibly
    // auto-scrolled) slot position — it never reflects the in-list
    // `Transform`'s own `liftDy` (see this file's C-1-area test comment on
    // why a `Transform`'s own matrix never affects its own render object's
    // reported frame). Adding `liftDy` back on top here is exactly what
    // cancels out any auto-scroll movement of that slot, leaving a result
    // that tracks the finger smoothly regardless of scrolling underneath
    // it — the same cancellation the old single-layer `Transform` relied
    // on, just applied to this proxy's position instead.
    final Offset originGlobalTopLeft = originBox.localToGlobal(Offset.zero);
    final Offset floatingGlobal =
        originGlobalTopLeft.translate(0, session.liftDy);
    final Offset localTopLeft = stackObject.globalToLocal(floatingGlobal);

    return Positioned(
      left: localTopLeft.dx,
      top: localTopLeft.dy,
      width: originBox.size.width,
      height: originBox.size.height,
      child: IgnorePointer(
        child: FmFloatingDragProxy(
          child: widget.itemBuilder(
            context,
            session.originIndex,
            FmRowDrag(lifted: true, reorderActive: true, tiltDegrees: session.tiltDegrees),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final Widget? floatingProxy = _buildFloatingProxy(context);
    return Stack(
      key: _stackKey,
      children: [
        ListView.builder(
          controller: _controller,
          padding: widget.padding,
          itemCount: widget.itemCount,
          itemBuilder: (BuildContext context, int index) {
            final _DragSession? session = _session;
            final bool isLiftedSlot =
                session != null && index == session.originIndex;
            final Widget child = widget.itemBuilder(
              context,
              index,
              _dragFor(index),
            );
            return KeyedSubtree(
              key: _keyFor(index),
              // Every row is *always* wrapped in an `Opacity` (never only
              // conditionally) so toggling a row lifted/not-lifted only
              // ever changes this `Opacity`'s `opacity` value, not the
              // widget tree's shape at this slot. Wrapping it only when
              // `isLiftedSlot` (i.e. varying the widget *type* built here
              // between frames) makes Flutter's element reconciliation
              // unmount and remount the `GestureDetector` this slot's
              // long-press/pan is bound to whenever a drag starts or ends
              // — which tears down the in-flight gesture recognizer mid
              // -drag and silently drops every subsequent
              // `onLongPressMoveUpdate`/`onLongPressEnd` for that pointer.
              // (Found via the widget-test regression this fix's own
              // added tests, plus every pre-existing move-then-assert
              // test, triggered.) The lifted row's in-list slot otherwise
              // keeps its full layout footprint/RenderBox/GlobalKey
              // registration (so the geometry code above — and
              // `_resolveTarget`'s hit-testing — stays completely intact)
              // but paints nothing, so it never duplicates the floating
              // proxy visually.
              child: Opacity(opacity: isLiftedSlot ? 0 : 1, child: child),
            );
          },
        ),
        if (floatingProxy != null) floatingProxy,
      ],
    );
  }
}

/// Wraps a non-draggable in-flow row (a category header, section notice,
/// footer spacer — anything in a page's flat row list that isn't itself
/// reorderable) so it participates in the exact same displacement
/// animation a draggable [FmListRow] sibling gets: the same `±rowHeight`
/// translate, using the same [FmMotion.displace]/[FmMotion.displaceCurve]
/// constants `FmListRow`'s own `AnimatedContainer` uses — never a second,
/// invented timing.
///
/// This is the other half of the fix that removed `_canDrag` from
/// [_FmReorderableRowListState._dragFor]'s displacement calculation (see
/// that method's comment): the engine now hands every row a correct
/// [FmRowDrag.displacement] regardless of whether it can drag, but a row
/// still has to actually consume that value to move on screen. Rows built
/// from [FmListRow] already do (it reads `drag.displacement`/
/// `drag.reorderActive` itself); this widget gives the same behavior to
/// every other row type a page builds directly.
class FmRowDisplacement extends StatelessWidget {
  const FmRowDisplacement({required this.drag, required this.child, super.key});

  /// The drag state this row was handed by [FmReorderableRowList]'s
  /// `itemBuilder`. [FmRowDrag.lifted] is intentionally not consulted here
  /// — a row wrapped in this widget can never itself be the lifted row,
  /// since [FmReorderableRowList.canDrag] gates which indices can start a
  /// drag in the first place.
  final FmRowDrag drag;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final double translateY = drag.reorderActive ? drag.displacement : 0;
    final Duration duration =
        drag.reorderActive ? FmMotion.displace : Duration.zero;
    return AnimatedContainer(
      duration: duration,
      curve: FmMotion.displaceCurve,
      transformAlignment: Alignment.center,
      transform: Matrix4.identity()
        ..translateByDouble(0.0, translateY, 0.0, 1.0),
      child: child,
    );
  }
}

/// Marker widget wrapping the floating drag proxy — exists solely so tests
/// can distinguish the floating copy of a lifted row's content from its
/// (invisible) in-list counterpart, both of which otherwise render
/// identical widget subtrees.
class FmFloatingDragProxy extends StatelessWidget {
  const FmFloatingDragProxy({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}
