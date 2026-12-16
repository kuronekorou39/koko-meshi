import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../../../config/features.dart';
import '../../../database/local_database.dart';
import '../../../models/meal_type.dart';
import '../../../providers/app_settings_providers.dart';
import '../../../providers/map_focus_providers.dart';
import '../../../providers/meal_providers.dart';
import '../../../services/app_settings_service.dart';
import '../../../services/location_service.dart';
import '../../../services/map_style.dart';
import '../../../services/places_service.dart';
import '../../../theme/meal_type_style.dart';
import '../../../widgets/coach_mark.dart';
import '../../../widgets/app_logo.dart';
import '../../../widgets/map_overlay_button.dart';
import '../../trace/trace_screen.dart';
import '../home_rail.dart';
import '../place_search_sheet.dart';
import 'map_filter.dart';
import 'map_filter_sheet.dart';
import 'map_layer_sheet.dart';
import 'map_clusters.dart';
import 'map_markers.dart';
import 'map_meal_groups.dart';
import 'map_record_sheet.dart';
import 'my_places_sheet.dart';

/// 地図を出してから、マイプレイスの案内を出すまで。ピンが並び、地図を
/// ひととおり眺めてもらってからにする
const _myPlacesTipDelay = Duration(seconds: 3);

/// 検索前に範囲を示すプレビュー円の既定値。検索条件を変えると追従する
const double _defaultSearchRadiusMeters = 500;

/// 束ねたピンを押したとき、ここまで寄っていたら、さらに寄らずに一覧を開く
const double _clusterOpenZoom = 18;

/// 束ねたピンの記録がこれより狭い範囲にあれば、寄っても分かれないので
/// 一覧を開く
const double _clusterOpenSpreadMeters = 30;

class MapTab extends ConsumerStatefulWidget {
  const MapTab({super.key, this.nav, this.isActive = true});

  /// 横向きのときのタブ切り替え。渡されたらヘッダを出さず、操作を左の列に並べる
  final HomeNav? nav;

  /// このタブが表に出ているか。裏に回っている間は現在地の取得を止める
  final bool isActive;

  @override
  ConsumerState<MapTab> createState() => _MapTabState();
}

class _MapTabState extends ConsumerState<MapTab> {
  GoogleMapController? _mapController;
  LatLng _initialPosition = const LatLng(35.6812, 139.7671);
  LatLng _currentCenter = const LatLng(35.6812, 139.7671);

  /// いまのズーム。視点を切り替えるときに保つ(16に戻すと、引いて
  /// 見ていた地図が切り替えのたびに寄ってしまう)
  double _currentZoom = 16;
  bool _loadingPosition = true;

  /// 地図に出すラベルの種類。設定に保存され、次に開いたときも保たれる
  Set<MapLabelLayer> _mapLabels = AppSettings.mapLabelLayers;
  bool _isTilted = true;

  // マーカー
  /// マイプレイスのピン
  Set<Marker> _savedPlaceMarkers = {};

  /// マイプレイスにまとめなかった記録のピン。ズームに合わせて束ね直す
  Set<Marker> _loneMarkers = {};

  /// マイプレイスにまとめなかった記録。ズームが変わったら、読み直さずに
  /// これを束ね直す
  List<MapLoneMeal> _lone = const [];

  /// [_loneMarkers] を束ねたときのズーム(0.5刻み)。変わったら束ね直す
  double? _clusteredZoom;
  // 蓄積型: placeId → Marker
  final Map<String, Marker> _placeMarkersMap = {};
  // 蓄積型: placeId → PlaceInfo（タップ用）
  final Map<String, PlaceInfo> _placeInfoMap = {};

  // 検索ボタン表示フラグ
  bool _showSearchButton = false;
  bool _isSearching = false;

  /// 検索条件。シートで変えるとプレビュー円の大きさにも反映される
  PlaceSearchOptions _searchOptions = const PlaceSearchOptions(
    radiusMeters: _defaultSearchRadiusMeters,
  );

