import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive_io.dart';
import 'package:flutter/foundation.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

import '../database/local_database.dart';
import '../database/photo_paths.dart';

/// 復元で何が足されたか。
class RestoreResult {
  const RestoreResult({required this.addedRecords, required this.copiedFiles});

  /// 追加した食事記録の件数(既にあったものは含まない)
  final int addedRecords;

  /// 追加した写真・サムネのファイル数
  final int copiedFiles;

  bool get isEmpty => addedRecords == 0 && copiedFiles == 0;
}

/// バックアップzipのメタ情報。
class BackupManifest {
  const BackupManifest({
    required this.formatVersion,
    required this.appVersion,
    required this.exportedAt,
    required this.baseDocsPath,
    required this.dbFileName,
  });

  final int formatVersion;
  final String appVersion;
  final String exportedAt;

  /// エクスポート元端末のアプリドキュメントディレクトリ。形式v1は写真の
  /// パスを絶対パスで持っていたので、これを手がかりに相対パスへ直す
  final String baseDocsPath;
  final String dbFileName;

  Map<String, dynamic> toJson() => {
        'formatVersion': formatVersion,
        'appVersion': appVersion,
        'exportedAt': exportedAt,
        'baseDocsPath': baseDocsPath,
        'dbFileName': dbFileName,
      };

  static BackupManifest? tryParse(String jsonStr) {
    try {
      final m = jsonDecode(jsonStr) as Map<String, dynamic>;
      final v = m['formatVersion'];
      if (v is! int) return null;
      return BackupManifest(
        formatVersion: v,
        appVersion: m['appVersion'] as String? ?? '',
        exportedAt: m['exportedAt'] as String? ?? '',
        baseDocsPath: m['baseDocsPath'] as String? ?? '',
        dbFileName: m['dbFileName'] as String? ?? 'koko_meshi.db',
      );
    } catch (_) {
      return null;
    }
  }
}

class BackupService {
  BackupService._();

  /// このバックアップ形式のバージョン。互換性のない変更で上げる。
  ///
  /// v2: 写真のパスをドキュメントディレクトリからの相対パスで持つ。
  /// v1 のアプリが v2 を読むと、相対パスのまま入れて写真が開けなくなるので
  /// 上げた(v1 のアプリは「読み込めない」と断る)
  static const int currentFormatVersion = 2;

  /// 読めるバックアップの形式。v1(写真のパスが絶対パス)は読むときに直す
  static const readableFormatVersions = {1, 2};

  static const _dbFileName = 'koko_meshi.db';

  // ─── エクスポート ───

  /// 書き出したzipの名前の頭。片づけるときに見分ける
  static const _exportPrefix = 'kokomeshi-backup-';

  /// 前に書き出したzipを消す(数百MB〜数GBあり、一時ディレクトリに
  /// 溜まっていた)。
  ///
  /// 共有を閉じた直後には消さない。受け取ったアプリ(ドライブなど)が、
  /// 共有のあとで読みに来ることがあるため。次に書き出すときと、アプリを
  /// 起動したときに消す
  static Future<void> deleteOldExports() async {
    try {
      final tmpDir = await getTemporaryDirectory();
      if (!tmpDir.existsSync()) return;
      for (final file in tmpDir.listSync().whereType<File>()) {
        final name = p.basename(file.path);
        if (name.startsWith(_exportPrefix) && name.endsWith('.zip')) {
          file.deleteSync();
        }
      }
    } catch (e) {
      debugPrint('[Backup] Failed to delete old exports: $e');
    }
  }

