import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:table_calendar/table_calendar.dart';

import '../../../models/meal_log.dart';
import '../../../models/meal_photo.dart';
import '../../../services/meal_stats.dart';
import '../../../theme/app_theme.dart';
import 'period_summary_card.dart';
import 'timeline_layout.dart';
import 'timeline_widgets.dart';

/// カレンダー表示。上に表示中の月の合計、下に選んだ日の記録を並べる。
///
/// 横長の画面では左にカレンダーだけを置き、高さに合わせて行を縮めて
/// 1か月を丸ごと収める(合計まで積むと電話の横向きでは下が切れる)。
/// 合計と選んだ日の記録は右に回す。
///
/// 選んだ日・表示中の月・日付セルに出す値は一覧のタブが持つ。表示を
/// 切り替えて戻ってきても、同じ月の同じ日のままにするため。
class TimelineCalendar extends StatelessWidget {
  const TimelineCalendar({
    super.key,
    required this.mealLogs,
    required this.photosByLog,
    required this.focusedDay,
    required this.selectedDay,
    required this.metric,
    required this.showAdvice,
    required this.onDaySelected,
    required this.onPageChanged,
    required this.onMetricChanged,
  });

  final List<MealLog> mealLogs;
  final Map<String, List<MealPhoto>> photosByLog;

  /// 表示中の月にある日
  final DateTime focusedDay;
  final DateTime? selectedDay;
  final CalendarMetric metric;

  /// 合計の右上に「分析」ボタンを出すか
  final bool showAdvice;

  final void Function(DateTime selected, DateTime focused) onDaySelected;

  /// 月を送ったとき(上の月の合計も切り替わる)
  final ValueChanged<DateTime> onPageChanged;

  final ValueChanged<CalendarMetric> onMetricChanged;

  static DateTime _dayOf(DateTime t) => DateTime(t.year, t.month, t.day);

  /// 横長の画面で、行を縮めて1か月を収めるのに要る高さ。これより低いと
  /// 日付と下の印が重なる
  static const double _minFillHeight = 300;

  @override
  Widget build(BuildContext context) {
    // 日付ごとにグルーピング
    final grouped = <DateTime, List<MealLog>>{};
    for (final log in mealLogs) {
      grouped.putIfAbsent(_dayOf(log.eatenAt), () => []).add(log);
    }

    final selectedDay = this.selectedDay;
    final selectedLogs = selectedDay != null
        ? (grouped[_dayOf(selectedDay)] ?? <MealLog>[])
        : <MealLog>[];

    final summary = MealStats.forMonth(focusedDay, mealLogs, photosByLog);
    final summaryCard = PeriodSummaryCard(
      summary: summary,
      metric: metric,
      onMetricChanged: onMetricChanged,
      adviceDay: selectedDay ?? focusedDay,
      showAdvice: showAdvice,
    );

    // 選択した日の食事一覧。カレンダーの脇や下は狭いので、1件でも
    // 列に並べて写真を大きく見せる
    final dayList = selectedLogs.isEmpty
        ? Center(
            child: Text(
              selectedDay != null
                  ? '${DateFormat('M月d日', 'ja').format(selectedDay)}の記録はありません'
                  : '日付をタップして記録を表示',
              style: TextStyle(color: KokoTokens.of(context).textFaint),
            ),
          )
        : LayoutBuilder(
            builder: (context, constraints) => MealTileGrid(
              logs: selectedLogs,
              photosByLog: photosByLog,
              columns: TimelineLayout.gridColumnsFor(constraints.maxWidth),
            ),
          );

    return LayoutBuilder(
      builder: (context, constraints) {
        // 横長の画面では縦に積むと一覧の高さが残らないので、左右に分ける
        if (constraints.maxWidth > constraints.maxHeight) {
          // 縮めても日付と印が収まらないほど低いときは、縮めずに送れるようにする
          final fits = constraints.maxHeight >= _minFillHeight;
          final calendar = _buildCalendar(
            context,
            grouped,
            summary,
            fillHeight: fits,
          );
          return Row(
            children: [
              SizedBox(
                width: (constraints.maxWidth * 0.5).clamp(0.0, 420.0),
                child: fits ? calendar : SingleChildScrollView(child: calendar),
              ),
              const VerticalDivider(width: 1),
              Expanded(
                child: Column(
                  children: [
                    summaryCard,
                    Expanded(child: dayList),
                  ],
                ),
              ),
            ],
          );
        }
        return Column(
          children: [
            summaryCard,
            _buildCalendar(context, grouped, summary),
            const Divider(height: 1),
            Expanded(child: dayList),
          ],
        );
      },
    );
  }

