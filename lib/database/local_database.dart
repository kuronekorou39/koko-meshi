import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';

import '../config/constants.dart';
import '../models/diet_advice.dart';
import '../models/meal_log.dart';
import '../models/meal_photo.dart';
import '../models/restaurant.dart';
import '../models/saved_place.dart';
import 'photo_paths.dart';

/// DBへの書き込みの知らせ。表ごとに、書き換わるたびに数を1つ進める。
///
/// 画面や provider はこれを購読して読み直す。書いた側が「誰に知らせるか」を
/// 覚えておく作りだと、知らせ忘れた画面だけが古いまま残る(解析の結果が
/// 詳細画面に届かない、編集した写真が一覧で古いまま、など)。
/// 書き込みは必ず [LocalDatabase] を通るので、ここで一度に知らせる。
///
/// 表を分けているのは、解析の結果が1枚書き換わるたびにマイプレイスまで
/// 読み直さないため。
class DbChanges {
  DbChanges._();

  static final mealLogs = ValueNotifier<int>(0);
  static final mealPhotos = ValueNotifier<int>(0);
  static final savedPlaces = ValueNotifier<int>(0);

  /// 何が変わったか分からない書き込み(バックアップの復元など)のあと
  static void all() {
    mealLogs.value++;
    mealPhotos.value++;
    savedPlaces.value++;
  }
}

class LocalDatabase {
  static Database? _database;

