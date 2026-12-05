import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:background_downloader/background_downloader.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter_gemma/flutter_gemma.dart';
import 'package:flutter_gemma_litertlm/flutter_gemma_litertlm.dart';
import 'package:image/image.dart' as img;
import 'package:path_provider/path_provider.dart';

import 'ai_log.dart';
import 'download_updates.dart';
import 'model_downloader.dart';
import 'serial_lease.dart';

/// 端末内AIのモデル。いまは E2B だけ(PoC で比べた E4B は、8GB 端末で
/// 不安定だったので使っていない)
enum GemmaModelKind {
  e2b(
    label: 'Gemma 4 E2B',
    fileName: 'gemma-4-E2B-it.litertlm',
    // resolve/mainではなくコミットにピン留め(上流が同名で差し替えても
    // expectedBytesとの食い違いで「毎回破損扱い」にならないように)
    url:
        'https://huggingface.co/litert-community/gemma-4-E2B-it-litert-lm/resolve/9262660a1676eed6d0c477ab1a86344430854664/gemma-4-E2B-it.litertlm',
    approxSize: '約2.4GB',
    // HuggingFaceのlfs.size。DL完了後のサイズ検証に使う(過去にDL中断の
    // 追記破損ファイルが「インストール済み」になった実績があるため)
    expectedBytes: 2588147712,
    // visualTokenBudget 1120(画像だけで1120トークン)+プロンプト+出力が
    // 収まるように確保。KVキャッシュ増は2B級では数十MBで8GB端末でも許容
    maxTokens: 3072,
    // 画像1枚の実効解像度を決める(280≈384px相当が既定。1120≈768px相当で
    // 麺の質感など細部に有利。_maxImageSideの768px入力がほぼ1:1で活きる)
    visualTokenBudget: 1120,
  );

  const GemmaModelKind({
    required this.label,
    required this.fileName,
    required this.url,
    required this.approxSize,
    required this.expectedBytes,
    required this.maxTokens,
    required this.visualTokenBudget,
  });

  final String label;
  final String fileName;
  final String url;
  final String approxSize;

  /// 正規モデルファイルの正確なバイト数(DL完了後のサイズ検証用)
  final int expectedBytes;

  final int maxTokens;
  final int visualTokenBudget;
}

enum GemmaInstallSource {
  /// adb push で事前配置されたファイル
  localFile,

  /// パッケージ(background_downloader)によるDL
  network,

  /// 自前DL([ModelDownloader])。iOSはこれ
  selfDownload,
}

/// サンプリングの版。ベンチで効果を比べるために切り替える。
///
/// 既定(0.9/40)は「再解析で毎回違う結果を出す」ために入れたもの。ただし
/// 振れ幅が大きく、同じ写真・同じプロンプトでもカロリーが320→1500のように
/// 変わる。プロンプトの効果を測るには、まずこの揺れを止める必要がある。
enum SamplingVariant {
  /// 本番で使う設定。topKを1(貪欲法)から広げないと、何度やり直しても
  /// まったく同じ文言しか出ない。構造化出力(JSON)が壊れない範囲で
  /// 振れ幅を持たせる
  current('現在', 0.9, 40),
  lowTemp('低温', 0.1, 1);

  const SamplingVariant(this._title, this.temperature, this.topK);

  final String _title;
  final double temperature;
  final int topK;

  /// ベンチの画面に出す名前(「現在 (0.9/40)」)
  String get label => '$_title ($temperature/$topK)';
}

/// 解析に使うプロンプトの版。ベンチで効果を比べるために切り替える。
enum PromptVariant {
  current('現在'),
  withHints('観察ヒント追加');

  const PromptVariant(this.label);

  final String label;
}

/// オンデバイス Gemma 4 (vision, LiteRT-LM) サービス。
/// プロンプトは小型モデル向けの精度対策(ジャンル固定リスト・麺類の観察
/// ヒント)と image_type 判定を含む端末内解析専用版。
class GemmaOnDeviceService {
  GemmaOnDeviceService._();
  static final GemmaOnDeviceService instance = GemmaOnDeviceService._();

