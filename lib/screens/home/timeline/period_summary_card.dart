import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../services/meal_stats.dart';
import '../../../theme/app_theme.dart';
import '../diet_advice_screen.dart';

/// カレンダーの日付セルに何を出すか。
/// 既定は記録の有無だけ(点)。数字を常に出すと読み取りづらいので、
/// 合計の「カロリー」「金額」をタップしたときだけその値に切り替える。
enum CalendarMetric { none, calories, price }

/// 表示中の月の合計。カロリーと金額は写真側の推定を積んだもので、
/// 記録側に手入力の合計があればそちらが優先される。
///
/// 記録が無い月でも集計中でも**高さを変えない**。ここが伸縮すると下の
/// カレンダーが上下にずれ、月を送るたびに日付の位置が動いてしまう。
/// 高さを数値で固定するのではなく、常に同じ構造(2セル+補足1行)を
/// 組んで値だけを差し替える。こうすると文字サイズの設定にも追従する。
///
/// 「分析」ボタンは右上に重ねるだけにして、出し入れで高さを変えない。
/// どの月かはすぐ下のカレンダーの見出しで分かるので、ここには書かない。
class PeriodSummaryCard extends StatelessWidget {
  const PeriodSummaryCard({
    super.key,
    required this.summary,
    required this.metric,
    required this.onMetricChanged,
    required this.adviceDay,
    required this.showAdvice,
  });

  final PeriodSummary summary;

  /// いま日付セルに出している値
  final CalendarMetric metric;

  final ValueChanged<CalendarMetric> onMetricChanged;

  /// 分析を開いたときに見せる日
  final DateTime adviceDay;

  /// 右上に「分析」ボタンを出すか([showAdviceButton])
  final bool showAdvice;

  @override
  Widget build(BuildContext context) {
    final s = summary;
    final tokens = KokoTokens.of(context);
    final fmt = NumberFormat('#,###');

    final hasData = !s.isEmpty;
    const noValue = '—';

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
      child: Card(
        child: Stack(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  IntrinsicHeight(
                    child: Row(
                      children: [
                        Expanded(
                          child: _cell(
                            context,
                            label: 'カロリー',
                            value: hasData
                                ? '${fmt.format(s.totalCalories)} kcal'
                                : noValue,
                            cellMetric: CalendarMetric.calories,
                            enabled: hasData,
                          ),
                        ),
                        VerticalDivider(
                          width: 12,
                          thickness: 0.8,
                          color: tokens.hairline,
                        ),
                        Expanded(
                          child: _cell(
                            context,
                            label: '金額',
                            value: hasData
                                ? '¥${fmt.format(s.totalPrice)}'
                                : noValue,
                            cellMetric: CalendarMetric.price,
                            enabled: hasData,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    hasData ? _footerOf(s, fmt) : 'この月の記録はありません',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: hasData ? tokens.textMuted : tokens.textFaint,
                    ),
                    // 2行に折り返すと枠の高さが変わってしまうので1行に収める
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            if (showAdvice)
              Positioned(
                top: 6,
                right: 6,
                child: _AdviceButton(
                  // 記録が無い月は分析のもとが無いので押せなくする
                  onPressed: hasData
                      ? () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) =>
                                DietAdviceScreen(initialDay: adviceDay),
                          ),
                        )
                      : null,
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// 合計の下に出す補足行。値が無い項目は出さない
  /// (食事種別は未設定のまま使われることが多く、「外食0回」を常に出しても
  /// 意味が無いため)。
  static String _footerOf(PeriodSummary s, NumberFormat fmt) {
    final parts = <String>['記録 ${s.recordedDays}日・${s.logCount}回'];
    if (s.eatingOutCount > 0) parts.add('外食 ${s.eatingOutCount}回');
    if (s.dailyAverageCalories != null) {
      parts.add('1日平均 ${fmt.format(s.dailyAverageCalories)}kcal');
    }
    if (s.totalPrice > 0 && s.logCount > 0) {
      parts.add('1食平均 ¥${fmt.format((s.totalPrice / s.logCount).round())}');
    }
    return parts.join('　');
  }

  /// 合計の1項目。タップするとカレンダーの日付セルがその値の表示に切り替わる
  /// (もう一度押すと解除)。[enabled] が false なら値が無いので押せない。
  Widget _cell(
    BuildContext context, {
    required String label,
    required String value,
    required CalendarMetric cellMetric,
    required bool enabled,
  }) {
    final tokens = KokoTokens.of(context);
    final scheme = Theme.of(context).colorScheme;
    final selected = enabled && metric == cellMetric;

    return Material(
      color: selected ? scheme.primaryContainer : Colors.transparent,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: enabled
            ? () => onMetricChanged(selected ? CalendarMetric.none : cellMetric)
            : null,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.8,
                  color: selected
                      ? scheme.onPrimaryContainer
                      : tokens.textFaint,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                value,
                style: tokens.numeral.copyWith(
                  fontSize: 18,
                  color: selected
                      ? scheme.onPrimaryContainer
                      : enabled
                      ? null
                      : tokens.textFaint,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 右上の控えめな「分析」ボタン
class _AdviceButton extends StatelessWidget {
  const _AdviceButton({required this.onPressed});

  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => TextButton.icon(
    onPressed: onPressed,
    icon: const Icon(Icons.auto_awesome_outlined, size: 14),
    label: const Text('分析'),
    style: TextButton.styleFrom(
      visualDensity: VisualDensity.compact,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      minimumSize: const Size(0, 30),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
    ),
  );
}
