import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/update_service.dart';

/// 出ている新しいバージョン(無ければ null)。一覧の知らせと設定の足元が
/// 同じものを見る。
///
/// 最初に見られたとき(起動して一覧を出したとき)に問い合わせる。
/// 通信するかどうかは [UpdateService.check] が間隔を見て決める。
final appUpdateProvider = AsyncNotifierProvider<AppUpdateNotifier, AppUpdate?>(
  AppUpdateNotifier.new,
);

class AppUpdateNotifier extends AsyncNotifier<AppUpdate?> {
  @override
  Future<AppUpdate?> build() => UpdateService.check();

  /// 間隔を無視して問い合わせ直す(設定から確かめるとき、テスト版の
  /// 受け取りを切り替えたとき)。問い合わせている間も前の結果は出しておく。
  ///
  /// 問い合わせに失敗したら state は AsyncError になる(前の結果は持った
  /// まま)。呼んだ側はそれを見て「確認できませんでした」と伝える
  Future<AppUpdate?> checkNow() async {
    // 起動時の問い合わせがまだなら、終わるのを待つ。あとから終わった
    // 古い結果で上書きされないように
    if (state.isLoading) await future.catchError((Object _) => null);
    final previous = state;
    state = const AsyncLoading<AppUpdate?>().copyWithPrevious(previous);
    final next = await AsyncValue.guard(() => UpdateService.check(force: true));
    state = next.hasError ? next.copyWithPrevious(previous) : next;
    return state.valueOrNull;
  }

  /// この版の知らせを閉じる。次の版が出るまで一覧には出さない
  /// (設定の足元には出し続ける)
  Future<void> dismiss(AppUpdate update) async {
    await UpdateService.dismiss(update.version);
    state = AsyncData(
      AppUpdate(
        version: update.version,
        url: update.url,
        dismissed: true,
        isBeta: update.isBeta,
      ),
    );
  }
}