  /// AI用に画像を縮小する長辺(px)。プリフィル遅延の支配要因なので小さめに。
  static const _maxImageSide = 768;

  /// cuisine_genreの選択肢。自由記述より固定リストからの選択のほうが
  /// 小型モデルの細粒度分類に強い(MCQ化)。麺類は誤認しやすいので分割。
  static const _genreList =
      'ラーメン、うどん・そば、パスタ、ピザ、寿司、海鮮、和食、丼・定食、カレー、'
      '中華、イタリアン、フレンチ、洋食、焼肉・ステーキ、韓国料理、エスニック、'
      'ファストフード、パン・サンドイッチ、カフェ・スイーツ、居酒屋・鍋、'
      '弁当・惣菜、その他';

  /// 小型モデルに一発でJSONを書かせると、カロリーが「それらしい丸い数字」に
  /// 寄る(実測: 同じ550kcalを連発)。構成要素に分けて積み上げさせると値が
  /// 写真ごとに動くようになる。
  /// (JSONは `_extractJson` が前後の文から救い出すので、前置きがあってよい)
  ///
  /// 観察ステップ(主食・主菜・盛りを先に書かせる)も試したが、料理名の精度は
  /// 上がらず1枚あたり8秒→15秒になっただけだったので入れていない。
  ///
  /// 内訳の例は必ず抽象形にすること。具体的な料理名で例示すると、似た写真で
  /// 例文の中身と合計値をそのまま書き写してくる(実測: 鮭の例文を出したら
  /// 鮭の写真で例文の合計515kcalがそのまま返ってきた)。
  static const _promptBase = '''この写真の料理を特定してください。

【1】内訳: 見えているものを分けて、それぞれのカロリーを積み上げる（1〜2行）
書き方) 〈見えた品〉=〈kcal〉, 〈見えた品〉=〈kcal〉 → 合計〈kcal〉

【2】そのうえでJSONを1つだけ出力する（すべて日本語）:
{
  "image_type": "food",
  "menu_name": "メニュー名（日本語）",
  "estimated_price": 数値（円、整数）,
  "estimated_calories": 数値（kcal、整数）,
  "cuisine_genre": "料理ジャンル"
}

image_typeは次の3つから1つ選んでください:
- "food": 料理・食べ物・飲み物が写っている
- "sensitive": 性的・アダルトな写真、裸や下着姿など露出の多い写真
- "not_food": 上記以外（風景・人物・物など）

注意:
- menu_nameは【1】で挙げた中身と矛盾しない、具体的な料理名にしてください（例: 「味噌ラーメン」「カルボナーラ」）
- menu_nameは必ず1つの料理名に断定してください。「AまたはB」のような併記や、「おそらく」「〜かもしれない」といった推測表現は禁止です。確信が持てない場合も、最も可能性が高い1つの名前だけを書いてください
- 「和風の肉料理」「琥珀色の飲み物」のような、料理名になっていない曖昧な説明は禁止です
- menu_nameに【1】の内訳をそのまま並べないでください。「鮭の塩焼き、ご飯、味噌汁」のような列挙ではなく、「焼き鮭定食」のように1つの料理名・献立名にまとめてください
- 麺料理は、麺の色と太さ・スープの有無・器の形・箸かフォークかを観察して、ラーメン/うどん/そば/パスタ/焼きそばを慎重に区別してください
- 複数の料理が写っている場合はメインの料理名を記載してください
- estimated_caloriesは【1】の合計と一致させてください。盛りが多ければ増やし、少なければ減らしてください
- estimated_priceは、その料理をその場で食べるとしたらいくら払うかを日本の相場で答えてください。撮影状況に食事種別があれば必ず従ってください（外食=店で出る値段 / テイクアウト・出前=中食の値段 / 自炊=材料費）
- cuisine_genreは次のリストから最も近いものを1つだけ選んでください: $_genreList
- 撮影状況（食事種別・場所・時間帯）が与えられている場合は、判断の参考にしてください
- image_typeが"food"でない場合は【1】を省き、JSONだけを返してください。写っているものを短く描写してmenu_nameに入れ、estimated_priceとestimated_caloriesは0、cuisine_genreは「写真」としてください（例: menu_name「夕焼けの海」）''';

