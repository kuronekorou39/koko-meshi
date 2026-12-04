import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../theme/app_theme.dart';
import 'map_filter.dart';

/// 絞り込みのシートを開く。適用したら新しい条件を、閉じただけなら null を返す
Future<MapFilter?> showMapFilterSheet(BuildContext context, MapFilter current) {
  return showModalBottomSheet<MapFilter>(
    context: context,
    isScrollControlled: true,
    builder: (_) => _MapFilterSheet(initial: current),
  );
}

class _MapFilterSheet extends StatefulWidget {
  const _MapFilterSheet({required this.initial});

  final MapFilter initial;

  @override
  State<_MapFilterSheet> createState() => _MapFilterSheetState();
}

class _MapFilterSheetState extends State<_MapFilterSheet> {
  late MapFilter _filter = widget.initial;

  /// 入力欄の中身はシートの描き直しをまたいで持つ(描き直すたびに作ると
  /// カーソルが先頭へ飛ぶ)。シートが閉じきってから捨てる
  late final _keyword = TextEditingController(text: widget.initial.keyword);

  @override
  void dispose() {
    _keyword.dispose();
    super.dispose();
  }

  void _apply() => Navigator.pop(context, _filter);

  void _selectPeriod(MapPeriod period) {
    final now = DateTime.now();
    setState(
      () => _filter = _filter.copyWith(
        dateFrom: period.startFrom(now),
        dateTo: now,
        period: period,
      ),
    );
  }

  Future<void> _pickCustomPeriod() async {
    final range = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
      locale: const Locale('ja'),
    );
    if (range == null || !mounted) return;
    setState(
      () => _filter = _filter.copyWith(
        dateFrom: range.start,
        dateTo: range.end,
        period: MapPeriod.custom,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = KokoTokens.of(context);
    final filter = _filter;
    // キーボードが出たぶんシートごと持ち上げる。中身はその上に残った
    // 高さで送れるので、横向きの低い画面でも入力欄が隠れない
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text('フィルタ', style: Theme.of(context).textTheme.titleMedium),
                  const Spacer(),
                  if (filter.isActive)
                    TextButton(
                      onPressed: () {
                        _keyword.clear();
                        setState(() => _filter = const MapFilter());
                      },
                      child: const Text('リセット'),
                    ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    color: tokens.textMuted,
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              const Divider(),
              const SizedBox(height: 16),

              // テキスト検索。キーボードが出ても見えるよう先頭に置く
              Text('キーワード', style: tokens.sectionLabel),
              const SizedBox(height: 8),
              TextField(
                controller: _keyword,
                textInputAction: TextInputAction.search,
                decoration: const InputDecoration(
                  hintText: 'メニュー名で検索',
                  prefixIcon: Icon(Icons.search, size: 20),
                ),
                onChanged: (v) => _filter = _filter.copyWith(keyword: v),
                onSubmitted: (_) => _apply(),
              ),
              const SizedBox(height: 16),

              // 期間
              Text('期間', style: tokens.sectionLabel),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [
                  _chip(
                    '全期間',
                    !filter.hasPeriod,
                    () => setState(
                      () => _filter = _filter.copyWith(clearPeriod: true),
                    ),
                  ),
                  for (final period in [
                    MapPeriod.week,
                    MapPeriod.month,
                    MapPeriod.threeMonths,
                  ])
                    _chip(
                      period.label,
                      filter.period == period,
                      () => _selectPeriod(period),
                    ),
                  ActionChip(
                    label: Text(
                      filter.period == MapPeriod.custom
                          ? '${DateFormat('M/d').format(filter.dateFrom!)}〜${DateFormat('M/d').format(filter.dateTo!)}'
                          : MapPeriod.custom.label,
                    ),
                    avatar: Icon(
                      Icons.calendar_today_outlined,
                      size: 16,
                      color: tokens.textMuted,
                    ),
                    onPressed: _pickCustomPeriod,
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // 適用ボタン
              SizedBox(
                width: double.infinity,
                child: FilledButton(onPressed: _apply, child: const Text('適用')),
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }

  Widget _chip(String label, bool selected, VoidCallback onTap) {
    return FilterChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => onTap(),
    );
  }
}
