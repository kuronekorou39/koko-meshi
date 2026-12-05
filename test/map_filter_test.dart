import 'package:flutter_test/flutter_test.dart';
import 'package:koko_meshi/models/meal_log.dart';
import 'package:koko_meshi/models/meal_photo.dart';
import 'package:koko_meshi/models/meal_type.dart';
import 'package:koko_meshi/screens/home/map/map_filter.dart';

/// マップの絞り込み(期間とキーワード)
void main() {
  final at = DateTime(2026, 7, 10, 12);

  MealLog log({DateTime? eatenAt, String? note}) => MealLog(
    id: 'l1',
    mealType: MealType.eatingOut,
    eatenAt: eatenAt ?? at,
    note: note,
    createdAt: at,
  );

  MealPhoto photo({String? aiName, String? corrected, String? genre}) =>
      MealPhoto(
        id: 'p1',
        mealLogId: 'l1',
        localPath: '/photos/p1.jpg',
        aiMenuName: aiName,
        userCorrectedName: corrected,
        aiCuisineGenre: genre,
        shotAt: at,
        createdAt: at,
      );

  test('何も絞っていなければ、どの記録も通す', () {
    const filter = MapFilter();
    expect(filter.isActive, isFalse);
    expect(filter.hasPeriod, isFalse);
    expect(filter.matches(log(), const []), isTrue);
    expect(const MapFilter(keyword: '').isActive, isFalse);
  });

  group('期間', () {
    final filter = MapFilter(
      dateFrom: DateTime(2026, 7, 1),
      dateTo: DateTime(2026, 7, 10),
      period: MapPeriod.custom,
    );

    test('始まりより前は外す', () {
      expect(filter.isActive, isTrue);
      expect(
        filter.matches(log(eatenAt: DateTime(2026, 6, 30, 23)), []),
        isFalse,
      );
      expect(filter.matches(log(eatenAt: DateTime(2026, 7, 1)), []), isTrue);
    });

    test('終わりの日は丸ごと含める', () {
      expect(
        filter.matches(log(eatenAt: DateTime(2026, 7, 10, 23, 59)), []),
        isTrue,
      );
      expect(
        filter.matches(log(eatenAt: DateTime(2026, 7, 11, 0, 1)), []),
        isFalse,
      );
    });

    test('期間を外すと、キーワードは残して日付だけ消える', () {
      final cleared = filter
          .copyWith(keyword: 'カレー')
          .copyWith(clearPeriod: true);
      expect(cleared.dateFrom, isNull);
      expect(cleared.dateTo, isNull);
      expect(cleared.period, isNull);
      expect(cleared.keyword, 'カレー');
    });
  });

  test('1週間などは押した時刻ではなく、比べる時点から遡る(日をまたいでも新しい記録が出る)', () {
    const filter = MapFilter.recent(MapPeriod.week, keyword: 'カレー');
    expect(filter.isActive, isTrue);
    expect(filter.hasPeriod, isTrue);
    expect(filter.keyword, 'カレー');

    final curry = photo(aiName: 'カレー');
    final today = DateTime(2026, 7, 10, 12);
    final tomorrow = today.add(const Duration(days: 1));
    // 翌日に食べた記録も、翌日に見れば出る
    expect(
      filter.matches(log(eatenAt: tomorrow), [curry], now: tomorrow),
      isTrue,
    );
    // 8日前のものは出さない
    expect(
      filter.matches(log(eatenAt: today.subtract(const Duration(days: 8))), [
        curry,
      ], now: today),
      isFalse,
    );
    expect(filter.copyWith(clearPeriod: true).hasPeriod, isFalse);
  });

  test('期間の選び方ごとの始まり', () {
    final now = DateTime(2026, 7, 10, 12);
    expect(MapPeriod.week.startFrom(now), DateTime(2026, 7, 3, 12));
    expect(MapPeriod.month.startFrom(now), DateTime(2026, 6, 10));
    expect(MapPeriod.threeMonths.startFrom(now), DateTime(2026, 4, 10));
    expect(MapPeriod.custom.startFrom(now), isNull);
  });

  group('キーワード', () {
    test('料理名(直した名前を優先)・ジャンル・メモのどれかに含めば通す', () {
      bool hit(String kw, {List<MealPhoto> photos = const [], String? note}) =>
          MapFilter(keyword: kw).matches(log(note: note), photos);

      expect(hit('ラーメン', photos: [photo(aiName: '醤油ラーメン')]), isTrue);
      expect(
        hit(
          'ラーメン',
          photos: [photo(aiName: '醤油ラーメン', corrected: 'つけ麺')],
        ),
        isFalse,
        reason: '直した名前で探す',
      );
      expect(hit('中華', photos: [photo(genre: '中華')]), isTrue);
      expect(hit('誕生日', note: '誕生日のお祝い'), isTrue);
      expect(hit('カレー', photos: [photo(aiName: '醤油ラーメン')]), isFalse);
    });

    test('大文字と小文字を区別しない', () {
      expect(
        const MapFilter(
          keyword: 'pasta',
        ).matches(log(), [photo(aiName: 'Pasta Carbonara')]),
        isTrue,
      );
    });
  });
}
