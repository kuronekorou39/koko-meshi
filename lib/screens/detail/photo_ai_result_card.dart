import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../database/local_database.dart';
import '../../models/meal_photo.dart';
import '../../providers/app_settings_providers.dart';
import '../../services/app_settings_service.dart';
import '../../services/device_capability.dart';
import '../../theme/app_theme.dart';

/// 写真1枚のAI解析の結果。解析の状態ごとに、結果・進み具合・失敗・案内を出す
class PhotoAiResultCard extends ConsumerWidget {
  const PhotoAiResultCard({
    super.key,
    required this.photo,
    required this.modelMissing,
    required this.onRetry,
    required this.onReanalyze,
    required this.onEditInfo,
  });

  final MealPhoto photo;

  /// 端末内AIのモデルがまだ落とされていないと分かっているか
  final bool modelMissing;

  /// 失敗した・飛ばした写真を、もう一度解析にかける
  final ValueChanged<MealPhoto> onRetry;

  /// 解析済みの写真を、キーワードを足して解析し直す(ダイアログから)
  final ValueChanged<MealPhoto> onReanalyze;

  /// 料理名・価格・カロリーを手で直す
  final ValueChanged<MealPhoto> onEditInfo;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final aiMode = ref.watch(aiModeProvider);
    final tokens = KokoTokens.of(context);
    // AI解析がオフのときは、未解析の写真に「AIオフ + 設定へ」を表示
    if (aiMode == AiAnalysisMode.off && photo.aiStatus != 'completed') {
      return _StatusCard(
        leading: Icon(
          Icons.smart_toy_outlined,
          size: 18,
          color: tokens.textFaint,
        ),
        message: 'AI解析はオフです',
        action: _settingsButton(context),
      );
    }
    // 端末内AIが動かない端末(32bit)では、モデルDLも再解析も意味が無いので
    // 入口ごと出さない。解析済みの結果(別端末で解析したものを復元した等)は
    // 見せる。手で入力すれば記録としては完結する
    if (!DeviceCapability.onDeviceAi && photo.aiStatus != 'completed') {
      return _StatusCard(
        leading: Icon(Icons.phonelink_off, size: 18, color: tokens.textFaint),
        message: 'この端末ではAI解析を使えません',
        detail:
            '端末内AIは64bit(arm64)端末にのみ対応しています。'
            '料理名や価格は手入力で記録できます。',
      );
    }
    switch (photo.aiStatus) {
      case 'completed':
        return _CompletedResult(
          photo: photo,
          onReanalyze: onReanalyze,
          onEditInfo: onEditInfo,
        );
      case 'pending':
      case 'processing':
        // 端末内AIモデルが未ダウンロードだと解析は始まらないので、
        // 「解析中」ではなく設定画面への誘導を出す
        if (aiMode == AiAnalysisMode.onDevice && modelMissing) {
          return _StatusCard(
            leading: Icon(
              Icons.download_for_offline_outlined,
              size: 18,
              color: tokens.textFaint,
            ),
            message: '端末内AIモデルが未ダウンロードです',
            action: _settingsButton(context),
          );
        }
        // pending は順番待ちでしかない。一覧のカードと同じ区別をして、
        // 「一覧では終わって見えるのに詳細だけ解析中」を作らない
        if (photo.aiStatus == 'pending') {
          return _StatusCard(
            leading: Icon(Icons.schedule, size: 18, color: tokens.textFaint),
            message: 'AI解析の順番待ちです',
          );
        }
        return const _StatusCard(
          leading: SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          message: 'AI解析中です',
        );
      case 'failed':
        final scheme = Theme.of(context).colorScheme;
        return _StatusCard(
          leading: Icon(Icons.error_outline, size: 18, color: scheme.error),
          message: '解析に失敗しました',
          messageColor: scheme.error,
          detail: photo.aiError,
          action: TextButton.icon(
            onPressed: () => onRetry(photo),
            icon: const Icon(Icons.refresh, size: 16),
            label: const Text('再解析'),
            style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
          ),
        );
      case 'skipped':
        return _skipped(tokens);
      case 'unavailable':
        // 写真の実体が無いので再解析しても同じ。ボタンは出さない
        return _StatusCard(
          leading: Icon(
            Icons.image_not_supported_outlined,
            size: 18,
            color: tokens.textFaint,
          ),
          message: '写真の実体が見つかりません',
          detail:
              photo.aiError ??
              'この記録の写真ファイルが失われているため、AI解析はできません。'
                  '料理名や価格は手入力で記録できます。',
        );
      default:
        // skipAiがtrueでstatusがcompletedでない場合
        if (photo.skipAi) return _skipped(tokens);
        return _StatusCard(
          leading: Icon(
            Icons.smart_toy_outlined,
            size: 18,
            color: tokens.textFaint,
          ),
          message: 'AI解析は未実行です',
        );
    }
  }

  /// AI解析スキップ時の表示
  Widget _skipped(KokoTokens tokens) => _StatusCard(
    leading: Icon(
      Icons.visibility_off_outlined,
      size: 18,
      color: tokens.textFaint,
    ),
    message: 'AI解析をスキップしました',
    action: TextButton.icon(
      onPressed: () => onRetry(photo),
      icon: const Icon(Icons.auto_awesome_outlined, size: 16),
      label: const Text('解析する'),
      style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
    ),
  );

  Widget _settingsButton(BuildContext context) => TextButton.icon(
    onPressed: () => context.push('/settings'),
    icon: const Icon(Icons.settings_outlined, size: 16),
    label: const Text('設定'),
    style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
  );
}