  /// 直近の検索結果(一覧表示用)。null なら一覧を出さない。
  /// 地図のピンは蓄積型なので、こちらとは寿命が違う
  List<PlaceInfo>? _searchResults;
  LatLng? _searchCenter;

  /// 開いているシートの中身。null なら閉じている
  MapSheetContent? _sheetContent;

  /// 記録のシート(キー→中身)。記録を読み直したあと、開いているシートを
  /// 新しい中身に差し替えるために持つ
  Map<String, MapSheetContent> _savedPlaceSheets = {};
  Map<String, MapSheetContent> _loneSheets = {};

  /// 場所ごとの記録を、写真のタイルで並べるか(false なら行の一覧)
  bool _sheetAsGrid = false;

  final _sheetController = DraggableScrollableController();

  /// マイプレイスのボタン。初めて開いたときの案内で囲む相手
  final _myPlacesKey = GlobalKey();

  /// 自分で地図を動かしたか。現在地が遅れて取れたときに連れ戻さないため
  bool _userMovedMap = false;

  /// 地図ができる前に現在地が取れたときの控え
  LatLng? _pendingCenter;

  // フィルタ
  MapFilter _filter = const MapFilter();

  /// いまのピンを描いたときの色。ライトとダークを切り替えたら描き直す
  ColorScheme? _markerColors;

  @override
  void initState() {
    super.initState();
    _initStartPosition();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final colors = Theme.of(context).colorScheme;
    if (_markerColors != null && _markerColors != colors) _loadMealMarkers();
  }

  @override
  void dispose() {
    _sheetController.dispose();
    _mapController?.dispose();
    super.dispose();
  }

  /// 初めてマップを開いた人に、マイプレイスを一度だけ教える。
  /// 待っている間に記録の一覧へ戻ったら出さない(次に開いたときに出す)
  Future<void> _maybeShowMyPlacesTip() async {
    if (AppSettings.isCoachTipSeen(CoachTip.myPlaces) || !mounted) return;
    final shown = await showCoachMark(
      context,
      targetKey: _myPlacesKey,
      delay: _myPlacesTipDelay,
      stillWanted: () => mounted && widget.isActive,
      message:
          'マイプレイスに自宅やよく行くお店を登録できます。\n'
          '近くで食べた記録はそのピンにまとまります。',
    );
    if (shown) await AppSettings.markCoachTipSeen(CoachTip.myPlaces);
  }

  /// ラベルの表示を切り替えるシート([showMapLayerSheet])
  Future<void> _showLayerSheet() => showMapLayerSheet(
    context,
    current: _mapLabels,
    onChanged: _applyMapLabels,
  );

  Future<void> _applyMapLabels(Set<MapLabelLayer> layers) async {
    setState(() => _mapLabels = layers);
    await AppSettings.setMapLabelLayers(layers);
  }

  /// 地図を最初に出す場所を決める。
  ///
  /// 現在地は取れるまで数秒かかることがあるので、待たずに前回の現在地
  /// (無ければ自宅)で地図を出し、取れたらそこへ寄る。
  Future<void> _initStartPosition() async {
    final last = AppSettings.lastMapPosition;
    var start = last == null ? null : LatLng(last.$1, last.$2);
    if (start == null) {
      final places = await LocalDatabase.getSavedPlaces();
      final home = places.where((p) => p.iconType == 'home').firstOrNull;
      if (home != null) start = LatLng(home.latitude, home.longitude);
    }
    if (!mounted) return;
    setState(() {
      if (start != null) {
        _initialPosition = start;
        _currentCenter = start;
      }
      _loadingPosition = false;
    });
    _moveToCurrentPosition(onlyIfUntouched: true);
  }

