import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../models/meal_log.dart';
import '../../../models/meal_photo.dart';
import '../../../providers/app_settings_providers.dart';
import '../../../providers/meal_providers.dart';
import '../../../services/advice_button_rule.dart';
import '../../../services/app_settings_service.dart';
import '../../../services/photo_service.dart';
import '../../../widgets/app_logo.dart';
import '../../../widgets/coach_mark.dart';
import '../../../widgets/meal_card.dart';
import '../../../theme/app_theme.dart';
import '../home_rail.dart';
import 'period_summary_card.dart';
import 'timeline_calendar.dart';
import 'timeline_layout.dart';
import 'timeline_widgets.dart';
import 'update_banner.dart';

enum ViewMode { list, grid, calendar }

class TimelineTab extends ConsumerStatefulWidget {
  final VoidCallback? onLibraryPressed;

  /// 横向きのときのタブ切り替え。渡されたらヘッダを出さず、操作を左の列に並べる
  final HomeNav? nav;

  /// このタブが表に出ているか。裏に回っている間は案内を出さない
  final bool isActive;

  const TimelineTab({
    super.key,
    this.onLibraryPressed,
    this.nav,
    this.isActive = true,
  });

  @override
  ConsumerState<TimelineTab> createState() => _TimelineTabState();
}

class _TimelineTabState extends ConsumerState<TimelineTab> {
  ViewMode _viewMode = ViewMode.list;

  // カレンダー用
  DateTime _focusedDay = DateTime.now();
  DateTime? _selectedDay = DateTime.now();

  CalendarMetric _calendarMetric = CalendarMetric.none;

  /// カレンダーで選んでいた日。表示を切り替えたときに、その日のあたりから
  /// 見えるようにするために持ち越す(先頭へ飛ばされると、どこを見ていたのか
  /// 分からなくなるため)。
  DateTime? _pendingScrollDay;

  final _listController = ScrollController();
  final _gridController = ScrollController();

  /// 表示切替のボタン。案内で囲む相手
  final _viewModeKey = GlobalKey();

  /// 表示切替の案内を、いま出そうとしているか(二重に出さないため)
  bool _viewModeTipPending = false;

