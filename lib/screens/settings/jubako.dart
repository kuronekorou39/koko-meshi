import 'package:flutter/material.dart';

/// 設定画面を、ひと目でお弁当と分かるようにする飾り。
///
/// 箱は漆塗りの重箱(外は黒漆の太い縁、中は朱塗り)にし、升のすき間が朱の
/// 仕切りに見えるようにする。仕切りの1本だけを緑のバランにし、箱の下に
/// 箸と箸置きを添える。どれも飾りなので、押しても何も起きない。
class JubakoColors {
  const JubakoColors._({
    required this.frame,
    required this.interior,
    required this.lip,
    required this.onInterior,
    required this.onInteriorMuted,
    required this.onInteriorLine,
    required this.baran,
    required this.baranEdge,
    required this.chopstick,
    required this.chopstickTip,
    required this.rest,
  });

  /// 外の縁(黒漆)
  final Color frame;

  /// 中の朱塗り。升のすき間に見える
  final Color interior;

  /// 縁の内側の細い線(朱の縁取り)
  final Color lip;

  /// 朱塗りの上にじかに置く字(地を塗らない升の数字)
  final Color onInterior;
  final Color onInteriorMuted;

  /// 朱塗りの上にじかに置く升の枠線
  final Color onInteriorLine;

  final Color baran;
  final Color baranEdge;

  /// 箸の塗りと、先の白木
  final Color chopstick;
  final Color chopstickTip;

  /// 箸置き
  final Color rest;

  static const _light = JubakoColors._(
    frame: Color(0xFF2B1810),
    interior: Color(0xFFA2432A),
    lip: Color(0xFFC4643F),
    onInterior: Color(0xFFFFF4EC),
    onInteriorMuted: Color(0xFFF3DACB),
    onInteriorLine: Color(0x99FFECDE),
    baran: Color(0xFF3E8E3A),
    baranEdge: Color(0xFF2A6B28),
    chopstick: Color(0xFF5B2110),
    chopstickTip: Color(0xFFE6D3B3),
    rest: Color(0xFF9FB3BE),
  );

  // 暗い配色では、黒漆の縁が地に沈まないように一段明るくし、朱は落とす。
  // AIの升(暗い朱)と見分けられるよう、中の朱はそれより暗くする
  static const _dark = JubakoColors._(
    frame: Color(0xFF3A2519),
    interior: Color(0xFF4F1E10),
    lip: Color(0xFF7A3019),
    onInterior: Color(0xFFFBE9DD),
    onInteriorMuted: Color(0xFFE2C2B0),
    onInteriorLine: Color(0x80FFE2CF),
    baran: Color(0xFF3A7D36),
    baranEdge: Color(0xFF285E25),
    chopstick: Color(0xFF9A4526),
    chopstickTip: Color(0xFFCDBB9C),
    rest: Color(0xFF6F8794),
  );

  static JubakoColors of(BuildContext context) =>
      Theme.of(context).brightness == Brightness.light ? _light : _dark;
}

/// 重箱。[child] の升を朱塗りの中に並べる
class Jubako extends StatelessWidget {
  const Jubako({super.key, required this.child, required this.padding});

  final Widget child;

  /// 朱塗りの内側の余白(升と縁の間)
  final double padding;

  /// 黒漆の縁の太さ
  static const double _frameWidth = 7;

  static const double _radius = 26;

  @override
  Widget build(BuildContext context) {
    final colors = JubakoColors.of(context);
    return Container(
      padding: const EdgeInsets.all(_frameWidth),
      decoration: BoxDecoration(
        color: colors.frame,
        borderRadius: BorderRadius.circular(_radius),
      ),
      child: Container(
        padding: EdgeInsets.all(padding),
        decoration: BoxDecoration(
          color: colors.interior,
          borderRadius: BorderRadius.circular(_radius - _frameWidth),
          border: Border.all(color: colors.lip, width: 1.5),
        ),
        child: child,
      ),
    );
  }
}

/// 縦に1本立てるバラン(両側がギザギザの緑の仕切り)
class Baran extends StatelessWidget {
  const Baran({super.key});

  static const double width = 12;

  @override
  Widget build(BuildContext context) {
    final colors = JubakoColors.of(context);
    return SizedBox(
      width: width,
      child: CustomPaint(
        painter: _BaranPainter(fill: colors.baran, edge: colors.baranEdge),
      ),
    );
  }
}

class _BaranPainter extends CustomPainter {
  _BaranPainter({required this.fill, required this.edge});

  final Color fill;
  final Color edge;

  /// ギザギザの山ひとつの高さ
  static const double _tooth = 10;

  /// 山の深さ
  static const double _depth = 3;

  @override
  void paint(Canvas canvas, Size size) {
    final teeth = (size.height / _tooth).round().clamp(1, 1000);
    final step = size.height / teeth;
    final path = Path()..moveTo(0, 0);
    for (var i = 1; i <= teeth; i++) {
      path.lineTo(i.isOdd ? _depth : 0, step * i);
    }
    path.lineTo(size.width, size.height);
    for (var i = teeth - 1; i >= 0; i--) {
      path.lineTo(
        (teeth - i).isOdd ? size.width - _depth : size.width,
        step * i,
      );
    }
    path.close();
    canvas.drawPath(path, Paint()..color = fill);
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.6
        ..color = edge,
    );
  }

  @override
  bool shouldRepaint(_BaranPainter old) => old.fill != fill || old.edge != edge;
}

/// 箱の下に添える箸と箸置き
class Chopsticks extends StatelessWidget {
  const Chopsticks({super.key});

  static const double height = 26;

  @override
  Widget build(BuildContext context) {
    final colors = JubakoColors.of(context);
    return SizedBox(
      height: height,
      width: double.infinity,
      child: CustomPaint(painter: _ChopsticksPainter(colors)),
    );
  }
}

class _ChopsticksPainter extends CustomPainter {
  _ChopsticksPainter(this.colors);

  final JubakoColors colors;

  /// 箸の長さ(幅に対する割合)。左右に少し余白を残す
  static const double _lengthRatio = 0.9;

  /// 先の白木の長さ(箸に対する割合)
  static const double _tipRatio = 0.16;

  @override
  void paint(Canvas canvas, Size size) {
    final length = size.width * _lengthRatio;
    final left = (size.width - length) / 2;
    final right = left + length;
    final tipStart = right - length * _tipRatio;
    final mid = size.height / 2;

    // 箸置き。持ち手の側に置く
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(left + length * 0.16, mid + 6),
        width: 44,
        height: 12,
      ),
      Paint()..color = colors.rest,
    );

    // 2本を少し開いて置く。持ち手は太く、先は細い
    for (final (top, bottom, tipTop, tipBottom) in [
      (mid - 5.0, mid - 1.0, mid - 2.6, mid - 0.6),
      (mid + 1.0, mid + 5.0, mid + 0.6, mid + 2.6),
    ]) {
      final stick = Path()
        ..moveTo(left, top)
        ..lineTo(right, tipTop)
        ..lineTo(right, tipBottom)
        ..lineTo(left, bottom)
        ..close();
      canvas.drawPath(stick, Paint()..color = colors.chopstick);
      final t = (tipStart - left) / length;
      final tip = Path()
        ..moveTo(tipStart, top + (tipTop - top) * t)
        ..lineTo(right, tipTop)
        ..lineTo(right, tipBottom)
        ..lineTo(tipStart, bottom + (tipBottom - bottom) * t)
        ..close();
      canvas.drawPath(tip, Paint()..color = colors.chopstickTip);
    }
  }

  @override
  bool shouldRepaint(_ChopsticksPainter old) => old.colors != colors;
}