  /// 試している追加指示。既定のプロンプトの「注意」に足す形で効果を測る。
  ///
  /// 実測した外れ方から書いた:
  /// - チキン南蛮(タルタルソース)を「鮭」と誤った。揚げ物は魚のフライと
  ///   紛れやすいので、麺類と同じように観察の手がかりを与える
  /// - 弁当を「定食」と呼び、中身を並べた名前になった。容器で判断させる
  /// - パッケージの印字は解析時に1文字7px程度まで潰れるので読めないが、
  ///   大きく写っているときは効くはず。読めないときに創作しないよう、
  ///   「読み取れる場合」と条件を付ける
  static const _promptExtraHints = '''
- 揚げ物は、衣の色と厚み・中身の断面・添えられたソース(タルタル/ウスター/ポン酢)を観察して、唐揚げ・チキン南蛮・とんかつ・白身魚のフライ・エビフライを慎重に区別してください
- 使い捨ての容器やフィルムに入っている場合は弁当・惣菜です。「定食」ではなく「〜弁当」「〜惣菜」のように商品として名前を付けてください
- パッケージやラベルに商品名・カロリーが印字されていて**文字がはっきり読み取れる場合**は、それを最優先で使ってください。読み取れない場合は推測で文字を創作しないでください''';

  /// 測りたいプロンプトの版。
  static const _prompt = _promptBase;
  static const _promptWithHints = '$_promptBase$_promptExtraHints';

  final _random = Random();

  bool _initialized = false;
  InferenceModel? _model;
  InferenceChat? _chat;
  GemmaModelKind? _loadedKind;

  // ─── 貸し出し ───

  late final _lease = SerialLease(onIdle: _disposeModel);

  /// モデルを読み込んだ状態で [run] を実行する。他が使っていれば、
  /// 終わるまで待つ。
  ///
  /// モデルとチャットは1組しか持てない。解析のバッチ・振り返りの生成・
  /// 解析ベンチが同時に使うと、互いのチャットを閉じたり、使っている最中に
  /// 解放したりする(バッチの残りの写真が「未ロード」で失敗していた)。
  /// モデルを使う処理は必ずここを通す。
  ///
  /// [run] にはロードにかかったミリ秒(読み込み済みなら0)が渡る。
  /// 使い終わって [keepLoadedFor] のあいだ誰も使わなければ解放する
  /// (続けて使うときに20秒のロードを繰り返さないための猶予)。
  /// ロードに失敗したら例外を投げる(読み込みかけの分は解放してある)。
  Future<T> withModel<T>(
    Future<T> Function(int loadMs) run, {
    GemmaModelKind kind = GemmaModelKind.e2b,
    Duration keepLoadedFor = Duration.zero,
  }) =>
      _lease.run(
        () async => run(await _load(kind)),
        releaseAfter: keepLoadedFor,
      );

  /// モデルを使っている、または順番を待っている処理があるか
  bool get isBusy => _lease.isBusy;

