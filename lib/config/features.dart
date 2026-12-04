/// ビルド時に切り替える機能フラグ。
class AppFeatures {
  AppFeatures._();

  /// 周辺の店舗検索(Google Places)を出すか。**配布ビルドでは無効。**
  ///
  /// Places は従量課金で、利用者が増えるほど費用が比例して増える。無料で
  /// 配っているアプリに素で載せると、使われるほど赤字が膨らむ形になる。
  /// 収益化の形(誰がその費用を負担するのか)が決まるまでは、開発者の手元
  /// でだけ動かして仕様を詰める。
  ///
  /// 有効にしてビルドする:
  ///     flutter build apk --release --dart-define=PLACE_SEARCH=true \
  ///       --target-platform android-arm64,android-arm
  ///
  /// CIのリリースビルド(.github/workflows/release.yml)は渡していないので、
  /// 配布物では検索のボタンごと出ない(「準備中」の表示は App Review で
  /// 差し戻しの対象になるので置かない)。
  static const placeSearch =
      bool.fromEnvironment('PLACE_SEARCH', defaultValue: false);

  /// 解析ベンチ(プロンプトの効果を測る画面)を設定に出すか。
  ///
  /// 元は kDebugMode だけで出していたが、開発ビルドは別アプリ(.dev)で
  /// データベースも別なので記録が空で、実データでは測れなかった。
  /// リリースビルドでも旗を立てれば開けるようにする。
  ///
  ///     flutter build apk --release --dart-define=ANALYSIS_BENCH=true \
  ///       --target-platform android-arm64,android-arm
  static const analysisBench =
      bool.fromEnvironment('ANALYSIS_BENCH', defaultValue: false);
}
