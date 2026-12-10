import 'package:flutter_test/flutter_test.dart';
import 'package:koko_meshi/models/meal_log.dart';
import 'package:koko_meshi/models/meal_type.dart';
import 'package:koko_meshi/services/advice_button_rule.dart';

void main() {
  final start = DateTime(2026, 12, 1, 12);

  /// [days] 日に分けた記録。1日に2件ずつ
  List<MealLog> logsOver(int days) => [
    for (var d = 0; d < days; d++)
      for (var i = 0; i < 2; i++)
        MealLog(
          id: 'log${d}_$i',
          mealType: MealType.unset,
          eatenAt: start.add(Duration(days: d, hours: i)),
          createdAt: start,
        ),
  ];

  test('記録のある日が1週間分そろうまでは自動で出さない', () {
    expect(hasEnoughForAdvice(logsOver(adviceUnlockDays - 1)), isFalse);
    expect(hasEnoughForAdvice(logsOver(adviceUnlockDays)), isTrue);
  });

  test('同じ日の記録は1日と数える', () {
    // 6日分で12件あっても足りない
    expect(logsOver(6).length, greaterThanOrEqualTo(adviceUnlockDays));
    expect(hasEnoughForAdvice(logsOver(6)), isFalse);
  });

  test('詳細設定で決めていればそちらに従う', () {
    expect(showAdviceButton(true, const []), isTrue);
    expect(showAdviceButton(false, logsOver(30)), isFalse);
    expect(showAdviceButton(null, logsOver(30)), isTrue);
  });
}
