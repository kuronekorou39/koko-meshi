import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:koko_meshi/config/constants.dart';
import 'package:koko_meshi/services/photo_service.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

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

/// 写真のファイルの扱い(サムネイル・回転・一時ファイルの片づけ)
void main() {
  late Directory root;

  setUp(() {
    root = Directory.systemTemp.createTempSync('photo_service');
    Directory(p.join(root.path, 'tmp')).createSync();
    PathProviderPlatform.instance = _FakePathProvider(root.path);
  });
  tearDown(() => root.deleteSync(recursive: true));

  String jpeg(String name, int width, int height) {
    final image = img.Image(width: width, height: height);
    img.fill(image, color: img.ColorRgb8(200, 120, 40));
    final path = p.join(root.path, name);
    File(path).writeAsBytesSync(img.encodeJpg(image));
    return path;
  }

  group('サムネイル', () {
    test('大きい写真は決まった幅に縮め、.jpg の名前で置く', () async {
      final width = AppConstants.thumbnailMaxWidth * 2;
      final source = jpeg('big.png', width, width ~/ 2);

      final thumb = await PhotoService.generateThumbnail(source);

      expect(p.basename(thumb!), 'thumb_big.jpg');
      final made = img.decodeJpg(File(thumb).readAsBytesSync())!;
      expect(made.width, AppConstants.thumbnailMaxWidth);
    });

    test('小さい写真は引き伸ばさない', () async {
      final thumb = await PhotoService.generateThumbnail(
        jpeg('small.jpg', 64, 48),
      );
      final made = img.decodeJpg(File(thumb!).readAsBytesSync())!;
      expect((made.width, made.height), (64, 48));
    });

    test('読めない形式なら作らず null(無いファイルのパスを記録に書かない)', () async {
      final heic = p.join(root.path, 'photo.heic');
      File(heic).writeAsStringSync('読めない中身');

      expect(await PhotoService.generateThumbnail(heic), isNull);
      expect(
        File(
          p.join(root.path, 'Documents', 'thumbnails', 'thumb_photo.jpg'),
        ).existsSync(),
        isFalse,
      );
    });
  });

  test('撮った写真を回して書く。読めなければ false', () async {
    final dest = p.join(root.path, 'rotated.jpg');
    expect(
      await PhotoService.rotatePhoto(jpeg('shot.jpg', 64, 48), dest, 90),
      isTrue,
    );
    final rotated = img.decodeJpg(File(dest).readAsBytesSync())!;
    expect((rotated.width, rotated.height), (48, 64));

    final broken = p.join(root.path, 'broken.jpg');
    File(broken).writeAsStringSync('JPEG ではない');
    expect(await PhotoService.rotatePhoto(broken, dest, 90), isFalse);
  });

  test('一時ディレクトリの中のファイルだけを片づける', () async {
    final inTmp = File(p.join(root.path, 'tmp', 'image_picker_1.jpg'))
      ..writeAsStringSync('x');
    final outside = File(p.join(root.path, 'mine.jpg'))..writeAsStringSync('x');

    await PhotoService.deleteTemporary([inTmp.path, outside.path]);

    expect(inTmp.existsSync(), isFalse);
    expect(outside.existsSync(), isTrue);
  });
}