  /// 全データ(DB+写真+設定)を1つのzipにまとめ、そのファイルパスを返す。
  /// 呼び出し側で share_plus 等を使って保存先を選ばせる。
  static Future<String> export() async {
    await deleteOldExports();
    final docsDir = await getApplicationDocumentsDirectory();
    final dbDir = await getDatabasesPath();
    final tmpDir = await getTemporaryDirectory();

    final stagingDir =
        Directory(p.join(tmpDir.path, 'backup_staging'));
    if (stagingDir.existsSync()) stagingDir.deleteSync(recursive: true);
    stagingDir.createSync(recursive: true);

    // 1. DBを一瞬だけ閉じてコピー(整合したスナップショットを得る)
    await LocalDatabase.close();
    final dbSrc = File(p.join(dbDir, _dbFileName));
    final dbStaged = File(p.join(stagingDir.path, _dbFileName));
    if (dbSrc.existsSync()) {
      await dbSrc.copy(dbStaged.path);
    }
    // すぐ再オープン(以降アプリは通常どおり動く)
    await LocalDatabase.database;

    // 2. manifest と settings を書き出す
    final info = await PackageInfo.fromPlatform();
    final manifest = BackupManifest(
      formatVersion: currentFormatVersion,
      appVersion: info.version,
      exportedAt: DateTime.now().toIso8601String(),
      baseDocsPath: docsDir.path,
      dbFileName: _dbFileName,
    );
    File(p.join(stagingDir.path, 'manifest.json'))
        .writeAsStringSync(jsonEncode(manifest.toJson()));
    File(p.join(stagingDir.path, 'settings.json'))
        .writeAsStringSync(jsonEncode(await _dumpSettings()));

    // 3. zip化するファイル一覧を作る(dbスナップショット+メタ+写真+サムネ)
    final entries = <_ZipEntry>[
      _ZipEntry(dbStaged.path, 'db/$_dbFileName'),
      _ZipEntry(p.join(stagingDir.path, 'manifest.json'), 'manifest.json'),
      _ZipEntry(p.join(stagingDir.path, 'settings.json'), 'settings.json'),
    ];
    _collectDir(Directory(p.join(docsDir.path, 'photos')), 'photos', entries);
    _collectDir(
        Directory(p.join(docsDir.path, 'thumbnails')), 'thumbnails', entries);

    // 4. 別isolateでストリーミングzip化(メモリに全載せしない)
    final stamp = DateTime.now()
        .toIso8601String()
        .replaceAll(RegExp(r'[:T]'), '-')
        .split('.')
        .first;
    final zipPath = p.join(tmpDir.path, '$_exportPrefix$stamp.zip');
    await Isolate.run(() => _zipEntries(entries, zipPath));

    // 5. staging掃除(zipは次に書き出すとき・次に起動したときに消す)
    try {
      stagingDir.deleteSync(recursive: true);
    } catch (_) {}

    return zipPath;
  }

  // ─── インポート(復元) ───

  /// zipのmanifestだけを軽く読む(復元前の確認用)。
  static Future<BackupManifest?> readManifest(String zipPath) async {
    InputFileStream? input;
    try {
      input = InputFileStream(zipPath);
      final archive = ZipDecoder().decodeStream(input);
      final file = archive.findFile('manifest.json');
      if (file == null) {
        debugPrint('[Backup] No manifest in zip '
            '(${File(zipPath).lengthSync()} bytes, ${archive.length} entries)');
        return null;
      }
      return BackupManifest.tryParse(utf8.decode(file.content));
    } catch (e) {
      debugPrint('[Backup] readManifest failed: $e');
      return null;
    } finally {
      input?.closeSync();
    }
  }

  /// 行を入れる順番。restaurants を先に入れてから、それを参照する
  /// meal_logs、さらに meal_photos の順で積む。
  static const _mergeTables = [
    'restaurants',
    'meal_logs',
    'meal_photos',
    'saved_places',
    'diet_advices',
  ];

