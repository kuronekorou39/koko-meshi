import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../../services/backup_service.dart';
import '../../services/storage_stats.dart';

/// バックアップの欄(詳細設定の中)。作成(zipに書き出して共有)と、
/// 復元(zipにしか無い記録を追加)
class BackupSection extends StatelessWidget {
  const BackupSection({
    super.key,
    required this.stats,
    required this.onRestored,
  });

  /// 溜まっている記録の量。作成する前に、ファイルのおよその大きさを伝える
  final StorageStats? stats;

  /// 復元が終わったとき(一覧や地図は書き込みの知らせで読み直されるが、
  /// 記録の量の欄は呼んだ側で読み直す)
  final VoidCallback onRestored;

  @override
  Widget build(BuildContext context) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          ListTile(
            leading: const Icon(Icons.save_alt_outlined),
            title: const Text('バックアップを作成'),
            onTap: () => _export(context),
          ),
          const Divider(height: 1),
          ListTile(
            leading: const Icon(Icons.restore_outlined),
            title: const Text('バックアップから復元'),
            onTap: () => _import(context),
          ),
        ],
      ),
    );
  }

  Future<void> _export(BuildContext context) async {
    // 何が書き出されるのか(写真も含む=ファイルが大きい)は、一覧に常時
    // 書いておくより、実行する直前に伝えたほうが読まれる
    final stats = this.stats;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('バックアップを作成'),
        content: Text(
          'すべての記録・写真・設定を1つのzipファイルに書き出します。\n\n'
          '${stats == null ? '写真を含むので、記録が多いとファイルは大きくなります。' : '写真を含むので、ファイルはおよそ ${formatBytes(stats.photoBytes)} になります。'}'
          '作成後に共有先を選んで保存してください。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('キャンセル'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('作成する'),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;

    _showBlockingProgress(context, 'バックアップを作成しています…');
    String? zipPath;
    try {
      zipPath = await BackupService.export();
    } catch (e) {
      if (context.mounted) Navigator.of(context).pop();
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('バックアップの作成に失敗しました: $e')));
      }
      return;
    }
    if (context.mounted) Navigator.of(context).pop();
    if (!context.mounted) return;

    try {
      await SharePlus.instance.share(
        ShareParams(files: [XFile(zipPath)], text: 'ココメシのバックアップ'),
      );
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('共有に失敗しました: $e')));
      }
    }
  }

  /// file_picker が選んだファイルを写した一時ファイルを消す
  static Future<void> _clearPickedCopy() async {
    try {
      await FilePicker.platform.clearTemporaryFiles();
    } catch (e) {
      debugPrint('[Backup] Failed to clear picked files: $e');
    }
  }

  Future<void> _import(BuildContext context) async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.any,
      withData: false,
    );
    // iOS では、写すのに失敗すると空の一覧が返る
    final path = picked?.files.firstOrNull?.path;
    if (path == null) return;
    try {
      if (context.mounted) await _restoreFrom(context, path);
    } finally {
      // 選んだzipを file_picker が一時ディレクトリに写したもの(大きい)。
      // 読めなかったときや、やめたときにも残さない
      unawaited(_clearPickedCopy());
    }
  }

  Future<void> _restoreFrom(BuildContext context, String path) async {
    if (!path.toLowerCase().endsWith('.zip')) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('zipファイルを選んでください')));
      return;
    }

    final manifest = await BackupService.readManifest(path);
    if (!context.mounted) return;
    if (manifest == null ||
        !BackupService.readableFormatVersions.contains(
          manifest.formatVersion,
        )) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('このアプリで読み込めるバックアップではありません')));
      return;
    }

    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('バックアップから復元'),
        content: Text(
          'バックアップにしか無い記録と写真を追加します。'
          'いまこの端末にある記録は消えません。\n\n'
          'この端末で削除した記録がバックアップに残っている場合は、'
          'もう一度出てきます。\n\n'
          'バックアップ日時: ${manifest.exportedAt.replaceFirst('T', ' ').split('.').first}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('キャンセル'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('追加する'),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;

    _showBlockingProgress(context, '復元しています…');
    try {
      final result = await BackupService.restore(path);
      if (context.mounted) Navigator.of(context).pop();
      if (!context.mounted) return;
      onRestored();
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('復元が完了しました'),
          content: Text(
            result.isEmpty
                ? 'このバックアップの記録は、すべてこの端末にありました。'
                      '追加したものはありません。'
                : '${result.addedRecords}件の記録を追加しました。\n'
                      '表示を確実に反映するため、アプリを一度再起動することを'
                      'おすすめします。',
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('OK'),
            ),
          ],
        ),
      );
    } catch (e) {
      if (context.mounted) Navigator.of(context).pop();
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('復元に失敗しました（元のデータは保持されています）: $e')),
        );
      }
    }
  }
}

/// 終わるまで閉じられない進み具合の表示。閉じるのは呼んだ側
void _showBlockingProgress(BuildContext context, String message) {
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => PopScope(
      canPop: false,
      child: AlertDialog(
        content: Row(
          children: [
            const CircularProgressIndicator(),
            const SizedBox(width: 16),
            Expanded(child: Text(message)),
          ],
        ),
      ),
    ),
  );
}