  /// engine登録(1回だけ)
  Future<void> _ensureInit() async {
    if (_initialized) return;
    // iOS実機の配布ビルドはPCからログを読めない。ネイティブ(LiteRT-LM)側の
    // 失敗理由を例外の文面に載せてもらい、AiLogに残るようにする。
    // Androidは stderr がlogcatに出るので、リダイレクトすると逆に見えなくなる
    litertLmCaptureNativeLog = Platform.isIOS;
    // 画像エンコーダはCPUで動かす。iPhone 12 Pro(RAM 6GB)では、本体2.4GBを
    // 抱えた状態でエンコーダをMetalに載せようとして
    // 「Failed to allocate id<MTLTexture>」で確保に失敗し、推論セッションの
    // 作成ごと落ちていた。エンコーダが動くのは画像1枚につき1回だけなので、
    // ここをCPUに落としてもトークン生成の速度には効かない
    litertLmVisionBackend = Platform.isIOS ? 'cpu' : null;
    await FlutterGemma.initialize(
      inferenceEngines: [LiteRtLmEngine()],
      // 更新ストリームは単一購読なので、broadcast化した同じものを渡す。
      // アプリ側も失敗の詳細を拾うために同じストリームを聞いている
      downloadUpdatesStream: DownloadUpdates.stream,
    );
    _initialized = true;
  }

  /// 指定モデルが端末に既にインストール済みか
  Future<bool> isInstalled(GemmaModelKind kind) async {
    await _ensureInit();
    if (!await FlutterGemma.isModelInstalled(kind.fileName)) return false;
    // パッケージの「インストール済み」は SharedPreferences のフラグだけで、
    // 実体の有無を見ていない。iOSは自前DLしたファイルを外部パスとして
    // 登録しているだけなので、実体が消えるとフラグだけが残る。
    // 「準備できています」と言うのにロードで落ちるのを防ぐため確かめる
    if (Platform.isIOS) {
      final f = File(await _selfDownloadPath(kind));
      return await f.exists() && await f.length() == kind.expectedBytes;
    }
    return true;
  }

  /// 指定モデルをインストール(進捗0-100)。返り値はインストール元。
  /// 端末外部に adb push で事前配置された正規ファイルがあればそれを使い、
  /// 無ければネットワークDLにフォールバック(中断時に追記破損する既知問題に注意)。
  Future<GemmaInstallSource> install(
    GemmaModelKind kind, {
    required void Function(int) onProgress,
  }) async {
    await _ensureInit();
    return _ensureInstalledAndActive(kind, onProgress);
  }

  /// 端末からモデルを消して容量を空ける。
  ///
  /// 使っている処理があれば、終わるのを待ってから読み込んだモデルを閉じて
  /// 消す(貸し出しの列に並ぶ)。adb push で置いた外部の原本には触らない。
  Future<void> uninstall(GemmaModelKind kind) => _lease.run(() async {
        await _ensureInit();
        await _disposeModel();
        if (Platform.isIOS) {
          // 自前で落としたファイル。パッケージには外のパスを登録している
          // だけなので、こちらで消す。消えていれば未インストール扱いになる
          final file = File(await _selfDownloadPath(kind));
          if (await file.exists()) await file.delete();
          try {
            await FlutterGemma.uninstallModel(kind.fileName);
          } catch (e) {
            AiLog.instance.add('登録の削除に失敗(ファイルは消した): $e');
          }
          return;
        }
        await FlutterGemma.uninstallModel(kind.fileName);
      });

  /// 指定モデルをロードしてチャットを準備。ロード所要msを返す。
  /// 別モデルがロード済みなら破棄してから切り替える。[withModel] から呼ぶ。
  Future<int> _load(GemmaModelKind kind) async {
    await _ensureInit();
    if (_loadedKind == kind && _chat != null) return 0;
    await _disposeModel();
    try {
      return await _loadFresh(kind);
    } catch (_) {
      // 途中で失敗すると、読み込んだ分(2GB超)を掴んだまま残る
      // (iOS の「Failed to create conversation」はモデルを読んだあと)
      try {
        await _disposeModel();
      } catch (e) {
        debugPrint('[Gemma] dispose after failed load: $e');
      }
      rethrow;
    }
  }

