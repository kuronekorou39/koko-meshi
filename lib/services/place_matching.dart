import 'package:geolocator/geolocator.dart';

import '../config/constants.dart';
import '../models/saved_place.dart';

/// [latitude],[longitude] でのことを、どのマイプレイスでのこととみなすか。
///
/// [AppConstants.myPlaceRadiusMeters] 以内の場所。いくつも当たれば
/// [places] の並びで最初のもの(近い順ではない)。どこにも当たらなければ null。
///
/// 記録に場所のタグを付けるとき(撮影・取り込み)と、地図でその場所の
/// ピンにまとめるときとで、同じ判定を使う。
SavedPlace? savedPlaceNear(
  List<SavedPlace> places,
  double latitude,
  double longitude,
) {
  for (final place in places) {
    final distance = Geolocator.distanceBetween(
      latitude,
      longitude,
      place.latitude,
      place.longitude,
    );
    if (distance <= AppConstants.myPlaceRadiusMeters) return place;
  }
  return null;
}
