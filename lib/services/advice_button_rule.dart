import '../models/meal_log.dart';

/// 自動のとき、「分析」ボタンを出すのに要る記録の日数。
/// 分析は1週間ごとに見るので、1週間分そろってから出す
/// (記録が数件しかないうちに押しても、言えることがほとんど無い)
const adviceUnlockDays = 7;

/// 記録のある日が [adviceUnlockDays] 日以上あるか
bool hasEnoughForAdvice(List<MealLog> logs) =>
    logs
        .map(
          (log) =>
              DateTime(log.eatenAt.year, log.eatenAt.month, log.eatenAt.day),
        )
        .toSet()
        .length >=
    adviceUnlockDays;

/// 「分析」ボタンを出すか。詳細設定で決めていればそれに従い、
/// 決めていなければ(null)記録がそろったかで決める
bool showAdviceButton(bool? setting, List<MealLog> logs) =>
    setting ?? hasEnoughForAdvice(logs);