  Future<int> _loadFresh(GemmaModelKind kind) async {
    // 入っていないモデルをここで落とさない。読み込みの延長で 2.4GB の
    // ダウンロードが黙って始まる(消した直後に解析が回ると落とし直していた)。
    // 落とすのは設定の「ダウンロード」([install])からだけ
    if (!await isInstalled(kind)) {
      throw StateError('${kind.label} が入っていません');
    }
    // アクティブモデルをこのkindに設定(インストール済みならDLはスキップされる)
    await _ensureInstalledAndActive(kind, null);
    // vendorパッチ経由で画像の実効解像度を設定(メッセージ送信時に反映される)
    litertLmVisualTokenBudget = kind.visualTokenBudget;
    // どの設定でロードしたのかを残す。次に失敗したとき、何が効いていないのか
    // ログだけで分かるようにするため
    AiLog.instance.add(
      'ロード開始 ${kind.label}: 本体=gpu / 画像=${litertLmVisionBackend ?? 'gpu'} / '
      'maxTokens=${kind.maxTokens} / 画像トークン=${kind.visualTokenBudget}',
    );
    final sw = Stopwatch()..start();
    _model = await FlutterGemma.getActiveModel(
      maxTokens: kind.maxTokens,
      preferredBackend: PreferredBackend.gpu,
      supportImage: true,
      maxNumImages: 1,
    );
    _chat = await _newChat();
    _loadedKind = kind;
    sw.stop();
    return sw.elapsedMilliseconds;
  }

  /// 毎回シードを変えたチャットを作る。
  ///
  /// flutter_gemma の既定は `topK: 1`(貪欲法) かつ `randomSeed: 1`(固定)で、
  /// 同じ写真を何度解析しても完全に同じ文言しか返ってこない。
  /// 候補を広げたうえで実行ごとにシードを振り直し、再解析すれば表現が変わる
  /// ようにする。数値(価格・カロリー)も揺れるが、そもそも唯一の正解がある
  /// 値ではなく、大きく外れていなければよいという整理。
  Future<InferenceChat> _newChat({
    SamplingVariant sampling = SamplingVariant.current,
  }) =>
      _model!.createChat(
        supportImage: true,
        temperature: sampling.temperature,
        topK: sampling.topK,
        randomSeed: _random.nextInt(1 << 31),
      );

  /// 画像1枚を解析。生テキスト・パース結果・推論msを返す。
  /// [context] に撮影状況(食事種別・場所・時間帯など)を渡すとプロンプトに
  /// 前置される(精度に効く)。
  Future<GemmaAnalysisResult> analyze(
    Uint8List originalBytes, {
    String? context,
    PromptVariant variant = PromptVariant.current,
    SamplingVariant sampling = SamplingVariant.current,
  }) async {
    if (_model == null) {
      throw StateError('モデルが未ロードです');
    }
    // 履歴のクリアではなくチャットごと作り直す。clearHistory はセッションを
    // 同じパラメータで作り直すためシードが変わらず、再解析しても出力が
    // 一字一句同じになってしまう
    await _chat?.close();
    final chat = _chat = await _newChat(sampling: sampling);

    final resized = await compute(resizeForModel, originalBytes);

    final body = switch (variant) {
      PromptVariant.current => _prompt,
      PromptVariant.withHints => _promptWithHints,
    };
    final prompt =
        (context == null || context.isEmpty) ? body : '$context\n\n$body';
    final sw = Stopwatch()..start();
    await chat.addQueryChunk(Message.withImages(
      text: prompt,
      imageBytes: [resized],
      isUser: true,
    ));
    final ModelResponse resp = await chat.generateChatResponse();
    sw.stop();

    final text = resp is TextResponse ? resp.token : resp.toString();
    return GemmaAnalysisResult(
      rawText: text,
      parsed: _extractJson(text),
      inferenceMs: sw.elapsedMilliseconds,
    );
  }

