import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koko_meshi/database/local_database.dart';
import 'package:koko_meshi/models/meal_log.dart';
import 'package:koko_meshi/models/meal_photo.dart';
import 'package:koko_meshi/models/meal_type.dart';
import 'package:koko_meshi/models/saved_place.dart';
import 'package:koko_meshi/providers/meal_providers.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

final _at = DateTime(2026, 12, 4, 12);

Future<void> insertLog(String id) => LocalDatabase.insertMealLog(MealLog(
      id: id,
      mealType: MealType.eatingOut,
      eatenAt: _at,
      createdAt: _at,
    ));

Future<void> insertPhoto(
  String id,
  String logId, {
  required String localPath,
  String? originalLocalPath,
  String? thumbnailUrl,
}) =>
    LocalDatabase.insertMealPhoto(MealPhoto(
      id: id,
      mealLogId: logId,
      localPath: localPath,
      originalLocalPath: originalLocalPath,
      thumbnailUrl: thumbnailUrl,
      shotAt: _at,
      createdAt: _at,
    ));

void main() {
  setUpAll(sqfliteFfiInit);

  setUp(() => LocalDatabase.openInMemoryForTest(databaseFactoryFfi));
  tearDown(LocalDatabase.close);

  group('記録の削除', () {
    test('記録と写真の行を消し、写真が指していたファイルを返す', () async {
      await insertLog('l1');
      await insertPhoto('p1', 'l1',
          localPath: '/photos/edited.jpg',
          originalLocalPath: '/photos/original.jpg',
          thumbnailUrl: '/thumbnails/thumb_edited.jpg');
      await insertPhoto('p2', 'l1', localPath: '/photos/b.jpg');

      final orphaned = await LocalDatabase.deleteMealLog('l1');

      expect(orphaned, unorderedEquals([
        '/photos/edited.jpg',
        '/photos/original.jpg',
        '/thumbnails/thumb_edited.jpg',
        '/photos/b.jpg',
      ]));
      expect(await LocalDatabase.getMealLog('l1'), isNull);
      expect(await LocalDatabase.getPhotosForMealLog('l1'), isEmpty);
    });

    test('原本と編集版が同じファイルでも1回だけ返す', () async {
      await insertLog('l1');
      await insertPhoto('p1', 'l1',
          localPath: '/photos/a.jpg', originalLocalPath: '/photos/a.jpg');

      expect(await LocalDatabase.deleteMealLog('l1'), ['/photos/a.jpg']);
    });

    test('別の記録の写真が指しているファイルは返さない(消すと向こうが壊れる)', () async {
      await insertLog('l1');
      await insertLog('l2');
      await insertPhoto('p1', 'l1',
          localPath: '/photos/shared.jpg', thumbnailUrl: '/thumbnails/t1.jpg');
      await insertPhoto('p2', 'l2',
          localPath: '/photos/other.jpg',
          originalLocalPath: '/photos/shared.jpg');

      final orphaned = await LocalDatabase.deleteMealLog('l1');

      expect(orphaned, ['/thumbnails/t1.jpg']);
      expect(await LocalDatabase.getPhotosForMealLog('l2'), hasLength(1),
          reason: '他の記録には触らない');
      expect(await LocalDatabase.getMealLog('l2'), isNotNull);
    });
  });

  test('一覧から記録を消すと、写真のファイルも消える', () async {
    final dir = await Directory.systemTemp.createTemp('kokomeshi_delete_');
    addTearDown(() => dir.delete(recursive: true));
    File file(String name) => File('${dir.path}/$name')..writeAsBytesSync([0]);
    final original = file('original.jpg');
    final edited = file('edited.jpg');
    final thumb = file('thumb.jpg');
    final unrelated = file('unrelated.jpg');

    await insertLog('l1');
    await insertPhoto('p1', 'l1',
        localPath: edited.path,
        originalLocalPath: original.path,
        thumbnailUrl: thumb.path);
    // 原本が先に無くなっていても(手で消された等)、残りは消す
    original.deleteSync();

    final container = ProviderContainer();
    addTearDown(container.dispose);
    await container.read(mealLogsProvider.future);

    await container.read(mealLogsProvider.notifier).deleteMealLog('l1');

    expect(edited.existsSync(), isFalse);
    expect(thumb.existsSync(), isFalse);
    expect(unrelated.existsSync(), isTrue, reason: '記録が指していないファイルは残す');
    expect(container.read(mealLogsProvider).value, isEmpty,
        reason: '一覧からも消える');
  });

  test('マイプレイスを同じ id で保存し直すと置き換わり、並びは変わらない', () async {
    SavedPlace place(String id, String name, DateTime createdAt) => SavedPlace(
      id: id,
      name: name,
      latitude: 35,
      longitude: 139,
      createdAt: createdAt,
    );
    final home = place('a', '自宅', DateTime(2026, 1, 1));
    await LocalDatabase.insertSavedPlace(home);
    await LocalDatabase.insertSavedPlace(place('b', '職場', DateTime(2026, 2)));

    await LocalDatabase.insertSavedPlace(place('a', '実家', home.createdAt));

    final places = await LocalDatabase.getSavedPlaces();
    expect(places.map((p) => p.name), ['実家', '職場']);
  });
}
