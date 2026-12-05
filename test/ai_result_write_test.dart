import 'package:flutter_test/flutter_test.dart';
import 'package:koko_meshi/config/constants.dart';
import 'package:koko_meshi/database/local_database.dart';
import 'package:koko_meshi/models/meal_photo.dart';
import 'package:koko_meshi/services/ai_analysis_service.dart';
import 'package:koko_meshi/services/analysis_verdict.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// 解析の結果をいつ書くか。
///
/// 解析は1枚に数十秒かかり、その間に利用者が再解析を頼んだり、名前を
/// 直したりする。書く直前のいまの行を見て決めないと、頼んだことが消える。
final _at = DateTime(2026, 12, 4, 12);

MealPhoto photo({
  String status = 'pending',
  bool skipAi = false,
  String? menuName,
  int? price,
  String? confidence,
  String? candidates,
  String? hint,
}) =>
    MealPhoto(
      id: 'p1',
      mealLogId: 'l1',
      localPath: '/photos/a.jpg',
      aiStatus: status,
      skipAi: skipAi,
      aiMenuName: menuName,
      aiEstimatedPrice: price,
      aiConfidence: confidence,
      aiCandidates: candidates,
      aiHint: hint,
      shotAt: _at,
      createdAt: _at,
    );

MealPhoto completedAs(MealPhoto cur, String name) => AiAnalysisService.withResult(
      cur,
      menuName: name,
      price: 800,
      calories: 600,
      genre: '和食',
    );

/// 詳細画面の「AIで再解析」と同じ書き方
MealPhoto? requestReanalysis(MealPhoto cur, String hint) => cur.copyWith(
      aiStatus: 'pending',
      aiHint: hint,
      clearConfidence: true,
      clearCandidates: true,
    );

