import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../models/meal_type.dart';
import '../../theme/app_theme.dart';
import '../../widgets/meal_type_picker.dart';
import '../editor/photo_edit_core.dart';
import 'capture_selection.dart';

/// 写真のタイルを並べる。1枚だけなら列を分けずに大きく見せ、2枚以上は2列。
/// 3列だとタイルが小さすぎて、料理も上に乗るボタンも見えなかった
class CapturePhotoGrid extends StatelessWidget {
  const CapturePhotoGrid({
    super.key,
    required this.photos,
    required this.onEdit,
    required this.onRemove,
  });

  final List<SelectedPhoto> photos;
  final ValueChanged<SelectedPhoto> onEdit;
  final ValueChanged<SelectedPhoto> onRemove;

  @override
  Widget build(BuildContext context) {
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: photos.length == 1 ? 1 : 2,
        crossAxisSpacing: 10,
        mainAxisSpacing: 10,
      ),
      itemCount: photos.length,
      itemBuilder: (context, index) =>
          _PhotoTile(item: photos[index], onEdit: onEdit, onRemove: onRemove),
    );
  }
}

/// 写真タイル。写真の上に置くのは「その写真への操作」だけにする。
/// 撮影日時とAIの入り切りは記録ごとの設定で、下のメタデータ欄に出ている
class _PhotoTile extends StatelessWidget {
  const _PhotoTile({
    required this.item,
    required this.onEdit,
    required this.onRemove,
  });

  final SelectedPhoto item;
  final ValueChanged<SelectedPhoto> onEdit;
  final ValueChanged<SelectedPhoto> onRemove;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Stack(
      fit: StackFit.expand,
      children: [
        ClipRRect(borderRadius: BorderRadius.circular(12), child: _thumbnail()),
        // 編集(編集済みならボタン自体を色で示す。別バッジは出さない)
        Positioned(
          top: 2,
          left: 2,
          child: _TileButton(
            icon: Icons.tune,
            onTap: () => onEdit(item),
            background: item.hasEdits ? scheme.tertiary : Colors.black54,
            foreground: item.hasEdits ? scheme.onTertiary : Colors.white,
          ),
        ),
        Positioned(
          top: 2,
          right: 2,
          child: _TileButton(icon: Icons.close, onTap: () => onRemove(item)),
        ),
      ],
    );
  }

  Widget _thumbnail() {
    // タイルの大きさに見合う解像度で読む。原寸で読むと 12MP の写真は1枚で
    // 48MB ほどになり、まとめて選ぶと全部を同時に展開して落ちうる。
    // 縦横比は読むまで分からないので、横長の写真を正方形に cover で
    // 出しても粗くならない幅(辺の 4/3 倍)で読む
    final image = LayoutBuilder(
      builder: (context, constraints) {
        final file = FileImage(File(item.originalFile.path));
        final side = constraints.biggest.shortestSide;
        final dpr = MediaQuery.devicePixelRatioOf(context);
        return Image(
          image: side.isFinite && side > 0
              ? ResizeImage(file, width: (side * 4 / 3 * dpr).round())
              : file,
          fit: BoxFit.cover,
          gaplessPlayback: true,
        );
      },
    );

    // クロップ/回転は焼き込み前なのでプレビューには反映しない（編集の
    // ボタンの色で示す）。フィルターのみColorFilteredで反映する
    final filter = item.editParams?.filter;
    if (filter == null || filter.isIdentity) return image;

    return ColorFiltered(
      colorFilter: ColorFilter.matrix(buildEditColorMatrix(filter)),
      child: image,
    );
  }
}

/// タイル上の丸ボタン。指で押せる大きさ(36)を確保する
class _TileButton extends StatelessWidget {
  const _TileButton({
    required this.icon,
    required this.onTap,
    this.background = Colors.black54,
    this.foreground = Colors.white,
  });

  final IconData icon;
  final VoidCallback onTap;
  final Color background;
  final Color foreground;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: background,
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(
          width: 36,
          height: 36,
          child: Icon(icon, size: 19, color: foreground),
        ),
      ),
    );
  }
}

/// 1つの食事として保存する組の枠。写真・日時・場所・種別と、まとめる/
/// 分けるの操作を収める
class PhotoGroupCard extends StatelessWidget {
  const PhotoGroupCard({
    super.key,
    required this.group,
    required this.dateFormat,
    required this.addressFor,
    required this.onMealTypeChanged,
    required this.onMergeWithAbove,
    required this.onSplit,
    required this.onEditPhoto,
    required this.onRemovePhoto,
  });

  final PhotoGroup group;
  final DateFormat dateFormat;

  /// 位置から住所を引く(一度引いたものは覚えておき、再描画で引き直さない)
  final Future<String?> Function(double lat, double lng) addressFor;

  final ValueChanged<MealType> onMealTypeChanged;

  /// すぐ上の組とまとめる。いちばん上の組では null
  final VoidCallback? onMergeWithAbove;

  final VoidCallback onSplit;
  final ValueChanged<SelectedPhoto> onEditPhoto;
  final ValueChanged<SelectedPhoto> onRemovePhoto;