  /// 画像なしでテキストだけ生成する(期間のアドバイスなど)。
  /// 履歴は毎回作り直すので、前の会話に引きずられない。
  Future<String> generateText(String prompt) async {
    if (_model == null) {
      throw StateError('モデルが未ロードです');
    }
    await _chat?.close();
    final chat = _chat = await _newChat();
    await chat.addQueryChunk(Message.text(text: prompt, isUser: true));
    final ModelResponse resp = await chat.generateChatResponse();
    return resp is TextResponse ? resp.token : resp.toString();
  }

  /// 直前のanalyze()と同じ会話にテキストのみの追い質問を送り、生テキストを返す。
  /// 画像がチャット履歴に残っているため、モデルは写真の内容を踏まえて答える
  /// (センシティブ画像のタイトル雰囲気変換に使用)。履歴は次のanalyze()で
  /// クリアされるので、この呼び出しが後続の解析を汚すことはない。
  Future<String> followUpText(String prompt) async {
    final chat = _chat;
    if (chat == null) {
      throw StateError('モデルが未ロードです');
    }
    await chat.addQueryChunk(Message.text(text: prompt, isUser: true));
    final ModelResponse resp = await chat.generateChatResponse();
    return resp is TextResponse ? resp.token : resp.toString();
  }

  /// モデルを解放する。閉じるのに失敗しても、持っていたものは手放した
  /// 扱いにする(次のロードで作り直す)
  Future<void> _disposeModel() async {
    final chat = _chat;
    final model = _model;
    _chat = null;
    _model = null;
    _loadedKind = null;
    try {
      await chat?.close();
    } finally {
      await model?.close();
    }
  }

  // ─── ヘルパー ───

  Future<GemmaInstallSource> _ensureInstalledAndActive(
    GemmaModelKind kind,
    void Function(int)? onProgress,
  ) async {
    var builder = FlutterGemma.installModel(
      modelType: ModelType.gemma4,
      fileType: ModelFileType.litertlm,
    );

    // 事前配置(adb push)があればそれが最優先
    var localPath = await _prePlacedModelPath(kind);
    var source =
        localPath != null ? GemmaInstallSource.localFile : GemmaInstallSource.network;

    // iOSはパッケージのDLが使えないので自分で落として、その場所を登録する。
    // fromFile はファイルをコピーせず外部パスを登録するだけなので、
    // ディスクを二重に食わない([ModelDownloader] のコメントに経緯)
    if (localPath == null && Platform.isIOS) {
      localPath = await _selfDownload(kind, onProgress);
      source = GemmaInstallSource.selfDownload;
    }

    // Androidでは foreground: true → background_downloaderが通知+フォアグラウンド
    // サービスでDLする(非フォアグラウンドWorkManagerの9分タイムアウト→0%リトライ
    // 対策)。必要なPOST_NOTIFICATIONS権限はSmartDownloaderがDL開始前に自動要求する
    builder = localPath != null
        ? builder.fromFile(localPath)
        : builder.fromNetwork(kind.url, foreground: true);
    if (onProgress != null) {
      builder = builder.withProgress(onProgress);
    }
    await builder.install();
    return source;
  }

  /// 自前DLの保存先(iOS だけが使う)。
  ///
  /// Documents ではなく Application Support に置き、iCloud バックアップから
  /// 外す。Documents に置くと 2.4GB が利用者の iCloud バックアップに載る
  /// (落とし直せる大きなデータはバックアップしない、が Apple の指針)。
  /// パッケージのDL先(Documents 直下)とも分かれ、どちらが置いたファイル
  /// なのかが混ざらない
  Future<String> _selfDownloadPath(GemmaModelKind kind) async {
    final dir = await _selfDownloadDir();
    return '${dir.path}/${kind.fileName}';
  }

  bool _selfDownloadDirPrepared = false;

  Future<Directory> _selfDownloadDir() async {
    final support = await getApplicationSupportDirectory();
    final dir = Directory('${support.path}/models');
    if (!_selfDownloadDirPrepared) {
      await dir.create(recursive: true);
      await _excludeFromBackup(dir);
      // 前の版は Documents/models に置いていた。落とし直させないよう移す
      final docs = await getApplicationDocumentsDirectory();
      await moveModelFiles(Directory('${docs.path}/models'), dir);
      _selfDownloadDirPrepared = true;
    }
    return dir;
  }

