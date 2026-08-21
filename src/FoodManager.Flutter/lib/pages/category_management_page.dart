import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../design/design.dart';
import '../models/category.dart';
import '../models/shopping_list.dart';
import '../services/app_services.dart';
import '../services/list_repository.dart';
import '../services/settings_service.dart';
import '../widgets/rename_category_sheet.dart';

FmDensity _densityFor(ListItemSize size) => FmDensity.values[size.index];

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
      backgroundColor: context.fmColors.canvas,
      // Spec 010 FR-001/D9: a standard AppBar with an automatic back button
      // (no explicit `leading`), matching the shopping-list screen's
      // 'Manage categories' popup-menu entry that navigates here.
      appBar: AppBar(title: const Text('Manage Categories')),
      body: SafeArea(
        child: Column(
          children: <Widget>[
            // Spec 010 FR-002/D9: the hint is re-homed to a banner below the
            // AppBar rather than serving as the screen's own header.
            Container(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              decoration: BoxDecoration(
                color: context.fmColors.canvas,
                border: Border(
                  bottom: BorderSide(color: context.fmColors.borderSubtle, width: 1),
                ),
              ),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'DOUBLE-TAP TO EDIT',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 1.2,
                    color: context.fmColors.textMuted,
                  ),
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
          _bodyForSize(itemSize),
    );
  }

  Widget _bodyForSize(ListItemSize itemSize) {
    if (_isLoading) {
      return Center(
          child: CircularProgressIndicator(color: context.fmColors.green));
    }
    if (_categories.isEmpty) {
      return Center(
          child: Text('No categories found.',
              style: TextStyle(color: context.fmColors.textMuted)));
    }
    return FmReorderableRowList(
      itemCount: _categories.length,
      canDrag: (int i) => !_isLocked(_categories[i]),
      onDragStarted: (_) => HapticFeedback.lightImpact(),
      onReorder: _handleReorder,
      itemBuilder: (BuildContext context, int index, FmRowDrag drag) =>
          _categoryRow(_categories[index], drag, _densityFor(itemSize),
              key: ValueKey<String>(_categories[index].id)),
    );
  }

  Widget _categoryRow(Category category, FmRowDrag drag, FmDensity density,
      {required Key key}) {
    final bool locked = _isLocked(category);

    return Dismissible(
      key: key,
      direction: locked ? DismissDirection.none : DismissDirection.endToStart,
      background: Container(
        color: context.fmColors.red,
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: const Text('✕',
            style: TextStyle(
                color: Colors.white,
                fontSize: 20,
                fontWeight: FontWeight.bold)),
      ),
      onDismissed: (_) => _delete(category),
      child: FmListRow(
        key: ValueKey<String>('row-${category.id}'),
        title: category.name,
        titleStyle: FmRowTitleStyle.category,
        trailing: locked ? FmRowTrailing.locked : FmRowTrailing.grip,
        density: density,
        onTitleTap: locked ? null : () => _handleNameSingleTap(category),
        onTitleDoubleTap: locked ? null : () => _handleNameDoubleTap(category),
        drag: drag,
      ),
    );
  }

  Widget _toast(String message) {
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
      decoration: BoxDecoration(
          color: context.fmColors.surfaceCard,
          border: Border.all(color: context.fmColors.border)),
      child: Row(
        children: <Widget>[
          Text('✦', style: TextStyle(color: context.fmColors.green)),
          const SizedBox(width: 10),
          Expanded(
              child: Text(message,
                  style: TextStyle(color: context.fmColors.textPrimary))),
        ],
      ),
    );
  }

  Widget _addBar() {
    final bool canAdd = _addController.text.trim().isNotEmpty;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      decoration: BoxDecoration(
        color: context.fmColors.canvas,
        border: Border(top: BorderSide(color: context.fmColors.border, width: 1)),
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Container(
              height: 48,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              alignment: Alignment.centerLeft,
              decoration: BoxDecoration(
                  border: Border.all(color: context.fmColors.border),
                  color: context.fmColors.surfaceCard),
              child: TextField(
                controller: _addController,
                onChanged: (_) => setState(() {}),
                onSubmitted: (_) => _commitAdd(),
                textInputAction: TextInputAction.done,
                style: const TextStyle(color: Colors.white, fontSize: 15),
                decoration: InputDecoration(
                  isDense: true,
                  border: InputBorder.none,
                  hintText: 'Add a category…',
                  hintStyle: TextStyle(color: context.fmColors.textFaint),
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
                color: canAdd ? context.fmColors.green : context.fmColors.greenMuted,
                borderRadius: BorderRadius.circular(9999),
              ),
              child: CustomPaint(
                  size: const Size(22, 22),
                  painter: _PlusIconPainter(color: context.fmColors.checkGlyph)),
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
  const _PlusIconPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint()
      ..color = color
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final Offset center = Offset(size.width / 2, size.height / 2);
    canvas.drawLine(
        Offset(center.dx, 0), Offset(center.dx, size.height), paint);
    canvas.drawLine(Offset(0, center.dy), Offset(size.width, center.dy), paint);
  }

  @override
  bool shouldRepaint(covariant _PlusIconPainter oldDelegate) =>
      oldDelegate.color != color;
}
