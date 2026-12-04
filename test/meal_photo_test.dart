import 'package:flutter_test/flutter_test.dart';
import 'package:koko_meshi/models/meal_photo.dart';

final _at = DateTime(2026, 12, 4, 12);

final analyzed = MealPhoto(
  id: 'p1',
  mealLogId: 'l1',
  localPath: '/photos/a.jpg',
  aiStatus: 'completed',
  aiMenuName: '黄色い麺料理',
  aiEstimatedPrice: 1200,
  aiEstimatedCalories: 800,
  aiCuisineGenre: '洋食',
  aiModel: 'Gemma',
  aiConfidence: 'low',
  aiCandidates: '["黄色い麺料理","ナポリタン"]',
  userCorrectedName: '焼きそば',
  aiHint: '麺',
  shotAt: _at,
  createdAt: _at,
);

void main() {
  test('null を渡した値は元のまま', () {
    final copy = analyzed.copyWith(aiStatus: 'pending');
    expect(copy.aiMenuName, '黄色い麺料理');
    expect(copy.aiConfidence, 'low');
    expect(copy.userCorrectedName, '焼きそば');
  });

  test('clearAiResult は解析の結果だけを消し、手で直した値は残す', () {
    final copy = analyzed.copyWith(clearAiResult: true);
    expect(copy.aiMenuName, isNull);
    expect(copy.aiEstimatedPrice, isNull);
    expect(copy.aiEstimatedCalories, isNull);
    expect(copy.aiCuisineGenre, isNull);
    expect(copy.aiModel, isNull);
    expect(copy.aiConfidence, isNull);
    expect(copy.aiCandidates, isNull);
    expect(copy.userCorrectedName, '焼きそば');
    expect(copy.aiHint, '麺');
  });

  test('消す指定と新しい値を両方渡したら、新しい値が入る', () {
    final copy = analyzed.copyWith(
      clearAiResult: true,
      aiMenuName: 'ナポリタン',
      aiEstimatedPrice: 900,
    );
    expect(copy.aiMenuName, 'ナポリタン');
    expect(copy.aiEstimatedPrice, 900);
    expect(copy.aiEstimatedCalories, isNull, reason: '渡さなかった値は消える');
  });

  test('clearConfidence は確からしさだけを消す', () {
    final copy = analyzed.copyWith(clearConfidence: true);
    expect(copy.aiConfidence, isNull);
    expect(copy.aiCandidates, isNotNull);
    expect(copy.needsNameReview, isFalse);
  });
}