  /// 現在地へ寄る。[onlyIfUntouched] なら、待っている間に自分で地図を
  /// 動かしていた場合は何もしない(見ていた場所から勝手に連れ戻さない)。
  Future<void> _moveToCurrentPosition({bool onlyIfUntouched = false}) async {
    // 取れなければ(時間切れなど) null。地図はすでに出ているので、そのままにする
    final pos = await LocationService.getCurrentPosition();
    if (!mounted || pos == null) return;
    final latLng = LatLng(pos.latitude, pos.longitude);
    await AppSettings.setLastMapPosition(latLng.latitude, latLng.longitude);
    if (!mounted || (onlyIfUntouched && _userMovedMap)) return;

    _currentCenter = latLng;
    final controller = _mapController;
    if (controller == null) {
      _pendingCenter = latLng;
    } else {
      controller.animateCamera(CameraUpdate.newLatLng(latLng));
    }
  }

  Future<void> _loadMealMarkers() async {
    final mealLogs = await LocalDatabase.getMealLogs();
    final savedPlaces = await LocalDatabase.getSavedPlaces();
    // 写真は記録ごとに問い合わせず、まとめて受け取る
    final photosByLog = await ref.read(mealPhotosByLogProvider.future);
    if (!mounted) return;
    final groups = groupMealsForMap(
      logs: mealLogs,
      photosByLog: photosByLog,
      places: savedPlaces,
      filter: _filter,
    );
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final colors = Theme.of(context).colorScheme;
    _markerColors = colors;
    final markers = <Marker>{};
    final sheets = <String, MapSheetContent>{};

    // SavedPlaceマーカー（食事件数バッジ付き）
    for (final place in savedPlaces) {
      final logs = groups.byPlace[place.tag] ?? const <MealLogWithPhotos>[];
      final count = logs.length;

      // 記録の無い場所も同じ形で立てる(件数のバッジだけ出さない)
      final icon = await countBadgeMarker(
        place.iconType == 'home' ? Icons.home : Icons.star,
        count,
        devicePixelRatio: dpr,
        colors: colors,
      );
      if (!mounted) return;

      final sheetKey = 'group_${place.tag}';
      if (count > 0) {
        sheets[sheetKey] = GroupSheet(
          key: sheetKey,
          name: place.name,
          meals: logs,
        );
      }

      markers.add(
        Marker(
          markerId: MarkerId('saved_${place.id}'),
          position: LatLng(place.latitude, place.longitude),
          icon: icon,
          anchor: markerAnchorCenter,
          zIndexInt: 3,
          onTap: count > 0 ? () => _openSheet(sheetKey) : null,
          infoWindow: count == 0
              ? InfoWindow(title: place.name)
              : InfoWindow.noText,
        ),
      );
    }

    if (!mounted) return;
    _savedPlaceMarkers = markers;
    _savedPlaceSheets = sheets;
    _lone = groups.lone;
    await _clusterLoneMeals(force: true);
  }

  /// まとめなかった記録を、いまのズームで近いものどうし束ねてピンにする。
  /// ズームが 0.5 より小さくしか変わっていなければ何もしない([force] を除く)
  Future<void> _clusterLoneMeals({bool force = false}) async {
    final zoom = (_currentZoom * 2).floorToDouble() / 2;
    if (!force && zoom == _clusteredZoom) return;
    _clusteredZoom = zoom;

    final dpr = MediaQuery.devicePixelRatioOf(context);
    final markers = <Marker>{};
    final sheets = <String, MapSheetContent>{};

    for (final cluster in clusterLoneMeals(_lone, zoom: zoom)) {
      final meals = cluster.meals;
      final position = LatLng(cluster.latitude, cluster.longitude);

      if (meals.length == 1) {
        final meal = meals.single.meal;
        final sheetKey = 'meal_${meal.log.id}';
        sheets[sheetKey] = MealSheet(
          key: sheetKey,
          log: meal.log,
          photos: meal.photos,
        );
        markers.add(
          Marker(
            markerId: MarkerId(sheetKey),
            position: position,
            icon: await mealTypeMarker(
              meal.log.mealType,
              devicePixelRatio: dpr,
            ),
            anchor: markerAnchorCenter,
            zIndexInt: 2,
            onTap: () => _openSheet(sheetKey),
          ),
        );
        continue;
      }

      // 束の名前は芯にした記録から付ける(ズームを変えても、芯が同じなら
      // 開いているシートがそのまま差し替わる)
      final sheetKey = 'near_${meals.first.meal.log.id}_${meals.length}';
      sheets[sheetKey] = GroupSheet(
        key: sheetKey,
        name: 'この辺りの記録',
        meals: [for (final m in meals) m.meal],
      );
      final types = {for (final m in meals) m.meal.log.mealType};
      markers.add(
        Marker(
          markerId: MarkerId(sheetKey),
          position: position,
          icon: await clusterMarker(
            meals.length,
            // 種別がそろっていればその色、混ざっていれば種別の無い色
            (types.length == 1 ? types.single : MealType.unset).onMap,
            devicePixelRatio: dpr,
          ),
          anchor: markerAnchorCenter,
          zIndexInt: 2,
          onTap: () => _openCluster(cluster, sheetKey),
        ),
      );
      if (!mounted) return;
    }

    if (!mounted) return;
    setState(() {
      _loneMarkers = markers;
      _loneSheets = sheets;
      // 開いているシートは新しい中身に差し替える。詳細で直した名前が
      // 反映され、消した記録は残らない
      final openKey = _sheetContent?.key;
      if (openKey != null) _sheetContent = _sheets[openKey];
    });
  }

