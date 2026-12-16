import 'package:flutter_test/flutter_test.dart';
import 'package:koko_meshi/models/meal_log.dart';
import 'package:koko_meshi/models/meal_type.dart';
import 'package:koko_meshi/screens/home/map/map_clusters.dart';
import 'package:koko_meshi/screens/home/map/map_meal_groups.dart';

/// 地図で近い記録をひとつのピンに束ねる
void main() {
  final at = DateTime(2026, 7, 1, 12);

  MapLoneMeal meal(String id, double lat, double lng) => (
    meal: MealLogWithPhotos(
      MealLog(id: id, mealType: MealType.unset, eatenAt: at, createdAt: at),
      const [],
    ),
    latitude: lat,
    longitude: lng,
  );

  List<List<String>> ids(List<MapCluster> clusters) => [
    for (final c in clusters) [for (final m in c.meals) m.meal.log.id],
  ];

  // 東京駅の近く。経度 0.001 度でおよそ 90m
  final meals = [
    meal('a', 35.6812, 139.7671),
    meal('b', 35.6812, 139.7681), // a の約90m東
    meal('c', 35.6900, 139.7000), // 約6km離れた所
  ];

  test('寄っているときは、離れた記録を1件ずつのまま出す', () {
    expect(ids(clusterLoneMeals(meals, zoom: 18)), [
      ['a'],
      ['b'],
      ['c'],
    ]);
  });

  test('引くと近い記録がひとつにまとまり、遠い記録は分かれたまま', () {
    expect(ids(clusterLoneMeals(meals, zoom: 13)), [
      ['a', 'b'],
      ['c'],
    ]);
  });

  test('うんと引けば全部がひとつになる', () {
    expect(ids(clusterLoneMeals(meals, zoom: 5)), [
      ['a', 'b', 'c'],
    ]);
  });

  test('同じ場所の記録はどれだけ寄ってもまとまる', () {
    final same = [meal('a', 35.6812, 139.7671), meal('b', 35.6812, 139.7671)];
    expect(ids(clusterLoneMeals(same, zoom: 21)), [
      ['a', 'b'],
    ]);
  });

  test('束の位置は入った記録の位置の平均', () {
    final c = clusterLoneMeals(meals.take(2).toList(), zoom: 10).single;
    expect(c.latitude, closeTo(35.6812, 1e-9));
    expect(c.longitude, closeTo(139.7676, 1e-9));
  });

  test('記録が無ければ束も無い', () {
    expect(clusterLoneMeals(const [], zoom: 15), isEmpty);
  });
}
