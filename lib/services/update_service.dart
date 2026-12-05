import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_settings_service.dart';

/// 新しいバージョンが出ていないか調べる。
///
/// Android はストア配布ではないので、更新の通知役がいない。利用者は新版が
/// 出たことを知る手段が無いままになる。配布元(rou39.com)に置いた案内の
/// JSON と自分のバージョンを比べて、アプリ側から知らせる。
///
/// GitHub Releases を直接見ないのは、タグを打った時点で全員に知らせて
/// しまうのを避けるため。案内の JSON は配信の操作をしたときだけ書き換わる
/// (個人サイト側の `scripts/kokomeshi/publish-android.mjs`)。リポジトリを
/// 非公開にしても更新確認が止まらない、という利点もある。
///
/// テスト版の経路もある。設定で「テスト版も受け取る」をオンにした端末だけ
/// update-beta.json も見て、新しいほうを知らせる。全員に配る前に、自分の
/// 端末へアプリ内の更新で入れて確かめるためのもの。
///
/// 案内の JSON(update.json と update-beta.json で共通):
/// ```json
/// {
///   "version": "0.13.1",
///   "release_notes": "変更内容",
///   "apk_url": "https://rou39.com/kokomeshi/kokomeshi-v0.13.1.apk"
/// }
/// ```
///
/// iOS は App Store で配る。更新そのものはストアが届けるが、自動アップデートを
/// 切っている人には気づく手段が無いので、ストアに出ている版と比べて知らせる。
/// 行き先は App Store のページにする(ストアの外へ更新を取りに行かせない)。
class UpdateService {
  UpdateService._();

  /// 公開版・テスト版の案内の取得元(Android)。配布場所を移すときはここを変える
  static const _updateJsonUrl = 'https://rou39.com/kokomeshi/update.json';
  static const _betaJsonUrl = 'https://rou39.com/kokomeshi/update-beta.json';

  /// App Store に出ている版の取得元(iOS)。認証は要らない。
  /// バンドルIDは実行時に取らずに固定する。再署名で入れたビルドは
  /// バンドルIDが書き換わっていることがあり、それだと引き当たらない
  static const _appStoreLookupApi =
      'https://itunes.apple.com/lookup?bundleId=com.rou39.kokomeshi&country=jp';

  /// 調べる間隔。更新はそう頻繁には出ないので、起動のたびには見に行かない
  static const _checkInterval = Duration(hours: 12);

  static const _timeout = Duration(seconds: 8);

  static const _keyLastChecked = 'update_last_checked';
  static const _keyLatestVersion = 'update_latest_version';
  static const _keyLatestUrl = 'update_latest_url';
  static const _keyLatestIsBeta = 'update_latest_is_beta';
  static const _keyDismissed = 'update_dismissed_version';

  /// 前回の結果を含めた、いま出せる更新情報。
  /// 通信せずに読めるので、画面の描画から呼んでよい。
  static Future<AppUpdate?> cached() async {
    final prefs = await SharedPreferences.getInstance();
    final latest = prefs.getString(_keyLatestVersion);
    final url = prefs.getString(_keyLatestUrl);
    if (latest == null || url == null) return null;

    final current = (await PackageInfo.fromPlatform()).version;
    if (!isNewer(latest, current)) return null;

    return AppUpdate(
      version: latest,
      url: url,
      dismissed: prefs.getString(_keyDismissed) == latest,
      isBeta: prefs.getBool(_keyLatestIsBeta) ?? false,
    );
  }

  /// 必要なら問い合わせて、結果を保存する。
  ///
  /// [force] で間隔を無視する(設定画面から手動で確認するとき)。手動の
  /// ときは、問い合わせに失敗したら例外を投げる(前の結果を返すと「最新です」
  /// と出てしまい、通信できなかったことが伝わらない)。自動のときは黙って
  /// 前の結果を返す。どちらも前の結果は消さない
  static Future<AppUpdate?> check({bool force = false}) async {
    final prefs = await SharedPreferences.getInstance();

    if (!force) {
      final last = prefs.getInt(_keyLastChecked);
      if (last != null) {
        final elapsed = DateTime.now().millisecondsSinceEpoch - last;
        if (elapsed < _checkInterval.inMilliseconds) return cached();
      }
    }

    try {
      // 取れなければ例外になり、下で前回の結果を返す。失敗しても前回の
      // 結果は消さない(通信できないことは更新が無いことではない)
      final latest = Platform.isIOS
          ? asRelease(parseAppStoreLookup(await _getJson(_appStoreLookupApi)))
          : await _fetchSelfHosted();

      await prefs.setInt(
        _keyLastChecked,
        DateTime.now().millisecondsSinceEpoch,
      );
      if (latest == null) {
        // 問い合わせは通ったが、出ている版が無い(ストア公開前など)。
        // 前の結果を残すと、もう無い版を知らせ続けてしまう
        await prefs.remove(_keyLatestVersion);
        await prefs.remove(_keyLatestUrl);
        await prefs.remove(_keyLatestIsBeta);
        return null;
      }
      await prefs.setString(_keyLatestVersion, normalize(latest.version));
      await prefs.setString(_keyLatestUrl, latest.url);
      await prefs.setBool(_keyLatestIsBeta, latest.isBeta);
      return await cached();
    } catch (e) {
      if (e is! TimeoutException && e is! SocketException) {
        debugPrint('[Update] failed: $e');
      }
      if (force) rethrow;
      return cached();
    }
  }

