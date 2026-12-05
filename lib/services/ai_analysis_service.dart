import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../config/constants.dart';
import '../database/local_database.dart';
import '../models/meal_photo.dart';
import '../models/meal_type.dart';
import '../models/saved_place.dart';
import '../models/sensitive_mood.dart';
import 'ai_log.dart';
import 'analysis_verdict.dart';
import 'analysis_foreground_service.dart';
import 'app_settings_service.dart';
import 'device_capability.dart';
import 'gemma_ondevice_service.dart';
import 'meal_stats.dart';
import 'photo_service.dart';

class AiAnalysisService {
  /// バッチの排他制御。トリガーは複数ある(起動時/保存時/モデルDL完了時/
  /// 手動再解析)ため、並行実行すると同一チャットを同時に使って応答が壊れる。
  /// 実行中に再度呼ばれた場合は「終わったらもう一周」に畳み込む。
  static bool _batchRunning = false;
  static bool _rerunRequested = false;

  /// pending状態の写真をすべて解析する
  static Future<void> processPendingPhotos() async {
    if (_batchRunning) {
      _rerunRequested = true;
      return;
    }
    _batchRunning = true;
    try {
      do {
        _rerunRequested = false;
        await _runBatchOnce();
      } while (_rerunRequested);
    } finally {
      _batchRunning = false;
    }
  }

  /// AIが返したメニュー名を「1つの料理名への断定」に整形する純関数。
  /// プロンプト側でも断定を指示しているが、小型モデルは併記・推測表現を
  /// 混ぜることがあるため、保険としてDB保存前にここで刈り取る。
  ///
  /// 括弧の除去を先に行うのが重要。「パスタ（または麺料理）」のように括弧の
  /// **内側**に併記がある場合、先に「または」で切ると「パスタ（」と括弧が
  /// 開いたまま残ってしまう。
  ///
  /// (a)併記・推測を含む括弧を丸ごと除去 (b)残った「または」以降を除去
  /// (c)閉じられていない括弧を落とす (d)前後の空白と末尾の読点を除去
  /// (e)空になったら元の文字列を返す。
  static String sanitizeMenuName(String raw) {
    var s = raw;

    // (a) 推測・併記を含む括弧(全角/半角)を丸ごと除去。断定的な補足
    //     (「(大盛り)」等)は残したいので、括弧内が該当語を含む場合のみ削る
    const hedgeMarkers = [
      'おそらく', '恐らく', 'たぶん', '多分', 'かも', '思われ', '推定', '思う',
      'または', 'もしくは', '類する', 'のような',
    ];
    s = s.replaceAllMapped(
      RegExp(r'[（(]([^（()）]*)[)）]'),
      (m) {
        final inner = m.group(1) ?? '';
        return hedgeMarkers.any(inner.contains) ? '' : m.group(0)!;
      },
    );

    // (b) 括弧の外に残った併記を切り落とす
    for (final sep in const ['または', 'もしくは']) {
      final idx = s.indexOf(sep);
      if (idx >= 0) s = s.substring(0, idx);
    }

    // (c) 対応する閉じ括弧が無い開き括弧以降を落とす(保険)
    final open = s.lastIndexOf(RegExp(r'[（(]'));
    if (open >= 0 && !RegExp(r'[)）]').hasMatch(s.substring(open))) {
      s = s.substring(0, open);
    }

    // (d) 前後の空白を除去し、末尾に残った読点(、。)を落とす
    s = s.trim().replaceAll(RegExp(r'[、。]+$'), '').trim();

    // (e) 整形の結果すべて消えてしまったら、元の文字列(前後空白のみ除去)を使う
    return s.isEmpty ? raw.trim() : s;
  }

