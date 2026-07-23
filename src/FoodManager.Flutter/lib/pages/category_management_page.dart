import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/category.dart';
import '../models/shopping_list.dart';
import '../services/app_services.dart';
import '../services/list_repository.dart';
import '../services/settings_service.dart';
import '../theme.dart';
import '../widgets/rename_category_sheet.dart';

/// Manage categories for one [ShoppingList] — inline add, rename via bottom
/// sheet, delete (guarded for the locked "Uncategorised" row), and
/// long-press drag-handle reorder of this list's own display order (FR-012).
/// Port of `Views/CategoryManagementPage.xaml` + `CategoryManagementViewModel`,
/// sharing row mechanics (swipe/drag/density) with the shopping-list page.
class CategoryManagementPage extends StatefulWidget {
  const CategoryManagementPage({required this.services, required this.list, super.key});

  final AppServices services;
  final ShoppingList list;

  @override
  State<CategoryManagementPage> createState() => _CategoryManagementPageState();
}

class _CategoryManagementPageState extends State<CategoryManagementPage> {
  final TextEditingController _addController = TextEditingController();

  List<Category> _categories = <Category>[];
  bool _isLoading = true;

  Timer? _toastTimer;
  String? _toastMessage;

  final Map<String, Timer> _pendingSingleTaps = <String, Timer>{};
  static const Duration _doubleTapWindow = Duration(milliseconds: 260);

