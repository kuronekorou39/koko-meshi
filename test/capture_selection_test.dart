import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:koko_meshi/models/meal_type.dart';
import 'package:koko_meshi/screens/capture/capture_selection.dart';

/// ライブラリから選んだ写真を、食事ごとの組に分ける・まとめる・分け直す
void main() {
  SelectedPhoto photo(String name, {DateTime? at, double? lat, double? lng}) =>
      SelectedPhoto(XFile(name))
        ..exifDateTime = at
        ..exifLatitude = lat
        ..exifLongitude = lng;

  List<List<String>> names(List<PhotoGroup> groups) => [
    for (final g in groups) [for (final p in g.photos) p.originalFile.path],
  ];

  // 昼(12時台に2枚)と夜(19時に1枚)。間が2時間を超えるので別の食事
  final lunch1 = photo('lunch1', at: DateTime(2026, 7, 1, 12, 0));
  final lunch2 = photo('lunch2', at: DateTime(2026, 7, 1, 12, 20));
  final dinner = photo('dinner', at: DateTime(2026, 7, 1, 19, 0));

  test('撮影日時で食事ごとに分け、新しい組から並べる', () {
    final selection = CaptureSelection()..addAll([lunch1, dinner, lunch2]);

    expect(names(selection.groups), [
      ['dinner'],
      ['lunch1', 'lunch2'],
    ]);
  });

  test('写真を足して組み直しても、代表が同じ組の種別は残る', () {
    final selection = CaptureSelection()..addAll([lunch1, lunch2]);
    selection.groups.single.mealType = MealType.eatingOut;

    selection.addAll([dinner]);

    final lunch = selection.groups.firstWhere(
      (g) => g.representative == lunch1,
    );
    expect(lunch.mealType, MealType.eatingOut);
    expect(
      selection.groups.firstWhere((g) => g.representative == dinner).mealType,
      MealType.unset,
    );
  });

  test('上とまとめると、古い順(日時の分からない写真は後ろ)に並べ直す', () {
    final undated = photo('undated');
    final selection = CaptureSelection()..addAll([lunch1, dinner, undated]);
    // 日時の分からない1枚はどれとも束ねず、いちばん上に来る
    expect(names(selection.groups), [
      ['undated'],
      ['dinner'],
      ['lunch1'],
    ]);

    selection.mergeWithAbove(2);

    expect(names(selection.groups), [
      ['undated'],
      ['lunch1', 'dinner'],
    ]);
    expect(selection.groups.last.shotAt, DateTime(2026, 7, 1, 12, 0));

    // 日時の分からない組へまとめても、日時の分かる写真が前に来る
    // (代表 = 記録の日時を決める1枚は、いちばん古い写真のまま)
    selection.mergeWithAbove(1);
    expect(names(selection.groups), [
      ['lunch1', 'dinner', 'undated'],
    ]);
    expect(selection.groups.single.representative, lunch1);
  });

  test('いちばん上の組はまとめられない', () {
    final selection = CaptureSelection()..addAll([lunch1, dinner]);
    selection.mergeWithAbove(0);
    expect(selection.groups.length, 2);
  });

  test('1枚ずつに分けると、種別はそれぞれの組へ引き継ぐ', () {
    final selection = CaptureSelection()..addAll([lunch1, lunch2]);
    selection.groups.single.mealType = MealType.homeCooking;

    selection.split(0);

    expect(names(selection.groups), [
      ['lunch1'],
      ['lunch2'],
    ]);
    expect(
      selection.groups.map((g) => g.mealType),
      everyElement(MealType.homeCooking),
    );
  });

  test('写真を外すと組み直す', () {
    final selection = CaptureSelection()..addAll([lunch1, lunch2, dinner]);
    selection.remove(dinner);
    expect(names(selection.groups), [
      ['lunch1', 'lunch2'],
    ]);
    selection.remove(lunch1);
    selection.remove(lunch2);
    expect(selection.isEmpty, isTrue);
    expect(selection.groups, isEmpty);
  });

  test('保存に回す写しは、あとで組を変えても変わらない', () {
    final selection = CaptureSelection()..addAll([lunch1, lunch2]);
    final snapshot = selection.snapshot();

    selection.split(0);
    selection.groups.first.mealType = MealType.snack;

    expect(names(snapshot), [
      ['lunch1', 'lunch2'],
    ]);
    expect(snapshot.single.mealType, MealType.unset);
  });

  test('組の日時と位置は、それを持つ一番古い写真から取る', () {
    final group = PhotoGroup([
      photo('a', at: DateTime(2026, 7, 1, 12, 30), lat: 35.2, lng: 139.2),
      photo('b'),
      photo('c', at: DateTime(2026, 7, 1, 12, 10)),
      photo('d', at: DateTime(2026, 7, 1, 12, 20), lat: 35.1, lng: 139.1),
    ]);

    expect(group.shotAt, DateTime(2026, 7, 1, 12, 10));
    expect(group.position, (lat: 35.1, lng: 139.1));
    expect(PhotoGroup([photo('x')]).shotAt, isNull);
    expect(PhotoGroup([photo('x')]).position, isNull);
  });
}
