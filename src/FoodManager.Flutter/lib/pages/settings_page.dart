import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../services/app_services.dart';
import '../services/settings_service.dart';
import '../theme.dart';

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
          children: <Widget>[
            _sectionHeader('ABOUT'),
            _row(label: 'Version', trailing: Text(_version, style: const TextStyle(fontFamily: monoFont, color: AppColors.textMuted))),
            _sectionHeader('CHECKED ITEMS'),
            for (final AutoDeleteMinutes option in AutoDeleteMinutes.values)
              _optionRow(
                label: 'Auto-delete after ${option.label}',
                selected: option == _autoDeleteMinutes,
                onTap: () => _selectAutoDelete(option),
              ),
            _sectionHeader('LIST ITEM SIZE'),
            for (final ListItemSize option in ListItemSize.values)
              _optionRow(
                label: option.label,
                selected: option == _listItemSize,
                onTap: () => _selectItemSize(option),
              ),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }

  Widget _sectionHeader(String title) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 8),
      child: Text(
        title,
        style: const TextStyle(color: AppColors.textFaint, fontSize: 12, fontWeight: FontWeight.bold, letterSpacing: 1.2),
      ),
    );
  }

  Widget _row({required String label, required Widget trailing}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.borderSubtle))),
      child: Row(
        children: <Widget>[
          Expanded(child: Text(label, style: const TextStyle(color: AppColors.textPrimary, fontSize: 15))),
          trailing,
        ],
      ),
    );
  }

  Widget _optionRow({required String label, required bool selected, required VoidCallback onTap}) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.borderSubtle))),
        child: Row(
          children: <Widget>[
            Expanded(
              child: Text(
                label,
                style: TextStyle(color: selected ? AppColors.textPrimary : AppColors.textSecondary, fontSize: 15),
              ),
            ),
            if (selected) const Text('✓', style: TextStyle(color: AppColors.primary, fontWeight: FontWeight.bold)),
          ],
        ),
      ),
    );
  }
}
