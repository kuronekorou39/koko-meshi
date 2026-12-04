import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'photo_edit_core.dart';

/// ルーラーの1度あたりピクセル数
const double kRulerPixelsPerDegree = 10;

/// 自由回転の範囲（±度）
const double kRulerMaxDegrees = 45;

/// 切り抜き枠のつまみ（角4つ・辺4つ）
enum FrameHandle {
  topLeft,
  topRight,
  bottomLeft,
  bottomRight,
  top,
  bottom,
  left,
  right;

  bool get isCorner => index < 4;
}

// ---------------------------------------------------------------------------
// キャンバス描画
//
// クロップモード（frame != null）: 画像 + scrim + 枠 + グリッド + 8ハンドル
// プレビューモード（clipRect != null）: 切り抜き範囲にクリップした画像 + ビネット
// 色調整はGPU（Paint.colorFilter）で適用し、焼き込みと同じ行列を使う。
// ---------------------------------------------------------------------------

class EditorCanvasPainter extends CustomPainter {
  final ui.Image image;
  final Size srcSize;
  final double rotationDeg;
  final double scale;
  final Offset offset;
  final PhotoEditFilter filter;
  final Rect? frame;
  final double gridOpacity;
  final FrameHandle? activeHandle;
  final Rect? clipRect;

  EditorCanvasPainter({
    required this.image,
    required this.srcSize,
    required this.rotationDeg,
    required this.scale,
    required this.offset,
    required this.filter,
    this.frame,
    this.gridOpacity = 0,
    this.activeHandle,
    this.clipRect,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final clip = clipRect;
    if (clip != null) {
      canvas.save();
      canvas.clipRect(clip);
    }
    _paintImage(canvas, size);
    if (clip != null) {
      if (filter.vignette > 0) _paintVignette(canvas, clip);
      canvas.restore();
    }
    final f = frame;
    if (f != null) {
      _paintScrim(canvas, size, f);
      if (gridOpacity > 0) _paintGrid(canvas, f);
      _paintFrameBorder(canvas, f);
      _paintHandles(canvas, f);
    }
  }

  void _paintImage(Canvas canvas, Size size) {
    final vc = size.center(Offset.zero);
    canvas.save();
    canvas.translate(vc.dx + offset.dx, vc.dy + offset.dy);
    canvas.rotate(rotationDeg * math.pi / 180);
    canvas.scale(scale);
    final paint = Paint()..filterQuality = FilterQuality.medium;
    final hasMatrix =
        filter.brightness != 0 ||
        filter.contrast != 0 ||
        filter.saturation != 0 ||
        filter.temperature != 0;
    if (hasMatrix) {
      paint.colorFilter = ColorFilter.matrix(buildEditColorMatrix(filter));
    }
    // プレビュー縮小率は描画先の寸法（EXIF正規化後の元画像寸法）が吸収する
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      Rect.fromCenter(
        center: Offset.zero,
        width: srcSize.width,
        height: srcSize.height,
      ),
      paint,
    );
    canvas.restore();
  }

  /// 焼き込み（_applyFilterBaked）と同じ減光カーブの放射グラデーション
  void _paintVignette(Canvas canvas, Rect rect) {
    final radius = math.sqrt(
      rect.width * rect.width / 4 + rect.height * rect.height / 4,
    );
    final paint = Paint()
      ..shader = RadialGradient(
        colors: [
          Colors.transparent,
          Colors.black.withValues(
            alpha: kVignetteStrength * filter.vignette / 100,
          ),
        ],
        stops: const [0.5, 1.0],
      ).createShader(Rect.fromCircle(center: rect.center, radius: radius));
    canvas.drawRect(rect, paint);
  }

  void _paintScrim(Canvas canvas, Size size, Rect f) {
    final path = Path()
      ..addRect(Rect.fromLTWH(0, 0, size.width, size.height))
      ..addRect(f)
      ..fillType = PathFillType.evenOdd;
    canvas.drawPath(path, Paint()..color = Colors.black.withValues(alpha: 0.6));
  }

  void _paintGrid(Canvas canvas, Rect f) {
    final paint = Paint()
      ..color = EditorColors.text.withValues(alpha: 0.35 * gridOpacity)
      ..strokeWidth = 0.5;
    for (var i = 1; i < 3; i++) {
      final x = f.left + f.width * i / 3;
      canvas.drawLine(Offset(x, f.top), Offset(x, f.bottom), paint);
      final y = f.top + f.height * i / 3;
      canvas.drawLine(Offset(f.left, y), Offset(f.right, y), paint);
    }
  }

