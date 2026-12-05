import 'package:flutter/material.dart';

import '../../services/import_export_service.dart';
import '../../utils/constants.dart';
import '../../utils/responsive.dart';
import '../../widgets/common/mini_player_aware_bottom_sheet.dart';
import 'settings_ui_helpers.dart';

class ImportExportScreen extends StatefulWidget {
  const ImportExportScreen({super.key});

  @override
  State<ImportExportScreen> createState() => _ImportExportScreenState();
}

class _ImportExportScreenState extends State<ImportExportScreen> {
  static const _months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];

  final _service = ImportExportService();
  bool _isLoading = false;
  DateTime? _lastExportTime;
  DateTime? _lastImportTime;

  @override
  void initState() {
    super.initState();
    _initService();
  }

  Future<void> _initService() async {
    await _service.initialize();
    if (!mounted) return;
    setState(() {
      _lastExportTime = _service.lastExportTime;
      _lastImportTime = _service.lastImportTime;
    });
  }

  String _formatDateTime(DateTime? dt) {
    if (dt == null) return 'Never';
    final hour = dt.hour > 12 ? dt.hour - 12 : (dt.hour == 0 ? 12 : dt.hour);
    final period = dt.hour >= 12 ? 'PM' : 'AM';
    final minute = dt.minute.toString().padLeft(2, '0');
    return '${dt.day} ${_months[dt.month - 1]} ${dt.year}, $hour:$minute $period';
  }

  Future<void> _export() async {
    setState(() => _isLoading = true);
    final result = await _service.exportData();
    if (!mounted) return;
    setState(() {
      _isLoading = false;
      if (result.success) _lastExportTime = _service.lastExportTime;
    });
  }

  Future<void> _import() async {
    final mode = await showAriamiSheet<ImportMode>(
      context: context,
      backgroundColor: Theme.of(context).colorScheme.surface,
      header: const AriamiSheetSectionTitle('Import Mode'),
      items: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
          child: Text(
            'How would you like to handle existing data?',
            style: TextStyle(fontSize: 13, color: Theme.of(context).colorScheme.onSurfaceVariant),
          ),
        ),
        _importModeTile(
          mode: ImportMode.merge,
          icon: Icons.merge_type_rounded,
          title: 'Merge',
          subtitle: 'Add new playlists, update existing stats',
        ),
        _importModeTile(
          mode: ImportMode.replace,
          icon: Icons.restart_alt_rounded,
          title: 'Replace',
          subtitle: 'Delete existing data and replace with backup',
          isDestructive: true,
        ),
      ],
    );
    if (mode == null) return;

    setState(() => _isLoading = true);
    final result = await _service.importData(mode);
    if (!mounted) return;
    setState(() {
      _isLoading = false;
      if (result.success) _lastImportTime = _service.lastImportTime;
    });
  }

  Widget _importModeTile({
    required ImportMode mode,
    required IconData icon,
    required String title,
    required String subtitle,
    bool isDestructive = false,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: ListTile(
        leading: Icon(icon, color: isDestructive ? Colors.orange : colorScheme.onSurfaceVariant, size: 20),
        title: Text(
          title,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: isDestructive ? Colors.orange : colorScheme.onSurface,
          ),
        ),
        subtitle: Text(
          subtitle,
          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w500, color: colorScheme.onSurfaceVariant),
        ),
        onTap: () => Navigator.pop(context, mode),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppTheme.tileRadius)),
      ),
    );
  }

  Widget _statusRow(String label, String value, bool isDark) => Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: TextStyle(
              color: isDark ? Colors.grey[600] : Colors.grey[500],
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
          Text(
            value,
            style: TextStyle(
              color: isDark ? Colors.white : Colors.black,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      );

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fg = isDark ? Colors.white : Colors.black;
    const buttonShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.all(Radius.circular(AppTheme.tileRadius)),
    );
    const buttonTextStyle = TextStyle(fontSize: 13, fontWeight: FontWeight.w600);

    return Scaffold(
      appBar: settingsAppBar(context, 'Backup & Restore', chevronBack: false),
      body: ContentWidthLimiter(
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(32, 0, 32, getMiniPlayerScrollBottomPadding(context) + 24),
          child: Column(
            children: [
              const SizedBox(height: 48),
              Padding(
                padding: const EdgeInsets.all(24),
                child: Icon(Icons.auto_awesome_motion_rounded, size: 64, color: fg),
              ),
              const SizedBox(height: 32),
              Text(
                'Data Portability',
                style: TextStyle(fontSize: 24, fontWeight: FontWeight.w900, color: fg, letterSpacing: -0.5),
              ),
              const SizedBox(height: 12),
              Text(
                'Export your playlists and listening stats to a backup file, or restore from a previous session.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: isDark ? Colors.grey[500] : Colors.grey[600],
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 32),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Column(
                  children: [
                    _statusRow('Last export', _formatDateTime(_lastExportTime), isDark),
                    const SizedBox(height: 16),
                    _statusRow('Last import', _formatDateTime(_lastImportTime), isDark),
                  ],
                ),
              ),
              const SizedBox(height: 32),
              SizedBox(
                width: double.infinity,
                height: 56,
                child: ElevatedButton(
                  onPressed: _isLoading ? null : _export,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: fg,
                    foregroundColor: isDark ? Colors.black : Colors.white,
                    shape: buttonShape,
                    elevation: 0,
                  ),
                  child: _isLoading
                      ? const SizedBox(
                          height: 20,
                          width: 20,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black),
                        )
                      : const Text('Export data', style: buttonTextStyle),
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                height: 56,
                child: OutlinedButton(
                  onPressed: _isLoading ? null : _import,
                  style: OutlinedButton.styleFrom(
                    side: BorderSide(
                      color: isDark ? const Color(0xFF222222) : const Color(0xFFEEEEEE),
                      width: 1.5,
                    ),
                    shape: buttonShape,
                    foregroundColor: fg,
                  ),
                  child: const Text('Import data', style: buttonTextStyle),
                ),
              ),
              const SizedBox(height: 32),
              Text(
                'Includes playlists and streaming statistics',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: isDark ? Colors.grey[700] : Colors.grey[400],
                  letterSpacing: 0.2,
                ),
              ),
              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }
}
