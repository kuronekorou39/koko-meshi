import 'package:flutter_test/flutter_test.dart';
import 'package:geocoding/geocoding.dart';
import 'package:koko_meshi/services/location_service.dart';

void main() {
  test('iOS が町名を2か所に入れて返しても、重ねずにつなぐ', () {
    final p = Placemark(
      administrativeArea: '東京都',
      locality: '渋谷区',
      subLocality: '道玄坂',
      thoroughfare: '道玄坂2丁目',
      subThoroughfare: '10-26',
    );
    expect(LocationService.formatJapaneseAddress(p), '東京都渋谷区道玄坂2丁目10-26');
  });

  test('重なりが無ければ、そのまま都道府県から番地へつなぐ', () {
    final p = Placemark(
      administrativeArea: '東京都',
      locality: '千代田区',
      subLocality: '丸の内',
      thoroughfare: '',
      subThoroughfare: '1丁目9-1',
    );
    expect(LocationService.formatJapaneseAddress(p), '東京都千代田区丸の内1丁目9-1');
  });

  test('何も無ければ null', () {
    expect(LocationService.formatJapaneseAddress(Placemark()), isNull);
  });
}