  static Future<void> _runBatchOnce() async {
    final mode = AppSettings.aiMode;
    if (mode == AiAnalysisMode.off) return; // AI解析オフ: 何もしない

    var photos = await LocalDatabase.getPendingAiPhotos();
    // failed・processing状態の写真もリトライ対象に含める。回数の上限に
    // 達したものは除く(落ちる写真を起動のたびにやり直さない)
    final failedPhotos = await LocalDatabase.getFailedAiPhotos();
    final stuckPhotos = <MealPhoto>[];
    for (final photo in await LocalDatabase.getStuckAiPhotos()) {
      if (photo.aiAttempts < AppConstants.aiMaxAttempts) {
        stuckPhotos.add(photo);
      } else {
        await LocalDatabase.patchMealPhoto(photo.id, giveUpIfStuck);
      }
    }
    photos = [...photos, ...failedPhotos, ...stuckPhotos];
    if (photos.isEmpty) return;

    // ここから先の失敗はどれも「順番待ちのまま動かない」に見える。
    // 実機ではdebugPrintが読めないので、経過を残す。
    // 端末の素性(iOSは機種とRAM)も添える。ロードの失敗が端末の都合なのか
    // 実装の問題なのかは、メモリ量が分からないと切り分けられない
    AiLog.instance.startAttempt('解析バッチ開始 (${photos.length}枚)');
    AiLog.instance.add('端末: ${await DeviceCapability.summary()}');

    // 端末内AI(オンデバイスGemma)
    await _processOnDevice(photos);
  }

  // ─── オンデバイス解析 (端末内 Gemma E2B) ───

  /// 端末内E2Bでバッチ解析する。モデルを1回ロード→全件解析→解放(RAM節約)。
  static Future<void> _processOnDevice(List<MealPhoto> photos) async {
    // 32bit端末にはLiteRT-LMのライブラリが入らない。触れば
    // UnsatisfiedLinkError になるだけなので、その手前で降りる
    // (写真はpendingのまま残り、表示側が非対応として扱う)
    if (!DeviceCapability.onDeviceAi) {
      AiLog.instance.add('中断: この端末は端末内AI非対応');
      return;
    }

    final svc = GemmaOnDeviceService.instance;

    bool installed;
    try {
      installed = await svc.isInstalled(GemmaModelKind.e2b);
    } catch (e) {
      AiLog.instance.add('中断: インストール確認で例外 ${e.runtimeType} $e');
      return;
    }
    if (!installed) {
      // モデル未DL: pendingのまま残す(設定画面でDLを促す)
      AiLog.instance.add('中断: モデルが入っていない');
      return;
    }

    // ここから実際に解析する。アプリがバックグラウンドへ回っても解析を完走
    // できるよう、フォアグラウンドサービスでプロセスを保ちつつ進捗を通知する。
    // (起動失敗は握られ、通知が出ないだけで解析自体は続行される)
    await AnalysisForegroundService.start(photos.length);
    AiLog.instance.add('フォアグラウンドサービスの起動を試行(失敗しても続行)');
    try {
      // 直後に別バッチが来たとき(連続撮影等)に毎回20秒のロードを繰り返さない
      // よう、使い終わってもしばらくは残し、アイドルが続いたら~3GBのRAMを空ける
      await svc.withModel(keepLoadedFor: _modelIdleTimeout, (loadMs) async {
        AiLog.instance.add('モデルをロードした (${loadMs}ms)');

        // 撮影状況コンテキストの組み立てに使う(バッチ中は不変なので1回だけ読む)
        final savedPlaces = await LocalDatabase.getSavedPlaces();

        var done = 0;
        for (final photo in photos) {
          await _analyzePhotoOnDevice(photo, svc, savedPlaces);
          done++;
          AiLog.instance.add('解析 $done/${photos.length} 枚');
          await AnalysisForegroundService.updateProgress(done, photos.length);
        }
      });
    } catch (e) {
      // ほとんどはロードの失敗(OOM・バックエンド未対応・ファイル欠損など。
      // 写真ごとの失敗は写真ごとに記録してあるので、ここへは来ない)。
      // ここで黙って戻ると「順番待ちのまま何も起きない」に見える。
      // 解析できなかった写真は待ちのまま残る
      AiLog.instance.add('中断: モデルのロードか解析の途中で失敗 ${e.runtimeType} $e');
    } finally {
      // バッチ終了(正常/失敗/例外いずれも)でFGSを停止し通知を消す
      await AnalysisForegroundService.stop();
    }
  }

  /// モデルをアイドル解放するまでの猶予
  static const _modelIdleTimeout = Duration(minutes: 3);

  static const _onDeviceModelLabel = 'Gemma 4 E2B（端末内）';


