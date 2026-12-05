import 'package:flutter_test/flutter_test.dart';
import 'package:koko_meshi/models/meal_log.dart';
import 'package:koko_meshi/models/meal_type.dart';
import 'package:koko_meshi/screens/home/timeline/timeline_layout.dart';

/// 一覧の並べ方の計算(列数、日付ごとの行、選んでいた日へのスクロール量)
void main() {
  MealLog at(String id, DateTime eatenAt) => MealLog(
    id: id,
    mealType: MealType.unset,
    eatenAt: eatenAt,
    createdAt: eatenAt,
  );

  // 新しい順。7/3 に3件、7/2 に1件、6/30 に2件(7/1 は記録なし)
  final logs = [
    at('a1', DateTime(2026, 7, 3, 20)),
    at('a2', DateTime(2026, 7, 3, 12)),
    at('a3', DateTime(2026, 7, 3, 8)),
    at('b1', DateTime(2026, 7, 2, 12)),
    at('c1', DateTime(2026, 6, 30, 19)),
    at('c2', DateTime(2026, 6, 30, 7)),
  ];

  /// 行を読みやすい形にする(見出しは日付、記録の行はIDの並び)
  List<String> describe(List<TimelineRow> rows) => [
    for (final row in rows)
      switch (row) {
        TimelineDateRow(:final day) => '${day.month}/${day.day}',
        TimelineMealRow(:final logs) => logs.map((l) => l.id).join(','),
      },
  ];

  test('列数は幅で決まり、リストは狭い画面では1列', () {
    expect(TimelineLayout.listColumnsFor(400), 1);
    expect(TimelineLayout.listColumnsFor(900), 2);
    expect(TimelineLayout.listColumnsFor(2000), 4);
    expect(TimelineLayout.gridColumnsFor(300), 2);
    expect(TimelineLayout.gridColumnsFor(836), 4);
    expect(TimelineLayout.gridColumnsFor(3000), 8);
  });

  test('日付の見出しのあとに、その日の記録を列の数ずつ束ねる', () {
    expect(describe(TimelineLayout.listRows(logs, 2)), [
      '7/3', 'a1,a2', 'a3', //
      '7/2', 'b1', //
      '6/30', 'c1,c2',
    ]);
    expect(describe(TimelineLayout.listRows(logs, 1)), [
      '7/3', 'a1', 'a2', 'a3', //
      '7/2', 'b1', //
      '6/30', 'c1', 'c2',
    ]);
    expect(TimelineLayout.listRows(const [], 2), isEmpty);
  });

  group('リストのスクロール量', () {
    // 幅400の1列: カードは 368 x 276、行の高さはすき間を足して 288
    const width = 400.0;
    final rows = TimelineLayout.listRows(logs, 1);
    const header = TimelineLayout.dateHeaderHeight;
    const row = 288.0;

    test('選んだ日の見出しが先頭に来る', () {
      expect(
        TimelineLayout.listOffsetFor(DateTime(2026, 7, 3), rows, width, 1),
        0,
      );
      expect(
        TimelineLayout.listOffsetFor(DateTime(2026, 7, 2, 15), rows, width, 1),
        header + row * 3,
      );
    });

    test('記録の無い日は、それより前で最初の日に着く', () {
      expect(
        TimelineLayout.listOffsetFor(DateTime(2026, 7, 1), rows, width, 1),
        header * 2 + row * 4,
      );
      // 記録より新しい日なら先頭
      expect(
        TimelineLayout.listOffsetFor(DateTime(2026, 8, 1), rows, width, 1),
        0,
      );
    });
  });

  group('グリッドのスクロール量', () {
    // 幅400の2列: タイルは 178 角、行の間隔はすき間を足して 190
    const width = 400.0;

    test('選んだ日以前で最初の記録がある行が先頭に来る', () {
      expect(
        TimelineLayout.gridOffsetFor(DateTime(2026, 7, 3), logs, width, 2),
        TimelineLayout.gridTopPadding,
      );
      // b1 は4件目なので2行目
      expect(
        TimelineLayout.gridOffsetFor(DateTime(2026, 7, 2), logs, width, 2),
        TimelineLayout.gridTopPadding + 190,
      );
      // 7/1 は記録なし。その前の c1 は5件目なので3行目
      expect(
        TimelineLayout.gridOffsetFor(DateTime(2026, 7, 1), logs, width, 2),
        TimelineLayout.gridTopPadding + 190 * 2,
      );
    });

    test('選んだ日より前に記録が無ければ先頭', () {
      expect(
        TimelineLayout.gridOffsetFor(DateTime(2026, 6, 1), logs, width, 2),
        0,
      );
    });
  });

  group('カレンダーで辿れる範囲', () {
    final now = DateTime(2026, 7, 10);

    test('ふだんは 2020 年から1年先まで', () {
      final range = calendarRange(logs, now);
      expect(range.first, DateTime(2020));
      expect(range.last, DateTime(2027, 7, 10));
    });

    test('それより前・先の記録があれば、その月まで広げる', () {
      final range = calendarRange([
        ...logs,
        at('old', DateTime(2018, 5, 20, 12)),
        at('future', DateTime(2028, 2, 3, 12)),
      ], now);
      expect(range.first, DateTime(2018, 5));
      expect(range.last, DateTime(2028, 2, 29));
    });

    test('2030 年を過ぎても今日が範囲に入る', () {
      final later = DateTime(2031, 3, 1);
      expect(calendarRange(const [], later).last.isAfter(later), isTrue);
    });
  });
}
