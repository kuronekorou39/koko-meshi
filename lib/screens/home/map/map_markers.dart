import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../../../models/meal_type.dart';

/// 1件で立てる記録のピンの色(食事の種別ごと)
double mealTypeHue(MealType type) => switch (type) {
  MealType.unset => BitmapDescriptor.hueViolet,
  MealType.eatingOut => BitmapDescriptor.hueOrange,
  MealType.homeCooking => BitmapDescriptor.hueGreen,
  MealType.takeout => BitmapDescriptor.hueYellow,
  MealType.delivery => BitmapDescriptor.hueBlue,
  MealType.snack => BitmapDescriptor.hueMagenta,
  MealType.other => BitmapDescriptor.hueRose,
};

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
  final iconPainter = TextPainter(
    text: TextSpan(
      text: String.fromCharCode(icon.codePoint),
      style: TextStyle(
        fontSize: 20 * dpr,
        fontFamily: icon.fontFamily,
        package: icon.fontPackage,
        color: Colors.white,
      ),
    ),
    textDirection: ui.TextDirection.ltr,
  )..layout();
  iconPainter.paint(
    canvas,
    Offset((size - iconPainter.width) / 2, (size - iconPainter.height) / 2),
  );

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
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);

  return BitmapDescriptor.bytes(
    bytes!.buffer.asUint8List(),
    imagePixelRatio: dpr,
  );
}