  /// zipから復元する。**この端末にある記録は消さない。**
  ///
  /// バックアップにしか無い記録・写真を「足す」だけで、既にあるものは
  /// 手を付けない(同じidの記録があれば、この端末側を残す)。復元は取り戻す
  /// ための操作なので、間違えたときに失われるものが無いほうを既定にする。
  /// 全部を置き換える方式だと、古いバックアップを選んだだけでそれ以降の
  /// 記録が消え、取り返しがつかない。
  ///
  /// 逆に、この端末で消した記録がバックアップに残っていると復活する。
  /// 消したものが戻るのは消し直せば済むが、消えたものは戻せない。
  ///
  /// 設定(フォント・AI解析のオン/オフ)は触らない。いま使っている設定を
  /// 上書きするのも「消す」ことに当たるため。
  ///
  /// 戻り値は追加した件数。
  static Future<RestoreResult> restore(String zipPath) async {
    final docsDir = await getApplicationDocumentsDirectory();
    final tmpDir = await getTemporaryDirectory();

    final staging = Directory(p.join(tmpDir.path, 'restore_staging'));
    if (staging.existsSync()) staging.deleteSync(recursive: true);
    staging.createSync(recursive: true);

    try {
      // 1. 別isolateでstagingへ展開
      await Isolate.run(() => extractFileToDisk(zipPath, staging.path));

      // 2. manifest検証
      final manifestFile = File(p.join(staging.path, 'manifest.json'));
      if (!manifestFile.existsSync()) {
        throw const BackupException('バックアップファイルの形式が不正です（manifestなし）');
      }
      final manifest = BackupManifest.tryParse(manifestFile.readAsStringSync());
      if (manifest == null ||
          !readableFormatVersions.contains(manifest.formatVersion)) {
        throw BackupException(
            'このバージョンでは読み込めないバックアップです（形式v${manifest?.formatVersion ?? '?'}）');
      }

      final dbSrc = File(p.join(staging.path, 'db', manifest.dbFileName));
      if (!dbSrc.existsSync()) {
        throw const BackupException('バックアップファイルの形式が不正です（DBなし）');
      }

      // 3. 写真とサムネを「無いものだけ」置く。既にあるファイルは触らない
      //    (同名でも中身は同じ写真なので、上書きする意味が無い)
      final copied = <String>[];
      final int added;
      try {
        _copyMissingFiles(
          Directory(p.join(staging.path, 'photos')),
          Directory(p.join(docsDir.path, 'photos')),
          copied,
        );
        _copyMissingFiles(
          Directory(p.join(staging.path, 'thumbnails')),
          Directory(p.join(docsDir.path, 'thumbnails')),
          copied,
        );

        // 4. バックアップのDBを読み取り専用で開き、無い行だけを足す
        added = await _mergeRows(
          backupDbPath: dbSrc.path,
          formerDocs: manifest.baseDocsPath,
        );
      } catch (_) {
        // 行は1つのトランザクションで足すので、失敗したら1行も入って
        // いない。置いた写真もどの記録も指さないので片づける
        for (final path in copied) {
          try {
            File(path).deleteSync();
          } catch (_) {}
        }
        rethrow;
      }

      return RestoreResult(addedRecords: added, copiedFiles: copied.length);
    } finally {
      try {
        if (staging.existsSync()) staging.deleteSync(recursive: true);
      } catch (_) {}
    }
  }

  /// バックアップDBの行を現在のDBへ足す。同じidが既にあれば飛ばす。
  /// 追加した meal_logs の件数を返す(利用者に伝えるのはこれが分かりやすい)。
  static Future<int> _mergeRows({
    required String backupDbPath,
    required String formerDocs,
  }) async {
    // 読み取り専用で開く。バージョンを指定して開くとスキーマの
    // マイグレーションが走り、バックアップ側のファイルを書き換えてしまう
    final backupDb = await openReadOnlyDatabase(backupDbPath);
    try {
      // 1つのトランザクションで足す。途中で失敗したときに、記録だけ・
      // 写真の一部だけが入った半端な状態を残さない
      final db = await LocalDatabase.database;
      return await db.transaction(
        (txn) => mergeInto(
          target: txn,
          source: backupDb,
          formerDocs: formerDocs,
        ),
      );
    } finally {
      await backupDb.close();
      // 行を直に足したので、どの表が変わったかを個別には知らせていない。
      // 一覧・地図・マイプレイスをまとめて読み直させる
      DbChanges.all();
    }
  }

