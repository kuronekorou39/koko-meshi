import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../database/local_database.dart';
import '../models/meal_log.dart';
import '../models/meal_photo.dart';
import '../models/restaurant.dart';
import '../models/saved_place.dart';
import '../services/meal_stats.dart';
import '../services/photo_service.dart';

/// 食事記録一覧
final mealLogsProvider = AsyncNotifierProvider<MealLogsNotifier, List<MealLog>>(
  MealLogsNotifier.new,
);

class MealLogsNotifier extends AsyncNotifier<List<MealLog>> {
  @override
  Future<List<MealLog>> build() async {
    // どこで書き換わっても読み直す(書いた側が知らせて回らなくて済むように)
    void reload() => refresh();
    DbChanges.mealLogs.addListener(reload);
    ref.onDispose(() => DbChanges.mealLogs.removeListener(reload));
    return LocalDatabase.getMealLogs();
  }

  /// 読み直す。読み込み中の状態を挟まない(挟むと一覧がいったん消えて
  /// 作り直され、解析が1枚終わるたびに画面がちらつく)。
  Future<void> refresh() async {
    state = AsyncData(await LocalDatabase.getMealLogs());
  }

  Future<void> addMealLog(MealLog log) async {
    await LocalDatabase.insertMealLog(log);
    await refresh();
  }

  /// 記録を消す。写真のファイル(原本・編集版・サムネ)も一緒に消す
  Future<void> deleteMealLog(String id) async {
    final orphanedFiles = await LocalDatabase.deleteMealLog(id);
    await PhotoService.deleteFiles(orphanedFiles);
    await refresh();
  }
}

/// 全記録の写真(記録ID→写真)。
///
/// 一覧やマップは記録ごとに写真を問い合わせず、ここからまとめて受け取る。
/// 1件ずつ読むと、スクロールで現れたカードが写真なしで一度描かれてから
/// 差し替わり、件数が増えるほど遅れが目につく。
final mealPhotosByLogProvider =
    FutureProvider<Map<String, List<MealPhoto>>>((ref) async {
  // 記録が読み直されたら写真も読み直す。マップはこれ1つを見てピンを
  // 作り直しているので、記録だけの変更(種別など)もここで拾う
  ref.watch(mealLogsProvider);
  // 写真が書き換わったとき(解析の結果・写真の編集)も
  _reloadOn(ref, DbChanges.mealPhotos);

  return MealStats.groupPhotos(await LocalDatabase.getAllMealPhotos());
});

/// 特定の食事記録の写真一覧。
/// 詳細画面を閉じたら捨てる(開いた記録の数だけ購読が残らないように)
final mealPhotosProvider =
    FutureProvider.autoDispose.family<List<MealPhoto>, String>(
  (ref, mealLogId) {
    _reloadOn(ref, DbChanges.mealPhotos);
    return LocalDatabase.getPhotosForMealLog(mealLogId);
  },
);

/// 特定の食事記録
final mealLogProvider = FutureProvider.autoDispose.family<MealLog?, String>(
  (ref, id) {
    _reloadOn(ref, DbChanges.mealLogs);
    return LocalDatabase.getMealLog(id);
  },
);

/// 特定の店舗
final restaurantProvider =
    FutureProvider.autoDispose.family<Restaurant?, String>(
  (ref, id) => LocalDatabase.getRestaurant(id),
);

/// 登録済みのマイプレイス(自宅・職場など)
final savedPlacesProvider = FutureProvider<List<SavedPlace>>((ref) {
  _reloadOn(ref, DbChanges.savedPlaces);
  return LocalDatabase.getSavedPlaces();
});

/// [changes] が進んだら読み直す。
///
/// 読み直しの間も前の値を出し続ける(一覧がいったん消えてちらつかない)
void _reloadOn(Ref ref, Listenable changes) {
  void reload() => ref.invalidateSelf();
  changes.addListener(reload);
  ref.onDispose(() => changes.removeListener(reload));
}