  String? _draggingCategoryId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _toastTimer?.cancel();
    for (final Timer timer in _pendingSingleTaps.values) {
      timer.cancel();
    }
    _addController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final List<Category> allCategories =
        await widget.services.categoryRepository.getAll();
    await widget.services.settingsService.getListItemSize();
    if (!mounted) {
      return;
    }
    setState(() {
      _categories = orderCategoriesForList(allCategories, widget.list.categoryOrder);
      _isLoading = false;
    });
  }

  bool _isLocked(Category category) => category.id == kUncategorizedId;

  void _showToast(String message) {
    _toastTimer?.cancel();
    setState(() => _toastMessage = message);
    _toastTimer = Timer(const Duration(milliseconds: 2500), () {
      if (mounted) {
        setState(() => _toastMessage = null);
      }
    });
  }

  Future<void> _commitAdd() async {
    final String raw = _addController.text.trim();
    _addController.clear();
    if (raw.isEmpty) {
      return;
    }
    final String name = raw[0].toUpperCase() + raw.substring(1);
    final int lockedIndex = _categories.indexWhere(_isLocked);
    final Category added = await widget.services.categoryRepository.add(
      Category(id: '', name: name, isSystemDefault: false, createdAt: DateTime.now().toUtc()),
    );
    if (!mounted) {
      return;
    }
    setState(() {
      if (lockedIndex == -1) {
        _categories.add(added);
      } else {
        _categories.insert(lockedIndex, added);
      }
    });
    _showToast('$name added');
  }

  Future<void> _rename(Category category) async {
    final String? newName =
        await showRenameCategorySheet(context, category.name);
    if (newName == null || newName == category.name) {
      return;
    }
    setState(() => category.name = newName);
    await widget.services.categoryRepository.rename(category.id, newName);
  }

  void _handleNameDoubleTap(Category category) {
    _pendingSingleTaps[category.id]?.cancel();
    _pendingSingleTaps.remove(category.id);
    _rename(category);
  }

  void _handleNameSingleTap(Category category) {
    _pendingSingleTaps[category.id]?.cancel();
    _pendingSingleTaps[category.id] = Timer(_doubleTapWindow, () {
      _pendingSingleTaps.remove(category.id);
    });
  }

  Future<void> _delete(Category category) async {
    if (_isLocked(category)) {
      return;
    }
    setState(
        () => _categories.removeWhere((Category c) => c.id == category.id));
    await widget.services.categoryRepository.delete(category.id);
    if (!mounted) {
      return;
    }
    _showToast('${category.name} moved to Uncategorised');
  }

  void _handleReorder(int oldIndex, int newIndex) {
    final Category dragged = _categories[oldIndex];
    if (_isLocked(dragged)) {
      return;
    }
    setState(() {
      _categories.removeAt(oldIndex);
      final int lockedIndex = _categories.indexWhere(_isLocked);
      final int clamped =
          lockedIndex == -1 ? newIndex : newIndex.clamp(0, lockedIndex);
      _categories.insert(clamped, dragged);
    });
    widget.services.listRepository
        .setCategoryOrder(widget.list.id, _categories.map((Category c) => c.id).toList());
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.appBackground,
      body: SafeArea(
        child: Column(
          children: <Widget>[
            Container(
              padding: const EdgeInsets.fromLTRB(16, 18, 16, 10),
              decoration: const BoxDecoration(
                border: Border(
                    bottom:
                        BorderSide(color: AppColors.borderSubtle, width: 1)),
              ),
              child: const Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'DOUBLE-TAP TO EDIT',
                  style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 1.2,
                      color: AppColors.textMuted),
                ),
              ),
            ),
            Expanded(child: _body()),
            if (_toastMessage != null) _toast(_toastMessage!),
            _addBar(),
          ],
        ),
      ),
    );
  }

  Widget _body() {
    return ValueListenableBuilder<ListItemSize>(
      valueListenable: widget.services.settingsService.itemSizeNotifier,
      builder: (BuildContext context, ListItemSize itemSize, _) =>
          _bodyForSize(itemSize.spec),
    );
  }

  Widget _bodyForSize(ItemSizeSpec spec) {
    if (_isLoading) {
      return const Center(
          child: CircularProgressIndicator(color: AppColors.primary));
    }
    if (_categories.isEmpty) {
      return const Center(
          child: Text('No categories found.',
              style: TextStyle(color: AppColors.textMuted)));
    }
    return ReorderableListView.builder(
      buildDefaultDragHandles: false,
      itemCount: _categories.length,
      onReorderItem: _handleReorder,
      onReorderStart: (int index) {
        final Category category = _categories[index];
        if (!_isLocked(category)) {
          HapticFeedback.lightImpact();
          setState(() => _draggingCategoryId = category.id);
        }
      },
      onReorderEnd: (_) => setState(() => _draggingCategoryId = null),
      itemBuilder: (BuildContext context, int index) => _categoryRow(
          _categories[index], index, spec,
          key: ValueKey<String>(_categories[index].id)),
      proxyDecorator: _dragProxyDecorator,
    );
  }

  Widget _dragProxyDecorator(
      Widget child, int index, Animation<double> animation) {
    return AnimatedBuilder(
      animation: animation,
      builder: (BuildContext context, Widget? _) {
        final double t = Curves.easeOut.transform(animation.value);
        return Transform.scale(
          scale: 1 + (0.03 * t),
          child: Container(
            decoration: BoxDecoration(
              boxShadow: <BoxShadow>[
                BoxShadow(
                    color: Colors.black.withValues(alpha: 0.72 * t),
                    blurRadius: 46,
                    offset: Offset(0, 22 * t)),
              ],
            ),
            child: Material(color: Colors.transparent, child: child),
          ),
        );
      },
    );
  }

  Widget _categoryRow(Category category, int index, ItemSizeSpec spec,
      {required Key key}) {
    final bool locked = _isLocked(category);
    final bool dragging = _draggingCategoryId == category.id;

    return Dismissible(
      key: key,
      direction: locked ? DismissDirection.none : DismissDirection.endToStart,
      background: Container(
        color: AppColors.danger,
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: const Text('✕',
            style: TextStyle(
                color: Colors.white,
                fontSize: 20,
                fontWeight: FontWeight.bold)),
      ),
      onDismissed: (_) => _delete(category),
      child: Container(
        color: dragging ? AppColors.borderStrong : AppColors.appBackground,
        foregroundDecoration: BoxDecoration(
          border: Border(
            left: BorderSide(
                color: dragging ? AppColors.primary : Colors.transparent,
                width: 3),
            bottom: BorderSide(
                color: dragging ? Colors.transparent : AppColors.borderSubtle,
                width: 1),
          ),
        ),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Container(
                  width: 3,
                  color: locked ? AppColors.textFaintest : AppColors.primary),
              Expanded(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                      13, spec.verticalPadding, 16, spec.verticalPadding),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: <Widget>[
                      Expanded(
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: locked
                              ? null
                              : () => _handleNameSingleTap(category),
                          onDoubleTap: locked
                              ? null
                              : () => _handleNameDoubleTap(category),
                          child: Text(
                            category.name.toUpperCase(),
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: spec.nameFontSize,
                              fontWeight: FontWeight.bold,
                              letterSpacing: 1.2,
                              color:
                                  locked ? AppColors.textFaint : Colors.white,
                            ),
                          ),
                        ),
                      ),
                      if (locked) ...<Widget>[
                        SizedBox(width: spec.gap),
                        const _LockedBadge(),
                      ],
                      if (!locked) ...<Widget>[
                        SizedBox(width: spec.gap),
                        ReorderableDelayedDragStartListener(
                          index: index,
                          child: const SizedBox(
                            width: 44,
                            height: 44,
                            child: Center(
                                child: Text('⠿',
                                    style: TextStyle(
                                        fontSize: 18,
                                        color: AppColors.textFaintest))),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _toast(String message) {
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
      decoration: BoxDecoration(
          color: AppColors.surfaceCard,
          border: Border.all(color: AppColors.borderStrong)),
      child: Row(
        children: <Widget>[
          const Text('✦', style: TextStyle(color: AppColors.primary)),
          const SizedBox(width: 10),
          Expanded(
              child: Text(message,
                  style: const TextStyle(color: AppColors.textPrimary))),
        ],
      ),
    );
  }

  Widget _addBar() {
    final bool canAdd = _addController.text.trim().isNotEmpty;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      decoration: const BoxDecoration(
        color: AppColors.appBackground,
        border:
            Border(top: BorderSide(color: AppColors.borderStrong, width: 1)),
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Container(
              height: 48,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              alignment: Alignment.centerLeft,
              decoration: BoxDecoration(
                  border: Border.all(color: AppColors.borderStrong),
                  color: AppColors.surfaceCard),
              child: TextField(
                controller: _addController,
                onChanged: (_) => setState(() {}),
                onSubmitted: (_) => _commitAdd(),
                textInputAction: TextInputAction.done,
                style: const TextStyle(color: Colors.white, fontSize: 15),
                decoration: const InputDecoration(
                  isDense: true,
                  border: InputBorder.none,
                  hintText: 'Add a category…',
                  hintStyle: TextStyle(color: AppColors.textFaint),
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          GestureDetector(
            onTap: canAdd ? _commitAdd : null,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              curve: Curves.easeInOut,
              width: 56,
              height: 48,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: canAdd ? AppColors.primary : AppColors.addDisabled,
                borderRadius: BorderRadius.circular(9999),
              ),
              child: const CustomPaint(
                  size: Size(22, 22), painter: _PlusIconPainter()),
            ),
          ),
        ],
      ),
    );
  }
}

/// Two-stroke plus glyph matching the shopping-list add button: 22x22,
/// stroke #181a20, stroke-width 2.4, round caps/joins.
class _PlusIconPainter extends CustomPainter {
  const _PlusIconPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint()
      ..color = AppColors.onAccentText
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final Offset center = Offset(size.width / 2, size.height / 2);
    canvas.drawLine(
        Offset(center.dx, 0), Offset(center.dx, size.height), paint);
    canvas.drawLine(Offset(0, center.dy), Offset(size.width, center.dy), paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Static status indicator shown in place of the grip on the locked
/// "Uncategorised" row — a rectangular tag with a padlock glyph and label.
class _LockedBadge extends StatelessWidget {
  const _LockedBadge();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: AppColors.surfaceRaised,
        border: Border.all(color: AppColors.borderStrong),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: const <Widget>[
          SizedBox(
              width: 12,
              height: 12,
              child: CustomPaint(painter: _PadlockPainter())),
          SizedBox(width: 5),
          Text(
            'LOCKED',
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.bold,
              letterSpacing: 0.8,
              color: AppColors.textFaint,
            ),
          ),
        ],
      ),
    );
  }
}

/// 12x12 padlock outline (shackle arc + body rect), stroke #5a6270 width 2.
class _PadlockPainter extends CustomPainter {
  const _PadlockPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint()
      ..color = AppColors.textFaint
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    const double bodyTop = 5.2;
    final Rect body =
        Rect.fromLTWH(1, bodyTop, size.width - 2, size.height - bodyTop - 0.6);
    canvas.drawRRect(
        RRect.fromRectAndRadius(body, const Radius.circular(1)), paint);

    final Rect shackleRect = Rect.fromLTWH(2.6, 0.6, size.width - 5.2, 8);
    canvas.drawArc(shackleRect, 3.4, 2.7, false, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