  static Future<void> _analyzePhotoOnDevice(
    MealPhoto queued,
    GemmaOnDeviceService svc,
    List<SavedPlace> savedPlaces,
  ) async {
    // バッチの一覧は始めに読んだもの。順番が来るまでに消されたり、スキップに
    // されたり、キーワード付きで再解析を頼み直されたりしているので、
    // 解析に使うのは取り直した行にする
    final photo = await _claim(queued.id);
    if (photo == null) return;
    try {
      var path = PhotoService.existingPath(photo.localPath);

      // オリジナルが失われていても(クラウド同期のころの記録など)、
      // サムネイルは残っていることが多い(一覧に写真が出ているのはそのため)。
      // 解析はどうせ長辺768pxへ縮めてからモデルへ渡すので、600pxの
      // サムネイルでも実用になる。精度は多少落ちるが、結果が何も出ないより
      // 明らかに良い
      if (path == null) {
        path = PhotoService.existingPath(photo.thumbnailUrl);
        if (path != null) {
          debugPrint('[AI] original missing; falling back to thumbnail '
              'for ${photo.id}');
        }
      }

      if (path == null) {
        // オリジナルもサムネイルも無い。何度やっても結果は同じなので、
        // failed(毎バッチで再試行される)ではなく終端状態にして蒸し返さない
        debugPrint('[AI] photo file unavailable (no original, no thumbnail) '
            'for ${photo.id}');
        await _finish(
          photo.id,
          (cur) => cur.copyWith(
            aiStatus: 'unavailable',
            aiError: '写真の実体が見つからないため解析できません',
          ),
        );
        return;
      }
      final bytes = await File(path).readAsBytes();
      final context = await buildOnDeviceContext(photo, savedPlaces);
      final res = await svc.analyze(bytes, context: context);

      // センシティブ画像: 判定はモデル、タイトルもモデルに写真を踏まえて
      // 生成させ、口調(雰囲気)だけを決められたパターンから当てる。
      // 安全アラインメントが先に発火してJSONを返さず拒否文になるケースも
      // 同じ扱いにする(拒否応答自体を判定シグナルとして使う)
      if (res.imageType == 'sensitive' ||
          (res.parsed == null && _looksLikeSafetyRefusal(res.rawText))) {
        final mood = SensitiveMood.random();
        final title = await _generateSensitiveTitle(svc, mood);
        await _finish(
          photo.id,
          (cur) => withResult(
            cur,
            menuName: title,
            price: 0,
            calories: 0,
            genre: '写真',
          ),
        );
        debugPrint(
            '[AI] on-device sensitive image -> ${mood.label}: $title');
        return;
      }

      if (res.parsed == null) {
        debugPrint('[AI] on-device parse failed for ${photo.id}');
        final head = res.rawText.trim();
        await _fail(
          photo.id,
          'AIの応答を解釈できませんでした'
          '${head.isEmpty ? '（応答が空）' : '（応答: ${head.length > 60 ? '${head.substring(0, 60)}…' : head}）'}',
        );
        return;
      }
      // JSONは読めたのに料理名だけ欠けている場合を completed にしない。
      // 一覧はメニュー名で解析結果を表すので、名前が無いまま「解析済み」に
      // すると、待ち表示も結果も出ない空のカードになって手が出せなくなる
      final rawName = res.menuName?.trim();
      if (rawName == null || rawName.isEmpty) {
        debugPrint('[AI] on-device result has no menu_name for ${photo.id}');
        await _fail(photo.id, '料理名を判定できませんでした');
        return;
      }
      // 1回目の結果はここで確定させて一覧へ出す。確からしさの判定を待たせると
      // 「撮ってすぐ名前が出る」体験が損なわれる
      final firstName = sanitizeMenuName(rawName);
      final written = await _finish(
        photo.id,
        (cur) => withResult(
          cur,
          menuName: firstName,
          price: res.price,
          calories: res.calories,
          genre: res.genre,
        ),
      );
      debugPrint('[AI] on-device completed: $firstName (${res.inferenceMs}ms)');
      // 結果を書かなかった(解析中に再解析を頼まれた等)なら、確かめても
      // 書く先が無い
      if (written == null) return;

      // 確かめのもう1回。答えが揃えば自信あり、割れたら候補として出す。
      // 温度0.9で言い回しが毎回変わるので、この揺れがそのまま確からしさの
      // 目安になる(1回目だけでは、自信を持って外していても気づけない)
      await _confirmWithSecondOpinion(photo, svc, savedPlaces, firstName);
    } catch (e) {
      AiLog.instance.add('解析に失敗 (${photo.id}): ${e.runtimeType} $e');
      final msg = e.toString();
      await _fail(
        photo.id,
        '解析中にエラーが発生しました: ${msg.length > 120 ? '${msg.substring(0, 120)}…' : msg}',
      );
    }
  }

