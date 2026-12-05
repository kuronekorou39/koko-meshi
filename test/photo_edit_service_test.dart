import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:koko_meshi/database/local_database.dart';
import 'package:koko_meshi/models/meal_photo.dart';
import 'package:koko_meshi/screens/editor/photo_edit_core.dart';
import 'package:koko_meshi/services/photo_edit_service.dart';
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

  @override
  Future<String?> getTemporaryPath() async => p.join(root, 'tmp');
}

/// 記録済みの写真を編集したとき・原本に戻したときの、ファイルと記録の書き換え
void main() {
  setUpAll(sqfliteFfiInit);

  late Directory root;
  final at = DateTime(2026, 7, 1).toIso8601String();

  // 64x48 の写真の真ん中を 32x24 で切り抜く
  const params = PhotoEditParams(
    rotationDeg: 0,
    cropRect: Rect.fromLTWH(8, 8, 32, 24),
    srcW: 64,
    srcH: 48,
  );

  setUp(() async {
    root = Directory.systemTemp.createTempSync('photo_edit');
    Directory(p.join(root.path, 'tmp')).createSync();
    PathProviderPlatform.instance = _FakePathProvider(root.path);
    await LocalDatabase.openInMemoryForTest(databaseFactoryFfi);
  });

  tearDown(() async {
    await LocalDatabase.close();
    root.deleteSync(recursive: true);
  });

  /// 64x48 の JPEG を [relative] に置く
  String putJpg(String relative) {
    final image = img.Image(width: 64, height: 48);
    img.fill(image, color: img.ColorRgb8(200, 120, 40));
    final file = File(p.join(root.path, relative))
      ..parent.createSync(recursive: true)
      ..writeAsBytesSync(img.encodeJpg(image));
    return file.path;
  }

  Future<MealPhoto> insertPhoto({
    required String localPath,
    String? originalLocalPath,
    String? thumbnail,
    String? editParams,
  }) async {
    final db = await LocalDatabase.database;
    await db.insert('meal_photos', {
      'id': 'p1',
      'meal_log_id': 'l1',
      'local_path': localPath,
      'original_local_path': originalLocalPath,
      'thumbnail_url': thumbnail,
      'ai_status': 'completed',
      'edit_params': editParams,
      'shot_at': at,
      'created_at': at,
    });
    return (await LocalDatabase.getMealPhoto('p1'))!;
  }

  Future<MealPhoto> current() async =>
      (await LocalDatabase.getMealPhoto('p1'))!;

  test('編集の元は原本を優先し、無ければいまの写真にする', () async {
    final original = putJpg('Documents/photos/orig.jpg');
    final edited = putJpg('Documents/photos/edited.jpg');
    final photo = await insertPhoto(
      localPath: edited,
      originalLocalPath: original,
    );
    expect(PhotoEditService.editSourceOf(photo), original);

    File(original).deleteSync();
    expect(PhotoEditService.editSourceOf(photo), edited);

    File(edited).deleteSync();
    expect(PhotoEditService.editSourceOf(photo), isNull);
  });

  test('前回の編集の値は、原本から編集するときだけ戻す', () async {
    final original = putJpg('Documents/photos/orig.jpg');
    final edited = putJpg('Documents/photos/edited.jpg');
    final photo = await insertPhoto(
      localPath: edited,
      originalLocalPath: original,
      editParams: jsonEncode(params.toJson()),
    );

    expect(
      PhotoEditService.savedParamsFor(photo, original)?.almostEquals(params),
      isTrue,
    );
    // 原本を失って焼き込み済みの写真から編集するなら、座標が合わないので戻さない
    expect(PhotoEditService.savedParamsFor(photo, edited), isNull);
    // 壊れた値なら初期状態から
    expect(
      PhotoEditService.savedParamsFor(
        photo.copyWith(editParamsJson: '{'),
        original,
      ),
      isNull,
    );
  });

  test('「オリジナルに戻す」は、編集済みで原本が別に残っているときだけ', () async {
    final original = putJpg('Documents/photos/orig.jpg');
    final edited = putJpg('Documents/photos/edited.jpg');
    final photo = await insertPhoto(
      localPath: edited,
      originalLocalPath: original,
    );

    expect(PhotoEditService.canRestoreOriginal(photo), isTrue);
    expect(
      PhotoEditService.canRestoreOriginal(photo.copyWith(localPath: original)),
      isFalse,
    );
    File(original).deleteSync();
    expect(PhotoEditService.canRestoreOriginal(photo), isFalse);
  });

  test('焼き込んだ写真に差し替え、原本は残し、前の焼き込みとサムネイルを消す', () async {
    final original = putJpg('Documents/photos/orig.jpg');
    final oldEdited = putJpg('Documents/photos/edited.jpg');
    final oldThumb = putJpg('Documents/thumbnails/thumb_edited.jpg');
    final photo = await insertPhoto(
      localPath: oldEdited,
      originalLocalPath: original,
      thumbnail: oldThumb,
    );

    final baked = (await PhotoEditService.bake(original, params))!;
    final updated = await PhotoEditService.replaceWithEdited(
      photo,
      editSource: original,
      params: params,
      localPath: baked.localPath,
      thumbnailPath: baked.thumbnailPath,
    );

    expect(updated, isNotNull);
    final row = await current();
    expect(row.localPath, baked.localPath);
    expect(row.originalLocalPath, original);
    expect(row.thumbnailUrl, baked.thumbnailPath);
    expect(row.editParamsJson, jsonEncode(params.toJson()));

    final image = img.decodeJpg(File(baked.localPath).readAsBytesSync())!;
    expect((image.width, image.height), (32, 24));
    expect(File(baked.thumbnailPath!).existsSync(), isTrue);
    expect(File(original).existsSync(), isTrue);
    expect(File(oldEdited).existsSync(), isFalse);
    expect(File(oldThumb).existsSync(), isFalse);
    // 焼き込みの一時ファイルは片付いている
    expect(Directory(p.join(root.path, 'tmp')).listSync(), isEmpty);
  });

  test('初めての編集でも原本は消さず、編集している間に入った解析の結果を巻き戻さない', () async {
    final original = putJpg('Documents/photos/orig.jpg');
    final photo = await insertPhoto(localPath: original);
    // 画面が持っている写真は解析前のまま。その間に解析が終わった
    await LocalDatabase.patchMealPhoto(
      'p1',
      (cur) => cur.copyWith(aiMenuName: 'カレー'),
    );

    final baked = (await PhotoEditService.bake(original, params))!;
    await PhotoEditService.replaceWithEdited(
      photo,
      editSource: original,
      params: params,
      localPath: baked.localPath,
      thumbnailPath: baked.thumbnailPath,
    );

    final row = await current();
    expect(row.aiMenuName, 'カレー');
    expect(row.localPath, baked.localPath);
    expect(row.originalLocalPath, original);
    expect(File(original).existsSync(), isTrue);
  });

  test('編集している間に記録が消されたら、作ったファイルを消す', () async {
    final original = putJpg('Documents/photos/orig.jpg');
    final photo = await insertPhoto(localPath: original);
    final baked = (await PhotoEditService.bake(original, params))!;
    await (await LocalDatabase.database).delete('meal_photos');

    final updated = await PhotoEditService.replaceWithEdited(
      photo,
      editSource: original,
      params: params,
      localPath: baked.localPath,
      thumbnailPath: baked.thumbnailPath,
    );

    expect(updated, isNull);
    expect(File(baked.localPath).existsSync(), isFalse);
    expect(File(baked.thumbnailPath!).existsSync(), isFalse);
    expect(File(original).existsSync(), isTrue);
  });

  test('原本に戻すと、編集の値を消して焼き込みと前のサムネイルを片付ける', () async {
    final original = putJpg('Documents/photos/orig.jpg');
    final edited = putJpg('Documents/photos/edited.jpg');
    final oldThumb = putJpg('Documents/thumbnails/thumb_edited.jpg');
    final photo = await insertPhoto(
      localPath: edited,
      originalLocalPath: original,
      thumbnail: oldThumb,
      editParams: jsonEncode(params.toJson()),
    );

    expect(await PhotoEditService.restoreOriginal(photo), isNotNull);

    final row = await current();
    expect(row.localPath, original);
    expect(row.editParamsJson, isNull);
    expect(row.thumbnailUrl, isNot(oldThumb));
    expect(File(row.thumbnailUrl!).existsSync(), isTrue);
    expect(File(original).existsSync(), isTrue);
    expect(File(edited).existsSync(), isFalse);
    expect(File(oldThumb).existsSync(), isFalse);
  });

  test('原本が無ければ戻さない', () async {
    final edited = putJpg('Documents/photos/edited.jpg');
    final photo = await insertPhoto(
      localPath: edited,
      originalLocalPath: p.join(root.path, 'gone.jpg'),
    );

    expect(await PhotoEditService.restoreOriginal(photo), isNull);
    expect((await current()).localPath, edited);
    expect(File(edited).existsSync(), isTrue);
  });
}