  /// [source] の行を [target] へ足す。**既にある行は書き換えず、消しもしない。**
  /// 追加した meal_logs の件数を返す。
  ///
  /// 同一性は主キー(id)で見る。idはUUIDなので、別端末で作られた記録と
  /// ぶつかることは実質起きない。ぶつかったら [target] 側を残す。
  ///
  /// 写真のパスは相対パスにして入れる。形式v1のバックアップは絶対パスで
  /// 持っているので、[formerDocs](エクスポート元のドキュメント
  /// ディレクトリ)を手がかりに直す。
  ///
  /// [target] に無い列は落とす。新しい版のアプリで作ったバックアップには、
  /// この版のDBに無い列があり、そのまま入れるとその表で止まる(復元が
  /// 途中で失敗する)。
  @visibleForTesting
  static Future<int> mergeInto({
    required DatabaseExecutor target,
    required DatabaseExecutor source,
    required String formerDocs,
  }) async {
    var addedLogs = 0;
    for (final table in _mergeTables) {
      final List<Map<String, Object?>> rows;
      try {
        rows = await source.query(table);
      } on DatabaseException catch (e) {
        // 古いバックアップに無いテーブルは飛ばす
        debugPrint('[Backup] skip table $table: $e');
        continue;
      }
      final columns = await _columnsOf(target, table);
      for (final row in rows) {
        final values = {
          for (final MapEntry(:key, :value) in row.entries)
            if (columns.contains(key)) key: value,
        };
        for (final column in LocalDatabase.photoFileColumns) {
          if (values[column] case final String path) {
            values[column] = PhotoPaths.toStored(path, formerDocs: formerDocs);
          }
        }
        final n = await target.insert(
          table,
          values,
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
        // ignore で飛ばされると 0 が返る
        if (n != 0 && table == 'meal_logs') addedLogs++;
      }
    }
    return addedLogs;
  }

  static Future<Set<String>> _columnsOf(
      DatabaseExecutor db, String table) async {
    final rows = await db.rawQuery('PRAGMA table_info($table)');
    return {for (final row in rows) row['name'] as String};
  }

  /// src配下のファイルを、dstに無いものだけコピーする。コピーした先の
  /// パスを [copied] に足す(失敗したときに片づけるため)。
  static void _copyMissingFiles(
    Directory src,
    Directory dst,
    List<String> copied,
  ) {
    if (!src.existsSync()) return;
    if (!dst.existsSync()) dst.createSync(recursive: true);
    for (final entity in src.listSync(recursive: true)) {
      if (entity is! File) continue;
      final rel = p.relative(entity.path, from: src.path);
      final target = File(p.join(dst.path, rel));
      if (target.existsSync()) continue;
      target.parent.createSync(recursive: true);
      entity.copySync(target.path);
      copied.add(target.path);
    }
  }

  // ─── ヘルパー ───

  static void _collectDir(Directory dir, String prefix, List<_ZipEntry> out) {
    if (!dir.existsSync()) return;
    for (final entity in dir.listSync(recursive: true)) {
      if (entity is File) {
        final rel = p.relative(entity.path, from: dir.path);
        out.add(_ZipEntry(entity.path, '$prefix/${rel.replaceAll(r'\', '/')}'));
      }
    }
  }

  static Future<Map<String, dynamic>> _dumpSettings() async {
    final prefs = await SharedPreferences.getInstance();
    final out = <String, dynamic>{};
    for (final key in prefs.getKeys()) {
      out[key] = prefs.get(key);
    }
    return out;
  }

  /// isolate内で実行: ストリーミングでzipを作る(addFileSyncはファイルを
  /// チャンク読みするのでメモリに全載せしない)。
  static void _zipEntries(List<_ZipEntry> entries, String zipPath) {
    final encoder = ZipFileEncoder();
    encoder.create(zipPath);
    for (final e in entries) {
      final f = File(e.sourcePath);
      if (f.existsSync()) encoder.addFileSync(f, e.archiveName);
    }
    encoder.closeSync();
  }
}

class _ZipEntry {
  const _ZipEntry(this.sourcePath, this.archiveName);
  final String sourcePath;
  final String archiveName;
}

class BackupException implements Exception {
  const BackupException(this.message);
  final String message;
  @override
  String toString() => message;
}