  static const _deviceChannel =
      MethodChannel('com.kokomeshi.koko_meshi/device');

  /// iCloud バックアップから外す(中のファイルもまとめて外れる)。
  /// 外せなくてもDLは続ける
  Future<void> _excludeFromBackup(Directory dir) async {
    if (!Platform.isIOS) return;
    try {
      await _deviceChannel.invokeMethod<void>('excludeFromBackup', dir.path);
    } catch (e) {
      AiLog.instance.add('モデルの置き場所をバックアップから外せなかった(続行): $e');
    }
  }

  /// [from] のファイルを [to] へ移す(同じボリューム内の rename なので
  /// 2.4GB でも一瞬で済む)。[to] に同じ名前があれば [from] 側を消す
  /// (二重に持たない)。移し終わって空になった [from] は消す。
  /// 移せなかったものは残して続ける
  @visibleForTesting
  static Future<void> moveModelFiles(Directory from, Directory to) async {
    if (!await from.exists()) return;
    await for (final entity in from.list()) {
      if (entity is! File) continue;
      final name = entity.uri.pathSegments.last;
      final target = File('${to.path}/$name');
      try {
        if (await target.exists()) {
          await entity.delete();
        } else {
          await entity.rename(target.path);
          AiLog.instance.add('モデルを移した: $name');
        }
      } catch (e) {
        AiLog.instance.add('モデルを移せなかった(続行): $name $e');
      }
    }
    try {
      await from.delete(); // 空でなければ消えずに残る
    } catch (_) {}
  }

  /// iOS用の自前DL。すでに落ちていればそれを使う(再インストールで
  /// 2.4GBを落とし直させない)。
  Future<String> _selfDownload(
    GemmaModelKind kind,
    void Function(int)? onProgress,
  ) async {
    final destPath = await _selfDownloadPath(kind);
    final dest = File(destPath);
    if (await dest.exists() && await dest.length() == kind.expectedBytes) {
      onProgress?.call(100);
      return destPath;
    }
    // 前回のパッケージ側のDLがバックグラウンドで走り続けていることがある
    // (実測: 失敗しても再enqueueされ、2.4GBを何度も落とし直していた)。
    // 自前DLと二重に通信しないよう止める
    await _cancelPackageDownloads();
    return ModelDownloader.download(
      url: kind.url,
      destPath: destPath,
      expectedBytes: kind.expectedBytes,
      onProgress: onProgress,
    );
  }

  Future<void> _cancelPackageDownloads() async {
    try {
      final ids = await FileDownloader().allTaskIds();
      if (ids.isEmpty) return;
      AiLog.instance.add('残っていたDLタスクを止める: ${ids.length}件');
      await FileDownloader().cancelTasksWithIds(ids);
    } catch (e) {
      AiLog.instance.add('残タスクの停止に失敗(続行): $e');
    }
  }

  /// adb push で配置された正規モデルのパス(存在すれば)。
  /// アプリ自身の外部ファイルディレクトリ `/sdcard/Android/data/<pkg>/files` を見る。
  Future<String?> _prePlacedModelPath(GemmaModelKind kind) async {
    try {
      final dir = await getExternalStorageDirectory();
      if (dir == null) return null;
      final f = File('${dir.path}/${kind.fileName}');
      return await f.exists() ? f.path : null;
    } catch (_) {
      return null;
    }
  }

