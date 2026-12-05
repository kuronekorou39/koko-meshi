import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';
import 'editor_painters.dart';
import 'photo_edit_core.dart';

/// エディタの下のタブ
enum EditorTab {
  crop('切り抜き', Icons.crop),
  filter('フィルター', Icons.auto_awesome_outlined),
  adjust('調整', Icons.tune);

  const EditorTab(this.label, this.icon);

  final String label;
  final IconData icon;
}

/// 切り抜きの縦横比
enum AspectPreset {
  free('フリー', null),
  square('1:1', 1),
  fourThree('4:3', 4 / 3),
  threeTwo('3:2', 3 / 2),
  sixteenNine('16:9', 16 / 9);

  const AspectPreset(this.label, this.ratio);

  final String label;

  /// null = 自由比率
  final double? ratio;
}

/// タブバー。いまと違うタブを押したときだけ [onSelect] を呼ぶ
class EditorTabBar extends StatelessWidget {
  const EditorTabBar({
    super.key,
    required this.current,
    required this.onSelect,
  });

  final EditorTab current;
  final ValueChanged<EditorTab> onSelect;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: EditorColors.hairline)),
      ),
      child: Row(
        children: EditorTab.values.map((tab) {
          final selected = tab == current;
          return Expanded(
            child: InkWell(
              onTap: () {
                if (current != tab) onSelect(tab);
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      tab.icon,
                      size: 22,
                      color: selected
                          ? EditorColors.accent
                          : EditorColors.textMuted,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      tab.label,
                      style: TextStyle(
                        fontSize: 11,
                        color: selected
                            ? EditorColors.accent
                            : EditorColors.textMuted,
                        fontWeight: selected
                            ? FontWeight.w700
                            : FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }
}

/// 切り抜きタブ: 角度のルーラー + 90度回転 + 縦横比
class CropControls extends StatelessWidget {
  const CropControls({
    super.key,
    required this.fineAngle,
    required this.aspect,
    required this.onRulerDragStart,
    required this.onRulerDragUpdate,
    required this.onRulerDragEnd,
    required this.onRotate90,
    required this.onAspectChanged,
  });

  /// 直近の90度単位からの相対角（-45〜45）
  final double fineAngle;
  final AspectPreset aspect;
  final GestureDragStartCallback onRulerDragStart;
  final GestureDragUpdateCallback onRulerDragUpdate;
  final GestureDragEndCallback onRulerDragEnd;
  final VoidCallback onRotate90;
  final ValueChanged<AspectPreset> onAspectChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        SizedBox(
          height: 56,
          width: double.infinity,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onHorizontalDragStart: onRulerDragStart,
            onHorizontalDragUpdate: onRulerDragUpdate,
            onHorizontalDragEnd: onRulerDragEnd,
            child: CustomPaint(
              painter: RulerPainter(degrees: fineAngle),
              child: Center(
                child: Text(
                  '${fineAngle.toStringAsFixed(1)}°',
                  style: KokoTokens.of(
                    context,
                  ).numeral.copyWith(fontSize: 12, color: EditorColors.accent),
                ),
              ),
            ),
          ),
        ),
        SizedBox(
          height: 48,
          child: Row(
            children: [
              const SizedBox(width: 4),
              IconButton(
                icon: const Icon(Icons.rotate_90_degrees_cw_outlined),
                color: EditorColors.text,
                tooltip: '90度回転',
                onPressed: onRotate90,
              ),
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Row(
                    children: AspectPreset.values.map((preset) {
                      final isSelected = aspect == preset;
                      return Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: GestureDetector(
                          onTap: () => onAspectChanged(preset),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? EditorColors.accent.withValues(alpha: 0.16)
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: isSelected
                                    ? EditorColors.accent
                                    : Colors.transparent,
                              ),
                            ),
                            child: Text(
                              preset.label,
                              style: TextStyle(
                                color: isSelected
                                    ? EditorColors.accent
                                    : EditorColors.textMuted,
                                fontSize: 13,
                                fontWeight: isSelected
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                              ),
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// フィルタータブ: プリセットを円いサムネイルで並べる
class FilterPresetStrip extends StatelessWidget {
  const FilterPresetStrip({
    super.key,
    required this.preview,
    required this.selectedIndex,
    required this.onSelect,
  });

  /// サムネイルに使うプレビュー画像
  final ui.Image preview;

  /// いまの値と一致するプリセットの番号（[kFilterPresets]。無ければ -1）
  final int selectedIndex;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        child: Row(
          children: List.generate(kFilterPresets.length, (index) {
            final preset = kFilterPresets[index];
            final isSelected = index == selectedIndex;
            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: GestureDetector(
                onTap: () => onSelect(index),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 72,
                      height: 72,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: isSelected
                              ? EditorColors.accent
                              : EditorColors.outline,
                          width: isSelected ? 2 : 1,
                        ),
                      ),
                      child: ClipOval(
                        child: ColorFiltered(
                          colorFilter: ColorFilter.matrix(
                            buildEditColorMatrix(preset),
                          ),
                          child: RawImage(
                            image: preview,
                            fit: BoxFit.cover,
                            width: 72,
                            height: 72,
                            filterQuality: FilterQuality.low,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      preset.preset,
                      style: TextStyle(
                        fontSize: 12,
                        color: isSelected
                            ? EditorColors.accent
                            : EditorColors.textMuted,
                        fontWeight: isSelected
                            ? FontWeight.w700
                            : FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            );
          }),
        ),
      ),
    );
  }
}

/// 調整タブ: スライダー5本。
///
/// 動かすと [onChange] に「いまの値をどう変えるか」を渡す。同じフレームの
/// うちに2本を動かしても、片方の変更をもう片方で上書きしないように、
/// 変更は呼び出し側の最新の値に当てる
class AdjustSliders extends StatelessWidget {
  const AdjustSliders({
    super.key,
    required this.filter,
    required this.onChange,
  });

  final PhotoEditFilter filter;
  final ValueChanged<PhotoEditFilter Function(PhotoEditFilter current)>
  onChange;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Column(
        children: [
          _AdjustSlider(
            label: '明るさ',
            icon: Icons.brightness_6_outlined,
            value: filter.brightness,
            range: FilterAdjustmentRanges.brightness,
            onChanged: (v) =>
                onChange((f) => f.copyWith(brightness: v, preset: '')),
          ),
          _AdjustSlider(
            label: 'コントラスト',
            icon: Icons.contrast_outlined,
            value: filter.contrast,
            range: FilterAdjustmentRanges.contrast,
            onChanged: (v) =>
                onChange((f) => f.copyWith(contrast: v, preset: '')),
          ),
          _AdjustSlider(
            label: '彩度',
            icon: Icons.palette_outlined,
            value: filter.saturation,
            range: FilterAdjustmentRanges.saturation,
            onChanged: (v) =>
                onChange((f) => f.copyWith(saturation: v, preset: '')),
          ),
          _AdjustSlider(
            label: '色温度',
            icon: Icons.thermostat_outlined,
            value: filter.temperature,
            range: FilterAdjustmentRanges.temperature,
            onChanged: (v) =>
                onChange((f) => f.copyWith(temperature: v, preset: '')),
          ),
          _AdjustSlider(
            label: 'ビネット',
            icon: Icons.vignette_outlined,
            value: filter.vignette,
            range: FilterAdjustmentRanges.vignette,
            onChanged: (v) =>
                onChange((f) => f.copyWith(vignette: v, preset: '')),
          ),
        ],
      ),
    );
  }
}

class _AdjustSlider extends StatelessWidget {
  const _AdjustSlider({
    required this.label,
    required this.icon,
    required this.value,
    required this.range,
    required this.onChanged,
  });

  final String label;
  final IconData icon;
  final double value;
  final FilterAdjustmentRange range;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        const SizedBox(width: 4),
        Icon(icon, size: 20, color: EditorColors.textMuted),
        const SizedBox(width: 8),
        SizedBox(
          width: 52,
          child: Text(
            label,
            style: const TextStyle(fontSize: 11, color: EditorColors.textMuted),
            maxLines: 1,
            overflow: TextOverflow.visible,
          ),
        ),
        Expanded(
          child: SliderTheme(
            data: SliderThemeData(
              trackHeight: 2,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
              activeTrackColor: EditorColors.accent,
              thumbColor: EditorColors.text,
              inactiveTrackColor: EditorColors.outline,
              overlayColor: EditorColors.accent.withValues(alpha: 0.12),
            ),
            // 整数に丸める。横の数字は丸めて出すので、「0」に戻したつもりで
            // 0.4 などが残ると、見た目は無編集なのに編集済み扱いになる
            // (全画素の焼き込み・破棄の確認が走る)
            child: Slider(
              value: value,
              min: range.min,
              max: range.max,
              onChanged: (v) => onChanged(v.roundToDouble()),
            ),
          ),
        ),
        SizedBox(
          width: 36,
          child: Text(
            value.round().toString(),
            textAlign: TextAlign.right,
            style: KokoTokens.of(
              context,
            ).numeral.copyWith(fontSize: 12, color: EditorColors.textMuted),
          ),
        ),
      ],
    );
  }
}