  void _paintFrameBorder(Canvas canvas, Rect f) {
    canvas.drawRect(
      f,
      Paint()
        ..color = EditorColors.text
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
  }

  void _paintHandles(Canvas canvas, Rect f) {
    final len = math.min(20.0, math.min(f.width, f.height) / 3);

    Paint handlePaint(FrameHandle handle) => Paint()
      ..color = handle == activeHandle ? EditorColors.accent : EditorColors.text
      ..strokeWidth = handle == activeHandle ? 4.5 : 3
      ..strokeCap = StrokeCap.round;

    // 角: L字
    void corner(FrameHandle handle, Offset pos, double dx, double dy) {
      final paint = handlePaint(handle);
      canvas.drawLine(pos, pos + Offset(dx * len, 0), paint);
      canvas.drawLine(pos, pos + Offset(0, dy * len), paint);
    }

    corner(FrameHandle.topLeft, f.topLeft, 1, 1);
    corner(FrameHandle.topRight, f.topRight, -1, 1);
    corner(FrameHandle.bottomLeft, f.bottomLeft, 1, -1);
    corner(FrameHandle.bottomRight, f.bottomRight, -1, -1);

    // 辺: 中点の短い線分
    void edge(FrameHandle handle, Offset center, bool horizontal) {
      final paint = handlePaint(handle);
      final half = Offset(horizontal ? len / 2 : 0, horizontal ? 0 : len / 2);
      canvas.drawLine(center - half, center + half, paint);
    }

    edge(FrameHandle.top, f.topCenter, true);
    edge(FrameHandle.bottom, f.bottomCenter, true);
    edge(FrameHandle.left, f.centerLeft, false);
    edge(FrameHandle.right, f.centerRight, false);
  }

  @override
  bool shouldRepaint(EditorCanvasPainter oldDelegate) =>
      oldDelegate.image != image ||
      oldDelegate.srcSize != srcSize ||
      oldDelegate.rotationDeg != rotationDeg ||
      oldDelegate.scale != scale ||
      oldDelegate.offset != offset ||
      oldDelegate.filter != filter ||
      oldDelegate.frame != frame ||
      oldDelegate.gridOpacity != gridOpacity ||
      oldDelegate.activeHandle != activeHandle ||
      oldDelegate.clipRect != clipRect;
}

// ---------------------------------------------------------------------------
// 回転ルーラー描画（見た目は旧crop_screenのルーラーを移植。
// 表示は直近の90度単位からの相対角で、±45度の範囲のみ目盛りを描く）
// ---------------------------------------------------------------------------

class RulerPainter extends CustomPainter {
  final double degrees;

  RulerPainter({required this.degrees});

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.width / 2;
    final tickPaint = Paint()
      ..color = EditorColors.textFaint
      ..strokeWidth = 1;

    final majorTickPaint = Paint()
      ..color = EditorColors.textMuted
      ..strokeWidth = 1.5;

    final zeroTickPaint = Paint()
      ..color = EditorColors.accent.withValues(alpha: 0.5)
      ..strokeWidth = 2;

    // 画面に表示される度数の範囲を計算
    final halfRange = (size.width / 2 / kRulerPixelsPerDegree).ceil() + 1;
    final degFloor = degrees.floor();

    for (var i = -halfRange; i <= halfRange; i++) {
      final d = degFloor + i;
      if (d.abs() > kRulerMaxDegrees) continue;
      final x = center + (d - degrees) * kRulerPixelsPerDegree;
      if (x < 0 || x > size.width) continue;

      final isMajor = d % 5 == 0;
      final isZero = d == 0;
      final tickH = isZero
          ? 20.0
          : isMajor
          ? 16.0
          : 8.0;
      final paint = isZero
          ? zeroTickPaint
          : isMajor
          ? majorTickPaint
          : tickPaint;

      canvas.drawLine(
        Offset(x, size.height - tickH - 4),
        Offset(x, size.height - 4),
        paint,
      );
    }

    // 中央インジケーター
    final indicatorPaint = Paint()
      ..color = EditorColors.accent
      ..strokeWidth = 2;
    canvas.drawLine(
      Offset(center, 4),
      Offset(center, size.height - 4),
      indicatorPaint,
    );
  }

  @override
  bool shouldRepaint(RulerPainter oldDelegate) =>
      oldDelegate.degrees != degrees;
}
