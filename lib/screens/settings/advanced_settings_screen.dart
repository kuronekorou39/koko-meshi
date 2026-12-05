import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/app_settings_providers.dart';
import '../../theme/app_theme.dart';
import 'font_settings_screen.dart';

/// 詳細設定。めったに変えない項目を、設定の升を増やさずにここへまとめる
class AdvancedSettingsScreen extends ConsumerWidget {
  const AdvancedSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      appBar: AppBar(title: const Text('詳細設定')),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          16,
          16,
          16,
          24 + context.systemBottomInset,
        ),
        children: [
          Card(
            clipBehavior: Clip.antiAlias,
            child: ListTile(
              leading: const Icon(Icons.text_fields_outlined),
              title: const Text('フォント'),
              subtitle: Text(ref.watch(appFontProvider).label),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const FontSettingsScreen()),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
