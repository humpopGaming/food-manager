import 'dart:async';

import 'package:flutter/material.dart';

import '../models/category.dart';
import '../services/app_services.dart';
import '../theme.dart';

/// Manage categories — inline add, inline rename, delete (guarded for the
/// system-default rows), and drag-handle reorder. Port of
/// `Views/CategoryManagementPage.xaml` + `CategoryManagementViewModel`.
class CategoryManagementPage extends StatefulWidget {
  const CategoryManagementPage({required this.services, super.key});

  final AppServices services;

  @override
  State<CategoryManagementPage> createState() => _CategoryManagementPageState();
}

class _CategoryManagementPageState extends State<CategoryManagementPage> {
  final TextEditingController _addController = TextEditingController();

  List<Category> _categories = <Category>[];
  bool _isLoading = true;

  String? _editingId;
  final TextEditingController _editController = TextEditingController();

  Timer? _toastTimer;
  String? _toastMessage;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _toastTimer?.cancel();
    _addController.dispose();
    _editController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final List<Category> categories = await widget.services.categoryRepository.getAllOrdered();
    if (!mounted) {
      return;
    }
    setState(() {
      _categories = categories;
      _isLoading = false;
    });
  }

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
    final String name = _addController.text.trim();
    _addController.clear();
    if (name.isEmpty) {
      return;
    }
    final Category added = await widget.services.categoryRepository.add(
      Category(id: '', name: name, displayOrder: 0, isSystemDefault: false, createdAt: DateTime.now().toUtc()),
    );
    if (!mounted) {
      return;
    }
    setState(() => _categories.add(added));
    _showToast('$name added');
  }

  void _startEdit(Category category) {
    setState(() {
      _editingId = category.id;
      _editController.text = category.name;
    });
  }

  Future<void> _commitRename(Category category) async {
    final String newName = _editController.text.trim();
    setState(() => _editingId = null);
    if (newName.isEmpty || newName == category.name) {
      return;
    }
    setState(() => category.name = newName);
    await widget.services.categoryRepository.rename(category.id, newName);
  }

  Future<void> _delete(Category category) async {
    if (category.isSystemDefault) {
      return;
    }
    setState(() => _categories.removeWhere((Category c) => c.id == category.id));
    await widget.services.categoryRepository.delete(category.id);
    if (!mounted) {
      return;
    }
    _showToast('${category.name} moved to Uncategorised');
  }

  Future<void> _dropOnto(Category dragged, Category target) async {
    if (dragged.id == target.id || target.isSystemDefault || dragged.isSystemDefault) {
      return;
    }
    setState(() {
      final int from = _categories.indexWhere((Category c) => c.id == dragged.id);
      final int to = _categories.indexWhere((Category c) => c.id == target.id);
      _categories.removeAt(from);
      _categories.insert(to, dragged);
    });
    await widget.services.categoryRepository.reorder(_categories.map((Category c) => c.id).toList());
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.appBackground,
      body: SafeArea(
        child: Column(
          children: <Widget>[
            Expanded(child: _body()),
            if (_toastMessage != null) _toast(_toastMessage!),
            _addBar(),
          ],
        ),
      ),
    );
  }

  Widget _body() {
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator(color: AppColors.primary));
    }
    return ListView.separated(
      itemCount: _categories.length,
      separatorBuilder: (BuildContext context, int index) => const Divider(height: 1, color: AppColors.borderSubtle),
      itemBuilder: (BuildContext context, int index) => _categoryRow(_categories[index]),
    );
  }

  Widget _categoryRow(Category category) {
    final bool isEditing = _editingId == category.id;

    return DragTarget<Category>(
      onWillAcceptWithDetails: (DragTargetDetails<Category> details) =>
          !category.isSystemDefault && details.data.id != category.id,
      onAcceptWithDetails: (DragTargetDetails<Category> details) => _dropOnto(details.data, category),
      builder: (BuildContext context, List<Category?> candidate, List<dynamic> rejected) {
        return Dismissible(
          key: ValueKey<String>(category.id),
          direction: category.isSystemDefault ? DismissDirection.none : DismissDirection.endToStart,
          background: Container(
            color: AppColors.danger,
            alignment: Alignment.centerRight,
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: const Text('✕', style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold)),
          ),
          onDismissed: (_) => _delete(category),
          child: Container(
            color: candidate.isNotEmpty ? AppColors.surfaceRaised : AppColors.appBackground,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: isEditing
                      ? TextField(
                          controller: _editController,
                          autofocus: true,
                          style: const TextStyle(color: AppColors.textPrimary, fontSize: 16),
                          decoration: const InputDecoration(isDense: true, border: InputBorder.none),
                          onSubmitted: (_) => _commitRename(category),
                          onEditingComplete: () => _commitRename(category),
                        )
                      : GestureDetector(
                          onTap: category.isSystemDefault ? null : () => _startEdit(category),
                          child: Text(
                            category.name,
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: category.isSystemDefault ? AppColors.textMuted : AppColors.textPrimary,
                            ),
                          ),
                        ),
                ),
                if (category.isSystemDefault)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(border: Border.all(color: AppColors.borderStrong)),
                    child: const Text(
                      '🔒 LOCKED',
                      style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: AppColors.textFaint),
                    ),
                  )
                else
                  Draggable<Category>(
                    data: category,
                    feedback: Material(
                      color: Colors.transparent,
                      child: Container(
                        width: 220,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(color: AppColors.surfaceCard, border: Border.all(color: AppColors.primary)),
                        child: Text(category.name, style: const TextStyle(color: AppColors.textPrimary)),
                      ),
                    ),
                    child: const SizedBox(
                      width: 44,
                      height: 44,
                      child: Center(child: Text('⠿', style: TextStyle(fontSize: 18, color: AppColors.textFaintest))),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _toast(String message) {
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
      decoration: BoxDecoration(color: AppColors.surfaceCard, border: Border.all(color: AppColors.borderStrong)),
      child: Row(
        children: <Widget>[
          const Text('✦', style: TextStyle(color: AppColors.primary)),
          const SizedBox(width: 10),
          Expanded(child: Text(message, style: const TextStyle(color: AppColors.textPrimary))),
        ],
      ),
    );
  }

  Widget _addBar() {
    final bool canAdd = _addController.text.trim().isNotEmpty;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      color: AppColors.appBackground,
      child: Row(
        children: <Widget>[
          Expanded(
            child: Container(
              height: 48,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              alignment: Alignment.centerLeft,
              decoration: BoxDecoration(border: Border.all(color: AppColors.borderStrong), color: AppColors.surfaceCard),
              child: TextField(
                controller: _addController,
                onChanged: (_) => setState(() {}),
                onSubmitted: (_) => _commitAdd(),
                textInputAction: TextInputAction.done,
                style: const TextStyle(color: AppColors.textPrimary, fontSize: 15),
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
            child: Container(
              width: 56,
              height: 48,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: canAdd ? AppColors.primary : AppColors.addDisabled,
                borderRadius: BorderRadius.circular(24),
              ),
              child: const Text('+', style: TextStyle(fontSize: 22, color: AppColors.onAccentText)),
            ),
          ),
        ],
      ),
    );
  }
}
