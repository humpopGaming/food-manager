import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../services/app_services.dart';
import '../services/settings_service.dart';
import '../theme.dart';
import 'join_household_sheet.dart';
import 'share_list_sheet.dart';

/// About/version + the two settings that are actually reachable in the
/// original app: checked-items auto-delete, and list item size. Port of
/// `Views/SettingsPage.xaml` + `SettingsViewModel`.
class SettingsPage extends StatefulWidget {
  const SettingsPage({required this.services, super.key});

  final AppServices services;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  String _version = '';
  AutoDeleteMinutes _autoDeleteMinutes = AutoDeleteMinutes.ten;
  ListItemSize _listItemSize = ListItemSize.medium;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final PackageInfo info = await PackageInfo.fromPlatform();
    final AutoDeleteMinutes autoDelete = await widget.services.settingsService.getAutoDeleteMinutes();
    final ListItemSize itemSize = await widget.services.settingsService.getListItemSize();
    if (!mounted) {
      return;
    }
    setState(() {
      _version = info.version;
      _autoDeleteMinutes = autoDelete;
      _listItemSize = itemSize;
    });
  }

  Future<void> _selectAutoDelete(AutoDeleteMinutes value) async {
    throw Exception('test'); // TEMPORARY: error-logging smoke test, remove after verifying
    setState(() => _autoDeleteMinutes = value);
    await widget.services.settingsService.setAutoDeleteMinutes(value);
  }

  Future<void> _selectItemSize(ListItemSize value) async {
    setState(() => _listItemSize = value);
    await widget.services.settingsService.setListItemSize(value);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.appBackground,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 28),
          children: <Widget>[
            _section(
              eyebrow: 'SHARING',
              description: 'Share this list with another device using a one-time code.',
              child: _Card(
                children: <Widget>[
                  _SelectableRow(
                    label: 'Share list',
                    selected: false,
                    showTopBorder: false,
                    onTap: () => showShareListSheet(
                      context,
                      generateInvite: widget.services.inviteService.generateInvite,
                    ),
                  ),
                  _SelectableRow(
                    label: 'Join via code',
                    selected: false,
                    showTopBorder: true,
                    onTap: () => showJoinHouseholdSheet(
                      context,
                      redeemInvite: widget.services.inviteService.redeemInvite,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 28),
            _section(
              eyebrow: 'ABOUT',
              child: _Card(
                children: <Widget>[
                  _Row(
                    label: 'Version',
                    trailing: Text(
                      _version,
                      style: const TextStyle(
                        fontFamily: monoFont,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: AppColors.accentYellow,
                        fontFeatures: <FontFeature>[FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 28),
            _section(
              eyebrow: 'CHECKED ITEMS',
              description: 'Checked items are automatically deleted after this time.',
              child: _Card(
                children: <Widget>[
                  for (final AutoDeleteMinutes option in AutoDeleteMinutes.values)
                    _SelectableRow(
                      label: 'After ${option.minutes} minutes',
                      selected: option == _autoDeleteMinutes,
                      showTopBorder: option != AutoDeleteMinutes.values.first,
                      onTap: () => _selectAutoDelete(option),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 28),
            _section(
              eyebrow: 'LIST ITEM SIZE',
              description: 'Controls the row size of shopping list and category items.',
              child: _Card(
                children: <Widget>[
                  for (final ListItemSize option in ListItemSize.values)
                    _SelectableRow(
                      label: option.label,
                      selected: option == _listItemSize,
                      showTopBorder: option != ListItemSize.values.first,
                      onTap: () => _selectItemSize(option),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _section({required String eyebrow, String? description, required Widget child}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          eyebrow,
          style: const TextStyle(
            color: AppColors.textMuted,
            fontSize: 12,
            fontWeight: FontWeight.bold,
            letterSpacing: 1.2,
          ),
        ),
        const SizedBox(height: 12),
        if (description != null) ...<Widget>[
          Text(
            description,
            style: const TextStyle(color: AppColors.textMuted, fontSize: 13, height: 1.5),
          ),
          const SizedBox(height: 12),
        ],
        child,
      ],
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surfaceCard,
        border: Border.all(color: AppColors.borderStrong),
        borderRadius: BorderRadius.circular(8),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(children: children),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.label, required this.trailing});

  final String label;
  final Widget trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: <Widget>[
          Text(label, style: const TextStyle(color: AppColors.textPrimary, fontSize: 15, fontWeight: FontWeight.w500)),
          trailing,
        ],
      ),
    );
  }
}

class _SelectableRow extends StatelessWidget {
  const _SelectableRow({
    required this.label,
    required this.selected,
    required this.showTopBorder,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final bool showTopBorder;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
        decoration: BoxDecoration(
          border: showTopBorder ? const Border(top: BorderSide(color: AppColors.borderStrong)) : null,
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: <Widget>[
            Text(
              label,
              style: TextStyle(
                color: selected ? AppColors.textPrimary : AppColors.textSecondary,
                fontSize: 15,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              ),
            ),
            if (selected) const SizedBox(width: 20, height: 20, child: CustomPaint(painter: _CheckmarkPainter())),
          ],
        ),
      ),
    );
  }
}

class _CheckmarkPainter extends CustomPainter {
  const _CheckmarkPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint()
      ..color = AppColors.primary
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final Path path = Path()
      ..moveTo(size.width * 0.18, size.height * 0.52)
      ..lineTo(size.width * 0.42, size.height * 0.75)
      ..lineTo(size.width * 0.85, size.height * 0.25);

    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _CheckmarkPainter oldDelegate) => false;
}
