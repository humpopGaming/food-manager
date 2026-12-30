import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../design/design.dart';
import '../services/settings_service.dart';

/// How the Shopping List looks and tidies itself: item size (which every page follows) and
/// auto-delete. Reached from the "List view" card in Settings (issue #171).
class ListViewOptionsPage extends StatefulWidget {
  const ListViewOptionsPage({required this.settingsService, super.key});

  final SettingsService settingsService;

  @override
  State<ListViewOptionsPage> createState() => _ListViewOptionsPageState();
}

class _ListViewOptionsPageState extends State<ListViewOptionsPage> {
  AutoDeleteMinutes _autoDeleteMinutes = AutoDeleteMinutes.ten;
  ListItemSize _listItemSize = ListItemSize.small;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final AutoDeleteMinutes autoDelete = await widget.settingsService.getAutoDeleteMinutes();
    final ListItemSize itemSize = await widget.settingsService.getListItemSize();
    if (!mounted) return;
    setState(() {
      _autoDeleteMinutes = autoDelete;
      _listItemSize = itemSize;
    });
  }

  Future<void> _selectAutoDelete(AutoDeleteMinutes value) async {
    setState(() => _autoDeleteMinutes = value);
    await widget.settingsService.setAutoDeleteMinutes(value);
  }

  Future<void> _selectItemSize(ListItemSize value) async {
    setState(() => _listItemSize = value);
    await widget.settingsService.setListItemSize(value);
  }

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: FmAppTheme.of(Theme.of(context).brightness),
      child: Builder(
        builder: (BuildContext context) {
          final FmColorScheme colors = context.fmColors;
          return Scaffold(
            backgroundColor: colors.canvas,
            body: SafeArea(
              child: Column(
                children: <Widget>[
                  _header(context, colors),
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
                      children: <Widget>[_card(colors)],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _header(BuildContext context, FmColorScheme colors) {
    return Container(
      height: 64,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLowest.withValues(alpha: 0.9),
        boxShadow: FmShadow.card,
      ),
      child: Row(
        children: <Widget>[
          IconButton(
            tooltip: 'Back',
            icon: Icon(Icons.arrow_back, color: colors.onSurface),
            onPressed: () => Navigator.of(context).maybePop(),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Text(
              'List view',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: colors.onSurface),
            ),
          ),
        ],
      ),
    );
  }

  Widget _card(FmColorScheme colors) {
    return Container(
      padding: context.fmDense(const EdgeInsets.all(16)),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(FmRadius.cardOuter),
        boxShadow: FmShadow.card,
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
      SizedBox(
        width: double.infinity,
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          children: <Widget>[
            Text('Auto-delete checked items', style: TextStyle(fontSize: 12, color: colors.onSurface)),
            Text(_autoDeleteMinutes.label,
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: colors.primary)),
          ],
        ),
      ),
      const SizedBox(height: 8),
      Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(color: colors.surfaceContainerLow, borderRadius: BorderRadius.circular(12)),
        child: Row(
          children: <Widget>[
            for (final AutoDeleteMinutes option in AutoDeleteMinutes.values)
              Expanded(
                child: _pill(
                  colors,
                  label: '${option.minutes}m',
                  selected: option == _autoDeleteMinutes,
                  onTap: () => _selectAutoDelete(option),
                ),
              ),
          ],
        ),
      ),
      const SizedBox(height: 16),
      SizedBox(
        width: double.infinity,
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          children: <Widget>[
            Text('Item row density', style: TextStyle(fontSize: 12, color: colors.onSurface)),
            Text(_listItemSize == ListItemSize.small ? '${_listItemSize.label} (Default)' : _listItemSize.label,
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: colors.secondary)),
          ],
        ),
      ),
      const SizedBox(height: 8),
      // A sample only: it shows the size and is not a control.
      ExcludeSemantics(
        child: IgnorePointer(
          child: FmListRow(
            title: 'Semi-skimmed milk',
            qty: 'Qty 2',
            showCheckbox: true,
            cardStyle: true,
            density: _listItemSize.density,
          ),
        ),
      ),
      Material(
        type: MaterialType.transparency,
        child: Slider(
          key: const Key('settings-item-size-slider'),
          value: _listItemSize.index.toDouble(),
          max: ListItemSize.values.length - 1,
          divisions: ListItemSize.values.length - 1,
          label: _listItemSize.label,
          semanticFormatterCallback: (double value) => ListItemSize.values[value.round()].label,
          activeColor: colors.primary,
          onChanged: (double value) {
            final ListItemSize size = ListItemSize.values[value.round()];
            if (size == _listItemSize) return;
            HapticFeedback.selectionClick();
            unawaited(_selectItemSize(size));
          },
        ),
      ),
      ]),
    );
  }

  Widget _pill(FmColorScheme colors, {required String label, required bool selected, required VoidCallback onTap}) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(vertical: 8),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? colors.surfaceContainerLowest : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          boxShadow: selected ? FmShadow.card : null,
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? colors.primary : colors.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}