  /// 別isolateで長辺_maxImageSideにリサイズしJPEGバイトを返す。
  ///
  /// **EXIFの回転を必ず焼き込む。** スマホの写真は縦持ちでも画素は横向きで
  /// 保存され、向きはEXIFのOrientationにしか書かれていない(手元のPixelの
  /// 写真は Orientation=6 = 90°回転が必要だった)。decodeImage はこれを
  /// 適用しないので、焼き込まないとモデルには倒れた画像が渡る。表示側
  /// (FlutterのImage)は回転を適用するため、画面では正しく見えているのに
  /// 解析だけ外すという食い違いになる。
  @visibleForTesting
  static Uint8List resizeForModel(Uint8List bytes) {
    // decodeImage は壊れた/途中で切れたファイルに対して null を返すのではなく
    // 例外を投げることがある。読めないなら加工せず渡して、判断はモデルと
    // 呼び出し側の失敗処理に任せる
    final img.Image? decoded;
    try {
      decoded = img.decodeImage(bytes);
    } catch (e) {
      debugPrint('[Gemma] 画像を読めないのでそのまま渡す: $e');
      return bytes;
    }
    if (decoded == null) return bytes;
    final image = img.bakeOrientation(decoded);
    img.Image out = image;
    if (image.width > _maxImageSide || image.height > _maxImageSide) {
      out = image.width >= image.height
          ? img.copyResize(image, width: _maxImageSide)
          : img.copyResize(image, height: _maxImageSide);
    }
    return Uint8List.fromList(img.encodeJpg(out, quality: 85));
  }

  /// モデル出力の fenced/braces からJSONを救出する。
  static Map<String, dynamic>? _extractJson(String text) {
    if (text.isEmpty) return null;
    final fenced = RegExp(r'```(?:json)?\s*([\s\S]*?)```').firstMatch(text);
    if (fenced != null) {
      final m = _tryDecode(fenced.group(1)!.trim());
      if (m != null) return m;
    }
    final braces = RegExp(r'\{[\s\S]*\}').firstMatch(text);
    if (braces != null) {
      final raw = braces.group(0)!;
      final m = _tryDecode(raw);
      if (m != null) return m;
      final fixed = raw
          .replaceAll(RegExp(r',\s*\}'), '}')
          .replaceAll(RegExp(r',\s*\]'), ']');
      return _tryDecode(fixed);
    }
    return null;
  }

  static Map<String, dynamic>? _tryDecode(String s) {
    try {
      final v = jsonDecode(s);
      return v is Map<String, dynamic> ? v : null;
    } catch (_) {
      return null;
    }
  }
}

class GemmaAnalysisResult {
  final String rawText;
  final Map<String, dynamic>? parsed;
  final int inferenceMs;

  GemmaAnalysisResult({
    required this.rawText,
    required this.parsed,
    required this.inferenceMs,
  });

  // 値の型はモデル任せで、指示どおりに来るとは限らない(価格が "約800円"
  // の文字列で来る、など)。型が違うだけで写真ごと失敗にすると、同じ写真を
  // 毎回やり直すことになるので、読める形なら読む

  String? get menuName => _text(parsed?['menu_name']);
  int? get price => _number(parsed?['estimated_price']);
  int? get calories => _number(parsed?['estimated_calories']);
  String? get genre => _text(parsed?['cuisine_genre']);

  /// 画像の種別判定: "food" / "sensitive" / "not_food"。
  /// 旧プロンプトの結果やモデルがフィールドを省いた場合はnull。
  String? get imageType => _text(parsed?['image_type']);

  static String? _text(Object? value) => switch (value) {
        String s => s,
        num n => n.toString(),
        _ => null,
      };

  /// 数値。文字列で来たら最初の数字を拾う("約800円" → 800、"1,200kcal" →
  /// 1200、全角数字も)。数字が無ければ null
  static int? _number(Object? value) {
    if (value is num) return value.round();
    if (value is! String) return null;
    final ascii = value.replaceAllMapped(
      RegExp('[０-９]'),
      (m) => String.fromCharCode(m[0]!.codeUnitAt(0) - 0xFF10 + 0x30),
    );
    final digits = RegExp(r'\d[\d,]*').firstMatch(ascii)?[0];
    return digits == null ? null : int.tryParse(digits.replaceAll(',', ''));
  }
}
