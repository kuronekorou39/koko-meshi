import Flutter
import GoogleMaps
import UIKit
import os // os_proc_available_memory

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    provideGoogleMapsApiKey()
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    registerDeviceChannel(engineBridge.pluginRegistry)
  }

  /// 端末の素性(機種識別子・物理メモリ)をFlutter側へ渡す。
  ///
  /// 端末内AIが動くかどうかは実質メモリ量で決まる(Gemma 4 E2B は2.4GBあり、
  /// iOSはアプリ1つが使えるメモリを端末のRAMから割った上限で切る)。ところが
  /// 実機から回収できるのはアプリ内の「AIの記録」だけで、そこに端末の情報が
  /// 無いため「モデルのロードに失敗」の理由が端末なのか実装なのか分けられ
  /// なかった。Androidの同名チャネルは32bit判定に使っており、こちらは
  /// deviceSummary と excludeFromBackup を実装する。
  private func registerDeviceChannel(_ registry: FlutterPluginRegistry) {
    guard let registrar = registry.registrar(forPlugin: "KokoMeshiDevice") else { return }
    let channel = FlutterMethodChannel(
      name: "com.kokomeshi.koko_meshi/device",
      binaryMessenger: registrar.messenger()
    )
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "deviceSummary":
        result(Self.deviceSummary())
      case "excludeFromBackup":
        guard let path = call.arguments as? String else {
          result(FlutterError(code: "bad_args", message: "パスを渡してください", details: nil))
          return
        }
        do {
          try Self.excludeFromBackup(path)
          result(nil)
        } catch {
          result(FlutterError(code: "exclude_failed", message: error.localizedDescription, details: nil))
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  /// 例: `iPhone13,3 / RAM 5.6GB / あと確保できる 2.1GB`。
  ///
  /// 機種名(iPhone 12 Pro 等)への変換表は持たない。識別子のままでも調べれば
  /// 分かるし、表は端末が出るたび古くなる。
  ///
  /// 3つ目は `os_proc_available_memory()`。iOSはアプリ1つが使えるメモリを
  /// 端末のRAMから割った上限で切るので、RAMの量だけでは2.4GBのモデルが
  /// 載るかどうか分からない。Runner.entitlements のメモリ上限の引き上げが
  /// 署名で生きているかどうかも、この値の大きさに出る
  private static func deviceSummary() -> String {
    var info = utsname()
    uname(&info)
    let machine = withUnsafeBytes(of: &info.machine) { raw in
      String(cString: raw.baseAddress!.assumingMemoryBound(to: CChar.self))
    }
    let gb = 1_073_741_824.0
    let ramGB = Double(ProcessInfo.processInfo.physicalMemory) / gb
    let availGB = Double(os_proc_available_memory()) / gb
    return String(format: "%@ / RAM %.1fGB / あと確保できる %.1fGB", machine, ramGB, availGB)
  }

  /// iCloud バックアップから外す。ディレクトリに付けると、中のファイルも
  /// まとめて外れる。
  ///
  /// 端末内AIのモデル(2.4GB)に使う。落とし直せる大きなデータは
  /// バックアップに載せない(Apple の指針)。
  private static func excludeFromBackup(_ path: String) throws {
    var url = URL(fileURLWithPath: path)
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try url.setResourceValues(values)
  }

  /// 地図SDKにAPIキーを渡す。
  ///
  /// キーは .env から Env.xcconfig 経由で Info.plist に埋まっている(生成は Podfile)。
  /// Androidは AndroidManifest の meta-data でSDKが勝手に読むが、iOSは自分で
  /// 呼ぶ必要があり、しかも最初の地図を作るより前でなければならない。
  ///
  /// キーが無くても呼ばずに進む。地図だけが出ない状態になるが、記録や一覧は
  /// そのまま使えるので、ここで落とすより起動させたほうが良い。
  private func provideGoogleMapsApiKey() {
    let key = Bundle.main.object(forInfoDictionaryKey: "GOOGLE_MAPS_API_KEY") as? String
    guard let key, !key.isEmpty else {
      NSLog("[Maps] APIキーが未設定のため地図は表示されません(.env の GOOGLE_MAPS_API_KEY を確認)")
      return
    }
    GMSServices.provideAPIKey(key)
  }
}