  /// Android: 配布元の案内を読む。テスト版を受け取る端末は update-beta.json
  /// も見て、新しいほうを返す
  static Future<ReleaseInfo?> _fetchSelfHosted() async {
    var latest = asRelease(parseManifest(await _getJson(_updateJsonUrl)));
    if (AppSettings.includeBetaUpdates) {
      try {
        final beta = parseManifest(await _getJson(_betaJsonUrl));
        latest = newerOf(latest, asRelease(beta, isBeta: true));
      } catch (e) {
        // テスト版の案内が読めなくても、公開版の確認は続ける。サイトは
        // 存在しないパスにも HTML を 200 で返すので、テスト版を一度も
        // 出していない間は JSON として読めない
        debugPrint('[Update] beta manifest unavailable: $e');
      }
    }
    return latest;
  }

  static Future<Map<String, dynamic>> _getJson(String url) async {
    final response = await http.get(
      Uri.parse(url),
      headers: const {'Cache-Control': 'no-cache'},
    ).timeout(_timeout);
    if (response.statusCode != 200) {
      throw HttpException('${response.statusCode}', uri: Uri.parse(url));
    }
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  /// 案内の JSON から、版と APK の場所を取り出す
  static ({String version, String url})? parseManifest(
      Map<String, dynamic> data) {
    final version = data['version'];
    final url = data['apk_url'];
    if (version is! String || url is! String) return null;
    return (version: version, url: url);
  }

  /// 案内から取り出した版に、テスト版かどうかを添える
  static ReleaseInfo? asRelease(
    ({String version, String url})? manifest, {
    bool isBeta = false,
  }) => manifest == null
      ? null
      : (version: manifest.version, url: manifest.url, isBeta: isBeta);

  /// 2つの案内のうち新しいほう。片方が無ければもう片方。同じ版なら [a]
  /// (公開版を先に渡す。テスト版で確かめた APK をそのまま全員に配ったとき、
  /// 「テスト版」と出し続けないように)
  static ReleaseInfo? newerOf(ReleaseInfo? a, ReleaseInfo? b) {
    if (a == null) return b;
    if (b == null) return a;
    return isNewer(b.version, a.version) ? b : a;
  }

  /// App Store の検索結果から、出ている版とストアのページを取り出す。
  /// 公開前は結果が0件で返ってくるので、そのときは null
  static ({String version, String url})? parseAppStoreLookup(
      Map<String, dynamic> data) {
    final results = data['results'];
    if (results is! List || results.isEmpty) return null;
    final app = results.first;
    if (app is! Map) return null;
    final version = app['version'];
    final url = app['trackViewUrl'];
    if (version is! String || url is! String) return null;
    return (version: version, url: url);
  }

  /// このバージョンの知らせを閉じる。次の版が出るまで出さない
  static Future<void> dismiss(String version) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyDismissed, version);
  }

  /// タグ名からバージョン部分を取り出す。`v0.9.0` → `0.9.0`
  static String normalize(String tag) {
    var s = tag.trim();
    if (s.startsWith('v') || s.startsWith('V')) s = s.substring(1);
    return s;
  }

  /// [candidate] が [current] より新しいか。
  ///
  /// `0.9.0` と `0.10.0` を文字列で比べると 0.9.0 のほうが大きくなるので、
  /// 数値として桁ごとに比べる。数字で始まらない部分(`1.0.0-beta` など)は
  /// 比較の対象にしない
  static bool isNewer(String candidate, String current) {
    final a = _parts(candidate);
    final b = _parts(current);
    for (var i = 0; i < (a.length > b.length ? a.length : b.length); i++) {
      final x = i < a.length ? a[i] : 0;
      final y = i < b.length ? b[i] : 0;
      if (x != y) return x > y;
    }
    return false;
  }

  static List<int> _parts(String version) => normalize(version)
      .split('.')
      .map((s) => int.tryParse(RegExp(r'^\d+').stringMatch(s) ?? '') ?? 0)
      .toList();
}

/// 配布元に出ている版。[isBeta] は update-beta.json から取ったもの
typedef ReleaseInfo = ({String version, String url, bool isBeta});

/// 出ている新しいバージョン。
class AppUpdate {
  const AppUpdate({
    required this.version,
    required this.url,
    required this.dismissed,
    this.isBeta = false,
  });

  final String version;

  /// テスト版(全員に配る前の版)か。テスト版を受け取る端末にだけ出る
  final bool isBeta;

  /// 知らせに出す版の名前。テスト版はそれと分かるようにする
  String get label => isBeta ? 'v$version（テスト版）' : 'v$version';

  /// 更新を取りに行く先。Android は APK そのもの、iOS は App Store のページ
  final String url;

  /// 利用者がこのバージョンの知らせを閉じたか
  final bool dismissed;
}
