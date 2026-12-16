import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../../../models/meal_type.dart';
import '../../../theme/meal_type_style.dart';

/// 円いマーカーの中心を、地図上の点に合わせる
const markerAnchorCenter = Offset(0.5, 0.5);

/// 描いたマーカーを覚えておく。記録が変わるたびに全部のピンを作り直すので、
/// 同じ絵(種別・件数・色・解像度が同じ)は描き直さない
final _drawn = <Object, Future<BitmapDescriptor>>{};

Future<BitmapDescriptor> _cached(
  Object key,
  Future<BitmapDescriptor> Function() draw,
) {
  final hit = _drawn[key];
  if (hit != null) return hit;
  final drawing = draw();
  _drawn[key] = drawing;
  // 描けなかったものは覚えない(次に描き直す)
  drawing.then<void>(
    (_) {},
    onError: (Object _) {
      _drawn.remove(key);
    },
  );
  return drawing;
}

/// 1件で立てる記録のピン。食事の種別の色の円に、種別のアイコンを白で描く。
/// (Google の既定のピンの色相では、種別の色をアプリとそろえられない)
Future<BitmapDescriptor> mealTypeMarker(
  MealType type, {
  required double devicePixelRatio,
}) => _cached((
  'meal',
  type,
  devicePixelRatio,
), () => _drawMealTypeMarker(type, devicePixelRatio));

Future<BitmapDescriptor> _drawMealTypeMarker(MealType type, double dpr) async {
  final size = 30.0 * dpr;
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder, Rect.fromLTWH(0, 0, size, size));
  final center = Offset(size / 2, size / 2);
  final radius = size / 2 - 1.5 * dpr;

  canvas.drawCircle(center, radius, Paint()..color = type.onMap);
  canvas.drawCircle(
    center,
    radius,
    Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2 * dpr,
  );
  _paintIcon(canvas, _mapIcon(type), 16 * dpr, center);

  return _toDescriptor(recorder, size, size, dpr);
}

/// ピンに描くアイコン。種別を決めていない記録はほかの画面では種別を出さない
/// ので、地図でも「？」にせず、食事のふつうの印にする
IconData _mapIcon(MealType type) =>
    type == MealType.unset ? Icons.restaurant : type.icon;

/// 近い記録をまとめたピン。[color] の円に件数を白で描く。
/// 件数の桁が増えるほど少し大きくする
Future<BitmapDescriptor> clusterMarker(
  int count,
  Color color, {
  required double devicePixelRatio,
}) => _cached(
  // 100件より上はどれも「99+」なので同じ絵
  ('cluster', math.min(count, 100), color, devicePixelRatio),
  () => _drawClusterMarker(count, color, devicePixelRatio),
);

Future<BitmapDescriptor> _drawClusterMarker(
  int count,
  Color color,
  double dpr,
) async {
  final label = count > 99 ? '99+' : '$count';
  final size = (label.length < 2 ? 34.0 : 38.0) * dpr;
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder, Rect.fromLTWH(0, 0, size, size));
  final center = Offset(size / 2, size / 2);
  final radius = size / 2 - 1.5 * dpr;

  canvas.drawCircle(center, radius, Paint()..color = color);
  canvas.drawCircle(
    center,
    radius,
    Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5 * dpr,
  );

  final text = TextPainter(
    text: TextSpan(
      text: label,
      style: TextStyle(
        fontSize: (label.length < 3 ? 14 : 12) * dpr,
        color: Colors.white,
        fontWeight: FontWeight.w800,
      ),
    ),
    textDirection: ui.TextDirection.ltr,
  )..layout();
  text.paint(canvas, center - Offset(text.width / 2, text.height / 2));
  text.dispose();

  return _toDescriptor(recorder, size, size, dpr);
}

/// マイプレイスのマーカー。まとめた記録があれば右上に件数を出す。
/// [devicePixelRatio] は画面の値(地図の上で滲まない解像度で描く)
Future<BitmapDescriptor> countBadgeMarker(
  IconData icon,
  int count, {
  required double devicePixelRatio,
  required ColorScheme colors,
}) => _cached(
  (
    'badge',
    icon,
    // 100件より上はどれも「99+」なので同じ絵
    math.min(count, 100),
    devicePixelRatio,
    colors.primary,
    colors.error,
  ),
  () => createCountBadgeMarker(
    icon,
    count,
    devicePixelRatio: devicePixelRatio,
    colors: colors,
  ),
);

