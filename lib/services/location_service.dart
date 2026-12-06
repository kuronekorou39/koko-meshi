import 'package:flutter/foundation.dart';
import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';

class LocationService {
  /// 位置情報の権限を確認・リクエストし、現在地を取得する。
  ///
  /// 取れなかったときは null を返し、**例外は投げない**。屋内では測位が
  /// 時間内に終わらないことが珍しくなく(TimeoutException)、呼び出し側が
  /// 個別に捕まえ忘れると読み込み中の表示が止まらなくなる(場所編集と
  /// カメラで実際に起きていた)。取れない理由を見分けて出し分ける画面は
  /// 無いので、ここで一律に null にする。
  static Future<Position?> getCurrentPosition() async {
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) return null;

      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
        if (permission == LocationPermission.denied) return null;
      }
      if (permission == LocationPermission.deniedForever) return null;

      return await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 10),
        ),
      );
    } catch (e) {
      debugPrint('[Location] 現在地を取得できませんでした: $e');
      return null;
    }
  }

  /// 座標から日本語の住所を取得（逆ジオコーディング）
  static Future<String?> getAddressFromPosition(Position position) =>
      getAddress(position.latitude, position.longitude);

  /// 座標から日本語の住所を取得。
  ///
  /// OS内蔵のジオコーダを使うので Maps Platform の課金対象外。
  static Future<String?> getAddress(double latitude, double longitude) async {
    try {
      final placemarks = await placemarkFromCoordinates(latitude, longitude);
      return placemarks.isEmpty
          ? null
          : formatJapaneseAddress(placemarks.first);
    } catch (_) {
      return null;
    }
  }

  /// 住所を日本の書き方(都道府県から番地へ)でつなぐ。何も無ければ null。
  ///
  /// iOS は町名を subLocality(「道玄坂」)と thoroughfare(「道玄坂2丁目」)の
  /// 両方に入れて返すので、そのままつなぐと「道玄坂道玄坂2丁目」になる。
  /// 次の部分が前の部分で始まっていれば、前の部分を落とす
  static String? formatJapaneseAddress(Placemark p) {
    final parts = <String>[];
    for (final part in [
      p.administrativeArea,
      p.locality,
      p.subLocality,
      p.thoroughfare,
      p.subThoroughfare,
    ]) {
      if (part == null || part.isEmpty) continue;
      if (parts.isNotEmpty && part.startsWith(parts.last)) parts.removeLast();
      parts.add(part);
    }
    return parts.isEmpty ? null : parts.join();
  }
}