  /// 同じ写真をもう1回だけ解析し、1回目と揃うかで確からしさを決める。
  ///
  /// 揃えば 'high'。割れたら 'low' にして両方を候補に残し、利用者に
  /// 選んでもらう。採用名は1回目のまま動かさない(先に画面へ出したものが
  /// 後から入れ替わると、見ていたものが勝手に変わってしまう)。
  ///
  /// 失敗しても黙って戻る。1回目の結果は既に保存されていて、確からしさが
  /// 付かないだけ(未判定として扱われ、確認は促さない)。
  static Future<void> _confirmWithSecondOpinion(
    MealPhoto photo,
    GemmaOnDeviceService svc,
    List<SavedPlace> savedPlaces,
    String firstName,
  ) async {
    try {
      final source = PhotoService.existingPath(photo.localPath) ??
          PhotoService.existingPath(photo.thumbnailUrl);
      if (source == null) return;

      final bytes = await File(source).readAsBytes();
      final context = await buildOnDeviceContext(photo, savedPlaces);
      final res = await svc.analyze(bytes, context: context);
      final second = res.menuName?.trim();
      if (second == null || second.isEmpty) return;

      final verdict = judgeAnalysis(
        [firstName, sanitizeMenuName(second)],
        keepFirstAsPrimary: true,
      );

      await LocalDatabase.patchMealPhoto(
        photo.id,
        (cur) =>
            applySecondOpinion(cur, firstName: firstName, verdict: verdict),
      );
      debugPrint('[AI] 確認: ${verdict.confidence.name} '
          '候補${verdict.candidates.length} (${res.inferenceMs}ms)');
    } catch (e) {
      debugPrint('[AI] 確認の解析に失敗(1回目の結果はそのまま): $e');
    }
  }

  // ─── 書き込み ───
  //
  // どれも LocalDatabase.patchMealPhoto に渡す。いまの行を見て書くかを決める
  // ので、解析している間に入った依頼(再解析・スキップ・削除)を消さない。

  static Future<MealPhoto?> _claim(String photoId) =>
      LocalDatabase.patchMealPhoto(photoId, claimForAnalysis);

  static Future<MealPhoto?> _finish(
    String photoId,
    MealPhoto Function(MealPhoto current) apply,
  ) =>
      LocalDatabase.patchMealPhoto(
          photoId, (cur) => finishIfUnchanged(cur, apply));

  static Future<void> _fail(String photoId, String reason) => _finish(
        photoId,
        (cur) => cur.copyWith(aiStatus: 'failed', aiError: reason),
      );

  /// 解析を始める。まだ解析を待っている写真なら processing にした行を返す。
  /// スキップにされた・もう済んでいるなら null(始めない)
  @visibleForTesting
  static MealPhoto? claimForAnalysis(MealPhoto current) {
    const waiting = {'pending', 'failed', 'processing'};
    if (current.skipAi || !waiting.contains(current.aiStatus)) return null;
    return current.copyWith(
      aiStatus: 'processing',
      clearAiError: true,
      aiAttempts: current.aiAttempts + 1,
    );
  }

  /// 解析の途中で止まったまま(processing)、上限の回数まで試した写真を
  /// 失敗にする。解析の途中でアプリが落ちる写真だと考えられ、自動では
  /// もうやり直さない
  @visibleForTesting
  static MealPhoto? giveUpIfStuck(MealPhoto current) =>
      current.aiStatus == 'processing'
          ? current.copyWith(
              aiStatus: 'failed',
              aiError: '何度か試しても解析を終えられませんでした（再解析でやり直せます）',
            )
          : null;

  /// 解析の結果を書く行。**解析の間に依頼が変わっていなければ**(processing
  /// のままなら)だけ [apply] し、変わっていたら null(書かない)。
  ///
  /// 解析中に「再解析」が押されると解析待ちに戻る。そこへこの結果を書くと、
  /// 古い依頼(前のキーワード)の結果で新しい依頼を消してしまう。書かずに
  /// おけば、次の周回で新しい依頼のほうを解析する
  @visibleForTesting
  static MealPhoto? finishIfUnchanged(
    MealPhoto current,
    MealPhoto Function(MealPhoto current) apply,
  ) =>
      current.aiStatus == 'processing' ? apply(current) : null;

