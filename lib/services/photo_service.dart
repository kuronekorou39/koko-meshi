import 'dart:io';
import 'package:exif/exif.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../config/constants.dart';

/// EXIF から取得したメタデータ
class PhotoExifData {
  final DateTime? dateTime;
  final double? latitude;
  final double? longitude;

  const PhotoExifData({this.dateTime, this.latitude, this.longitude});

  bool get hasLocation => latitude != null && longitude != null;
  bool get hasDateTime => dateTime != null;
}

class PhotoService {
  static final _picker = ImagePicker();
  static const _uuid = Uuid();
  static const _deviceChannel = MethodChannel('com.kokomeshi.koko_meshi/device');

  /// ライブラリから選択（複数可）
  static Future<List<XFile>> pickPhotos() async {
    await _ensureMediaLocationPermission();
    return _picker.pickMultiImage();
  }

  /// EXIFの位置情報を受け取るための権限を選択前に確保する。
  ///
  /// Android 10以降、ACCESS_MEDIA_LOCATION が無いとライブラリの写真は
  /// OSが位置情報を削って渡してくる(image_picker_android のvendorパッチと対)。
  /// 拒否されても選択は続行する。その場合は今までどおり位置なしで記録される。
  static Future<void> _ensureMediaLocationPermission() async {
    if (defaultTargetPlatform != TargetPlatform.android) return;
    try {
      final granted = await _deviceChannel
          .invokeMethod<bool>('requestMediaLocationPermission');
      if (granted != true) {
        debugPrint('[Photo] ACCESS_MEDIA_LOCATION が未許可。位置情報なしで続行');
      }
    } catch (e) {
      debugPrint('[Photo] 権限リクエストに失敗: $e');
    }
  }

  /// [filePath] のファイルを写真の置き場所へ写し、写した先のパスを返す
  static Future<String> saveToLocalFromPath(String filePath) async {
    final dir = await _getPhotoDir();
    final ext = p.extension(filePath).isEmpty ? '.jpg' : p.extension(filePath);
    final fileName = '${_uuid.v4()}$ext';
    final savedPath = p.join(dir.path, fileName);
    await File(filePath).copy(savedPath);
    return savedPath;
  }

  /// [path] のファイルがあればそのパス、無ければ null
  static String? existingPath(String? path) =>
      path != null && path.isNotEmpty && File(path).existsSync() ? path : null;

  /// 写真のファイルを消す。無いものは飛ばし、消せなかったものは記録だけ
  /// 残して続ける(記録はもう消えているので、ファイルが残っても表示には出ない)
  static Future<void> deleteFiles(Iterable<String> paths) async {
    for (final path in paths) {
      try {
        final file = File(path);
        if (await file.exists()) await file.delete();
      } catch (e) {
        debugPrint('[Photo] Failed to delete $path: $e');
      }
    }
  }

  /// サムネイルを作って置き、そのパスを返す。
  ///
  /// 読めない形式(HEIC など)では作れないので null を返す。無いファイルの
  /// パスを記録に書くと、表示のたびに壊れた画像を探しに行くことになる。
  /// 表示する側はサムネイルが無ければ原本を出す
  static Future<String?> generateThumbnail(String originalPath) async {
    final thumbDir = await _getThumbnailDir();
    // 中身は常に JPEG なので、拡張子も .jpg にする
    final fileName = 'thumb_${p.basenameWithoutExtension(originalPath)}.jpg';
    final thumbPath = p.join(thumbDir.path, fileName);

    try {
      // 別isolateでリサイズ
      final written = await compute(
        _resizeImage,
        _ResizeParams(
          inputPath: originalPath,
          outputPath: thumbPath,
          maxWidth: AppConstants.thumbnailMaxWidth,
        ),
      );
      return written ? thumbPath : null;
    } catch (e) {
      debugPrint('[Photo] Failed to make thumbnail for $originalPath: $e');
      return null;
    }
  }

  /// [srcPath] の写真を [degrees] 度(時計回り)回して [destPath] に書く。
  /// 別 isolate で回す(12MP の写真だと数秒かかり、画面が止まる)。
  /// 読めない形式なら書かずに false を返す
  static Future<bool> rotatePhoto(
    String srcPath,
    String destPath,
    int degrees,
  ) => compute(_rotateImage, (srcPath, destPath, degrees));

  /// 一時ディレクトリにあるファイルだけを消す(カメラが撮ったファイル、
  /// 回した写真、image_picker が写したもの)。写真の置き場所へ写し終えた
  /// あとに呼ぶ。一時ディレクトリの外のものは、利用者のファイルかも
  /// しれないので触らない
  static Future<void> deleteTemporary(Iterable<String> paths) async {
    final tmp = p.normalize((await getTemporaryDirectory()).path);
    await deleteFiles(
      paths.where((path) => p.isWithin(tmp, p.normalize(path))),
    );
  }

