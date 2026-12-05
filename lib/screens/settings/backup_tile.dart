import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../../services/backup_service.dart';
import '../../services/storage_stats.dart';
import 'settings_widgets.dart';

/// バックアップの升。作成(zipに書き出して共有)と、復元(zipにしか無い
/// 記録を追加)
class BackupTile extends StatelessWidget {
  const BackupTile({super.key, required this.stats, required this.onRestored});

  /// 溜まっている記録の量。作成する前に、ファイルのおよその大きさを伝える
  final StorageStats? stats;

  /// 復元が終わったとき(一覧や地図は書き込みの知らせで読み直されるが、
  /// 設定画面の欄は呼んだ側で読み直す)
  final VoidCallback onRestored;

  /// 中身を崩さずに組める最小の大きさ
  static const _minContentSize = Size(220, 116);

  @override
  Widget build(BuildContext context) {
    return BentoTile(
      minContentSize: _minContentSize,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              BentoTileIcon(Icons.inventory_2_outlined),
              SizedBox(width: 8),
              Expanded(child: BentoTileLabel('バックアップ')),
            ],
          ),
          const SizedBox(height: 10),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: FilledButton.tonalIcon(
                    onPressed: () => _export(context),
                    icon: const Icon(Icons.save_alt_outlined, size: 18),
                    label: const Text('作成'),
                  ),
                ),
                const SizedBox(width: BentoTile.gap),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _import(context),
                    icon: const Icon(Icons.restore_outlined, size: 18),
                    label: const Text('復元'),
                  ),
                ),
              ],
            ),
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
    final path = picked?.files.single.path;
    if (path == null || !context.mounted) return;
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
      // 選んだzipを file_picker が一時ディレクトリに写したもの(大きい)
      unawaited(_clearPickedCopy());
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
      unawaited(_clearPickedCopy());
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