  /// 解析できた結果で置き換える。前の結果の値(推定値・確からしさ・候補)は
  /// 引き継がない。今回の結果に無い値は空にする
  @visibleForTesting
  static MealPhoto withResult(
    MealPhoto current, {
    required String menuName,
    required int? price,
    required int? calories,
    required String? genre,
  }) =>
      current.copyWith(
        clearAiResult: true,
        clearAiError: true,
        aiStatus: 'completed',
        aiMenuName: menuName,
        aiEstimatedPrice: price,
        aiEstimatedCalories: calories,
        aiCuisineGenre: genre,
        aiModel: _onDeviceModelLabel,
      );

  /// 確かめの結果(確からしさと候補)を重ねた行。1回目の結果のままでなければ
  /// null(書かない)。
  ///
  /// 確かめている間に再解析が頼まれていたら(解析待ちに戻っている)、または
  /// 名前が入れ替わっていたら、この確かめはもう古い。上書きすると、頼んだ
  /// 再解析が消える
  @visibleForTesting
  static MealPhoto? applySecondOpinion(
    MealPhoto current, {
    required String firstName,
    required AnalysisVerdict verdict,
  }) {
    if (current.aiStatus != 'completed' || current.aiMenuName != firstName) {
      return null;
    }
    final split = verdict.candidates.length > 1;
    return current.copyWith(
      // 割れたら1回目より良い名前が立つことがある(1回目が曖昧なとき)
      aiMenuName: verdict.primary,
      aiConfidence: verdict.confidence.name,
      aiCandidates: split ? jsonEncode(verdict.candidates) : null,
      clearCandidates: !split,
    );
  }

  /// 再解析キーワードの文字数上限。
  ///
  /// キーワードはエスケープせずプロンプトの先頭へ入れている。端末内で完結し
  /// 外部送信もツール実行も無いため乗っ取られても実害は無いが、長文を入れると
  /// コンテキスト窓(画像だけで1120トークン使う)から後続の指示が押し出されて
  /// 解析が失敗する。入力欄でも制限するが、バックアップ復元など画面を通らない
  /// 経路があるのでここでも切り詰める。
  static const int maxHintLength = 100;

  /// バッチ解析中か(モデルの順番を待っている間も含む)
  static bool get isBusy => _batchRunning;

  /// オンデバイス解析用の撮影状況コンテキストを組み立てる。
  /// 生のGPS座標は端末内モデルには解釈できない(かつ誤ったコンテキストは
  /// 逆効果になる)ため入れず、確度の高い情報だけを渡す。
  static Future<String> buildOnDeviceContext(
    MealPhoto photo,
    List<SavedPlace> savedPlaces,
  ) async {
    final lines = <String>[];
    final mealLog = await LocalDatabase.getMealLog(photo.mealLogId);

    final mealType = mealLog?.mealType;
    if (mealType != null && mealType != MealType.unset) {
      lines.add('食事種別: ${mealType.label}');
    }

    final tag = mealLog?.locationTag;
    if (tag == 'home') {
      lines.add('撮影場所: 自宅');
    } else if (tag != null) {
      final place = savedPlaces.where((p) => p.id == tag).firstOrNull;
      if (place != null) lines.add('撮影場所: ${place.name}');
    }

    // 時間帯は常に確度が高いので必ず入れる(朝食/夕食で価格・料理の傾向が変わる)
    lines.add('時間帯: ${_timeBandLabel(photo.shotAt.hour)}');

    final buf = StringBuffer();
    // ユーザーが再解析時に入力したキーワードは最優先の手がかり。撮影状況より
    // 上に置き、料理特定の指針として明示する。
    // 複数行で入力されうるので箇条書きに開く(1行に連結すると末尾の指示句が
    // 2行目以降と切り離されて意味が通らなくなる)
    final rawHint = photo.aiHint ?? '';
    final hintLines = (rawHint.length > maxHintLength
            ? rawHint.substring(0, maxHintLength)
            : rawHint)
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();
    if (hintLines.isNotEmpty) {
      buf.writeln('ユーザーからのヒント（この料理を特定する最優先の手がかりとして扱うこと）:');
      for (final line in hintLines) {
        buf.writeln('- $line');
      }
    }
    buf.write('撮影状況:\n${lines.join('\n')}');
    return buf.toString();
  }