  /// 記録ができたのに表示を切り替えたことが無い人へ、切り替えられることを
  /// 一度だけ教える。撮影や確認の画面が上に載っている間は出さず、一覧に
  /// 戻ってきてから出す(一覧を描き直すたびに呼ばれるので、次の機会に出る)。
  void _maybeShowViewModeTip() {
    if (!widget.isActive ||
        _viewModeTipPending ||
        AppSettings.isCoachTipSeen(CoachTip.viewMode)) {
      return;
    }
    _viewModeTipPending = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        if (!mounted || !widget.isActive) return;
        final shown = await showCoachMark(
          context,
          targetKey: _viewModeKey,
          // 待っている間にマップへ移ったら、地図の上には出さない
          stillWanted: () => mounted && widget.isActive,
          message: '表示を切り替えられます。\nリスト・グリッド・カレンダーの3つから選べます。',
        );
        if (shown) await AppSettings.markCoachTipSeen(CoachTip.viewMode);
      } finally {
        _viewModeTipPending = false;
      }
    });
  }

  @override
  void dispose() {
    _listController.dispose();
    _gridController.dispose();
    super.dispose();
  }

  /// 切り替え直後にスクロール位置を合わせる。
  /// ビルド後でないとスクロール量が確定しないので1フレーム待つ。
  void _scrollToPendingDay(
    ScrollController controller,
    double Function(DateTime day) offsetFor,
  ) {
    final day = _pendingScrollDay;
    if (day == null) return;
    _pendingScrollDay = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!controller.hasClients) return;
      final max = controller.position.maxScrollExtent;
      controller.jumpTo(offsetFor(day).clamp(0.0, max));
    });
  }

  @override
  Widget build(BuildContext context) {
    final mealLogsAsync = ref.watch(mealLogsProvider);
    // 写真は記録ごとに問い合わせず、まとめて受け取る。読み直しの間も
    // 前の値を出し続けるので、解析が終わるたびに一覧が消えることはない
    final photosAsync = ref.watch(mealPhotosByLogProvider);
    final photosByLog = photosAsync.valueOrNull;
    final nav = widget.nav;

    final actions = [
      RailAction(
        // 写真に「+」。並べ方の切り替え(隣のボタン)と見分けやすくする
        icon: Icons.add_photo_alternate_outlined,
        tooltip: '写真を取り込む',
        onTap: widget.onLibraryPressed ?? _defaultLibraryPressed,
      ),
      RailAction(
        key: _viewModeKey,
        icon: _viewModeIcon,
        tooltip: _viewModeLabel,
        onTap: _cycleViewMode,
      ),
      RailAction(
        icon: Icons.settings_outlined,
        tooltip: '設定',
        onTap: () => context.push('/settings'),
      ),
    ];

    return Scaffold(
      // 横向きは縦が足りないので、ヘッダを出さず操作を左の列へ移す
      appBar: nav != null
          ? null
          : AppBar(
              title: const AppLogo(),
              actions: [for (final a in actions) a.toIconButton()],
            ),
      body: Row(
        children: [
          if (nav != null) HomeRail(nav: nav, actions: actions),
          Expanded(
            child: SafeArea(
              left: false,
              bottom: false,
              child: Column(
                children: [
                  const UpdateBanner(),
                  Expanded(
                    child: mealLogsAsync.when(
                      skipLoadingOnReload: true,
                      loading: () =>
                          const Center(child: CircularProgressIndicator()),
                      error: (e, _) => Center(child: Text('エラー: $e')),
                      data: (mealLogs) {
                        if (mealLogs.isEmpty) return const TimelineEmptyState();
                        // 写真が揃う前に並べると、空のカードが一度出てしまう
                        if (photosByLog == null) {
                          // 読めなかったら回り続けず、そう伝えて読み直せるようにする
                          if (photosAsync.hasError && !photosAsync.isLoading) {
                            return _PhotosLoadError(
                              error: photosAsync.error!,
                              onRetry: () =>
                                  ref.invalidate(mealPhotosByLogProvider),
                            );
                          }
                          return const Center(
                            child: CircularProgressIndicator(),
                          );
                        }
                        _maybeShowViewModeTip();

                        return switch (_viewMode) {
                          ViewMode.list => _buildListView(
                            mealLogs,
                            photosByLog,
                          ),
                          ViewMode.grid => _buildGridView(
                            mealLogs,
                            photosByLog,
                          ),
                          ViewMode.calendar => TimelineCalendar(
                            mealLogs: mealLogs,
                            photosByLog: photosByLog,
                            focusedDay: _focusedDay,
                            selectedDay: _selectedDay,
                            metric: _calendarMetric,
                            showAdvice: showAdviceButton(
                              ref.watch(adviceButtonProvider),
                              mealLogs,
                            ),
                            onDaySelected: (selected, focused) => setState(() {
                              _selectedDay = selected;
                              _focusedDay = focused;
                            }),
                            // 上の月の合計も切り替わるので setState が要る
                            onPageChanged: (focused) =>
                                setState(() => _focusedDay = focused),
                            onMetricChanged: (metric) =>
                                setState(() => _calendarMetric = metric),
                          ),
                        };
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  IconData get _viewModeIcon => switch (_viewMode) {
    ViewMode.list => Icons.view_list_outlined,
    ViewMode.grid => Icons.grid_view_outlined,
    ViewMode.calendar => Icons.calendar_month_outlined,
  };

  String get _viewModeLabel => switch (_viewMode) {
    ViewMode.list => 'リスト表示',
    ViewMode.grid => 'グリッド表示',
    ViewMode.calendar => 'カレンダー表示',
  };

  Future<void> _defaultLibraryPressed() async {
    final photos = await PhotoService.pickPhotos();
    if (photos.isEmpty || !mounted) return;
    context.push('/capture', extra: photos);
  }

  void _cycleViewMode() {
    // 自分で切り替えられた人に、あとから案内を出さない
    AppSettings.markCoachTipSeen(CoachTip.viewMode);
    final leavingCalendar = _viewMode == ViewMode.calendar;
    setState(() {
      _viewMode =
          ViewMode.values[(_viewMode.index + 1) % ViewMode.values.length];
    });
    if (leavingCalendar && _selectedDay != null) {
      _pendingScrollDay = _selectedDay;
    }
  }

  // ─── リスト表示（日付でグルーピング） ───

  Widget _buildListView(
    List<MealLog> mealLogs,
    Map<String, List<MealPhoto>> photosByLog,
  ) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final columns = TimelineLayout.listColumnsFor(width);
        final rows = TimelineLayout.listRows(mealLogs, columns);

        _scrollToPendingDay(
          _listController,
          (day) => TimelineLayout.listOffsetFor(day, rows, width, columns),
        );

        return RefreshIndicator(
          onRefresh: () => ref.read(mealLogsProvider.notifier).refresh(),
          child: ListView.builder(
            controller: _listController,
            padding: const EdgeInsets.only(bottom: 100),
            itemCount: rows.length,
            itemBuilder: (context, index) => switch (rows[index]) {
              TimelineDateRow(:final day) => TimelineDateHeader(day),
              TimelineMealRow(:final logs) => Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: TimelineLayout.pagePadding,
                  vertical: TimelineLayout.tileSpacing / 2,
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (var i = 0; i < columns; i++) ...[
                      if (i > 0)
                        const SizedBox(width: TimelineLayout.tileSpacing),
                      Expanded(
                        child: i < logs.length
                            ? MealCard(
                                key: ValueKey(logs[i].id),
                                mealLog: logs[i],
                                photos: photosByLog[logs[i].id] ?? const [],
                                onTap: () =>
                                    context.push('/meal/${logs[i].id}'),
                              )
                            : const SizedBox.shrink(),
                      ),
                    ],
                  ],
                ),
              ),
            },
          ),
        );
      },
    );
  }

  // ─── グリッド表示 ───

  Widget _buildGridView(
    List<MealLog> mealLogs,
    Map<String, List<MealPhoto>> photosByLog,
  ) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final columns = TimelineLayout.gridColumnsFor(width);

        _scrollToPendingDay(
          _gridController,
          (day) => TimelineLayout.gridOffsetFor(day, mealLogs, width, columns),
        );

        return RefreshIndicator(
          onRefresh: () => ref.read(mealLogsProvider.notifier).refresh(),
          child: MealTileGrid(
            logs: mealLogs,
            photosByLog: photosByLog,
            columns: columns,
            controller: _gridController,
          ),
        );
      },
    );
  }
}

/// 写真をまとめて読めなかったときの表示
class _PhotosLoadError extends StatelessWidget {
  const _PhotosLoadError({required this.error, required this.onRetry});

  final Object error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final tokens = KokoTokens.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.error_outline, color: tokens.textMuted),
            const SizedBox(height: 8),
            Text('写真を読み込めませんでした', style: TextStyle(color: tokens.textMuted)),
            const SizedBox(height: 4),
            Text(
              '$error',
              style: TextStyle(fontSize: 12, color: tokens.textFaint),
              textAlign: TextAlign.center,
              maxLines: 3,
            ),
            const SizedBox(height: 12),
            OutlinedButton(onPressed: onRetry, child: const Text('読み直す')),
          ],
        ),
      ),
    );
  }
}
