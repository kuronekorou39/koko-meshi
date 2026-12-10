import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../models/meal_photo.dart';
import '../../services/photo_service.dart';
import '../../widgets/side_gutter.dart';
import 'photo_saver.dart';

class PhotoViewerScreen extends StatefulWidget {
  final List<MealPhoto> photos;
  final int initialIndex;

  const PhotoViewerScreen({
    super.key,
    required this.photos,
    this.initialIndex = 0,
  });

  @override
  State<PhotoViewerScreen> createState() => _PhotoViewerScreenState();
}

class _PhotoViewerScreenState extends State<PhotoViewerScreen> {
  /// 写真上に重ねるUIの下地（黒地の画面専用）
  static const _overlayColor = Colors.black54;

  late PageController _pageController;
  late int _currentIndex;
  bool _showUI = true;

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.initialIndex;
    _pageController = PageController(initialPage: _currentIndex);
  }

  @override
  void dispose() {
    _pageController.dispose();
    // 表示を隠したまま戻ると、全画面表示がアプリ全体に残る
    if (!_showUI) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
    super.dispose();
  }

  void _toggleUI() {
    setState(() => _showUI = !_showUI);
    SystemChrome.setEnabledSystemUIMode(
      _showUI ? SystemUiMode.edgeToEdge : SystemUiMode.immersiveSticky,
    );
  }

  /// 枠やボタンを出し入れするときの速さ
  static const _fade = Duration(milliseconds: 180);

  @override
  Widget build(BuildContext context) {
    final photo = widget.photos[_currentIndex];
    final hasMultiple = widget.photos.length > 1;
    final name = photo.displayName;

    // 写真は常に画面いっぱいに置き、枠やボタンはその上に重ねるだけにする。
    // 枠を Scaffold の上下の欄に入れると、出し入れのたびに写真の領域の
    // 高さが変わって写真が上下に動いてしまう
    return SideGutterColor(
      color: Colors.black,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(
          children: [
            Positioned.fill(
              child: GestureDetector(
                onTap: _toggleUI,
                child: PageView.builder(
                  controller: _pageController,
                  itemCount: widget.photos.length,
                  onPageChanged: (index) =>
                      setState(() => _currentIndex = index),
                  itemBuilder: (context, index) =>
                      _PhotoPage(photo: widget.photos[index]),
                ),
              ),
            ),
            Positioned.fill(
              child: IgnorePointer(
                ignoring: !_showUI,
                child: AnimatedOpacity(
                  opacity: _showUI ? 1 : 0,
                  duration: _fade,
                  child: SafeArea(
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: Column(
                        children: [
                          Row(
                            children: [
                              IconButton(
                                style: IconButton.styleFrom(
                                  backgroundColor: _overlayColor,
                                  foregroundColor: Colors.white,
                                ),
                                icon: const Icon(Icons.close, size: 20),
                                tooltip: '閉じる',
                                onPressed: () =>
                                    Navigator.of(context).maybePop(),
                              ),
                              Expanded(
                                child: Center(
                                  child: hasMultiple
                                      ? _PageIndicator(
                                          index: _currentIndex,
                                          count: widget.photos.length,
                                        )
                                      : null,
                                ),
                              ),
                              SavePhotoButton(
                                // 写真を送ったら、その写真の保存に切り替える
                                key: ValueKey(photo.id),
                                photo: photo,
                                background: _overlayColor,
                                iconSize: 20,
                              ),
                            ],
                          ),
                          const Spacer(),
                          if (name != null) _NameBar(name: name),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 何枚目かの表示
class _PageIndicator extends StatelessWidget {
  const _PageIndicator({required this.index, required this.count});

  final int index;
  final int count;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
    decoration: BoxDecoration(
      color: _PhotoViewerScreenState._overlayColor,
      borderRadius: BorderRadius.circular(999),
    ),
    child: Text(
      '${index + 1} / $count',
      style: const TextStyle(
        color: Colors.white,
        fontSize: 13,
        fontWeight: FontWeight.w600,
        fontFeatures: [FontFeature.tabularFigures()],
      ),
    ),
  );
}

/// 下に出すメニュー名
class _NameBar extends StatelessWidget {
  const _NameBar({required this.name});

  final String name;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    margin: const EdgeInsets.fromLTRB(8, 0, 8, 8),
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
    decoration: BoxDecoration(
      color: _PhotoViewerScreenState._overlayColor,
      borderRadius: BorderRadius.circular(12),
    ),
    child: Text(
      name,
      textAlign: TextAlign.center,
      style: const TextStyle(
        color: Colors.white,
        fontSize: 15,
        fontWeight: FontWeight.w600,
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    ),
  );
}

class _PhotoPage extends StatefulWidget {
  final MealPhoto photo;

  const _PhotoPage({required this.photo});

  @override
  State<_PhotoPage> createState() => _PhotoPageState();
}

class _PhotoPageState extends State<_PhotoPage> {
  String? _path;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadPhoto();
  }

  Future<void> _loadPhoto() async {
    final path =
        PhotoService.existingPath(widget.photo.localPath) ??
        PhotoService.existingPath(widget.photo.thumbnailUrl);
    if (mounted) {
      setState(() {
        _path = path;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(
        child: CircularProgressIndicator(color: Colors.white),
      );
    }

    if (_path == null || !File(_path!).existsSync()) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.broken_image_outlined,
              color: Colors.white.withValues(alpha: 0.4),
              size: 48,
            ),
            const SizedBox(height: 12),
            Text(
              '写真を読み込めません',
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.6),
                fontSize: 13,
              ),
            ),
          ],
        ),
      );
    }

    return InteractiveViewer(
      minScale: 0.5,
      maxScale: 4.0,
      child: Center(child: Image.file(File(_path!), fit: BoxFit.contain)),
    );
  }
}
