import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show compute;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../database/local_database.dart';
import '../models/meal_photo.dart';
import '../screens/editor/photo_edit_core.dart';
import 'photo_service.dart';

/// 記録済みの写真を編集する・原本に戻すときの、ファイルと記録の書き換え。
///
/// 編集は常に真のオリジナル(originalLocalPath)から焼き込む。焼き込んだ
/// 写真は別のファイルとして置き、記録の localPath をそちらへ差し替える
/// (原本は残すので、何度編集しても劣化しない)。
class PhotoEditService {
  PhotoEditService._();

  static const _uuid = Uuid();

  /// 編集の元にするファイル(常に真のオリジナルを優先)。どちらも無ければ null
  static String? editSourceOf(MealPhoto photo) {
    final original = photo.originalLocalPath;
    if (original != null && File(original).existsSync()) return original;
    if (File(photo.localPath).existsSync()) return photo.localPath;
    return null;
  }

  /// 前回の編集の値(v2のみ。v1や欠損は null = 初期状態から)。
  /// オリジナルを失って焼き込み済みの写真を編集元にする場合は、座標系が
  /// 合わないので戻さない
  static PhotoEditParams? savedParamsFor(MealPhoto photo, String editSource) {
    final json = photo.editParamsJson;
    final editingOriginal =
        photo.originalLocalPath == null ||
        editSource == photo.originalLocalPath;
    if (!editingOriginal || json == null) return null;
    try {
      return PhotoEditParams.fromJson(jsonDecode(json) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  /// 「オリジナルに戻す」を出せるか(編集済みで、オリジナルが別ファイル
  /// として残っている)
  static bool canRestoreOriginal(MealPhoto photo) {
    final original = photo.originalLocalPath;
    return original != null &&
        original != photo.localPath &&
        File(original).existsSync();
  }

  /// 編集を [editSource] に焼き込み、写真の置き場所へ保存する。
  /// 焼き込めなかった(HEIC など)ら null
  static Future<({String localPath, String? thumbnailPath})?> bake(
    String editSource,
    PhotoEditParams params,
  ) async {
    final tmpDir = await getTemporaryDirectory();
    // 取り込みでは続けて何枚も焼くので、時刻だけでなく一意なidも混ぜる
    final outputPath = p.join(
      tmpDir.path,
      'edit_${DateTime.now().millisecondsSinceEpoch}_${_uuid.v4()}.jpg',
    );
    final baked = await compute(
      bakePhotoEdit,
      PhotoEditBakeRequest(
        inputPath: editSource,
        outputPath: outputPath,
        params: params,
      ),
    );
    if (baked == null) return null;
    final localPath = await PhotoService.saveToLocalFromPath(baked);
    final thumbnailPath = await PhotoService.generateThumbnail(localPath);
    // 写真の置き場所へ写したので、焼き込みの一時ファイルは片付ける
    try {
      await File(baked).delete();
    } catch (_) {}
    return (localPath: localPath, thumbnailPath: thumbnailPath);
  }

  /// 写真を、焼き込んだもの([localPath]・[thumbnailPath])に差し替える。
  /// 差し替えた行を返す。記録が消されていたら null(作ったファイルは消す)
  static Future<MealPhoto?> replaceWithEdited(
    MealPhoto photo, {
    required String editSource,
    required PhotoEditParams params,
    required String localPath,
    required String? thumbnailPath,
  }) async {
    // 編集した列だけを、DBのいまの行に重ねる。編集している間に完了した
    // AI解析の結果を、全列上書きで巻き戻さないため
    late String oldLocalPath;
    String? oldThumbPath;
    late String resolvedOriginal;
    final updated = await LocalDatabase.patchMealPhoto(photo.id, (cur) {
      oldLocalPath = cur.localPath;
      oldThumbPath = cur.thumbnailUrl;
      // 真のオリジナルは上書きしない（未設定か、ファイルが失われている
      // 場合だけ今回の編集元を記録する。失われたパスを原本のまま残すと、
      // 編集元を「差し替えで不要になったファイル」として消してしまう）
      resolvedOriginal =
          PhotoService.existingPath(cur.originalLocalPath) ?? editSource;
      return cur.copyWith(
        localPath: localPath,
        originalLocalPath: resolvedOriginal,
        thumbnailUrl: thumbnailPath,
        editParamsJson: jsonEncode(params.toJson()),
      );
    });
    if (updated == null) {
      // 編集している間に記録が消された。作ったファイルは誰も指さない
      await PhotoService.deleteFiles([localPath, ?thumbnailPath]);
      return null;
    }

    // 差し替えで不要になった旧焼き込みファイル・旧サムネイルを削除
    await _deleteStaleFiles(
      oldLocalPath: oldLocalPath,
      oldThumbPath: oldThumbPath,
      originalPath: resolvedOriginal,
      newLocalPath: localPath,
      newThumbPath: thumbnailPath,
    );
    return updated;
  }

  /// 編集前の原本に戻す(編集の値を消し、サムネイルを作り直す)。
  /// 戻した行を返す。原本が無いか、記録が消されていたら null
  static Future<MealPhoto?> restoreOriginal(MealPhoto photo) async {
    final originalPath = photo.originalLocalPath;
    if (originalPath == null || !File(originalPath).existsSync()) return null;
    final newThumbPath = await PhotoService.generateThumbnail(originalPath);

    // 戻した列だけを、DBのいまの行に重ねる(解析の結果を巻き戻さない)
    late String oldLocalPath;
    String? oldThumbPath;
    final updated = await LocalDatabase.patchMealPhoto(photo.id, (cur) {
      oldLocalPath = cur.localPath;
      oldThumbPath = cur.thumbnailUrl;
      return cur.copyWith(
        localPath: originalPath,
        thumbnailUrl: newThumbPath,
        clearEditParams: true,
      );
    });
    if (updated == null) return null; // 記録が消されていた

    // 差し替えで不要になった旧焼き込みファイル・旧サムネイルを削除。
    // newLocalPath にオリジナルを渡すことで、オリジナルは削除対象から必ず外れる
    await _deleteStaleFiles(
      oldLocalPath: oldLocalPath,
      oldThumbPath: oldThumbPath,
      originalPath: originalPath,
      newLocalPath: originalPath,
      newThumbPath: newThumbPath,
    );
    return updated;
  }

  /// 画像差し替え後に不要となった旧本体・旧サムネイルを削除する。
  /// オリジナル（[originalPath]）と新しいファイルは絶対に消さない。
  static Future<void> _deleteStaleFiles({
    required String oldLocalPath,
    required String? oldThumbPath,
    required String? originalPath,
    required String newLocalPath,
    required String? newThumbPath,
  }) async {
    // 旧本体: オリジナルでも新ファイルでもない焼き込みファイルのみ削除
    if (oldLocalPath != originalPath && oldLocalPath != newLocalPath) {
      try {
        await File(oldLocalPath).delete();
      } catch (_) {}
    }
    // 旧サムネイル: 新サムネイル・オリジナルと異なる場合のみ削除
    if (oldThumbPath != null &&
        oldThumbPath != newThumbPath &&
        oldThumbPath != originalPath) {
      try {
        await File(oldThumbPath).delete();
      } catch (_) {}
    }
  }
}
