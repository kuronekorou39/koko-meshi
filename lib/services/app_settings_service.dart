import 'package:shared_preferences/shared_preferences.dart';

import 'map_style.dart';

/// AI解析のモード
/// - off: AI解析を使わない(手動入力のみ)
/// - onDevice: 端末内Gemma(E2B)で解析(オフライン・無料)
enum AiAnalysisMode { off, onDevice }

/// 本文フォント。日本語フォントはサブセット化されないため、同梱すると
/// 1ウェイトあたり数MBかかる。既定の BIZ UDゴシックだけを同梱している。
///
/// Zen角ゴシック New / M PLUS 2 / Noto Sans JP も比較したうえで不採用。
/// 比較のやり直しは tool/fetch_fonts.py のコメントを参照。
enum AppFont {
  bizUdGothic('BIZUDGothic', 'BIZ UDゴシック', 'ユニバーサルデザイン設計。可読性重視'),

  /// 端末既定(同梱フォントを使わない)。機種によって表示が変わる
  system(null, '端末の標準', '同梱フォントを使わず、機種ごとの標準で表示します');

  const AppFont(this.family, this.label, this.description);

  /// pubspec.yaml で宣言したファミリ名。null なら端末既定
  final String? family;
  final String label;
  final String description;
}

/// 記録そのものには要らない、試しに作った機能。
///
/// 一般には出さない。デバッグの画面でだけ切り替えられ、デバッグを出して
/// いる間だけ効く(隠すと一緒に切れる)。増やすときはここに追加すれば、
/// デバッグの画面にも項目が並ぶ。
enum FunFeature {
  trace(
    '軌跡の再生',
    '記録した場所の動きを、地図の上で再生します',
    // 縦向きは上のバー、横向きは左の列で、どちらもフィルタの隣に並ぶ
    'マップのフィルタの隣に、再生ボタンが出ます',
  );

  const FunFeature(this.label, this.description, this.hint);

  final String label;
  final String description;

  /// どこに出るのかの案内。オンにしたあと迷わせないため
  final String hint;
}

/// 初めての人に一度だけ見せる操作の案内。
/// 増やしすぎると読まれなくなるので、無いと先へ進めないものだけにする。
enum CoachTip {
  /// 初めて開いた人へのあいさつ。何ができるのかと、位置情報の扱いを伝える
  welcome('coach_tip_welcome_seen'),

  /// 記録がまだ無いときに、撮影ボタンを教える
  camera('coach_tip_camera_seen'),

  /// 初めてマップを開いたときに、マイプレイスを教える
  myPlaces('coach_tip_my_places_seen'),

  /// 記録ができたあとに、表示の切り替えを教える
  viewMode('coach_tip_view_mode_seen');

  const CoachTip(this.prefsKey);

  final String prefsKey;
}

class AppSettings {
  AppSettings._();

  static SharedPreferences? _prefs;

