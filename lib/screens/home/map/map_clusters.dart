import 'dart:math' as math;

import 'map_meal_groups.dart';

/// 地図の上で近い記録をひとつのピンにまとめたもの
typedef MapCluster = ({
  List<MapLoneMeal> meals,
  double latitude,
  double longitude,
});

/// 画面の上でこれより近い記録はひとつのピンにまとめる(論理ピクセル)。
/// ピンの直径(30)より少し広く取り、ピンどうしが重ならないようにする
const clusterRadiusPx = 40.0;

/// マイプレイスにまとめなかった記録を、いまのズームで画面の上の近さで束ねる。
/// 引くほど大きな範囲がひとつになり、寄れば元の1件ずつに戻る。
///
/// 先に出てきた記録を束の芯にし、芯から [radiusPx] 以内の記録をそこへ入れる。
/// 束の位置は入った記録の位置の平均
List<MapCluster> clusterLoneMeals(
  List<MapLoneMeal> lone, {
  required double zoom,
  double radiusPx = clusterRadiusPx,
}) {
  final scale = 256 * math.pow(2, zoom).toDouble();
  final cores = <math.Point<double>>[];
  final members = <List<MapLoneMeal>>[];

  for (final meal in lone) {
    final p = _project(meal.latitude, meal.longitude, scale);
    var hit = -1;
    for (var i = 0; i < cores.length; i++) {
      if (cores[i].distanceTo(p) <= radiusPx) {
        hit = i;
        break;
      }
    }
    if (hit < 0) {
      cores.add(p);
      members.add([meal]);
    } else {
      members[hit].add(meal);
    }
  }

  return [
    for (final meals in members)
      (
        meals: meals,
        latitude:
            meals.map((m) => m.latitude).reduce((a, b) => a + b) / meals.length,
        longitude:
            meals.map((m) => m.longitude).reduce((a, b) => a + b) /
            meals.length,
      ),
  ];
}

/// 緯度経度を、地図の世界座標(Webメルカトル)の論理ピクセルへ移す
math.Point<double> _project(double lat, double lng, double scale) {
  final sin = math.sin(lat * math.pi / 180).clamp(-0.9999, 0.9999);
  final x = (lng + 180) / 360;
  final y = 0.5 - math.log((1 + sin) / (1 - sin)) / (4 * math.pi);
  return math.Point(x * scale, y * scale);
}
