import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:package_info_plus/package_info_plus.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_typography.dart';
import '../../../core/constants/game_constants.dart';
import '../../../core/providers/theme_provider.dart';
import '../../../core/utils/haptic_utils.dart';
import '../../../data/backup/backup_data.dart';
import '../../../data/datasources/settings_store.dart';
import '../../game/providers/game_provider.dart';
import '../../stats/providers/stats_provider.dart';
import '../../word_bank/providers/word_bank_provider.dart';
import '../providers/backup_provider.dart';
import '../../../core/theme/app_theme.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  bool _haptic = SettingsStore.hapticEnabled;
  final Future<PackageInfo> _packageInfo = PackageInfo.fromPlatform();

  /// True while a backup or restore runs, so a second one cannot start.
  bool _busy = false;

  /// Runs [action], which returns the message to show or null if the player cancelled.
  Future<void> _run(String failure, Future<String?> Function() action) async {
    if (_busy) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    String? message;
    try {
      message = await action();
    } on BackupException catch (e) {
      message = e.message;
    } catch (_) {
      message = failure;
    }
    if (mounted) setState(() => _busy = false);
    if (message != null) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<void> _createBackup() => _run('Could not create the backup.', () async {
        final service = await ref.read(backupServiceProvider.future);
        final backup = await service.capture(appVersion: (await _packageInfo).version);
        final saved = await FilePicker.saveFile(
          fileName: 'wordwise-backup-${GameConstants.dateKey(backup.createdAt)}.json',
          bytes: utf8.encode(backup.encode()),
          mimeType: 'application/json',
        );
        return saved == null ? null : 'Backup saved.';
      });

  Future<void> _restoreBackup() => _run('Restore failed. Your data has not changed.', () async {
        // Outlives this screen, so the app refreshes even if the player leaves meanwhile.
        final container = ProviderScope.containerOf(context, listen: false);

        // Any file type: many file apps do not label .json files, which would hide the backup.
        final file = await FilePicker.pickFile();
        if (file == null) return null;
        if ((await file.length() ?? 0) > _maxBackupBytes) {
          throw const BackupException('This is not a WordWise backup file.');
        }
        final service = await container.read(backupServiceProvider.future);
        final backup = await service.read(await file.readAsBytes());

        if (!mounted || await _confirmRestore(backup) != true) return null;
        await service.restore(backup, appVersion: (await _packageInfo).version);

        container.read(themeProvider.notifier).setTheme(SettingsStore.isDarkMode);
        container.read(statsProvider.notifier).reload();
        container.invalidate(bookmarkedWordsProvider);
        await container.read(gameProvider.notifier).initGame();
        if (mounted) setState(() => _haptic = SettingsStore.hapticEnabled);
        return 'Backup restored.';
      });

  /// Far above any real backup; stops a wrongly picked video from being read into memory.
  static const int _maxBackupBytes = 10 * 1024 * 1024;

  Future<bool?> _confirmRestore(BackupData backup) {
    return showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Replace your data?'),
        content: Text(
          'Backup from ${GameConstants.dateKey(backup.createdAt)}\n'
          'Games played: ${backup.gamesPlayed}\n'
          'Saved words: ${backup.bookmarks.length}\n\n'
          'Everything now in the app is replaced: Word Bank, stats, streak and settings. '
          'This cannot be undone.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('CANCEL')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('REPLACE')),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = ref.watch(themeProvider);
    final palette = AppPalette.of(context);
    final textPrimary = palette.textPrimary;
    final textSecondary = palette.textSecondary;
    final borderColor = palette.border;
    final bgColor = palette.background;

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        backgroundColor: bgColor,
        elevation: 0,
        iconTheme: IconThemeData(color: textSecondary),
        title: Text(
          'SETTINGS',
          style: AppTypography.title.copyWith(letterSpacing: 2.0, color: textPrimary),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16.0),
        children: [
          SwitchListTile(
            title: Text('Dark Theme', style: TextStyle(color: textPrimary)),
            subtitle: Text(
              isDark ? 'Dark mode is on' : 'Light mode is on',
              style: TextStyle(color: textSecondary),
            ),
            value: isDark,
            activeThumbColor: AppColors.correct,
            onChanged: (val) {
              ref.read(themeProvider.notifier).setTheme(val);
            },
          ),
          Divider(color: borderColor),
          SwitchListTile(
            title: Text('Haptic Feedback', style: TextStyle(color: textPrimary)),
            subtitle: Text('Vibrations on tile submit and key presses', style: TextStyle(color: textSecondary)),
            value: _haptic,
            activeThumbColor: AppColors.correct,
            onChanged: (val) async {
              setState(() => _haptic = val);
              await SettingsStore.setHapticEnabled(val);
              // Confirms the setting took effect when switching it on.
              HapticUtils.selection();
            },
          ),
          Divider(color: borderColor),
          ListTile(
            enabled: !_busy,
            title: Text('Create Backup', style: TextStyle(color: textPrimary)),
            subtitle: Text(
              'Save Word Bank, stats and settings to a file',
              style: TextStyle(color: textSecondary),
            ),
            trailing: Icon(Icons.upload_file_outlined, size: 20, color: textSecondary),
            onTap: _createBackup,
          ),
          Divider(color: borderColor),
          ListTile(
            enabled: !_busy,
            title: Text('Restore Backup', style: TextStyle(color: textPrimary)),
            subtitle: Text('Replace current data with a backup file', style: TextStyle(color: textSecondary)),
            trailing: Icon(Icons.settings_backup_restore_rounded, size: 20, color: textSecondary),
            onTap: _restoreBackup,
          ),
          Divider(color: borderColor),
          ListTile(
            title: Text('How to Play', style: TextStyle(color: textPrimary)),
            trailing: Icon(Icons.arrow_forward_ios_rounded, size: 16, color: textSecondary),
            onTap: () => context.push('/how-to-play'),
          ),
          Divider(color: borderColor),
          ListTile(
            title: Text('About WordWise', style: TextStyle(color: textPrimary)),
            subtitle: FutureBuilder<PackageInfo>(
              future: _packageInfo,
              builder: (context, snapshot) {
                final info = snapshot.data;
                return Text(
                  info == null ? 'Version …' : 'Version ${info.version} (${info.buildNumber})',
                  style: TextStyle(color: textSecondary),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

