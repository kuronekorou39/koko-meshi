import 'package:flutter_test/flutter_test.dart';
import 'package:koko_meshi/services/gemma_ondevice_service.dart';

GemmaAnalysisResult result(Map<String, dynamic> json) => GemmaAnalysisResult(
      modelKind: null,
      rawText: '',
      parsed: json,
      inferenceMs: 0,
    );

/// モデルは値の型を指示どおりに返すとは限らない。型が違うだけで写真ごと
/// 失敗にすると、同じ写真を毎回やり直すことになる。
void main() {
  test('指示どおりの型ならそのまま読む', () {
    final r = result({
      'menu_name': '味噌ラーメン',
      'estimated_price': 900,
      'estimated_calories': 650.6,
      'cuisine_genre': 'ラーメン',
      'image_type': 'food',
    });
    expect(r.menuName, '味噌ラーメン');
    expect(r.price, 900);
    expect(r.calories, 651);
    expect(r.genre, 'ラーメン');
    expect(r.imageType, 'food');
  });

  test('数値が文字列で来たら、最初の数字を拾う', () {
    expect(result({'estimated_price': '約800円'}).price, 800);
    expect(result({'estimated_price': '1,200円'}).price, 1200);
    expect(result({'estimated_calories': '６５０kcal'}).calories, 650,
        reason: '全角数字');
    expect(result({'estimated_price': '800〜1000円'}).price, 800);
  });

  test('読めない値は空にする(例外にしない)', () {
    final r = result({
      'menu_name': ['ラーメン'],
      'estimated_price': '不明',
      'estimated_calories': {'kcal': 600},
      'cuisine_genre': null,
    });
    expect(r.menuName, isNull);
    expect(r.price, isNull);
    expect(r.calories, isNull);
    expect(r.genre, isNull);
  });

  test('料理名が数字だけで来ても文字列にする', () {
    expect(result({'menu_name': 7}).menuName, '7');
  });
}
