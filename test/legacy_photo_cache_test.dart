import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:koko_meshi/database/local_database.dart';
import 'package:koko_meshi/services/legacy_photo_cache.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _FakePathProvider extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  _FakePathProvider(this.root);
  final String root;

  @override
  Future<String?> getApplicationDocumentsPath() async =>
      p.join(root, 'Documents');
}

/// クラウド同期のころに取り寄せた原本は、OS に消されうるキャッシュに
/// 残っている。消されないうちに写真の置き場所へ移す。
void main() {
  setUpAll(sqfliteFfiInit);

  late Directory root;
  late Directory cache;
  const url = 'https://cdn.example.com/photos/a.jpg';
  final at = DateTime(2026, 7, 1).toIso8601String();

  setUp(() async {
    root = Directory.systemTemp.createTempSync('legacy');
    cache = Directory(p.join(root.path, 'cache', 'photo_cache'))
      ..createSync(recursive: true);
    PathProviderPlatform.instance = _FakePathProvider(root.path);
    await LocalDatabase.openInMemoryForTest(databaseFactoryFfi);
  });

  tearDown(() async {
    await LocalDatabase.close();
    root.deleteSync(recursive: true);
  });

  File put(String path, String body) => File(path)
    ..createSync(recursive: true)
    ..writeAsStringSync(body);

  Future<void> insertCloudPhoto(
    String id, {
    required String localPath,
    String? originalLocalPath,
    String? thumbnail,
    String aiStatus = 'completed',
    String? editParams,
  }) async {
    final db = await LocalDatabase.database;
    await db.insert('meal_photos', {
      'id': id,
      'meal_log_id': 'l1',
      'local_path': localPath,
      'original_local_path': originalLocalPath,
      'original_url': url,
      'thumbnail_url': thumbnail,
      'ai_status': aiStatus,
      'ai_error': aiStatus == 'unavailable' ? '写真の実体が見つかりません' : null,
      'edit_params': editParams,
      'shot_at': at,
      'created_at': at,
    });
  }

  test('原本が無い写真に、キャッシュの原本を移して指す', () async {
    final thumb = put(p.join(root.path, 'thumb_a.jpg'), 'thumb');
    final cached = put(
        p.join(cache.path, LegacyPhotoCache.cacheFileName(url)), 'original');
    await insertCloudPhoto(
      'p1',
      localPath: p.join(root.path, 'gone', 'a.jpg'),
      originalLocalPath: p.join(root.path, 'gone', 'a_orig.jpg'),
      thumbnail: thumb.path,
      aiStatus: 'unavailable',
      editParams: '{"v":2}',
    );

    expect(await LegacyPhotoCache.rescue(cache), 1);

    final photo = (await LocalDatabase.getMealPhoto('p1'))!;
    expect(File(photo.localPath).readAsStringSync(), 'original');
    expect(p.isWithin(p.join(root.path, 'Documents', 'photos'), photo.localPath),
        isTrue, reason: 'バックアップに入る置き場所');
    // 編集前の原本も無いので、取り込んだものを原本にし、編集の値は捨てる
    expect(photo.originalLocalPath, photo.localPath);
    expect(photo.editParamsJson, isNull);
    expect(photo.thumbnailUrl, thumb.path, reason: 'あるサムネイルはそのまま');
    // 写真が無くてあきらめていた解析をやり直す
    expect(photo.aiStatus, 'pending');
    expect(photo.aiError, isNull);
    expect(cached.existsSync(), isFalse);
  });

  test('原本がある写真と、キャッシュに無い写真は触らない', () async {
    final local = put(p.join(root.path, 'Documents', 'photos', 'b.jpg'), 'b');
    final cached =
        put(p.join(cache.path, LegacyPhotoCache.cacheFileName(url)), 'x');
    await insertCloudPhoto('has-original', localPath: local.path);

    expect(await LegacyPhotoCache.rescue(cache), 0);
    expect((await LocalDatabase.getMealPhoto('has-original'))!.localPath,
        local.path);
    expect(cached.existsSync(), isTrue);

    cached.deleteSync();
    await insertCloudPhoto('not-cached',
        localPath: p.join(root.path, 'gone', 'c.jpg'));
    expect(await LegacyPhotoCache.rescue(cache), 0);
  });

  test('キャッシュの置き場所が無ければ何もしない', () async {
    cache.deleteSync(recursive: true);
    expect(await LegacyPhotoCache.rescue(cache), 0);
  });
}