  Widget _buildCalendar(
    BuildContext context,
    Map<DateTime, List<MealLog>> grouped,
    PeriodSummary summary, {
    bool fillHeight = false,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = KokoTokens.of(context);

    final range = calendarRange(mealLogs, DateTime.now());
    return TableCalendar<MealLog>(
      locale: 'ja_JP',
      firstDay: range.first,
      lastDay: range.last,
      focusedDay: focusedDay,
      selectedDayPredicate: (day) => isSameDay(selectedDay, day),
      eventLoader: (day) => grouped[_dayOf(day)] ?? [],
      onDaySelected: onDaySelected,
      onPageChanged: onPageChanged,
      // 常に同じ高さの枠を返してセルの高さを一定に保つ(中身が
      // 点だったり数字だったりで行の高さが動かないように)
      calendarBuilders: CalendarBuilders<MealLog>(
        markerBuilder: (context, day, events) =>
            _buildDayMarker(context, day, events, summary),
      ),
      // table_calendarの既定文字色はテーマ非連動(ライトで白文字等)なので
      // 明示的にトークンから指定する
      calendarStyle: CalendarStyle(
        defaultTextStyle: TextStyle(fontSize: 14, color: scheme.onSurface),
        weekendTextStyle: TextStyle(fontSize: 14, color: scheme.onSurface),
        outsideTextStyle: TextStyle(fontSize: 14, color: tokens.textFaint),
        disabledTextStyle: TextStyle(fontSize: 14, color: tokens.textFaint),
        todayTextStyle: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w700,
          color: scheme.primary,
        ),
        selectedTextStyle: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w700,
          color: scheme.onSurface,
        ),
        markerDecoration: BoxDecoration(
          color: scheme.primary,
          shape: BoxShape.circle,
        ),
        markerSize: 6,
        markersMaxCount: 3,
        // 今日は文字色だけで示す(選択の輪郭と競合させない)
        todayDecoration: const BoxDecoration(shape: BoxShape.circle),
        // 選択は塗りつぶさず輪郭にする。塗ると下に出る数字が円の縁に
        // かぶって読めなくなるため
        selectedDecoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: scheme.primary, width: 2),
        ),
      ),
      daysOfWeekStyle: DaysOfWeekStyle(
        weekdayStyle: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: tokens.textMuted,
        ),
        weekendStyle: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: tokens.textMuted,
        ),
      ),
      headerStyle: HeaderStyle(
        formatButtonVisible: false,
        titleCentered: true,
        titleTextStyle: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w700,
          color: scheme.onSurface,
        ),
        leftChevronIcon: Icon(Icons.chevron_left, color: tokens.textMuted),
        rightChevronIcon: Icon(Icons.chevron_right, color: tokens.textMuted),
      ),
      // 渡された高さいっぱいに行を広げる(縮める)
      shouldFillViewport: fillHeight,
      calendarFormat: CalendarFormat.month,
      availableCalendarFormats: const {CalendarFormat.month: '月'},
    );
  }

  /// 日付セルの下に出す表示。高さは常に固定。
  Widget _buildDayMarker(
    BuildContext context,
    DateTime day,
    List<MealLog> events,
    PeriodSummary summary,
  ) {
    final tokens = KokoTokens.of(context);
    const height = 14.0;
    if (events.isEmpty) return const SizedBox(height: height);

    // 既定は「記録があるか」だけを点で示す
    if (metric == CalendarMetric.none) {
      return SizedBox(
        height: height,
        child: Center(
          child: Container(
            width: 5,
            height: 5,
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.primary,
              shape: BoxShape.circle,
            ),
          ),
        ),
      );
    }

    // 数字を出すモードでは点を混ぜない(点と数字が並ぶと読みづらいため)。
    // 0は0のまま出し、値が取れない日(前後の月の日など)は何も出さない
    final key = _dayOf(day);
    final value = metric == CalendarMetric.calories
        ? summary.caloriesByDay[key]
        : summary.priceByDay[key];
    if (value == null) return const SizedBox(height: height);

    final text = metric == CalendarMetric.price
        ? '¥${NumberFormat('#,###').format(value)}'
        : NumberFormat('#,###').format(value);
    return SizedBox(
      height: height,
      child: Center(
        child: Text(
          text,
          style: tokens.numeral.copyWith(fontSize: 9, color: tokens.textMuted),
          maxLines: 1,
          overflow: TextOverflow.visible,
        ),
      ),
    );
  }
}