  /// 画像ファイルからEXIFメタデータを読み取る
  static Future<PhotoExifData> readExifData(String filePath) async {
    try {
      final bytes = await File(filePath).readAsBytes();
      final tags = await readExifFromBytes(bytes);
      if (tags.isEmpty) return const PhotoExifData();

      return PhotoExifData(
        dateTime: _parseExifDateTime(tags),
        latitude: _parseExifGpsCoord(tags, 'GPS GPSLatitude', 'GPS GPSLatitudeRef'),
        longitude: _parseExifGpsCoord(tags, 'GPS GPSLongitude', 'GPS GPSLongitudeRef'),
      );
    } catch (e) {
      debugPrint('[Photo] EXIF read error: $e');
      return const PhotoExifData();
    }
  }

  static DateTime? _parseExifDateTime(Map<String, IfdTag> tags) {
    final dateTag = tags['EXIF DateTimeOriginal'] ??
        tags['EXIF DateTimeDigitized'] ??
        tags['Image DateTime'];
    if (dateTag == null) return null;

    try {
      // EXIF format: "2024:03:15 14:30:00"
      final str = dateTag.printable;
      final parts = str.split(' ');
      if (parts.length != 2) return null;
      final datePart = parts[0].replaceAll(':', '-');
      return DateTime.tryParse('${datePart}T${parts[1]}');
    } catch (_) {
      return null;
    }
  }

  static double? _parseExifGpsCoord(
    Map<String, IfdTag> tags,
    String coordKey,
    String refKey,
  ) {
    final coord = tags[coordKey];
    final ref = tags[refKey];
    if (coord == null) return null;

    try {
      final values = coord.values as IfdRatios;
      final degrees = values.ratios[0].numerator / values.ratios[0].denominator;
      final minutes = values.ratios[1].numerator / values.ratios[1].denominator;
      final seconds = values.ratios[2].numerator / values.ratios[2].denominator;
      var result = degrees + minutes / 60.0 + seconds / 3600.0;

      final refStr = ref?.printable ?? '';
      if (refStr == 'S' || refStr == 'W') {
        result = -result;
      }
      return result;
    } catch (_) {
      return null;
    }
  }

  /// 写真とサムネイルの置き場所(容量の集計用)
  static Future<List<Directory>> storageDirectories() async =>
      [await _getPhotoDir(), await _getThumbnailDir()];

  static Future<Directory> _getPhotoDir() async {
    final appDir = await getApplicationDocumentsDirectory();
    final photoDir = Directory(p.join(appDir.path, 'photos'));
    if (!await photoDir.exists()) {
      await photoDir.create(recursive: true);
    }
    return photoDir;
  }

  static Future<Directory> _getThumbnailDir() async {
    final appDir = await getApplicationDocumentsDirectory();
    final thumbDir = Directory(p.join(appDir.path, 'thumbnails'));
    if (!await thumbDir.exists()) {
      await thumbDir.create(recursive: true);
    }
    return thumbDir;
  }

  static Future<bool> _resizeImage(_ResizeParams params) async {
    final bytes = await File(params.inputPath).readAsBytes();
    final decoded = img.decodeImage(bytes);
    if (decoded == null) return false;

    // EXIFの回転を焼き込む。縦持ちの写真は画素が横向きで保存されていて、
    // 向きはOrientationにしか書かれていない。焼き込まないと横倒しの
    // サムネイルができる(再エンコードでOrientationが落ちるため、
    // 表示側で直すこともできない)
    final image = img.bakeOrientation(decoded);
    // 小さい写真は引き伸ばさない(ぼやけたうえにファイルが大きくなる)
    final resized = image.width > params.maxWidth
        ? img.copyResize(image, width: params.maxWidth)
        : image;
    final encoded = img.encodeJpg(resized, quality: 80);
    await File(params.outputPath).writeAsBytes(encoded);
    return true;
  }

  static Future<bool> _rotateImage((String, String, int) args) async {
    final (srcPath, destPath, degrees) = args;
    final decoded = img.decodeImage(await File(srcPath).readAsBytes());
    if (decoded == null) return false;
    // 先に EXIF の向きを画素へ焼き込む。残したまま画素だけ回すと、表示の
    // ときに Orientation の分がもう一度かかる
    final rotated = img.copyRotate(img.bakeOrientation(decoded), angle: degrees);
    await File(destPath).writeAsBytes(img.encodeJpg(rotated, quality: 95));
    return true;
  }
}

class _ResizeParams {
  final String inputPath;
  final String outputPath;
  final int maxWidth;

  const _ResizeParams({
    required this.inputPath,
    required this.outputPath,
    required this.maxWidth,
  });
}