  Map<String, MapSheetContent> get _sheets => {
    ..._savedPlaceSheets,
    ..._loneSheets,
  };

  /// 束ねたピンを押したとき。寄れば分かれるなら、束の全部が入るところまで
  /// 寄る。同じ場所に重なっていて寄っても分かれないなら、一覧を開く
  void _openCluster(MapCluster cluster, String sheetKey) {
    final lats = cluster.meals.map((m) => m.latitude);
    final lngs = cluster.meals.map((m) => m.longitude);
    final bounds = LatLngBounds(
      southwest: LatLng(lats.reduce(math.min), lngs.reduce(math.min)),
      northeast: LatLng(lats.reduce(math.max), lngs.reduce(math.max)),
    );
    final spread = Geolocator.distanceBetween(
      bounds.southwest.latitude,
      bounds.southwest.longitude,
      bounds.northeast.latitude,
      bounds.northeast.longitude,
    );
    if (_currentZoom >= _clusterOpenZoom || spread < _clusterOpenSpreadMeters) {
      _openSheet(sheetKey);
      return;
    }
    _mapController?.animateCamera(CameraUpdate.newLatLngBounds(bounds, 72));
  }

  void _openSheet(String key) {
    final content = _sheets[key];
    if (content != null) setState(() => _sheetContent = content);
  }

  /// 条件シートを開いてから検索する。条件を決めずに閉じたら何もしない
  Future<void> _openSearchOptions() async {
    final options = await showPlaceSearchOptions(context, _searchOptions);
    if (options == null || !mounted) return;
    setState(() => _searchOptions = options);
    await _searchNearbyRestaurants();
  }

