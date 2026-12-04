import 'dart:convert';

import 'package:uuid/uuid.dart';

import '../../database/local_database.dart';
import '../../models/meal_log.dart';
import '../../models/meal_photo.dart';
import '../../services/photo_edit_service.dart';
import '../../services/photo_service.dart';
import '../../services/place_matching.dart';
import 'capture_selection.dart';

const _uuid = Uuid();

/// 取り込んだ写真を、組ごとに別々の記録として保存する。
///
/// ライブラリからまとめて取り込むと別の日・別の店が混ざるので、1件に
/// 押し込むと日時と場所が一番古い写真のものに揃えられてしまう。
///
/// 撮影日時の分からない組は、いつ食べたかを決められないので
/// [fallbackEatenAt](記録した時刻)で埋める。編集のある写真は原本へ
/// 焼き込み、原本も残す(詳細画面から原本を基準に編集し直せるように)。
///
/// 焼き込めずに原本のまま保存した写真の枚数を返す。
Future<int> saveCapturedGroups(
  List<PhotoGroup> groups, {
  required bool aiEnabled,
  required DateTime fallbackEatenAt,
}) async {
  var bakeFailures = 0;
  // 場所の判定に使うので1回だけ読む
  final savedPlaces = await LocalDatabase.getSavedPlaces();

  for (final group in groups) {
    final mealLogId = _uuid.v4();
    final eatenAt = group.shotAt ?? fallbackEatenAt;
    final position = group.position;
    final lat = position?.lat;
    final lng = position?.lng;

    await LocalDatabase.insertMealLog(
      MealLog(
        id: mealLogId,
        mealType: group.mealType,
        eatenAt: eatenAt,
        latitude: lat,
        longitude: lng,
        locationTag: position == null
            ? null
            : savedPlaceNear(savedPlaces, position.lat, position.lng)?.tag,
        createdAt: DateTime.now(),
      ),
    );

    for (final item in group.photos) {
      // まずオリジナル（未編集）画像を保存
      final originalPath = await PhotoService.saveToLocalFromPath(
        item.originalFile.path,
      );

      var localPath = originalPath;
      String? thumbnailPath;
      String? editParamsJson;
      if (item.editParams case final params? when item.hasEdits) {
        final baked = await PhotoEditService.bake(
          item.originalFile.path,
          params,
        );
        if (baked != null) {
          localPath = baked.localPath;
          thumbnailPath = baked.thumbnailPath;
          editParamsJson = jsonEncode(params.toJson());
        } else {
          // 非対応の画像形式やI/Oの失敗。原本で保存を続け、あとでまとめて
          // 知らせる
          bakeFailures++;
        }
      }
      thumbnailPath ??= await PhotoService.generateThumbnail(localPath);

      await LocalDatabase.insertMealPhoto(
        MealPhoto(
          id: _uuid.v4(),
          mealLogId: mealLogId,
          localPath: localPath,
          originalLocalPath: originalPath,
          thumbnailUrl: thumbnailPath,
          skipAi: !aiEnabled,
          aiStatus: aiEnabled ? 'pending' : 'skipped',
          editParamsJson: editParamsJson,
          shotAt: item.exifDateTime ?? eatenAt,
          latitude: item.exifLatitude ?? lat,
          longitude: item.exifLongitude ?? lng,
          createdAt: DateTime.now(),
        ),
      );
    }
  }
  return bakeFailures;
}
