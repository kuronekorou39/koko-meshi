import '../../../models/meal_log.dart';
import '../../../models/meal_photo.dart';

/// 期間の選び方。カスタムは日付を自分で選ぶ
enum MapPeriod {
  week('1週間'),
  month('1ヶ月'),
  threeMonths('3ヶ月'),
  custom('カスタム');

  const MapPeriod(this.label);

  final String label;

  /// [now] から遡ったときの期間の始まり。カスタムは自分で選ぶので null
  DateTime? startFrom(DateTime now) => switch (this) {
    week => now.subtract(const Duration(days: 7)),
    month => DateTime(now.year, now.month - 1, now.day),
    threeMonths => DateTime(now.year, now.month - 3, now.day),
    custom => null,
  };
}

/// マップに出す記録の絞り込み(期間とキーワード)
class MapFilter {
  final DateTime? dateFrom;
  final DateTime? dateTo;

  /// どの選び方で期間を決めたか(チップの選択の表示に使う)
  final MapPeriod? period;
  final String? keyword;

  const MapFilter({this.dateFrom, this.dateTo, this.period, this.keyword});

  bool get isActive =>
      dateFrom != null || (keyword != null && keyword!.isNotEmpty);

  /// 期間で絞っているか
  bool get hasPeriod => dateFrom != null && dateTo != null;

  bool matches(MealLog log, List<MealPhoto> photos) {
    // 日付フィルタ。終わりの日は丸ごと含める(カスタムで選んだ最後の日は
    // 0時を指しているので、1日足してから比べる)
    if (dateFrom != null && log.eatenAt.isBefore(dateFrom!)) return false;
    if (dateTo != null &&
        log.eatenAt.isAfter(dateTo!.add(const Duration(days: 1)))) {
      return false;
    }

    // キーワード
    if (keyword != null && keyword!.isNotEmpty) {
      final kw = keyword!.toLowerCase();
      final menuNames = photos
          .where((p) => p.displayName != null)
          .map((p) => p.displayName!.toLowerCase());
      final genres = photos
          .where((p) => p.aiCuisineGenre != null)
          .map((p) => p.aiCuisineGenre!.toLowerCase());
      final note = log.note?.toLowerCase() ?? '';

      final matched =
          menuNames.any((n) => n.contains(kw)) ||
          genres.any((g) => g.contains(kw)) ||
          note.contains(kw);
      if (!matched) return false;
    }

    return true;
  }

  MapFilter copyWith({
    DateTime? dateFrom,
    DateTime? dateTo,
    MapPeriod? period,
    String? keyword,
    bool clearPeriod = false,
  }) {
    return MapFilter(
      dateFrom: clearPeriod ? null : (dateFrom ?? this.dateFrom),
      dateTo: clearPeriod ? null : (dateTo ?? this.dateTo),
      period: clearPeriod ? null : (period ?? this.period),
      keyword: keyword ?? this.keyword,
    );
  }
}
