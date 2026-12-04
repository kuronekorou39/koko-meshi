import 'package:flutter_test/flutter_test.dart';
import 'package:koko_meshi/models/meal_log.dart';
import 'package:koko_meshi/models/meal_photo.dart';
import 'package:koko_meshi/models/meal_type.dart';
import 'package:koko_meshi/models/saved_place.dart';
import 'package:koko_meshi/screens/home/map/map_filter.dart';
import 'package:koko_meshi/screens/home/map/map_meal_groups.dart';

/// 地図のピンへの記録の仕分け
void main() {
  final at = DateTime(2026, 7, 1, 12);

  // 東京駅の近く。緯度 0.0001 度でおよそ 11m
  const homeLat = 35.6812, homeLng = 139.7671;
  const shopLat = 35.6900, shopLng = 139.7000;

  final home = SavedPlace(
    id: 'p-home',
    name: '自宅',
    latitude: homeLat,
    longitude: homeLng,
    iconType: 'home',
    createdAt: at,
  );
  final shop = SavedPlace(
    id: 'p-shop',
    name: '行きつけ',
    latitude: shopLat,
    longitude: shopLng,
    iconType: 'favorite',
    createdAt: at,
  );

  MealLog log(
    String id, {
    String? tag,
    double? lat,
    double? lng,
    String? note,
    DateTime? eatenAt,
  }) => MealLog(
    id: id,
    mealType: MealType.eatingOut,
    eatenAt: eatenAt ?? at,
    note: note,
    locationTag: tag,
    latitude: lat,
    longitude: lng,
    createdAt: at,
  );

  MealPhoto photo(String logId, {double? lat, double? lng, String? name}) =>
      MealPhoto(
        id: 'ph-$logId-$lat',
        mealLogId: logId,
        localPath: '/photos/$logId.jpg',
        aiMenuName: name,
        shotAt: at,
        latitude: lat,
        longitude: lng,
        createdAt: at,
      );

  MapMealGroups group(
    List<MealLog> logs, {
    Map<String, List<MealPhoto>> photos = const {},
    List<SavedPlace>? places,
    MapFilter filter = const MapFilter(),
  }) => groupMealsForMap(
    logs: logs,
    photosByLog: photos,
    places: places ?? [home, shop],
    filter: filter,
  );

  List<String> ids(List<MealLogWithPhotos>? meals) => [
    for (final m in meals ?? const <MealLogWithPhotos>[]) m.log.id,
  ];

  test('タグが今あるマイプレイスを指していれば、位置に関係なくそこへまとめる', () {
    final groups = group([
      log('a', tag: 'home', lat: shopLat, lng: shopLng),
      log('b', tag: shop.id),
    ]);

    expect(ids(groups.byPlace['home']), ['a']);
    expect(ids(groups.byPlace[shop.id]), ['b']);
    expect(groups.lone, isEmpty);
  });

  test('消したマイプレイスのタグは無視して、位置で仕分ける', () {
    final groups = group([
      log('near-home', tag: 'deleted-place', lat: homeLat, lng: homeLng),
      log('nowhere', tag: 'deleted-place'),
    ]);

    expect(ids(groups.byPlace['home']), ['near-home']);
    expect(groups.lone, isEmpty, reason: '位置の無い記録は地図に出さない');
  });

  test('マイプレイスから100m以内はその場所へ、外は1件でピンを立てる', () {
    final groups = group([
      // 北へ約 89m
      log('inside', lat: homeLat + 0.0008, lng: homeLng),
      // 北へ約 133m
      log('outside', lat: homeLat + 0.0012, lng: homeLng),
    ]);

    expect(ids(groups.byPlace['home']), ['inside']);
    expect(groups.lone.single.meal.log.id, 'outside');
    expect(groups.lone.single.latitude, homeLat + 0.0012);
    expect(groups.lone.single.longitude, homeLng);
  });

  test('記録に位置が無ければ、位置のある最初の写真の位置を使う', () {
    final groups = group(
      [log('by-photo'), log('lone-photo')],
      photos: {
        'by-photo': [
          photo('by-photo'),
          photo('by-photo', lat: shopLat, lng: shopLng),
        ],
        'lone-photo': [
          photo('lone-photo', lat: 35.0, lng: 135.0),
          photo('lone-photo', lat: 36.0, lng: 136.0),
        ],
      },
    );

    expect(ids(groups.byPlace[shop.id]), ['by-photo']);
    final lone = groups.lone.single;
    expect(lone.meal.log.id, 'lone-photo');
    expect((lone.latitude, lone.longitude), (35.0, 135.0));
    expect(lone.meal.photos, hasLength(2), reason: '写真は記録と一緒に渡す');
  });

  test('マイプレイスが無ければ、位置のある記録はすべて1件ずつ', () {
    final groups = group([
      log('a', tag: 'home', lat: homeLat, lng: homeLng),
      log('b', lat: shopLat, lng: shopLng),
    ], places: const []);

    expect(groups.byPlace, isEmpty);
    expect([for (final l in groups.lone) l.meal.log.id], ['a', 'b']);
  });

  test('絞り込みに合わない記録は出さない', () {
    final groups = group(
      [
        log('ramen', lat: homeLat, lng: homeLng),
        log('curry', lat: homeLat, lng: homeLng),
      ],
      photos: {
        'ramen': [photo('ramen', name: '醤油ラーメン')],
        'curry': [photo('curry', name: 'カツカレー')],
      },
      filter: const MapFilter(keyword: 'ラーメン'),
    );

    expect(ids(groups.byPlace['home']), ['ramen']);
  });
}