/// 解析中/失敗/スキップ/オフの共通カード
class _StatusCard extends StatelessWidget {
  const _StatusCard({
    required this.leading,
    required this.message,
    this.messageColor,
    this.action,
    this.detail,
  });

  final Widget leading;
  final String message;
  final Color? messageColor;
  final Widget? action;
  final String? detail;

  @override
  Widget build(BuildContext context) {
    final tokens = KokoTokens.of(context);
    final detail = this.detail;
    return Card(
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 10, action != null ? 8 : 16, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                leading,
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    message,
                    style: TextStyle(
                      fontSize: 13.5,
                      color: messageColor ?? tokens.textMuted,
                    ),
                  ),
                ),
                ?action,
              ],
            ),
            if (detail != null)
              Padding(
                padding: const EdgeInsets.only(left: 26, top: 2, right: 8),
                child: Text(
                  detail,
                  style: TextStyle(fontSize: 12, color: tokens.textFaint),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// 解析完了時の結果表示
class _CompletedResult extends StatelessWidget {
  const _CompletedResult({
    required this.photo,
    required this.onReanalyze,
    required this.onEditInfo,
  });

  final MealPhoto photo;
  final ValueChanged<MealPhoto> onReanalyze;
  final ValueChanged<MealPhoto> onEditInfo;

  @override
  Widget build(BuildContext context) {
    final tokens = KokoTokens.of(context);
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    final isUserCorrected =
        photo.userCorrectedName != null ||
        photo.userCorrectedPrice != null ||
        photo.userCorrectedCalories != null;
    final name = photo.displayName;

    return Card(
      // ブロック全体のリップルを角丸の内側に収める
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (photo.needsNameReview)
            _CandidatePicker(photo: photo, onEditInfo: onEditInfo),
          // 記録本体(メニュー名 + 価格/カロリー)。ここ全体がひとつの編集導線。
          // 別に「編集」ボタンを置くと入口が二重になるため、値そのものを
          // タップさせる形に一本化している
          InkWell(
            onTap: () => onEditInfo(photo),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          name ?? 'メニュー名を追加',
                          style: textTheme.titleLarge?.copyWith(
                            fontSize: 19,
                            height: 1.35,
                            fontWeight: FontWeight.w700,
                            color: name == null ? tokens.textFaint : null,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Padding(
                        padding: const EdgeInsets.only(top: 3),
                        child: Icon(
                          Icons.edit_outlined,
                          size: 18,
                          color: tokens.textMuted,
                        ),
                      ),
                    ],
                  ),

                  // 価格・カロリーは罫線で区切った数値組にして「記録」らしく見せる
                  Container(
                    margin: const EdgeInsets.only(top: 12),
                    padding: const EdgeInsets.only(top: 12),
                    decoration: BoxDecoration(
                      border: Border(
                        top: BorderSide(color: tokens.hairline, width: 0.8),
                      ),
                    ),
                    child: IntrinsicHeight(
                      child: Row(
                        children: [
                          Expanded(
                            child: _StatCell(
                              label: '価格',
                              value: photo.displayPrice == null
                                  ? null
                                  : '¥${NumberFormat('#,###').format(photo.displayPrice)}',
                            ),
                          ),
                          VerticalDivider(
                            width: 28,
                            thickness: 0.8,
                            color: tokens.hairline,
                          ),
                          Expanded(
                            child: _StatCell(
                              label: 'カロリー',
                              value: photo.displayCalories == null
                                  ? null
                                  : '${NumberFormat('#,###').format(photo.displayCalories)} kcal',
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),

          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // 値の出所(AIモデル / ユーザー修正)
                if (isUserCorrected || photo.aiModel != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Row(
                      children: [
                        if (isUserCorrected)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: scheme.secondaryContainer,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              'ユーザー修正済',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: scheme.onSecondaryContainer,
                              ),
                            ),
                          ),
                        const Spacer(),
                        if (photo.aiModel != null)
                          Text(
                            photo.aiModel!,
                            style: TextStyle(
                              fontSize: 11,
                              color: tokens.textFaint,
                            ),
                          ),
                      ],
                    ),
                  ),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () => onReanalyze(photo),
                    icon: const Icon(Icons.refresh, size: 16),
                    label: const Text('AIで再解析'),
                    style: OutlinedButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      minimumSize: const Size(0, 36),
                      textStyle: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 解析が決めきれなかったときの候補。
///
/// AIが何度まわしても答えが割れたか、料理名になっていない言い回しだった
/// 場合に出る。押しつけがましくならないよう、結果カードの上に静かに置いて
/// 無視もできるようにする(既に主候補は採用されているので、選ばなくても
/// 記録としては成立している)。
class _CandidatePicker extends StatelessWidget {
  const _CandidatePicker({required this.photo, required this.onEditInfo});

  final MealPhoto photo;
  final ValueChanged<MealPhoto> onEditInfo;

  /// 候補を選んだときの反映。
  ///
  /// 選んだ名前は手修正として保存する(AIの推測より利用者の選択が上)。
  /// あわせてキーワードにも入れて、次に再解析したときの手がかりにする。
  Future<void> _apply(String name) => LocalDatabase.patchMealPhoto(
    photo.id,
    (cur) => cur.copyWith(
      userCorrectedName: name,
      aiHint: name,
      aiConfidence: 'high',
      clearCandidates: true,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final candidates = photo.candidateNames;
    final tokens = KokoTokens.of(context);
    final scheme = Theme.of(context).colorScheme;

    return Container(
      width: double.infinity,
      color: scheme.surfaceContainerHigh,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.help_outline, size: 16, color: tokens.textMuted),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  candidates.length > 1
                      ? 'AIが決めきれませんでした。近いものを選べます'
                      : 'AIが料理名を絞りきれませんでした',
                  style: TextStyle(fontSize: 12.5, color: tokens.textMuted),
                ),
              ),
            ],
          ),
          if (candidates.length > 1) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final name in candidates)
                  ActionChip(
                    label: Text(name),
                    onPressed: () => _apply(name),
                    visualDensity: VisualDensity.compact,
                  ),
              ],
            ),
          ],
          const SizedBox(height: 6),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => onEditInfo(photo),
              icon: const Icon(Icons.edit_outlined, size: 15),
              label: const Text('自分で入力する'),
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                textStyle: const TextStyle(fontSize: 12.5),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 価格/カロリーの1セル。未入力は「—」にして、編集で埋められることを示す。
class _StatCell extends StatelessWidget {
  const _StatCell({required this.label, this.value});

  final String label;
  final String? value;

  @override
  Widget build(BuildContext context) {
    final tokens = KokoTokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.8,
            color: tokens.textFaint,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          value ?? '—',
          style: tokens.numeral.copyWith(
            fontSize: 17,
            color: value == null ? tokens.textFaint : null,
          ),
        ),
      ],
    );
  }
}