  static Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();
  }

  // --- AI解析モード(オフ / 端末内) ---
  static const _keyAiMode = 'ai_analysis_mode';

  static AiAnalysisMode get aiMode {
    switch (_prefs?.getString(_keyAiMode)) {
      case 'off':
        return AiAnalysisMode.off;
      default:
        // 'cloud'(廃止済み)や不明値を含め、既定は端末内AI
        return AiAnalysisMode.onDevice;
    }
  }

  static Future<void> setAiMode(AiAnalysisMode mode) async {
    await _prefs?.setString(_keyAiMode, mode.name);
  }

  // --- 地図に出すラベル ---
  static const _keyMapLabels = 'map_label_layers';

  /// 既定は空(まっさらな地図)。自分の記録のピンを主役にするため
  static Set<MapLabelLayer> get mapLabelLayers {
    final names = _prefs?.getStringList(_keyMapLabels);
    if (names == null) return const {};
    return names
        .map((n) => MapLabelLayer.values.where((l) => l.name == n).firstOrNull)
        .whereType<MapLabelLayer>()
        .toSet();
  }

  static Future<void> setMapLabelLayers(Set<MapLabelLayer> layers) async {
    await _prefs?.setStringList(
      _keyMapLabels,
      layers.map((l) => l.name).toList(),
    );
  }

  // --- マップを最初に出す場所 ---
  static const _keyLastMapPosition = 'map_last_position';

  /// 前回マップで取れた現在地(緯度, 経度)。現在地が取れるのを待たずに
  /// 地図を出すための出発点。端末の外には出ない
  static (double, double)? get lastMapPosition {
    final parts = _prefs?.getStringList(_keyLastMapPosition);
    if (parts == null || parts.length != 2) return null;
    final lat = double.tryParse(parts[0]);
    final lng = double.tryParse(parts[1]);
    return lat == null || lng == null ? null : (lat, lng);
  }

  static Future<void> setLastMapPosition(double lat, double lng) async {
    await _prefs?.setStringList(_keyLastMapPosition, ['$lat', '$lng']);
  }

  // --- デバッグ ---
  static const _keyDebugMode = 'debug_mode';
  static const _keyIncludeBetaUpdates = 'include_beta_updates';

  /// デバッグを出しているか(設定のいちばん下のバージョンを5回続けて
  /// タップすると出る)。中身はテスト版の受け取りなど、配る側が自分の端末で
  /// 確かめるためのもので、ふつうの利用には要らない
  static bool get debugMode => _prefs?.getBool(_keyDebugMode) ?? false;

  /// デバッグを出す・隠す。隠すときはテスト版の受け取りも切る
  /// (見えなくなった設定が効いたまま残らないように)
  static Future<void> setDebugMode(bool enabled) async {
    await _prefs?.setBool(_keyDebugMode, enabled);
    if (!enabled) {
      await setIncludeBetaUpdates(false);
      await _prefs?.remove(_keyFunFeatures);
    }
  }

  /// 全員に配る前のテスト版も、更新として受け取るか(Android のみ)。
  /// 既定はオフ。切り替えはデバッグの画面から
  static bool get includeBetaUpdates =>
      _prefs?.getBool(_keyIncludeBetaUpdates) ?? false;

  static Future<void> setIncludeBetaUpdates(bool enabled) async {
    await _prefs?.setBool(_keyIncludeBetaUpdates, enabled);
  }

  // --- 試作の機能(デバッグの中) ---
  static const _keyFunFeatures = 'fun_features';

  /// 有効にしている試作の機能。既定は空(どれも出さない)。
  ///
  /// デバッグを出していなければ空。前の版では設定の升から誰でもオンに
  /// できたので、そのとき保存したものが残っていても効かせない
  static Set<FunFeature> get funFeatures {
    if (!debugMode) return const {};
    final names = _prefs?.getStringList(_keyFunFeatures);
    if (names == null) return const {};
    return names
        .map((n) => FunFeature.values.where((f) => f.name == n).firstOrNull)
        .whereType<FunFeature>()
        .toSet();
  }

  static bool isFunEnabled(FunFeature feature) => funFeatures.contains(feature);

  static Future<void> setFunFeature(FunFeature feature, bool enabled) async {
    final next = {...funFeatures};
    if (enabled) {
      next.add(feature);
    } else {
      next.remove(feature);
    }
    await _prefs?.setStringList(
      _keyFunFeatures,
      next.map((f) => f.name).toList(),
    );
  }

  // --- 書き出す写真に位置情報を含めるか ---
  static const _keyExportExifGps = 'export_exif_gps';

  /// カメラロールへ保存する写真に、記録の位置情報をEXIFで書き込むか。
  ///
  /// 既定はオン。ただし黙っては付けない。オンのときは保存のたびに付けるかを
  /// 尋ねる(写真を誰かに渡すと、食べた場所も一緒に渡ることがあるため)。
  /// オフにすると尋ねずに、いつも付けないで保存する。
  static bool get exportExifGps => _prefs?.getBool(_keyExportExifGps) ?? true;

  static Future<void> setExportExifGps(bool enabled) async {
    await _prefs?.setBool(_keyExportExifGps, enabled);
  }

  // --- 操作の案内 ---

  /// その案内をもう見せたか。一度見せたら二度と出さない
  static bool isCoachTipSeen(CoachTip tip) =>
      _prefs?.getBool(tip.prefsKey) ?? false;

  static Future<void> markCoachTipSeen(CoachTip tip) async {
    await _prefs?.setBool(tip.prefsKey, true);
  }

  static const _keyExportGpsOffHintShown = 'export_gps_off_hint_shown';

  /// 「付けずに保存」を選んだ人に、設定でオフにできることをもう伝えたか
  static bool get exportGpsOffHintShown =>
      _prefs?.getBool(_keyExportGpsOffHintShown) ?? false;

  static Future<void> markExportGpsOffHintShown() async {
    await _prefs?.setBool(_keyExportGpsOffHintShown, true);
  }

  // --- 食事の分析ボタン ---
  static const _keyAdviceButton = 'advice_button';

  /// カレンダーに「分析」ボタンを出すか。詳細設定で決める。
  /// null は自動(記録がそろうまでは出さない。[showAdviceButton])
  static bool? get adviceButton => _prefs?.getBool(_keyAdviceButton);

  /// null を渡すと自動に戻す
  static Future<void> setAdviceButton(bool? shown) async {
    if (shown == null) {
      await _prefs?.remove(_keyAdviceButton);
    } else {
      await _prefs?.setBool(_keyAdviceButton, shown);
    }
  }

  // --- 本文フォント ---
  static const _keyFont = 'app_font';

  static AppFont get font {
    final name = _prefs?.getString(_keyFont);
    // 未設定や、廃止したファミリ名が保存されている場合は既定へ落とす
    return AppFont.values.firstWhere(
      (f) => f.name == name,
      orElse: () => AppFont.bizUdGothic,
    );
  }

  static Future<void> setFont(AppFont font) async {
    await _prefs?.setString(_keyFont, font.name);
  }
}
