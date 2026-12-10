import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/ai_analysis_service.dart';
import '../services/app_settings_service.dart';

/// 現在の本文フォント。設定画面で変えるとテーマが作り直されてアプリ全体に反映される。
/// 永続化は [AppSettings.setFont] が担当し、この Provider は表示用の現在値を持つ。
final appFontProvider = StateProvider<AppFont>((ref) => AppSettings.font);

/// カレンダーの「分析」ボタンを出すか。null は自動。詳細設定で切り替えると
/// カレンダーにすぐ反映される。永続化は [AppSettings.setAdviceButton] が担当する。
final adviceButtonProvider =
    StateProvider<bool?>((ref) => AppSettings.adviceButton);

/// 有効にしている試作の機能。デバッグの画面で切り替えると、置き場所
/// (マップなど)にすぐ反映される。永続化は [AppSettings.setFunFeature] が担当する。
final funFeaturesProvider =
    StateProvider<Set<FunFeature>>((ref) => AppSettings.funFeatures);

/// AI解析のオン・オフ。一覧の「AI解析はオフ」の表示などが、切り替えた
/// その場で変わるように provider で持つ。永続化は [AppSettings.setAiMode]。
final aiModeProvider =
    NotifierProvider<AiModeNotifier, AiAnalysisMode>(AiModeNotifier.new);

class AiModeNotifier extends Notifier<AiAnalysisMode> {
  @override
  AiAnalysisMode build() => AppSettings.aiMode;

  Future<void> set(AiAnalysisMode mode) async {
    await AppSettings.setAiMode(mode);
    state = mode;
    // オフの間に撮った写真が待っている。オンに戻したら解析を始める
    // (次に何かを保存するまで始まらないと、待ちのまま止まって見える)
    if (mode != AiAnalysisMode.off) {
      unawaited(AiAnalysisService.processPendingPhotos().catchError(
          (Object e) => debugPrint('[AI] 解析を始められませんでした: $e')));
    }
  }
}