  static Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDatabase();
    return _database!;
  }

  /// スキーマの版。列やテーブルを変えたら上げて、[_onUpgrade] に移行を足す
  static const _schemaVersion = 15;

  static Future<Database> _initDatabase() async {
    // 写真のパスの読み替えに使う。行を読む前・移行の前に要る
    await PhotoPaths.init();
    final dbPath = await getDatabasesPath();
    final path = join(dbPath, 'koko_meshi.db');

    return openDatabase(
      path,
      version: _schemaVersion,
      onCreate: _onCreate,
      onUpgrade: _onUpgrade,
    );
  }

  /// テスト用: [factory] で今のスキーマのDBをメモリ上に作り、以後それを使う。
  /// 終わったら [close] を呼ぶ
  @visibleForTesting
  static Future<void> openInMemoryForTest(DatabaseFactory factory) async {
    await close();
    _database = await factory.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: _schemaVersion,
        onCreate: _onCreate,
        onUpgrade: _onUpgrade,
        // 切らないと、:memory: を開き直しても前のテストのDBが返る
        singleInstance: false,
      ),
    );
  }

  static Future<void> _onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE restaurants (
        id TEXT PRIMARY KEY,
        google_place_id TEXT,
        name TEXT NOT NULL,
        address TEXT,
        latitude REAL,
        longitude REAL,
        cuisine_genre TEXT,
        created_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE meal_logs (
        id TEXT PRIMARY KEY,
        user_id TEXT,
        meal_type TEXT NOT NULL,
        restaurant_id TEXT,
        eaten_at TEXT NOT NULL,
        total_price INTEGER,
        note TEXT,
        location_tag TEXT,
        latitude REAL,
        longitude REAL,
        sync_status TEXT NOT NULL DEFAULT 'pending',
        created_at TEXT NOT NULL,
        FOREIGN KEY (restaurant_id) REFERENCES restaurants(id)
      )
    ''');

    await db.execute('''
      CREATE TABLE meal_photos (
        id TEXT PRIMARY KEY,
        meal_log_id TEXT NOT NULL,
        local_path TEXT NOT NULL,
        original_local_path TEXT,
        original_url TEXT,
        thumbnail_url TEXT,
        ai_status TEXT NOT NULL DEFAULT 'pending',
        ai_error TEXT,
        ai_menu_name TEXT,
        ai_estimated_price INTEGER,
        ai_estimated_calories INTEGER,
        ai_cuisine_genre TEXT,
        ai_model TEXT,
        ai_confidence TEXT,
        ai_candidates TEXT,
        user_corrected_name TEXT,
        user_corrected_price INTEGER,
        user_corrected_calories INTEGER,
        ai_hint TEXT,
        ai_advice TEXT,
        ai_attempts INTEGER NOT NULL DEFAULT 0,
        upload_status TEXT NOT NULL DEFAULT 'pending',
        skip_ai INTEGER NOT NULL DEFAULT 0,
        edit_params TEXT,
        shot_at TEXT NOT NULL,
        latitude REAL,
        longitude REAL,
        created_at TEXT NOT NULL,
        FOREIGN KEY (meal_log_id) REFERENCES meal_logs(id)
      )
    ''');
    await _createSavedPlacesTable(db);
    await _createDietAdvicesTable(db);
  }

  /// テスト用: [oldVersion] の形で作った [db] を、本物のマイグレーションで
  /// 今のスキーマへ上げる
  @visibleForTesting
  static Future<void> upgradeForTest(Database db, int oldVersion) =>
      _onUpgrade(db, oldVersion, _schemaVersion);

  /// テスト用: 新しく入れたときに作るスキーマで [db] を作る
  @visibleForTesting
  static Future<void> createForTest(Database db) =>
      _onCreate(db, _schemaVersion);

  static Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 2) {
      await _createSavedPlacesTable(db);
    }
    if (oldVersion < 3) {
      await db.execute('ALTER TABLE meal_photos ADD COLUMN ai_model TEXT');
    }
    if (oldVersion < 4) {
      await db.execute('ALTER TABLE meal_logs ADD COLUMN location_tag TEXT');
      await db.execute('ALTER TABLE meal_logs ADD COLUMN latitude REAL');
      await db.execute('ALTER TABLE meal_logs ADD COLUMN longitude REAL');
    }
    // oldVersion < 5: ai_usage_logテーブルを作成していたが、
    // クラウドAI判定の廃止に伴いv9で削除するためno-op化
    if (oldVersion < 6) {
      await db.execute('ALTER TABLE meal_photos ADD COLUMN skip_ai INTEGER NOT NULL DEFAULT 0');
    }
    if (oldVersion < 7) {
      await db.execute('ALTER TABLE meal_photos ADD COLUMN original_local_path TEXT');
    }
    if (oldVersion < 8) {
      await db.execute('ALTER TABLE meal_photos ADD COLUMN edit_params TEXT');
    }
    if (oldVersion < 9) {
      // クラウドAI判定の廃止: レート制限用の使用ログテーブルを撤去
      await db.execute('DROP TABLE IF EXISTS ai_usage_log');
    }
    if (oldVersion < 10) {
      // AI解析失敗の理由を保存(詳細画面に表示する)
      await db.execute('ALTER TABLE meal_photos ADD COLUMN ai_error TEXT');
    }
    if (oldVersion < 11) {
      // 再解析時にユーザーが与える料理特定のキーワード(ローカル専用)
      await db.execute('ALTER TABLE meal_photos ADD COLUMN ai_hint TEXT');
    }
    if (oldVersion < 12) {
      // 食事のアドバイス(写真単位と期間単位)。生成に時間がかかるので保存する
      await db.execute('ALTER TABLE meal_photos ADD COLUMN ai_advice TEXT');
      await _createDietAdvicesTable(db);
    }
    if (oldVersion < 13) {
      // 解析の確からしさと、割れたときの候補。低い場合は利用者に選んでもらう
      await db.execute('ALTER TABLE meal_photos ADD COLUMN ai_confidence TEXT');
      await db.execute('ALTER TABLE meal_photos ADD COLUMN ai_candidates TEXT');
    }
    if (oldVersion < 14) {
      // 写真のパスを、ドキュメントディレクトリからの相対パスにする。iOS は
      // アプリの更新でコンテナのパスが変わり、絶対パスだと写真が開けなくなる
      await migratePhotoPaths(db);
    }
    if (oldVersion < 15) {
      // 自動で解析しにいった回数。落ちる写真を起動のたびにやり直さない
      await db.execute(
        'ALTER TABLE meal_photos ADD COLUMN ai_attempts INTEGER NOT NULL DEFAULT 0',
      );
    }
  }

  /// v14: 写真の行のパスを、DBに書く形([PhotoPaths.toStored])にそろえる。
  ///
  /// あわせて、写真の実体が無いとして解析をあきらめた行(unavailable)の
  /// うち、今は開けるものを解析待ちに戻す。iOS ではコンテナのパスが変わって
  /// 古い絶対パスで開けなかっただけで、実体はあったことがある
  @visibleForTesting
  static Future<void> migratePhotoPaths(DatabaseExecutor db) async {
    final rows = await db.query('meal_photos',
        columns: ['id', 'ai_status', ...photoFileColumns]);
    final batch = db.batch();
    for (final row in rows) {
      final changed = <String, Object?>{
        for (final column in photoFileColumns)
          if (row[column] case final String path
              when PhotoPaths.toStored(path) != path)
            column: PhotoPaths.toStored(path),
      };
      if (row['ai_status'] == 'unavailable' &&
          photoFileColumns.any((column) =>
              row[column] is String &&
              File(PhotoPaths.resolve(row[column] as String)).existsSync())) {
        changed['ai_status'] = 'pending';
        changed['ai_error'] = null;
      }
      if (changed.isNotEmpty) {
        batch.update('meal_photos', changed,
            where: 'id = ?', whereArgs: [row['id']]);
      }
    }
    await batch.commit(noResult: true);
  }

  static Future<void> _createDietAdvicesTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS diet_advices (
        id TEXT PRIMARY KEY,
        period_type TEXT NOT NULL,
        period_start TEXT NOT NULL,
        body TEXT NOT NULL,
        log_count INTEGER NOT NULL,
        created_at TEXT NOT NULL
      )
    ''');
  }

  static Future<void> _createSavedPlacesTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS saved_places (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        latitude REAL NOT NULL,
        longitude REAL NOT NULL,
        icon_type TEXT NOT NULL DEFAULT 'custom',
        created_at TEXT NOT NULL
      )
    ''');
  }

  // --- DietAdvice CRUD ---

  static Future<void> saveDietAdvice(DietAdvice advice) async {
    final db = await database;
    await db.insert(
      'diet_advices',
      advice.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  static Future<DietAdvice?> getDietAdvice(
      AdvicePeriod type, DateTime start) async {
    final db = await database;
    final maps = await db.query(
      'diet_advices',
      where: 'id = ?',
      whereArgs: [DietAdvice.idFor(type, start)],
      limit: 1,
    );
    return maps.isEmpty ? null : DietAdvice.fromMap(maps.first);
  }

  // --- MealLog CRUD ---

  static Future<void> insertMealLog(MealLog log) async {
    final db = await database;
    await db.insert('meal_logs', log.toMap());
    DbChanges.mealLogs.value++;
  }

  /// 記録とその写真を、まとめて書く。途中で失敗したら何も残さない
  /// (記録だけが残ると、写真の無い記録ができ、保存し直すと重複する)
  static Future<void> insertMealWithPhotos(
    MealLog log,
    List<MealPhoto> photos,
  ) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn.insert('meal_logs', log.toMap());
      for (final photo in photos) {
        await txn.insert('meal_photos', photo.toMap());
      }
    });
    DbChanges.mealLogs.value++;
    DbChanges.mealPhotos.value++;
  }

  static Future<List<MealLog>> getMealLogs() async {
    final db = await database;
    final maps = await db.query('meal_logs', orderBy: 'eaten_at DESC');
    return maps.map((m) => MealLog.fromMap(m)).toList();
  }

  static Future<MealLog?> getMealLog(String id) async {
    final db = await database;
    final maps = await db.query('meal_logs', where: 'id = ?', whereArgs: [id]);
    if (maps.isEmpty) return null;
    return MealLog.fromMap(maps.first);
  }

  static Future<void> updateMealLog(MealLog log) async {
    final db = await database;
    await db.update('meal_logs', log.toMap(), where: 'id = ?', whereArgs: [log.id]);
    DbChanges.mealLogs.value++;
  }

  /// 写真の行のうち、端末内のファイルを指す列。値はドキュメントディレクトリ
  /// からの相対パス([PhotoPaths])
  static const photoFileColumns = [
    'local_path',
    'original_local_path',
    'thumbnail_url',
  ];

  /// 記録と、その写真の行を消す。
  ///
  /// 返すのは、消した写真が指していたファイルのうち、もうどの写真からも
  /// 指されていないもの。ファイルは呼び出し側が消す(行より先にファイルを
  /// 消すと、行の削除に失敗したときに写真の無い記録が残る)
  static Future<List<String>> deleteMealLog(String id) async {
    final db = await database;
    final orphaned = await db.transaction((txn) async {
      final rows = await txn.query(
        'meal_photos',
        columns: photoFileColumns,
        where: 'meal_log_id = ?',
        whereArgs: [id],
      );
      await txn.delete('meal_photos', where: 'meal_log_id = ?', whereArgs: [id]);
      await txn.delete('meal_logs', where: 'id = ?', whereArgs: [id]);

      final paths = {
        for (final row in rows)
          for (final column in photoFileColumns)
            if (row[column] case final String path when path.isNotEmpty) path,
      };
      // 別の写真が同じファイルを指していたら残す
      final whereUsed =
          photoFileColumns.map((column) => '$column = ?').join(' OR ');
      final orphaned = <String>[];
      for (final path in paths) {
        final stillUsed = await txn.query(
          'meal_photos',
          columns: ['id'],
          where: whereUsed,
          whereArgs: List.filled(photoFileColumns.length, path),
          limit: 1,
        );
        if (stillUsed.isEmpty) orphaned.add(PhotoPaths.resolve(path));
      }
      return orphaned;
    });
    DbChanges.mealPhotos.value++;
    DbChanges.mealLogs.value++;
    return orphaned;
  }

  /// 写真の行が指しているファイルの名前(ディレクトリを除いた名前)。
  /// どの行からも指されていないファイルを見つけるのに使う
  static Future<Set<String>> photoFileNamesInUse() async {
    final db = await database;
    final rows = await db.query('meal_photos', columns: photoFileColumns);
    return {
      for (final row in rows)
        for (final column in photoFileColumns)
          if (row[column] case final String path when path.isNotEmpty)
            posix.basename(path),
    };
  }

  // --- MealPhoto CRUD ---

  static Future<void> insertMealPhoto(MealPhoto photo) async {
    final db = await database;
    await db.insert('meal_photos', photo.toMap());
    DbChanges.mealPhotos.value++;
  }

  static Future<MealPhoto?> getMealPhoto(String id) async {
    final db = await database;
    final maps = await db.query('meal_photos', where: 'id = ?', whereArgs: [id]);
    if (maps.isEmpty) return null;
    return MealPhoto.fromMap(maps.first);
  }

  static Future<List<MealPhoto>> getPhotosForMealLog(String mealLogId) async {
    final db = await database;
    final maps = await db.query(
      'meal_photos',
      where: 'meal_log_id = ?',
      whereArgs: [mealLogId],
      orderBy: 'shot_at ASC',
    );
    return maps.map((m) => MealPhoto.fromMap(m)).toList();
  }

  /// 全写真レコード(一覧・集計・バックアップ用)。
  /// 記録ごとに束ねたときに [getPhotosForMealLog] と同じ並びになるよう、撮影順で返す
  static Future<List<MealPhoto>> getAllMealPhotos() async {
    final db = await database;
    final maps = await db.query('meal_photos', orderBy: 'shot_at ASC');
    return maps.map((m) => MealPhoto.fromMap(m)).toList();
  }

  /// 記録と写真の件数
  static Future<({int meals, int photos})> getRecordCounts() async {
    final db = await database;
    Future<int> count(String table) async =>
        Sqflite.firstIntValue(
            await db.rawQuery('SELECT COUNT(*) FROM $table')) ??
        0;
    return (meals: await count('meal_logs'), photos: await count('meal_photos'));
  }

  /// DBを閉じる(バックアップのエクスポート/復元でファイルを差し替える前に呼ぶ)。
  /// 次に database ゲッターへアクセスすると自動で再オープンされる。
  static Future<void> close() async {
    await _database?.close();
    _database = null;
  }

  static Future<List<MealPhoto>> getPendingAiPhotos() async {
    final db = await database;
    final maps = await db.query(
      'meal_photos',
      where: 'ai_status = ? AND skip_ai = 0',
      whereArgs: ['pending'],
    );
    return maps.map((m) => MealPhoto.fromMap(m)).toList();
  }

  /// 失敗した写真のうち、まだやり直す回数が残っているもの
  static Future<List<MealPhoto>> getFailedAiPhotos() async {
    final db = await database;
    final maps = await db.query(
      'meal_photos',
      where: 'ai_status = ? AND skip_ai = 0 AND ai_attempts < ?',
      whereArgs: ['failed', AppConstants.aiMaxAttempts],
    );
    return maps.map((m) => MealPhoto.fromMap(m)).toList();
  }

  /// processing状態で止まっている写真を取得（中断されたもの）
  static Future<List<MealPhoto>> getStuckAiPhotos() async {
    final db = await database;
    final maps = await db.query(
      'meal_photos',
      where: 'ai_status = ? AND skip_ai = 0',
      whereArgs: ['processing'],
    );
    return maps.map((m) => MealPhoto.fromMap(m)).toList();
  }

  /// クラウド同期のころの原本のURLが残っている写真。取り寄せてあった
  /// 原本を取り込むのに使う([LegacyPhotoCache])
  static Future<List<({MealPhoto photo, String originalUrl})>>
      photosWithOriginalUrl() async {
    final db = await database;
    final rows = await db.query(
      'meal_photos',
      where: "original_url IS NOT NULL AND original_url != ''",
    );
    return [
      for (final row in rows)
        (photo: MealPhoto.fromMap(row), originalUrl: row['original_url'] as String),
    ];
  }

  /// 写真の行を、**いまの行を元に**書き換える。写真の行を書き換える入口は
  /// これだけにしている。
  ///
  /// [change] にはDBから読み直した行が渡る。返した行で全列を書き、null を
  /// 返したら何も書かない(条件付きの更新に使う)。読みと書きを1つの
  /// トランザクションで行うので、間に別の書き込みが挟まらない。
  ///
  /// 画面や解析が手元に持っている行をそのまま書く作りだと、読んでから
  /// 書くまでの間に入った書き込み(解析の結果、写真の編集、再解析の依頼)を
  /// 全列上書きで巻き戻してしまう。
  ///
  /// 書いた行を返す。行が無い(消された)か [change] が null を返したら null
  static Future<MealPhoto?> patchMealPhoto(
    String id,
    MealPhoto? Function(MealPhoto current) change,
  ) async {
    final db = await database;
    final written = await db.transaction((txn) async {
      final rows = await txn.query(
        'meal_photos',
        where: 'id = ?',
        whereArgs: [id],
        limit: 1,
      );
      if (rows.isEmpty) return null;
      final next = change(MealPhoto.fromMap(rows.first));
      if (next == null) return null;
      await txn.update('meal_photos', next.toMap(),
          where: 'id = ?', whereArgs: [id]);
      return next;
    });
    if (written != null) DbChanges.mealPhotos.value++;
    return written;
  }

  // --- Restaurant CRUD ---

  static Future<void> insertRestaurant(Restaurant restaurant) async {
    final db = await database;
    await db.insert(
      'restaurants',
      restaurant.toMap(),
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
  }

  static Future<Restaurant?> getRestaurant(String id) async {
    final db = await database;
    final maps = await db.query('restaurants', where: 'id = ?', whereArgs: [id]);
    if (maps.isEmpty) return null;
    return Restaurant.fromMap(maps.first);
  }

  static Future<Restaurant?> getRestaurantByPlaceId(String placeId) async {
    final db = await database;
    final maps = await db.query(
      'restaurants',
      where: 'google_place_id = ?',
      whereArgs: [placeId],
    );
    if (maps.isEmpty) return null;
    return Restaurant.fromMap(maps.first);
  }

  // --- SavedPlace CRUD ---

  /// マイプレイスを保存する。同じ id があれば置き換える(1つの文なので、
  /// 途中で失敗して場所が消えることはない)
  static Future<void> insertSavedPlace(SavedPlace place) async {
    final db = await database;
    await db.insert(
      'saved_places',
      place.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    DbChanges.savedPlaces.value++;
  }

  static Future<List<SavedPlace>> getSavedPlaces() async {
    final db = await database;
    final maps = await db.query('saved_places', orderBy: 'created_at ASC');
    return maps.map((m) => SavedPlace.fromMap(m)).toList();
  }

  static Future<void> deleteSavedPlace(String id) async {
    final db = await database;
    await db.delete('saved_places', where: 'id = ?', whereArgs: [id]);
    DbChanges.savedPlaces.value++;
  }
}
