import 'package:flutter_test/flutter_test.dart';
import 'package:koko_meshi/models/saved_place.dart';
import 'package:koko_meshi/services/place_matching.dart';

/// 記録した位置を、どのマイプレイスでのこととみなすか
void main() {
  SavedPlace place(String id, double lat, double lng) => SavedPlace(
    id: id,
    name: id,
    latitude: lat,
    longitude: lng,
    createdAt: DateTime(2026, 6, 1),
  );

  // 緯度 0.0001 度でおよそ 11m
  final office = place('office', 35.0006, 139); // 約67m
  final cafe = place('cafe', 35.0002, 139); // 約22m
  final station = place('station', 35.0014, 139); // 約156m

  test('100m以内の場所。いくつも当たれば並びで最初のもの(近い順ではない)', () {
    expect(savedPlaceNear([office, cafe], 35, 139), office);
    expect(savedPlaceNear([cafe, office], 35, 139), cafe);
  });

  test('100mより遠ければ当てない', () {
    expect(savedPlaceNear([station], 35, 139), isNull);
    expect(savedPlaceNear([station, office], 35, 139), office);
    expect(savedPlaceNear(const [], 35, 139), isNull);
  });
}
