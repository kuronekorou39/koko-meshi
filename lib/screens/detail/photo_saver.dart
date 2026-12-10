import 'dart:io';

import 'package:flutter/material.dart';
import 'package:gal/gal.dart';

import '../../models/meal_photo.dart';
import '../../services/app_settings_service.dart';
import '../../services/photo_export_service.dart';
import '../../services/photo_service.dart';

/// 写真をカメラロールへ保存する。食事詳細の写真とビューアの両方から使う。
///
/// 位置のある写真は、設定がオンなら付けるかを尋ねる(写真を誰かに渡すと
/// 食べた場所も一緒に伝わることがあるため)。結果はスナックバーで伝える。
Future<void> savePhotoToCameraRoll(
  BuildContext context,
  MealPhoto photo,
) async {
  var includeGps = false;
  final hasLocation = photo.latitude != null && photo.longitude != null;
  if (AppSettings.exportExifGps && hasLocation) {
    final answer = await _askIncludeGps(context);
    if (answer == null || !context.mounted) return;
    includeGps = answer;
  }
  final declinedGps = AppSettings.exportExifGps && hasLocation && !includeGps;

  void tell(String message) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  try {
    // フル画質のパス(原本が無ければサムネイル)
    final path =
        PhotoService.existingPath(photo.localPath) ??
        PhotoService.existingPath(photo.thumbnailUrl);
    if (path == null || !File(path).existsSync()) {
      tell('写真が見つかりません');
      return;
    }

    // 記録が持っている日時と場所をEXIFに戻してから保存する。編集した写真は
    // 焼き込みでEXIFが落ちており、撮影したものは元から位置が入っていない
    final exportPath = await PhotoExportService.prepareForExport(
      sourcePath: path,
      shotAt: photo.shotAt,
      latitude: photo.latitude,
      longitude: photo.longitude,
      includeGps: includeGps,
    );
    try {
      await Gal.putImage(exportPath, album: 'ココメシ');
    } finally {
      await PhotoExportService.cleanup(exportPath, path);
    }

    tell('カメラロールに保存しました');
    if (declinedGps && !AppSettings.exportGpsOffHintShown && context.mounted) {
      await _showGpsOffHint(context);
    }
  } on GalException catch (e) {
    tell(
      e.type == GalExceptionType.accessDenied
          ? 'ギャラリーへのアクセスが許可されていません'
          : '保存に失敗しました',
    );
  } catch (e) {
    tell('保存に失敗: $e');
  }
}

/// 位置情報を付けて保存するかを尋ねる。付けるなら true、付けないなら false、
/// 保存そのものをやめるなら null
Future<bool?> _askIncludeGps(BuildContext context) {
  return showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('位置情報を付けて保存しますか？'),
      content: const Text(
        '付けると、写真アプリの地図にこの写真が出るようになります。\n\n'
        '保存した写真を誰かに渡すと、食べた場所も一緒に伝わることがあります。',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('キャンセル'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('付けずに保存'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('付けて保存'),
        ),
      ],
    ),
  );
}

/// 「付けずに保存」を初めて選んだ人に、毎回尋ねられずに済む方法を伝える
Future<void> _showGpsOffHint(BuildContext context) async {
  await AppSettings.markExportGpsOffHintShown();
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('位置情報を付けずに保存しました'),
      content: const Text(
        'いつも付けない場合は、設定の「その他」にある'
        '「位置情報を付けて保存する」をオフにすると、この確認は出なくなります。',
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('OK'),
        ),
      ],
    ),
  );
}

/// 写真の上に重ねる保存ボタン。保存している間は回る印に替わる
class SavePhotoButton extends StatefulWidget {
  const SavePhotoButton({
    super.key,
    required this.photo,
    required this.background,
    this.padding = 10,
    this.iconSize = 18,
  });

  final MealPhoto photo;
  final Color background;
  final double padding;
  final double iconSize;

  @override
  State<SavePhotoButton> createState() => _SavePhotoButtonState();
}

class _SavePhotoButtonState extends State<SavePhotoButton> {
  bool _saving = false;

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await savePhotoToCameraRoll(context, widget.photo);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'カメラロールに保存',
      child: Material(
        color: widget.background,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: _saving ? null : _save,
          child: Padding(
            padding: EdgeInsets.all(widget.padding),
            child: SizedBox.square(
              dimension: widget.iconSize,
              child: _saving
                  ? const CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    )
                  : Icon(
                      Icons.download_outlined,
                      color: Colors.white,
                      size: widget.iconSize,
                    ),
            ),
          ),
        ),
      ),
    );
  }
}
