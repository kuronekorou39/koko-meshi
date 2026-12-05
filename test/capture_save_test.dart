import 'dart:io';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:koko_meshi/database/local_database.dart';
import 'package:koko_meshi/models/meal_type.dart';
import 'package:koko_meshi/models/saved_place.dart';
import 'package:koko_meshi/screens/capture/capture_save.dart';
import 'package:koko_meshi/screens/capture/capture_selection.dart';
import 'package:koko_meshi/screens/editor/photo_edit_core.dart';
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

/// ライブラリから取り込んだ写真を、組ごとに別々の記録として保存する
void main() {
  setUpAll(sqfliteFfiInit);

  late Directory root;

  // 64x48 の写真の真ん中を 32x24 で切り抜く
  const crop = PhotoEditParams(
    rotationDeg: 0,
    cropRect: Rect.fromLTWH(8, 8, 32, 24),
    srcW: 64,
    srcH: 48,
  );

  setUp(() async {
    root = Directory.systemTemp.createTempSync('capture_save');
    Directory(p.join(root.path, 'tmp')).createSync();
    PathProviderPlatform.instance = _FakePathProvider(root.path);
    await LocalDatabase.openInMemoryForTest(databaseFactoryFfi);
  });

  tearDown(() async {
    await LocalDatabase.close();
    root.deleteSync(recursive: true);
  });

  /// ライブラリで選んだ写真(64x48 の JPEG)
  SelectedPhoto picked(
    String name, {
    DateTime? at,
    double? lat,
    double? lng,
    String? body,
  }) {
    final file = File(p.join(root.path, 'picked', name))
      ..parent.createSync(recursive: true);
    if (body != null) {
      file.writeAsStringSync(body);
    } else {
      final image = img.Image(width: 64, height: 48);
      img.fill(image, color: img.ColorRgb8(200, 120, 40));
      file.writeAsBytesSync(img.encodeJpg(image));
    }
    return SelectedPhoto(XFile(file.path))
      ..exifDateTime = at
      ..exifLatitude = lat
      ..exifLongitude = lng;
  }

  test('組ごとに別の記録にし、日時・場所のタグ・編集を記録する', () async {
    await LocalDatabase.insertSavedPlace(
      SavedPlace(
        id: 'p-home',
        name: '自宅',
        latitude: 35,
        longitude: 139,
        iconType: 'home',
        createdAt: DateTime(2026, 6, 1),
      ),
    );
    // 自宅から30mほどの昼ごはん2枚(古いほうは位置なしで、編集あり)と、
    // 日時の分からない1枚
    final edited = picked('b.jpg', at: DateTime(2026, 7, 1, 12, 0))
      ..editParams = crop;
    final plain = picked(
      'a.jpg',
      at: DateTime(2026, 7, 1, 12, 10),
      lat: 35.0003,
      lng: 139,
    );
    final undated = picked('c.jpg');
    final fallback = DateTime(2026, 7, 2, 9);

    final failures = await saveCapturedGroups(
      [
        PhotoGroup([edited, plain], mealType: MealType.homeCooking),
        PhotoGroup([undated]),
      ],
      aiEnabled: true,
      fallbackEatenAt: fallback,
    );

    expect(failures, 0);
    final logs = await LocalDatabase.getMealLogs();
    expect(logs, hasLength(2));

    final lunch = logs.singleWhere((l) => l.mealType == MealType.homeCooking);
    expect(lunch.eatenAt, DateTime(2026, 7, 1, 12, 0));
    expect(lunch.latitude, 35.0003);
    expect(lunch.locationTag, 'home');

    final lunchPhotos = await LocalDatabase.getPhotosForMealLog(lunch.id);
    expect(lunchPhotos, hasLength(2));
    final saved = lunchPhotos.singleWhere((ph) => ph.editParamsJson != null);
    expect(saved.localPath, isNot(saved.originalLocalPath));
    final bakedImage = img.decodeJpg(File(saved.localPath).readAsBytesSync())!;
    expect((bakedImage.width, bakedImage.height), (32, 24));
    expect(File(saved.originalLocalPath!).existsSync(), isTrue);
    expect(saved.shotAt, DateTime(2026, 7, 1, 12, 0));
    // 位置の無い写真には、組の位置を入れる
    expect(saved.latitude, 35.0003);
    final unedited = lunchPhotos.singleWhere((ph) => ph.editParamsJson == null);
    expect(unedited.localPath, unedited.originalLocalPath);
    for (final ph in lunchPhotos) {
      expect(ph.aiStatus, 'pending');
      expect(ph.skipAi, isFalse);
      expect(File(ph.thumbnailUrl!).existsSync(), isTrue);
    }

    // 日時の分からない組は、記録した時刻で埋める。位置も場所のタグも無い
    final other = logs.singleWhere((l) => l.id != lunch.id);
    expect(other.eatenAt, fallback);
    expect(other.latitude, isNull);
    expect(other.locationTag, isNull);
    final otherPhoto = (await LocalDatabase.getPhotosForMealLog(
      other.id,
    )).single;
    expect(otherPhoto.shotAt, fallback);

    // 焼き込みの一時ファイルは片付いている
    expect(Directory(p.join(root.path, 'tmp')).listSync(), isEmpty);
  });

  test('焼き込めない写真は原本のまま保存して数える。AIを切ると解析を飛ばす', () async {
    final broken = picked(
      'broken.jpg',
      at: DateTime(2026, 7, 1, 8),
      body: 'JPEG ではない',
    )..editParams = crop;

    final failures = await saveCapturedGroups(
      [
        PhotoGroup([broken]),
      ],
      aiEnabled: false,
      fallbackEatenAt: DateTime(2026, 7, 2),
    );

    expect(failures, 1);
    final log = (await LocalDatabase.getMealLogs()).single;
    final photo = (await LocalDatabase.getPhotosForMealLog(log.id)).single;
    expect(photo.editParamsJson, isNull);
    expect(photo.localPath, photo.originalLocalPath);
    expect(photo.aiStatus, 'skipped');
    expect(photo.skipAi, isTrue);
  });

  test('途中の組で失敗したら、その組は何も残さず、書けた組を知らせる', () async {
    final lunch = picked('lunch.jpg', at: DateTime(2026, 7, 1, 12));
    final dinnerOk = picked('dinner.jpg', at: DateTime(2026, 7, 1, 19));
    // 2枚目はライブラリの写しが消えていて、写せない
    final dinnerGone = picked('gone.jpg', at: DateTime(2026, 7, 1, 19, 5));
    File(dinnerGone.originalFile.path).deleteSync();

    final lunchGroup = PhotoGroup([lunch]);
    final saved = <PhotoGroup>[];
    await expectLater(
      saveCapturedGroups(
        [
          lunchGroup,
          PhotoGroup([dinnerOk, dinnerGone]),
        ],
        aiEnabled: true,
        fallbackEatenAt: DateTime(2026, 7, 2),
        onGroupSaved: saved.add,
      ),
      throwsA(isA<FileSystemException>()),
    );

    expect(saved, [lunchGroup]);
    final log = (await LocalDatabase.getMealLogs()).single;
    expect(log.eatenAt, DateTime(2026, 7, 1, 12));
    final photo = (await LocalDatabase.getPhotosForMealLog(log.id)).single;
    // 夕食の組のために置いたファイル(1枚目の写しとサムネイル)は消えている
    final photosDir = Directory(p.join(root.path, 'Documents', 'photos'));
    expect(photosDir.listSync().map((f) => f.path), [photo.localPath]);
    final thumbsDir = Directory(p.join(root.path, 'Documents', 'thumbnails'));
    expect(thumbsDir.listSync().map((f) => f.path), [photo.thumbnailUrl]);
  });
}