  @override
  Widget build(BuildContext context) {
    final at = group.shotAt;
    final pos = group.position;
    final onMergeWithAbove = this.onMergeWithAbove;

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CapturePhotoGrid(
              photos: group.photos,
              onEdit: onEditPhoto,
              onRemove: onRemovePhoto,
            ),
            const SizedBox(height: 10),

            // 日時。分からないものを「いまの時刻」で埋めて本物のように
            // 見せない。保存時に記録した時刻が入ることだけ伝える
            _MetaRow(
              icon: Icons.schedule,
              text: at != null
                  ? dateFormat.format(at)
                  : '撮影日時が分かりません（保存時の時刻を使います）',
              muted: at == null,
              numeral: at != null,
            ),
            const SizedBox(height: 4),
            // 場所。無いときも黙らずに書く(出ないのか無いのか分からなくなる)
            if (pos == null)
              const _MetaRow(
                icon: Icons.location_off_outlined,
                text: '位置情報がありません',
                muted: true,
              )
            else
              FutureBuilder<String?>(
                future: addressFor(pos.lat, pos.lng),
                builder: (context, snapshot) => _MetaRow(
                  icon: Icons.place_outlined,
                  text:
                      snapshot.data ??
                      (snapshot.connectionState == ConnectionState.waiting
                          ? '住所を調べています…'
                          : '位置情報あり（住所は不明）'),
                  muted: snapshot.data == null,
                ),
              ),
            const SizedBox(height: 10),

            Align(
              alignment: Alignment.centerLeft,
              child: MealTypeField(
                value: group.mealType,
                onChanged: onMealTypeChanged,
              ),
            ),

            // まとめる / 分ける。どちらも押し戻せるようにしておく
            Wrap(
              spacing: 4,
              children: [
                if (onMergeWithAbove != null)
                  TextButton.icon(
                    onPressed: onMergeWithAbove,
                    icon: const Icon(Icons.merge, size: 15),
                    label: const Text('上とまとめる'),
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      textStyle: const TextStyle(fontSize: 12),
                    ),
                  ),
                if (group.photos.length > 1)
                  TextButton.icon(
                    onPressed: onSplit,
                    icon: const Icon(Icons.call_split, size: 15),
                    label: const Text('1枚ずつに分ける'),
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      textStyle: const TextStyle(fontSize: 12),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// 組の枠に出す1行(日時・場所)
class _MetaRow extends StatelessWidget {
  const _MetaRow({
    required this.icon,
    required this.text,
    this.muted = false,
    this.numeral = false,
  });

  final IconData icon;
  final String text;
  final bool muted;
  final bool numeral;

  @override
  Widget build(BuildContext context) {
    final tokens = KokoTokens.of(context);
    final color = muted ? tokens.textFaint : tokens.textMuted;
    return Row(
      children: [
        Icon(icon, size: 14, color: tokens.textFaint),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            text,
            style: numeral
                ? tokens.numeral.copyWith(fontSize: 12.5, color: color)
                : TextStyle(fontSize: 12.5, color: color),
            maxLines: 2,
          ),
        ),
      ],
    );
  }
}

/// 写真を足す導線。実線の枠だと写真の枠と同じ強さで並んでしまうので、
/// 点線にして一段弱く見せる(Flutterに点線の枠が無いので自分で描く)
class AddPhotoButton extends StatelessWidget {
  const AddPhotoButton({super.key, required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final tokens = KokoTokens.of(context);
    return CustomPaint(
      painter: _DashedBorderPainter(color: tokens.hairline),
      child: SizedBox(
        width: double.infinity,
        child: TextButton.icon(
          onPressed: onPressed,
          icon: const Icon(Icons.photo_library_outlined, size: 18),
          label: const Text('ライブラリから追加'),
          style: TextButton.styleFrom(
            foregroundColor: tokens.textMuted,
            padding: const EdgeInsets.symmetric(vertical: 14),
            textStyle: const TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}

/// AI解析の入り切り。保存ボタンの隣に置く
class AiToggleButton extends StatelessWidget {
  const AiToggleButton({
    super.key,
    required this.enabled,
    required this.onToggle,
  });

  final bool enabled;

  /// null なら押せない(保存中)
  final VoidCallback? onToggle;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fg = enabled
        ? scheme.onPrimaryContainer
        : KokoTokens.of(context).textMuted;

    return Material(
      color: enabled ? scheme.primaryContainer : scheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onToggle,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                enabled ? Icons.auto_awesome : Icons.auto_awesome_outlined,
                size: 20,
                color: fg,
              ),
              const SizedBox(width: 4),
              Text(
                'AI',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: fg,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 点線の角丸枠。実線だと写真の枠と同じ強さで並んでしまうので、
/// 「写真を足す」の導線はこれで一段弱く見せる。
class _DashedBorderPainter extends CustomPainter {
  const _DashedBorderPainter({required this.color});

  final Color color;

  static const _radius = 12.0;
  static const _dash = 5.0;
  static const _gap = 4.0;
  static const _strokeWidth = 1.2;

  @override
  void paint(Canvas canvas, Size size) {
    final border = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          Offset.zero & size,
          const Radius.circular(_radius),
        ),
      );
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = _strokeWidth
      ..color = color;

    // 枠線を辿りながら、線と間隔を交互に置く
    for (final metric in border.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        final end = math.min(distance + _dash, metric.length);
        canvas.drawPath(metric.extractPath(distance, end), paint);
        distance = end + _gap;
      }
    }
  }

  @override
  bool shouldRepaint(_DashedBorderPainter old) => old.color != color;
}
