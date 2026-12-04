import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import '../database/local_database.dart';
import 'photo_service.dart';

/// どの記録からも指されていない写真・サムネのファイルを消す。
///
/// v0.13 までは、記録を消しても写真のファイルが残っていた。残ったファイルは
/// 表示には出ないが、容量を取り、バックアップの zip にも入り続ける。
/// 今は記録を消すときにファイルも消すので、溜まった分を一度だけ掃除する。
///
/// 消し過ぎないことを優先する:
/// - 照合はファイル名で行う(行のパスの前半が古くても、名前が合えば残す)
/// - 記録を読めなかったら消さない
/// - 掃除を始めたあとに書かれたファイルは消さない(保存の途中で、行が
///   まだ書かれていないだけかもしれない)
class PhotoFileSweep {
  PhotoFileSweep._();

  static const _keyDone = 'photo_file_sweep_done';

  /// 起動時に呼ぶ。一度済んだら何もしない
  static Future<void> runOnce() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool(_keyDone) ?? false) return;

      final startedAt = DateTime.now();
      final Set<String> inUse;
      try {
        inUse = await LocalDatabase.photoFileNamesInUse();
      } catch (e) {
        debugPrint('[Sweep] 記録を読めないので掃除しない: $e');
        return;
      }
      if (inUse.isEmpty) {
        // 写真の記録が1枚も無い。DBが作り直されたばかりかもしれないので
        // 触らない(写真が記録されてから、次の起動で掃除する)
        return;
      }

      final removed = await deleteUnused(
        await PhotoService.storageDirectories(),
        inUse: inUse,
        before: startedAt,
      );
      debugPrint('[Sweep] どの記録も指していないファイルを $removed 件消した');
      await prefs.setBool(_keyDone, true);
    } catch (e) {
      // 掃除できなくても困らない。次の起動でやり直す
      debugPrint('[Sweep] 掃除に失敗: $e');
    }
  }

  /// [dirs] の直下のファイルのうち、名前が [inUse] に無く、[before] より前に
  /// 書かれたものを消す。消した件数を返す
  @visibleForTesting
  static Future<int> deleteUnused(
    List<Directory> dirs, {
    required Set<String> inUse,
    required DateTime before,
  }) async {
    var removed = 0;
    for (final dir in dirs) {
      if (!await dir.exists()) continue;
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is! File) continue;
        final name = p.basename(entity.path);
        if (name.startsWith('.') || inUse.contains(name)) continue;
        try {
          if (!(await entity.lastModified()).isBefore(before)) continue;
          await entity.delete();
          removed++;
        } catch (e) {
          debugPrint('[Sweep] $name を消せなかった: $e');
        }
      }
    }
    return removed;
  }
}