void main() {
  group('解析を始めるか', () {
    test('待っている写真は processing にして始める', () {
      for (final status in ['pending', 'failed', 'processing']) {
        final claimed =
            AiAnalysisService.claimForAnalysis(photo(status: status));
        expect(claimed?.aiStatus, 'processing', reason: status);
      }
    });

    test('始めるたびに回数を数える', () {
      final first = AiAnalysisService.claimForAnalysis(photo())!;
      expect(first.aiAttempts, 1);
      final second = AiAnalysisService.claimForAnalysis(
        first.copyWith(aiStatus: 'failed'),
      )!;
      expect(second.aiAttempts, 2);
    });

    test('途中で止まったまま上限まで試した写真は、失敗にしてやり直さない', () {
      final given = AiAnalysisService.giveUpIfStuck(
        photo(status: 'processing'),
      );
      expect(given?.aiStatus, 'failed');
      expect(given?.aiError, contains('再解析'));
      // その間に済んだ・頼み直された写真には触れない
      expect(AiAnalysisService.giveUpIfStuck(photo()), isNull);
      expect(
        AiAnalysisService.giveUpIfStuck(photo(status: 'completed')),
        isNull,
      );
    });

    test('スキップにされた・済んだ写真は始めない', () {
      expect(AiAnalysisService.claimForAnalysis(photo(skipAi: true)), isNull);
      expect(
          AiAnalysisService.claimForAnalysis(photo(status: 'completed')), isNull);
      expect(
          AiAnalysisService.claimForAnalysis(photo(status: 'skipped')), isNull);
    });
  });

  group('結果で置き換える', () {
    test('前の結果の推定値・確からしさ・候補を引き継がない', () {
      final before = photo(
        status: 'processing',
        menuName: '黄色い麺料理',
        price: 1200,
        confidence: 'low',
        candidates: '["黄色い麺料理","ナポリタン"]',
      );
      final after = AiAnalysisService.withResult(
        before,
        menuName: 'ナポリタン',
        price: null, // 今回は値が出なかった
        calories: 700,
        genre: '洋食',
      );
      expect(after.aiStatus, 'completed');
      expect(after.aiMenuName, 'ナポリタン');
      expect(after.aiEstimatedPrice, isNull, reason: '前の 1200 を残さない');
      expect(after.aiConfidence, isNull);
      expect(after.aiCandidates, isNull);
    });

    test('解析中に再解析を頼まれていたら書かない', () {
      final asked = requestReanalysis(photo(status: 'processing'), '冷やし中華')!;
      final written =
          AiAnalysisService.finishIfUnchanged(asked, (c) => completedAs(c, 'ラーメン'));
      expect(written, isNull);
    });
  });

  group('確かめの結果を重ねるか', () {
    const verdict = AnalysisVerdict(
      primary: '味噌ラーメン',
      candidates: ['味噌ラーメン', '担々麺'],
      confidence: AnalysisConfidence.low,
    );

    test('1回目のままなら、確からしさと候補を足す', () {
      final first = completedAs(photo(status: 'processing'), '味噌ラーメン');
      final written = AiAnalysisService.applySecondOpinion(first,
          firstName: '味噌ラーメン', verdict: verdict);
      expect(written?.aiConfidence, 'low');
      expect(written?.candidateNames, ['味噌ラーメン', '担々麺']);
    });

    test('確かめている間に再解析を頼まれていたら書かない', () {
      final first = completedAs(photo(status: 'processing'), '味噌ラーメン');
      final asked = requestReanalysis(first, '担々麺')!;
      expect(
        AiAnalysisService.applySecondOpinion(asked,
            firstName: '味噌ラーメン', verdict: verdict),
        isNull,
      );
    });
  });

  group('DBで通す', () {
    setUpAll(sqfliteFfiInit);
    setUp(() => LocalDatabase.openInMemoryForTest(databaseFactoryFfi));
    tearDown(LocalDatabase.close);

    test('解析中に頼んだ再解析は、解析の結果に消されない', () async {
      await LocalDatabase.insertMealPhoto(photo());

      // 解析が始まる
      await LocalDatabase.patchMealPhoto(
          'p1', AiAnalysisService.claimForAnalysis);
      // 解析している間に、利用者がキーワード付きで再解析を頼む
      await LocalDatabase.patchMealPhoto(
          'p1', (cur) => requestReanalysis(cur, '冷やし中華'));
      // 古い依頼の結果が届く
      final written = await LocalDatabase.patchMealPhoto(
        'p1',
        (cur) => AiAnalysisService.finishIfUnchanged(
            cur, (c) => completedAs(c, 'ラーメン')),
      );

      expect(written, isNull);
      final row = await LocalDatabase.getMealPhoto('p1');
      expect(row?.aiStatus, 'pending', reason: '次の周回で解析される');
      expect(row?.aiHint, '冷やし中華');
      expect(row?.aiMenuName, isNull);
    });

    test('書いたときだけ写真の変更を知らせる', () async {
      await LocalDatabase.insertMealPhoto(photo(status: 'completed'));
      final before = DbChanges.mealPhotos.value;

      await LocalDatabase.patchMealPhoto(
          'p1', AiAnalysisService.claimForAnalysis); // 済んでいるので書かない
      expect(DbChanges.mealPhotos.value, before);

      await LocalDatabase.patchMealPhoto(
          'p1', (cur) => cur.copyWith(userCorrectedName: '冷やし中華'));
      expect(DbChanges.mealPhotos.value, before + 1);
    });

    test('消された写真には書かない', () async {
      final written = await LocalDatabase.patchMealPhoto(
          'missing', (cur) => cur.copyWith(aiStatus: 'completed'));
      expect(written, isNull);
    });
  });

  test('失敗した写真は、上限の回数に達したら自動ではやり直さない', () async {
    sqfliteFfiInit();
    await LocalDatabase.openInMemoryForTest(databaseFactoryFfi);
    addTearDown(LocalDatabase.close);

    await LocalDatabase.insertMealPhoto(
      photo(status: 'failed').copyWith(aiAttempts: 2),
    );
    expect(await LocalDatabase.getFailedAiPhotos(), hasLength(1));

    await LocalDatabase.patchMealPhoto(
      'p1',
      (cur) => cur.copyWith(aiAttempts: AppConstants.aiMaxAttempts),
    );
    expect(await LocalDatabase.getFailedAiPhotos(), isEmpty);
    // 数は DB に残る(アプリを入れ直さないかぎり、起動し直しても同じ)
    expect(
      (await LocalDatabase.getMealPhoto('p1'))?.aiAttempts,
      AppConstants.aiMaxAttempts,
    );
  });
}
