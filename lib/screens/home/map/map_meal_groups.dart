import 'dart:math' as math;

import '../../../models/meal_log.dart';
import '../../../models/meal_photo.dart';
import '../../../models/saved_place.dart';
import 'map_filter.dart';

/// マイプレイスからこの距離(メートル)までの記録は、その場所のピンにまとめる
const myPlaceRadiusMeters = 100.0;

/// 記録とその写真
class MealLogWithPhotos {
  const MealLogWithPhotos(this.log, this.photos);

  final MealLog log;
  final List<MealPhoto> photos;
}

/// どのマイプレイスにもまとめなかった記録と、そのピンを立てる位置
typedef MapLoneMeal = ({
  MealLogWithPhotos meal,
  double latitude,
  double longitude,
});

/// 地図に出す記録の仕分け
class MapMealGroups {
  const MapMealGroups({required this.byPlace, required this.lone});

  /// マイプレイスごとの記録([SavedPlace.tag] → 記録)。記録の無い場所は入らない
  final Map<String, List<MealLogWithPhotos>> byPlace;

  /// どのマイプレイスにもまとめなかった記録。1件ずつピンを立てる
  final List<MapLoneMeal> lone;
}

/// 記録を、地図のピンに仕分ける。
///
/// - [filter] に合わない記録は出さない
/// - 記録のタグ(locationTag)が今あるマイプレイスを指していれば、そこへ
/// - そうでなければ位置(記録の位置、無ければ写真の位置)から
///   [myPlaceRadiusMeters] 以内のマイプレイスへ([places] の並びで最初の場所)
/// - どこにも当たらなければ、その位置に1件で立てる
/// - 位置の無い記録は出さない
MapMealGroups groupMealsForMap({
  required List<MealLog> logs,
  required Map<String, List<MealPhoto>> photosByLog,
  required List<SavedPlace> places,
  required MapFilter filter,
}) {
  final byPlace = <String, List<MealLogWithPhotos>>{};
  final lone = <MapLoneMeal>[];
  // 記録のタグが指せる場所。消した場所のタグは記録に残ったままなので、
  // これに無いタグは無いものとして扱う(そのまま束ねると、どのピンにも
  // 載らずに地図から消える)
  final placeTags = {for (final place in places) place.tag};

  for (final log in logs) {
    final photos = photosByLog[log.id] ?? const <MealPhoto>[];
    if (!filter.matches(log, photos)) continue;
    final meal = MealLogWithPhotos(log, photos);

    final tag = log.locationTag;
    if (tag != null && placeTags.contains(tag)) {
      byPlace.putIfAbsent(tag, () => []).add(meal);
      continue;
    }

    final position = _positionOf(log, photos);
    if (position == null) continue;
    final (latitude, longitude) = position;

    final near = places.where(
      (place) =>
          _distanceMeters(
            latitude,
            longitude,
            place.latitude,
            place.longitude,
          ) <=
          myPlaceRadiusMeters,
    );
    if (near.isNotEmpty) {
      byPlace.putIfAbsent(near.first.tag, () => []).add(meal);
    } else {
      lone.add((meal: meal, latitude: latitude, longitude: longitude));
    }
  }

  return MapMealGroups(byPlace: byPlace, lone: lone);
}

/// 記録の位置。記録に無ければ、位置のある最初の写真の位置
(double, double)? _positionOf(MealLog log, List<MealPhoto> photos) {
  final lat = log.latitude;
  final lng = log.longitude;
  if (lat != null && lng != null) return (lat, lng);
  for (final photo in photos) {
    final photoLat = photo.latitude;
    final photoLng = photo.longitude;
    if (photoLat != null && photoLng != null) return (photoLat, photoLng);
  }
  return null;
}

/// 2点間の距離(メートル。ハーバサイン)
double _distanceMeters(double lat1, double lng1, double lat2, double lng2) {
  const p = 0.017453292519943295; // pi / 180
  final a =
      0.5 -
      math.cos((lat2 - lat1) * p) / 2 +
      math.cos(lat1 * p) *
          math.cos(lat2 * p) *
          (1 - math.cos((lng2 - lng1) * p)) /
          2;
  return 12742000 * math.asin(math.sqrt(a)); // 2 * R * asin (meters)
}
