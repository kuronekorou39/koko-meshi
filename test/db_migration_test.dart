import 'package:flutter_test/flutter_test.dart';
import 'package:koko_meshi/database/local_database.dart';
import 'package:koko_meshi/models/meal_photo.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// スキーマを変えたときに既存の記録が壊れないことを確かめる。
///
/// マイグレーションは失敗しても静かに壊れる(列が増えないだけでアプリは
/// 起動し、書き込み時に初めて落ちる)ので、ここで先に踏んでおく。
/// 古い形の DB を作り、アプリの本物のマイグレーション
/// ([LocalDatabase.upgradeForTest])で今の形へ上げる。
///
/// v12 の meal_photos(手元の古い DB の形をそのまま写したもの)。
/// v13 で ai_confidence / ai_candidates、v15 で ai_attempts を足した
const _v12Schema = '''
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
  user_corrected_name TEXT,
  user_corrected_price INTEGER,
  user_corrected_calories INTEGER,
  ai_hint TEXT,
  ai_advice TEXT,
  upload_status TEXT NOT NULL DEFAULT 'pending',
  skip_ai INTEGER NOT NULL DEFAULT 0,
  edit_params TEXT,
  shot_at TEXT NOT NULL,
  latitude REAL,
  longitude REAL,
  created_at TEXT NOT NULL
)
''';

Future<Database> _open() => databaseFactoryFfi.openDatabase(
  inMemoryDatabasePath,
  options: OpenDatabaseOptions(singleInstance: false),
);

Future<Database> openV12WithData() async {
  final db = await _open();
  await db.execute(_v12Schema);
  await db.insert('meal_photos', {
    'id': 'p1',
    'meal_log_id': 'l1',
    'local_path': '/photos/a.jpg',
    'ai_status': 'completed',
    'ai_menu_name': '味噌ラーメン',
    'ai_estimated_calories': 600,
    'user_corrected_name': '家系ラーメン',
    'shot_at': '2026-07-31T12:00:00.000',
    'created_at': '2026-07-31T12:00:00.000',
  });
  return db;
}

Future<Set<String>> columnsOf(Database db, String table) async => {
  for (final row in await db.rawQuery('PRAGMA table_info($table)'))
    row['name'] as String,
};

void main() {
  setUpAll(sqfliteFfiInit);

  test('v12 の記録は、今の形へ上げても中身が変わらない', () async {
    final db = await openV12WithData();
    await LocalDatabase.upgradeForTest(db, 12);

    final row = (await db.query('meal_photos')).single;
    expect(row['id'], 'p1');
    expect(row['ai_menu_name'], '味噌ラーメン');
    expect(row['user_corrected_name'], '家系ラーメン', reason: '手修正が残る');
    expect(row['ai_estimated_calories'], 600);
    // アプリの読み方で読める
    final photo = MealPhoto.fromMap(row);
    expect(photo.displayName, '家系ラーメン');
    await db.close();
  });

  test('増えた列は、既存の行では未判定・0回として読める', () async {
    final db = await openV12WithData();
    await LocalDatabase.upgradeForTest(db, 12);

    final row = (await db.query('meal_photos')).single;
    expect(row['ai_confidence'], isNull);
    expect(row['ai_candidates'], isNull);
    expect(row['ai_attempts'], 0);
    await db.close();
  });

  test('上げた DB と新しく作った DB で、写真の列がそろう', () async {
    final upgraded = await openV12WithData();
    await LocalDatabase.upgradeForTest(upgraded, 12);
    final fresh = await _open();
    await LocalDatabase.createForTest(fresh);

    expect(
      await columnsOf(upgraded, 'meal_photos'),
      await columnsOf(fresh, 'meal_photos'),
    );
    await upgraded.close();
    await fresh.close();
  });

  test('移行後は新しい列に書き込める', () async {
    final db = await openV12WithData();
    await LocalDatabase.upgradeForTest(db, 12);

    await db.update(
      'meal_photos',
      {
        'ai_confidence': 'low',
        'ai_candidates': '["唐揚げ弁当","唐揚げ定食"]',
        'ai_attempts': 2,
      },
      where: 'id = ?',
      whereArgs: ['p1'],
    );

    final photo = MealPhoto.fromMap((await db.query('meal_photos')).single);
    expect(photo.aiConfidence, 'low');
    expect(photo.aiCandidates, '["唐揚げ弁当","唐揚げ定食"]');
    expect(photo.aiAttempts, 2);
    await db.close();
  });
}