void _paintIcon(Canvas canvas, IconData icon, double fontSize, Offset center) {
  final painter = TextPainter(
    text: TextSpan(
      text: String.fromCharCode(icon.codePoint),
      style: TextStyle(
        fontSize: fontSize,
        fontFamily: icon.fontFamily,
        package: icon.fontPackage,
        color: Colors.white,
      ),
    ),
    textDirection: ui.TextDirection.ltr,
  )..layout();
  painter.paint(canvas, center - Offset(painter.width / 2, painter.height / 2));
  painter.dispose();
}

/// 件数バッジ付きのマーカー(マイプレイスにまとめた記録)を描く。
/// [devicePixelRatio] は画面の値(地図の上で滲まない解像度で描く)
Future<BitmapDescriptor> createCountBadgeMarker(
  IconData icon,
  int count, {
  required double devicePixelRatio,
  required ColorScheme colors,
}) async {
  final dpr = devicePixelRatio;
  final size = 48.0 * dpr;
  final badgeSize = 18.0 * dpr;

  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder, Rect.fromLTWH(0, 0, size, size));

  // 背景円
  canvas.drawCircle(
    Offset(size / 2, size / 2),
    size / 2 - 2 * dpr,
    Paint()..color = colors.primary,
  );
  canvas.drawCircle(
    Offset(size / 2, size / 2),
    size / 2 - 2 * dpr,
    Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2 * dpr,
  );

  // アイコン
  _paintIcon(canvas, icon, 20 * dpr, Offset(size / 2, size / 2));

  // バッジ（右上）
  if (count > 0) {
    final badgeCenter = Offset(size - badgeSize / 2, badgeSize / 2);
    canvas.drawCircle(
      badgeCenter,
      badgeSize / 2,
      Paint()..color = colors.error,
    );
    canvas.drawCircle(
      badgeCenter,
      badgeSize / 2,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5 * dpr,
    );

    final badgeText = TextPainter(
      text: TextSpan(
        text: count > 99 ? '99+' : '$count',
        style: TextStyle(
          fontSize: (count > 99 ? 7 : 9) * dpr,
          color: Colors.white,
          fontWeight: FontWeight.bold,
        ),
      ),
      textDirection: ui.TextDirection.ltr,
    )..layout();
    badgeText.paint(
      canvas,
      Offset(
        badgeCenter.dx - badgeText.width / 2,
        badgeCenter.dy - badgeText.height / 2,
      ),
    );
    badgeText.dispose();
  }

  return _toDescriptor(recorder, size, size, dpr);
}

/// 店の名前を下に添えたマーカー(検索で見つけた店)を描く
Future<BitmapDescriptor> createLabeledMarker(
  String label, {
  required double devicePixelRatio,
  required ColorScheme colors,
}) async {
  final dpr = devicePixelRatio;
  final truncated = label.length > 5 ? '${label.substring(0, 5)}…' : label;

  final textPainter = TextPainter(
    text: TextSpan(
      text: truncated,
      style: TextStyle(
        fontSize: 9 * dpr,
        color: const Color(0xFF333333),
        fontWeight: FontWeight.w600,
      ),
    ),
    textDirection: ui.TextDirection.ltr,
  )..layout();

  final padding = 2.0 * dpr;
  final pinR = 5.0 * dpr;
  final gap = 1.0 * dpr;
  final bgW = textPainter.width + padding * 2;
  final bgH = textPainter.height + padding;
  final w = math.max(bgW, pinR * 2);
  final h = pinR * 2 + gap + bgH;

  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder, Rect.fromLTWH(0, 0, w, h));

  // ピン
  canvas.drawCircle(Offset(w / 2, pinR), pinR, Paint()..color = colors.primary);
  canvas.drawCircle(
    Offset(w / 2, pinR),
    pinR,
    Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2 * dpr,
  );

  // ラベル背景
  final bgRect = RRect.fromRectAndRadius(
    Rect.fromLTWH((w - bgW) / 2, pinR * 2 + gap, bgW, bgH),
    Radius.circular(2 * dpr),
  );
  canvas.drawRRect(bgRect, Paint()..color = const Color(0xDDFFFFFF));

  // ラベルテキスト
  textPainter.paint(
    canvas,
    Offset((w - textPainter.width) / 2, pinR * 2 + gap + padding / 2),
  );
  textPainter.dispose();

  return _toDescriptor(recorder, w, h, dpr);
}

Future<BitmapDescriptor> _toDescriptor(
  ui.PictureRecorder recorder,
  double width,
  double height,
  double dpr,
) async {
  final picture = recorder.endRecording();
  final image = await picture.toImage(width.ceil(), height.ceil());
  picture.dispose();
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();

  return BitmapDescriptor.bytes(
    bytes!.buffer.asUint8List(),
    imagePixelRatio: dpr,
  );
}
