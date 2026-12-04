import 'package:flutter/material.dart';

import '../../../services/map_style.dart';
import '../../../theme/app_theme.dart';

/// ラベルの表示を切り替えるシート。切り替えるたびに [onChanged] を呼ぶ。
///
/// 効果がその場で見えないと選べないので、設定画面ではなくマップに置く。
/// どれをオンにしても費用は増えない([MapLabelLayer] のコメント参照)。
Future<void> showMapLayerSheet(
  BuildContext context, {
  required Set<MapLabelLayer> current,
  required ValueChanged<Set<MapLabelLayer>> onChanged,
}) {
  var layers = current;
  return showModalBottomSheet<void>(
    context: context,
    builder: (sheetCtx) => StatefulBuilder(
      builder: (context, setSheetState) {
        final tokens = KokoTokens.of(context);
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 8, 0),
                child: Row(
                  children: [
                    Text(
                      '地図に出すもの',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const Spacer(),
                    IconButton(
                      icon: const Icon(Icons.close),
                      color: tokens.textMuted,
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
              ),
              const Divider(),
              for (final layer in MapLabelLayer.values)
                SwitchListTile(
                  dense: true,
                  title: Text(layer.label),
                  value: layers.contains(layer),
                  onChanged: (on) {
                    final next = {...layers};
                    if (on) {
                      next.add(layer);
                    } else {
                      next.remove(layer);
                    }
                    // シートと地図の両方を更新する
                    setSheetState(() => layers = next);
                    onChanged(next);
                  },
                ),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    ),
  );
}
