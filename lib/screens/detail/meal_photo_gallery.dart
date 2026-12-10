import 'package:flutter/material.dart';

import '../../models/meal_photo.dart';
import '../../theme/app_theme.dart';
import '../../widgets/cached_photo_image.dart';
import 'photo_saver.dart';
import 'photo_viewer_screen.dart';

/// 写真セクション: 選んだ写真を大きく出し、2枚以上ならサムネイルを並べる。
/// 大きい写真を押すとビューアを開く
class MealPhotoGallery extends StatelessWidget {
  const MealPhotoGallery({
    super.key,
    required this.photos,
    required this.selectedIndex,
    required this.onSelect,
    required this.onEdit,
  });

  final List<MealPhoto> photos;
  final int selectedIndex;

  /// サムネイルを押したとき
  final ValueChanged<int> onSelect;

  /// 大きい写真の編集ボタンを押したとき
  final ValueChanged<MealPhoto> onEdit;

  /// 写真の上に重ねるボタンや枚数の下地
  static final _buttonBackground = Colors.black.withValues(alpha: 0.55);

  @override
  Widget build(BuildContext context) {
    final tokens = KokoTokens.of(context);

    if (photos.isEmpty) {
      return Container(
        height: 200,
        width: double.infinity,
        decoration: BoxDecoration(
          color: tokens.photoPlaceholder,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.image_outlined, size: 32, color: tokens.textFaint),
            const SizedBox(height: 8),
            Text(
              '写真がありません',
              style: TextStyle(fontSize: 13, color: tokens.textMuted),
            ),
          ],
        ),
      );
    }

    final selectedPhoto = photos[selectedIndex];

    return Column(
      children: [
        // 選択中の写真を大きく表示
        ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Stack(
            children: [
              GestureDetector(
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => PhotoViewerScreen(
                      photos: photos,
                      initialIndex: selectedIndex,
                    ),
                  ),
                ),
                child: CachedPhotoImage(
                  localPath: selectedPhoto.localPath,
                  thumbnailPath: selectedPhoto.thumbnailUrl,
                  height: 300,
                  width: double.infinity,
                  fullQuality: true,
                ),
              ),
              // 保存と編集のボタン。保存はビューアを開かずにここからもできる
              Positioned(
                right: 12,
                bottom: 12,
                child: Row(
                  children: [
                    SavePhotoButton(
                      key: ValueKey(selectedPhoto.id),
                      photo: selectedPhoto,
                      background: _buttonBackground,
                    ),
                    const SizedBox(width: 8),
                    Material(
                      color: _buttonBackground,
                      borderRadius: BorderRadius.circular(999),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(999),
                        onTap: () => onEdit(selectedPhoto),
                        child: const Padding(
                          padding: EdgeInsets.all(10),
                          child: Icon(
                            Icons.tune,
                            color: Colors.white,
                            size: 18,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              // 枚数表示
              if (photos.length > 1)
                Positioned(
                  left: 12,
                  bottom: 12,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: _buttonBackground,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '${selectedIndex + 1} / ${photos.length}',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),

        // サムネイル一覧（2枚以上の場合）
        if (photos.length > 1) ...[
          const SizedBox(height: 12),
          SizedBox(
            height: 56,
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              itemCount: photos.length,
              itemBuilder: (context, index) {
                final photo = photos[index];
                final isSelected = index == selectedIndex;
                return GestureDetector(
                  onTap: () => onSelect(index),
                  child: Container(
                    width: 56,
                    margin: EdgeInsets.only(
                      right: index == photos.length - 1 ? 0 : 8,
                    ),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: isSelected
                            ? Theme.of(context).colorScheme.primary
                            : tokens.hairline,
                        width: isSelected ? 2 : 1,
                      ),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: CachedPhotoImage(
                        localPath: photo.localPath,
                        thumbnailPath: photo.thumbnailUrl,
                        height: 56,
                        width: 56,
                        fullQuality: false,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ],
    );
  }
}
