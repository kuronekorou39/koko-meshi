import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../database/local_database.dart';
import 'photo_service.dart';

/// クラウド同期のころに取り寄せた原本を、写真の置き場所へ移す(一度だけ)。
///
/// v0.7 までは原本をクラウドに置き、端末に無い写真は表示のたびに
/// キャッシュ(photo_cache/)へ取り寄せていた。クラウドはもう無く、取り寄せも
/// やめた。キャッシュに残っている原本は OS に消されうる場所にあり、
/// バックアップにも入らないので、残っているうちに写真の置き場所へ移して
/// 記録から指す。
class LegacyPhotoCache {
  LegacyPhotoCache._();

  static const _keyDone = 'legacy_photo_cache_rescued';

  /// 起動時に呼ぶ。一度済んだら何もしない。取り込んだ枚数を返す
  static Future<int> rescueOnce() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool(_keyDone) ?? false) return 0;
      final cacheRoot = await getApplicationCacheDirectory();
      final rescued =
          await rescue(Directory(p.join(cacheRoot.path, 'photo_cache')));
      if (rescued > 0) debugPrint('[LegacyCache] 原本を $rescued 枚取り込んだ');
      await prefs.setBool(_keyDone, true);
      return rescued;
    } catch (e) {
      debugPrint('[LegacyCache] 取り込みに失敗(次の起動でやり直す): $e');
      return 0;
    }
  }

  /// [cache] に残っている原本を取り込み、取り込んだ枚数を返す
  @visibleForTesting
  static Future<int> rescue(Directory cache) async {
    if (!await cache.exists()) return 0;
    var rescued = 0;
    for (final (:photo, :originalUrl)
        in await LocalDatabase.photosWithOriginalUrl()) {
      if (PhotoService.existingPath(photo.localPath) != null) continue;
      final cached = File(p.join(cache.path, cacheFileName(originalUrl)));
      if (!await cached.exists()) continue;

      final localPath = await PhotoService.saveToLocalFromPath(cached.path);
      final thumbnail = PhotoService.existingPath(photo.thumbnailUrl) == null
          ? await PhotoService.generateThumbnail(localPath)
          : null;
      final written = await LocalDatabase.patchMealPhoto(photo.id, (cur) {
        // 取り込んでいる間に原本が戻っていた(バックアップの復元など)
        if (PhotoService.existingPath(cur.localPath) != null) return null;
        final originalLost =
            PhotoService.existingPath(cur.originalLocalPath) == null;
        final gaveUp = cur.aiStatus == 'unavailable';
        return cur.copyWith(
          localPath: localPath,
          thumbnailUrl: thumbnail,
          // 編集前の原本も無ければ、取り込んだものを原本にする。編集の値は
          // 失われた原本に対するものなので捨てる(クラウドにあったのは
          // 編集を焼き込んだあとの写真で、重ねると二重にかかる)
          originalLocalPath: originalLost ? localPath : null,
          clearEditParams: originalLost,
          // 写真が無くて解析をあきらめていたなら、解析し直す
          aiStatus: gaveUp ? 'pending' : null,
          clearAiError: gaveUp,
        );
      });
      if (written == null) {
        await PhotoService.deleteFiles([localPath, ?thumbnail]);
        continue;
      }
      rescued++;
      try {
        await cached.delete();
      } catch (_) {}
    }
    return rescued;
  }

  /// 取り寄せたときのキャッシュの名前(前の PhotoCacheService と同じ決め方)
  @visibleForTesting
  static String cacheFileName(String url) => url.hashCode.toRadixString(36);
}
