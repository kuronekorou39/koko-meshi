import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:koko_meshi/database/local_database.dart';
import 'package:koko_meshi/database/photo_paths.dart';
import 'package:koko_meshi/models/meal_photo.dart';
import 'package:koko_meshi/services/photo_file_sweep.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// iOS はアプリの更新でコンテナのパスが変わる。DBに絶対パスで書くと、
/// 更新したとたんに全部の写真が開けなくなる。
const _ios = '/var/mobile/Containers/Data/Application';
const _docs = '$_ios/NEW-UUID/Documents';
const _formerDocs = '$_ios/OLD-UUID/Documents';

final _at = DateTime(2026, 12, 4, 12);

void main() {
  setUp(() => PhotoPaths.setDocsForTest(_docs));
  tearDown(() => PhotoPaths.setDocsForTest(null));

  group('DBに書く形', () {
    test('ドキュメントディレクトリの下なら相対パス', () {
      expect(PhotoPaths.toStored('$_docs/photos/a.jpg'), 'photos/a.jpg');
      expect(PhotoPaths.toStored('$_docs/thumbnails/thumb_a.jpg'),
          'thumbnails/thumb_a.jpg');
    });

    test('前のコンテナの絶対パスも相対パスにする', () {
      expect(PhotoPaths.toStored('$_formerDocs/photos/a.jpg'), 'photos/a.jpg');
    });

    test('エクスポート元のディレクトリが分かれば、名前が違っても直す', () {
      const android = '/data/user/0/com.kokomeshi.koko_meshi/app_flutter';
      expect(
        PhotoPaths.toStored('$android/photos/a.jpg', formerDocs: android),
        'photos/a.jpg',
      );
    });

    test('相対パスと、置き場所の外のパスはそのまま', () {
      expect(PhotoPaths.toStored('photos/a.jpg'), 'photos/a.jpg');
      expect(PhotoPaths.toStored('/tmp/picked/a.jpg'), '/tmp/picked/a.jpg');
      expect(PhotoPaths.toStored('$_formerDocs/other/a.jpg'),
          '$_formerDocs/other/a.jpg');
    });
  });

  group('ファイルを開く形', () {
    test('相対パスに今のドキュメントディレクトリを付ける', () {
      expect(PhotoPaths.resolve('photos/a.jpg'), '$_docs/photos/a.jpg');
    });

    test('前のコンテナの絶対パスのまま残った行も、今の置き場所で開く', () {
      expect(PhotoPaths.resolve('$_formerDocs/thumbnails/thumb_a.jpg'),
          '$_docs/thumbnails/thumb_a.jpg');
    });

    test('URL と置き場所の外のパスはそのまま', () {
      expect(PhotoPaths.resolve('https://example.com/a.jpg'),
          'https://example.com/a.jpg');
      expect(PhotoPaths.resolve('/tmp/picked/a.jpg'), '/tmp/picked/a.jpg');
    });
  });

  group('DB', () {
    setUpAll(sqfliteFfiInit);
    setUp(() => LocalDatabase.openInMemoryForTest(databaseFactoryFfi));
    tearDown(LocalDatabase.close);

    MealPhoto photo(String id, String name) => MealPhoto(
          id: id,
          mealLogId: 'l1',
          localPath: '$_docs/photos/$name',
          originalLocalPath: '$_docs/photos/$name',
          thumbnailUrl: '$_docs/thumbnails/thumb_$name',
          shotAt: _at,
          createdAt: _at,
        );

    test('相対パスで書き、絶対パスで読む', () async {
      await LocalDatabase.insertMealPhoto(photo('p1', 'a.jpg'));

      final db = await LocalDatabase.database;
      final row = (await db.query('meal_photos')).single;
      expect(row['local_path'], 'photos/a.jpg');
      expect(row['thumbnail_url'], 'thumbnails/thumb_a.jpg');

      final read = await LocalDatabase.getMealPhoto('p1');
      expect(read?.localPath, '$_docs/photos/a.jpg');
      expect(read?.originalLocalPath, '$_docs/photos/a.jpg');
      expect(read?.thumbnailUrl, '$_docs/thumbnails/thumb_a.jpg');
    });

    test('移行で、絶対パスの行を相対パスにそろえる', () async {
      final db = await LocalDatabase.database;
      Future<void> insertRaw(String id, String localPath) =>
          db.insert('meal_photos', {
            'id': id,
            'meal_log_id': 'l1',
            'local_path': localPath,
            'thumbnail_url': null,
            'shot_at': _at.toIso8601String(),
            'created_at': _at.toIso8601String(),
          });
      await insertRaw('now', '$_docs/photos/a.jpg');
      await insertRaw('former', '$_formerDocs/photos/b.jpg');
      await insertRaw('done', 'photos/c.jpg');
      await insertRaw('outside', '/tmp/d.jpg');

      await LocalDatabase.migratePhotoPaths(db);

      final rows = {
        for (final r in await db.query('meal_photos'))
          r['id']: r['local_path'],
      };
      expect(rows, {
        'now': 'photos/a.jpg',
        'former': 'photos/b.jpg',
        'done': 'photos/c.jpg',
        'outside': '/tmp/d.jpg',
      });
    });

    test('移行で、開けなかっただけの写真を解析待ちに戻す', () async {
      // 実体がある置き場所。名前は iOS と同じ Documents にする
      final root = Directory.systemTemp.createTempSync('container');
      addTearDown(() => root.deleteSync(recursive: true));
      final docs = Directory(p.join(root.path, 'Documents'));
      // Windows で走らせても、アプリと同じ POSIX の形で渡す
      PhotoPaths.setDocsForTest(docs.path.replaceAll(r'\', '/'));
      File(p.join(docs.path, 'photos', 'a.jpg'))
        ..createSync(recursive: true)
        ..writeAsStringSync('x');

      final db = await LocalDatabase.database;
      Future<void> insertUnavailable(String id, String localPath) =>
          db.insert('meal_photos', {
            'id': id,
            'meal_log_id': 'l1',
            'local_path': localPath,
            'ai_status': 'unavailable',
            'ai_error': '写真の実体が見つからないため解析できません',
            'shot_at': _at.toIso8601String(),
            'created_at': _at.toIso8601String(),
          });
      // 前のコンテナの絶対パス。今の置き場所には実体がある
      await insertUnavailable('stale', '$_formerDocs/photos/a.jpg');
      // ほんとうに実体が無い
      await insertUnavailable('gone', '$_formerDocs/photos/gone.jpg');

      await LocalDatabase.migratePhotoPaths(db);

      final rows = {
        for (final r in await db.query('meal_photos')) r['id']: r,
      };
      expect(rows['stale']?['ai_status'], 'pending');
      expect(rows['stale']?['ai_error'], isNull);
      expect(rows['gone']?['ai_status'], 'unavailable');
    });

    test('記録を消したら、消すファイルは開ける形で返す', () async {
      await LocalDatabase.insertMealPhoto(photo('p1', 'a.jpg'));

      final orphaned = await LocalDatabase.deleteMealLog('l1');

      expect(orphaned, unorderedEquals([
        '$_docs/photos/a.jpg',
        '$_docs/thumbnails/thumb_a.jpg',
      ]));
    });

    test('使っているファイルの名前', () async {
      await LocalDatabase.insertMealPhoto(photo('p1', 'a.jpg'));

      expect(await LocalDatabase.photoFileNamesInUse(),
          {'a.jpg', 'thumb_a.jpg'});
    });
  });

  group('使われていないファイルの掃除', () {
    late Directory root;
    late Directory photos;
    late Directory thumbs;
    final before = DateTime(2026, 12, 4, 9);
    final earlier = DateTime(2026, 11, 1);
    final later = DateTime(2026, 12, 4, 10);

    File put(Directory dir, String name, DateTime modified) =>
        File(p.join(dir.path, name))
          ..writeAsStringSync('x')
          ..setLastModifiedSync(modified);

    setUp(() {
      root = Directory.systemTemp.createTempSync('sweep');
      photos = Directory(p.join(root.path, 'photos'))..createSync();
      thumbs = Directory(p.join(root.path, 'thumbnails'))..createSync();
    });
    tearDown(() => root.deleteSync(recursive: true));

    test('どの記録も指していない、前からあるファイルだけを消す', () async {
      final inUse = put(photos, 'keep.jpg', earlier);
      final inUseThumb = put(thumbs, 'thumb_keep.jpg', earlier);
      final leftover = put(photos, 'deleted.jpg', earlier);
      final leftoverThumb = put(thumbs, 'thumb_deleted.jpg', earlier);
      // 掃除を始めたあとに書かれた(保存の途中で、行がまだ無い)
      final saving = put(photos, 'saving.jpg', later);
      final hidden = put(photos, '.nomedia', earlier);

      final removed = await PhotoFileSweep.deleteUnused(
        [photos, thumbs],
        inUse: {'keep.jpg', 'thumb_keep.jpg'},
        before: before,
      );

      expect(removed, 2);
      expect(leftover.existsSync(), isFalse);
      expect(leftoverThumb.existsSync(), isFalse);
      for (final kept in [inUse, inUseThumb, saving, hidden]) {
        expect(kept.existsSync(), isTrue, reason: kept.path);
      }
    });

    test('置き場所が無くても落ちない', () async {
      root.deleteSync(recursive: true);
      root.createSync();
      expect(
        await PhotoFileSweep.deleteUnused([photos, thumbs],
            inUse: {'a.jpg'}, before: before),
        0,
      );
    });
  });
}
