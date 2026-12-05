import '../../../models/meal_log.dart';

/// リストの1行。日付の見出しか、記録を列の数ぶん束ねたもの
sealed class TimelineRow {
  const TimelineRow();
}

/// その日の記録の前に置く見出し
final class TimelineDateRow extends TimelineRow {
  const TimelineDateRow(this.day);

  /// 日付だけ(時刻は 0:00)
  final DateTime day;
}

/// 横に並べる記録(列の数まで)
final class TimelineMealRow extends TimelineRow {
  TimelineMealRow(this.logs);

  final List<MealLog> logs;
}

/// カレンダーで辿れる範囲。記録のある月を全部含め、少なくとも 2020 年から
/// [now] の1年先までは開ける。
///
/// 決め打ちの 2020〜2030 年だと、それより前の写真を取り込んだ記録は
/// カレンダーで辿れず、2030 年には今日が範囲の外になって落ちる
({DateTime first, DateTime last}) calendarRange(
  Iterable<MealLog> logs,
  DateTime now,
) {
  var first = DateTime(2020);
  var last = DateTime(now.year + 1, now.month, now.day);
  for (final log in logs) {
    final at = log.eatenAt;
    if (at.isBefore(first)) first = DateTime(at.year, at.month);
    if (at.isAfter(last)) last = DateTime(at.year, at.month + 1, 0);
  }
  return (first: first, last: last);
}

/// 一覧(リスト・グリッド)の並べ方の計算。
///
/// 描くときと同じ寸法で、表示を切り替えたときに選んでいた日のあたりへ
/// スクロールする量も出す。寸法が食い違うと着地がずれるので、ここに集める。
class TimelineLayout {
  TimelineLayout._();

  /// 一覧の左右の余白
  static const double pagePadding = 16;

  /// 記録どうしのすき間(縦横とも)
  static const double tileSpacing = 12;

  /// グリッドの上の余白
  static const double gridTopPadding = 8;

  /// 日付見出しの高さ。見出しはこの高さに固定する
  static const double dateHeaderHeight = 44;

  /// リストの列数。写真を大きく見せたいので、広い画面でだけ並べる
  static int listColumnsFor(double width) =>
      width < 600 ? 1 : (width / 340).floor().clamp(2, 4);

  /// グリッドの列数
  static int gridColumnsFor(double width) => (width / 190).floor().clamp(2, 8);

  /// 新しい順の記録を、日付の見出しと、記録を [columns] 件ずつ束ねた行に
  /// 並べる。行ごとに描くので、何年ぶん溜まっても見えている分しか組まない
  static List<TimelineRow> listRows(List<MealLog> logs, int columns) {
    final rows = <TimelineRow>[];
    DateTime? lastDay;
    for (final log in logs) {
      final day = _dayOf(log.eatenAt);
      final last = rows.lastOrNull;
      if (day != lastDay) {
        rows
          ..add(TimelineDateRow(day))
          ..add(TimelineMealRow([log]));
        lastDay = day;
      } else if (last is TimelineMealRow && last.logs.length < columns) {
        last.logs.add(log);
      } else {
        rows.add(TimelineMealRow([log]));
      }
    }
    return rows;
  }

  /// リストで、[day] の見出しが先頭に来るスクロール量。
  /// 一覧は新しい順なので、その日以前で最初に現れる見出しで止める
  /// (選んだ日に記録が無くても近いところに着地する)。
  ///
  /// カードの高さは幅から縦横比(4:3)で決まり、見出しは高さを固定してあるので
  /// 積み上げれば正確に出せる。
  static double listOffsetFor(
    DateTime day,
    List<TimelineRow> rows,
    double width,
    int columns,
  ) {
    final target = _dayOf(day);
    final rowHeight = _tileWidth(width, columns) * 3 / 4 + tileSpacing;
    var offset = 0.0;
    for (final row in rows) {
      switch (row) {
        case TimelineDateRow(:final day):
          if (!day.isAfter(target)) return offset;
          offset += dateHeaderHeight;
        case TimelineMealRow():
          offset += rowHeight;
      }
    }
    return offset;
  }

  /// グリッドで、[day] 以前で最初に現れる記録の行が先頭に来るスクロール量。
  /// タイルは正方形なので、行数から直接出せる。
  static double gridOffsetFor(
    DateTime day,
    List<MealLog> logs,
    double width,
    int columns,
  ) {
    final target = _dayOf(day);
    final index = logs.indexWhere(
      (log) => !_dayOf(log.eatenAt).isAfter(target),
    );
    if (index < 0) return 0;
    final tile = _tileWidth(width, columns);
    return gridTopPadding + (index ~/ columns) * (tile + tileSpacing);
  }

  /// [columns] 列に並べたときの1枚の幅
  static double _tileWidth(double width, int columns) =>
      (width - pagePadding * 2 - tileSpacing * (columns - 1)) / columns;

  static DateTime _dayOf(DateTime t) => DateTime(t.year, t.month, t.day);
}