  Future<void> _searchNearbyRestaurants() async {
    setState(() => _isSearching = true);

    final searchCenter = _currentCenter;
    final result = await PlacesService.searchNearbyRestaurants(
      latitude: searchCenter.latitude,
      longitude: searchCenter.longitude,
      options: _searchOptions,
    );

    if (!mounted) return;

    // 失敗を0件として黙って返すと「この辺に店が無い」と読めてしまう
    if (!result.ok) {
      setState(() => _isSearching = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(result.error!.message)));
      return;
    }
    if (result.places.isEmpty) {
      setState(() => _isSearching = false);
      // 条件で絞った結果の0件は「店が無い」ではないので、言い分けて出す
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _searchOptions.hasNarrowing
                ? '条件に合うお店は見つかりませんでした'
                : 'この辺りにお店は見つかりませんでした',
          ),
        ),
      );
      return;
    }

    // 結果を蓄積（重複はplaceIdで除外）
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final colors = Theme.of(context).colorScheme;
    for (final place in result.places) {
      if (_placeInfoMap.containsKey(place.id)) continue;

      _placeInfoMap[place.id] = place;
      final icon = await createLabeledMarker(
        place.name,
        devicePixelRatio: dpr,
        colors: colors,
      );
      if (!mounted) return;

      _placeMarkersMap[place.id] = Marker(
        markerId: MarkerId('place_${place.id}'),
        position: LatLng(place.latitude, place.longitude),
        icon: icon,
        anchor: const Offset(0.5, 0.3),
        zIndexInt: 1,
        alpha: 0.9,
        onTap: () => _showPlaceSheet(_placeInfoMap[place.id]!),
      );
    }

    setState(() {
      _showSearchButton = false;
      _isSearching = false;
      // 並び順を指定できてもピンだけでは順序が見えないので一覧を出す
      _searchResults = result.places;
      _searchCenter = searchCenter;
    });
  }

  void _showPlaceSheet(PlaceInfo place) {
    setState(() => _sheetContent = PlaceSheet(place));
  }

  void _closeSheet() {
    if (_sheetContent == null) return;
    setState(() => _sheetContent = null);
  }

  Future<void> _toggleTilt() async {
    final newTilt = _isTilted ? 0.0 : 45.0;
    setState(() => _isTilted = !_isTilted);
    _mapController?.animateCamera(
      CameraUpdate.newCameraPosition(
        CameraPosition(
          target: _currentCenter,
          zoom: _currentZoom,
          tilt: newTilt,
          bearing: 0,
        ),
      ),
    );
  }

  /// マイプレイスのシート([showMyPlacesSheet])。「この場所に移動」で寄る
  Future<void> _showPlacesManager() => showMyPlacesSheet(
    context,
    onMoveTo: (place) => _mapController?.animateCamera(
      CameraUpdate.newCameraPosition(
        CameraPosition(
          target: LatLng(place.latitude, place.longitude),
          zoom: 16,
          tilt: _isTilted ? 45 : 0,
        ),
      ),
    ),
  );

  void _clearSearchResults() {
    setState(() {
      _placeMarkersMap.clear();
      _placeInfoMap.clear();
      _searchResults = null;
    });
  }

  /// 詳細画面から渡された場所へ寄る。読んだら消して、次に開いたときに
  /// また寄ってしまわないようにする。
  Future<void> _consumeMapFocus() async {
    final focus = ref.read(mapFocusProvider);
    if (focus == null) return;
    ref.read(mapFocusProvider.notifier).state = null;

    final target = LatLng(focus.latitude, focus.longitude);
    // 遅れて取れた現在地で、指定された場所から離れてしまわないように
    _userMovedMap = true;
    setState(() => _currentCenter = target);
    await _mapController?.animateCamera(CameraUpdate.newLatLngZoom(target, 17));
    final label = focus.label;
    if (label != null && label.isNotEmpty && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(label), duration: const Duration(seconds: 2)),
      );
    }
  }

  /// 一覧から店を選んだとき: 地図をそこへ寄せて詳細シートに切り替える
  Future<void> _focusPlace(PlaceInfo place) async {
    setState(() => _searchResults = null);
    await _mapController?.animateCamera(
      CameraUpdate.newLatLngZoom(LatLng(place.latitude, place.longitude), 17),
    );
    if (mounted) _showPlaceSheet(place);
  }

  @override
  Widget build(BuildContext context) {
    // 記録か写真が変わったらピンを作り直す(写真の側は記録の変更も拾う)
    ref.listen(mealPhotosByLogProvider, (_, next) {
      if (next.hasValue && !next.isLoading) _loadMealMarkers();
    });
    // マイプレイスが変わったときも(設定画面で消した・名前を変えた等)
    ref.listen(savedPlacesProvider, (_, next) {
      if (next.hasValue && !next.isLoading) _loadMealMarkers();
    });
    // マップを開いたままで場所を指定された場合(タブが既にマップのとき)
    ref.listen(mapFocusProvider, (_, next) {
      if (next != null) _consumeMapFocus();
    });

    final nav = widget.nav;
    final actions = [
      // 記録に必要な機能ではないので、設定で足した人にだけ出す
      if (ref.watch(funFeaturesProvider).contains(FunFeature.trace))
        RailAction(
          icon: Icons.play_circle_outline,
          tooltip: '軌跡を再生',
          onTap: () => Navigator.of(
            context,
          ).push(MaterialPageRoute(builder: (_) => const TraceScreen())),
        ),
      RailAction(
        icon: Icons.filter_list,
        tooltip: 'フィルタ',
        badge: _filter.isActive,
        onTap: _showFilterSheet,
      ),
    ];

    return Scaffold(
      // キーボードが出ても地図の大きさを変えない。変えると地図が出入りの
      // たびに伸び縮みして、裏でぴくぴく動いて見える(入力欄はシートの側で
      // キーボードを避ける)
      resizeToAvoidBottomInset: false,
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
              child: _loadingPosition
                  ? const Center(child: CircularProgressIndicator())
                  : LayoutBuilder(
                      builder: (context, constraints) =>
                          _buildMapStack(constraints, sidePanel: nav != null),
                    ),
            ),
          ),
        ],
      ),
    );
  }

  /// 地図と、その上に重ねる操作・シート。
  /// [sidePanel] なら記録を下からのシートではなく左の欄に出す(横向き)。
  Widget _buildMapStack(BoxConstraints constraints, {required bool sidePanel}) {
    final allMarkers = {
      ..._savedPlaceMarkers,
      ..._loneMarkers,
      ..._placeMarkersMap.values,
    };
    final scheme = Theme.of(context).colorScheme;
    final content = _sheetContent;

    // プレビュー円（検索前に範囲を示す）
    final previewCircle = Circle(
      circleId: const CircleId('preview'),
      center: _currentCenter,
      radius: _searchOptions.radiusMeters,
      fillColor: scheme.primary.withValues(alpha: 0.06),
      strokeColor: scheme.primary.withValues(alpha: 0.4),
      strokeWidth: 2,
    );

    final allCircles = {
      if (_showSearchButton && AppFeatures.placeSearch) previewCircle,
    };

    // シートや欄に隠れないように、重ねるボタンを逃がす
    final panelInset = sidePanel && content != null ? mapSidePanelWidth : 0.0;
    final sheetInset = !sidePanel && content != null
        ? constraints.maxHeight * mapSheetPeekSize
        : 0.0;

    return Stack(
      children: [
        // 指で地図に触れたことを覚えておく(現在地へ連れ戻さないため)
        Listener(
          onPointerDown: (_) => _userMovedMap = true,
          child: GoogleMap(
            initialCameraPosition: CameraPosition(
              target: _initialPosition,
              zoom: 16,
              tilt: 45,
            ),
            markers: allMarkers,
            circles: allCircles,
            // 裏に回っている間は現在地を追わない(電池のため)
            myLocationEnabled: widget.isActive,
            myLocationButtonEnabled: false,
            zoomControlsEnabled: false,
            mapToolbarEnabled: false,
            compassEnabled: false,
            buildingsEnabled: true,
            style: buildMapStyle(_mapLabels),
            onMapCreated: (controller) {
              _mapController = controller;
              final pending = _pendingCenter;
              if (pending != null) {
                _pendingCenter = null;
                controller.moveCamera(CameraUpdate.newLatLng(pending));
              }
              _loadMealMarkers().then((_) => _maybeShowMyPlacesTip());
              // 詳細画面から場所を指定されて開かれた場合。地図が
              // できるまでカメラを動かせないのでここで消化する
              _consumeMapFocus();
              // 費用対策: 自動検索は廃止。マップを開くたびに課金APIが飛ぶのを防ぐ。
              // 店舗検索は「このエリアで検索」ボタンの明示タップ時のみ実行する。
            },
            onCameraMove: (position) {
              _currentCenter = position.target;
              _currentZoom = position.zoom;
              final tilted = position.tilt > 10;
              if (tilted != _isTilted || _showSearchButton) {
                setState(() {
                  _isTilted = tilted;
                  _showSearchButton = false;
                });
              }
            },
            onCameraIdle: () {
              setState(() => _showSearchButton = true);
              _clusterLoneMeals();
            },
            onTap: (_) => _closeSheet(),
          ),
        ),

        // 視点切り替え・ラベル表示の切り替え
        Positioned(
          top: 16,
          left: 16 + panelInset,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              MapOverlayButton(
                icon: _isTilted
                    ? Icons.map_outlined
                    : Icons.view_in_ar_outlined,
                tooltip: _isTilted ? '真上から表示' : '立体表示',
                onTap: _toggleTilt,
              ),
              const SizedBox(height: 8),
              MapOverlayButton(
                icon: _mapLabels.isEmpty ? Icons.layers_outlined : Icons.layers,
                tooltip: '地図に出すもの',
                onTap: _showLayerSheet,
              ),
            ],
          ),
        ),

        // 検索結果クリアボタン
        if (_placeMarkersMap.isNotEmpty)
          Positioned(
            top: 16,
            right: 16,
            child: MapOverlayButton(
              icon: Icons.layers_clear_outlined,
              tooltip: '検索結果をクリア',
              onTap: _clearSearchResults,
            ),
          ),

        // 「このエリアで検索」ボタン。
        // 配布ビルドでは丸ごと出さない([AppFeatures.placeSearch])。
        // 以前は「準備中」と分かる形のボタンを置いていたが、App Review
        // ガイドライン2.1 が coming soon 表示を差し戻し対象にしている
        if (_showSearchButton && AppFeatures.placeSearch)
          Positioned(
            top: 16,
            left: panelInset,
            right: 0,
            child: Center(
              child: MapSearchButton(
                searching: _isSearching,
                narrowed: _searchOptions.hasNarrowing,
                onTap: _openSearchOptions,
              ),
            ),
          ),

        // 検索結果の一覧
        if (_searchResults != null && _searchCenter != null)
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Material(
              color: Theme.of(context).colorScheme.surface,
              elevation: 8,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: constraints.maxHeight * 0.5,
                ),
                child: SafeArea(
                  top: false,
                  child: PlaceSearchResultList(
                    places: _searchResults!,
                    centerLat: _searchCenter!.latitude,
                    centerLng: _searchCenter!.longitude,
                    options: _searchOptions,
                    onTapPlace: _focusPlace,
                    onClose: () => setState(() => _searchResults = null),
                  ),
                ),
              ),
            ),
          ),

        // マイプレイス・現在地ボタン
        Positioned(
          bottom: 16 + sheetInset,
          right: 16,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              MapOverlayButton(
                key: _myPlacesKey,
                icon: Icons.bookmark_outline,
                tooltip: 'マイプレイス',
                onTap: _showPlacesManager,
              ),
              const SizedBox(height: 8),
              MapOverlayButton(
                icon: Icons.my_location,
                tooltip: '現在地へ移動',
                onTap: _moveToCurrentPosition,
              ),
            ],
          ),
        ),

        if (content != null && sidePanel)
          Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            width: mapSidePanelWidth,
            child: MapRecordPanel(
              content: content,
              asGrid: _sheetAsGrid,
              onToggleGrid: _toggleSheetGrid,
              onClose: _closeSheet,
            ),
          ),
        if (content != null && !sidePanel)
          MapRecordSheet(
            content: content,
            controller: _sheetController,
            asGrid: _sheetAsGrid,
            onToggleGrid: _toggleSheetGrid,
            onClose: _closeSheet,
          ),
      ],
    );
  }

  void _toggleSheetGrid() => setState(() => _sheetAsGrid = !_sheetAsGrid);

  /// 絞り込みのシート([showMapFilterSheet])。適用したらピンを作り直す
  Future<void> _showFilterSheet() async {
    final next = await showMapFilterSheet(context, _filter);
    if (next == null || !mounted) return;
    setState(() => _filter = next);
    _loadMealMarkers();
  }
}