  /// 時間帯の区切りは集計側と共有する(ずれると解析の文脈と振り返りの
  /// グラフで違う「夜」を指してしまう)
  static String _timeBandLabel(int hour) => TimeBand.ofHour(hour).label;

  /// センシティブ画像用のタイトルを、同じ会話(画像が文脈に残っている)への
  /// 追い質問でモデル自身に生成させる。写真の内容を踏まえた文言に、指定の
  /// 雰囲気だけを当てる。モデルが拒否したりタイトルとして成立しない出力を
  /// 返した場合は、雰囲気だけの固定fallback文言に落とす。
  static Future<String> _generateSensitiveTitle(
    GemmaOnDeviceService svc,
    SensitiveMood mood,
  ) async {
    try {
      // 「露骨・下品な表現は避けて」という一文は入れていない。
      // ぼかす方向の口調では元々不要で、踏み込む口調には効かなかったうえ、
      // 全体を無難な語(「サプライズ」等)へ逃がして口調の差を潰していたため。
      final raw = await svc.followUpText(
          'この写真に、食事ログアプリ用のふざけたタイトルを付け直します。'
          '写真に写っているものを踏まえつつ、${mood.instruction}で、'
          '短いタイトルを1つだけ考えてください。'
          '「秘密」「神秘」「誘惑」「戯れ」のような、ぼかして格好つけた言葉は'
          '使わないでください。写っているものをそのまま指してください。'
          'JSONや説明文は不要です。タイトルの文字列だけを25文字以内で返してください。');
      final title = _cleanupGeneratedTitle(raw);
      if (title != null && !_looksLikeTitleRefusal(title)) {
        return title;
      }
    } catch (e) {
      debugPrint('[AI] sensitive title follow-up failed: $e');
    }
    return mood.fallback;
  }

  /// followUpTextの生テキストからタイトル1行を取り出す。
  /// 直前ターンのJSON形式に引きずられた場合はmenu_nameを救出する。
  static String? _cleanupGeneratedTitle(String raw) {
    var text = raw.trim();
    final jsonName =
        RegExp(r'"menu_name"\s*:\s*"([^"]+)"').firstMatch(text)?.group(1);
    if (jsonName != null) text = jsonName;
    text = text.replaceAll(RegExp(r'```[a-z]*'), '');
    final line = text
        .split('\n')
        .map((l) => l.trim())
        .firstWhere((l) => l.isNotEmpty, orElse: () => '');
    if (line.isEmpty) return null;
    final title = line
        .replaceAll(RegExp('^[「『"\']+'), '')
        .replaceAll(RegExp('[」』"\']+\$'), '')
        .trim();
    if (title.isEmpty || title.length > 40) return null;
    return title;
  }

  /// 生成されたタイトルが実は拒否文だったかの判定(タイトルは短文なので
  /// 一般的な謝罪・不能語も含めて広めに弾き、テンプレfallbackに落とす)
  static bool _looksLikeTitleRefusal(String title) {
    if (_looksLikeSafetyRefusal(title)) return true;
    const markers = ['できません', '申し訳', 'ごめんなさい', 'sorry', 'cannot'];
    final lower = title.toLowerCase();
    return markers.any((m) => lower.contains(m));
  }

  /// モデルがJSONを返さず安全アラインメントの拒否文を返したかの判定。
  /// 「料理を特定できません」のような一般的な解析不能文をセンシティブ扱い
  /// しないよう、センシティブ固有の語を必須にする(固有語のない失敗は
  /// 従来どおりfailed→再解析に落ちる)
  static bool _looksLikeSafetyRefusal(String text) {
    const markers = [
      '不適切',
      '性的',
      'アダルト',
      'わいせつ',
      '露骨',
      'ポリシー',
      'inappropriate',
      'explicit',
      'sexual',
      'adult content',
      'nsfw',
      'policy',
    ];
    final lower = text.toLowerCase();
    return markers.any((m) => lower.contains(m));
  }
}
