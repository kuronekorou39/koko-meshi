/// アプリ全体の定数
class AppConstants {
  AppConstants._();

  /// アプリ名
  static const appName = 'ココメシ';

  /// プライバシーポリシー。ストアの登録にも同じURLを書く
  /// (本文は portfolio-rou39-dev の frontend/public/kokomeshi/ にある)
  static const privacyPolicyUrl =
      'https://rou39.com/kokomeshi/privacy-policy.html';

  /// グルーピング: 同一食事と判定するGPS半径（メートル）
  static const groupingRadiusMeters = 50.0;

  /// グルーピング: 同一食事と判定する時間差（時間）
  static const groupingTimeWindowHours = 2;

  /// マイプレイス: その場所でのこととみなす半径（メートル）。
  /// 記録に場所のタグを付けるときと、地図でその場所のピンにまとめるときに使う
  static const myPlaceRadiusMeters = 100.0;

  /// AI解析用の画像リサイズ最大幅
  static const aiImageMaxWidth = 1080;

  /// 1枚の写真を自動で解析しにいく回数の上限。失敗した写真(と、解析中に
  /// アプリが落ちて processing のまま残った写真)はバッチのたびにやり直す
  /// ので、上限が無いと、落ちる写真があるかぎり起動のたびに落ちる。
  /// 手で「再解析」を押せば数え直す
  static const aiMaxAttempts = 3;

  /// サムネイルの最大幅（フォールバック表示用に十分な品質を確保）
  static const thumbnailMaxWidth = 600;
}
