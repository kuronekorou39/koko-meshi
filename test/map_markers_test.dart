import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koko_meshi/models/meal_type.dart';
import 'package:koko_meshi/screens/home/map/map_markers.dart';
import 'package:koko_meshi/theme/app_theme.dart';

/// 地図のピン。記録が変わるたびに全部作り直すので、同じ絵は描き直さない
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final colors = AppTheme.light(null).colorScheme;

  test('同じ種別・解像度のピンは、一度描いたものを使い回す', () async {
    final a = mealTypeMarker(MealType.eatingOut, devicePixelRatio: 3);
    final b = mealTypeMarker(MealType.eatingOut, devicePixelRatio: 3);
    expect(identical(a, b), isTrue);
    await a;

    expect(
      identical(a, mealTypeMarker(MealType.homeCooking, devicePixelRatio: 3)),
      isFalse,
    );
    expect(
      identical(a, mealTypeMarker(MealType.eatingOut, devicePixelRatio: 2)),
      isFalse,
    );
  });

  test('件数のバッジは件数と色ごとに描き、100件より上は同じ絵', () async {
    Future<Object> badge(int count, ColorScheme scheme) => countBadgeMarker(
      Icons.home,
      count,
      devicePixelRatio: 3,
      colors: scheme,
    );

    expect(identical(badge(3, colors), badge(3, colors)), isTrue);
    expect(identical(badge(3, colors), badge(4, colors)), isFalse);
    expect(identical(badge(120, colors), badge(500, colors)), isTrue);

    // ダークに切り替えたら描き直す
    final dark = AppTheme.dark(null).colorScheme;
    expect(identical(badge(3, colors), badge(3, dark)), isFalse);
    await badge(0, colors);
  });

  test('束ねたピンは件数と色ごとに描き、100件より上は同じ絵', () async {
    Future<Object> pin(int count, Color color) =>
        clusterMarker(count, color, devicePixelRatio: 3);
    const a = Color(0xFF83786A), b = Color(0xFFB0492A);

    expect(identical(pin(3, a), pin(3, a)), isTrue);
    expect(identical(pin(3, a), pin(4, a)), isFalse);
    expect(identical(pin(3, a), pin(3, b)), isFalse);
    expect(identical(pin(120, a), pin(500, a)), isTrue);
    await pin(12, a);
  });
}
