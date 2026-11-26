import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../models/log_entry.dart';
import '../providers.dart';
import '../widgets/log_tile.dart';

class LogsScreen extends ConsumerStatefulWidget {
  const LogsScreen({super.key});

  @override
  ConsumerState<LogsScreen> createState() => _LogsScreenState();
}

class _LogsScreenState extends ConsumerState<LogsScreen> {
  LogLevel? _filter;

  Future<void> _clear() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Loglar silinsin mi?'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Vazgeç')),
          FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Sil')),
        ],
      ),
    );
    if (ok == true) {
      await ref.read(storageProvider).clearLogs();
      ref.invalidate(logsProvider);
    }
  }

  @override
  Widget build(BuildContext context) {
    final logs = ref.watch(logsProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Loglar'),
        actions: [
          IconButton(
            tooltip: 'Yenile',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () => ref.invalidate(logsProvider),
          ),
          IconButton(
            tooltip: 'Temizle',
            icon: const Icon(Icons.delete_outline_rounded),
            onPressed: _clear,
          ),
        ],
      ),
      body: Column(
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              children: [
                _chip(null, 'Tümü'),
                _chip(LogLevel.success, 'Başarılı'),
                _chip(LogLevel.info, 'Bilgi'),
                _chip(LogLevel.warning, 'Uyarı'),
                _chip(LogLevel.error, 'Hata'),
              ],
            ),
          ),
          Expanded(
            child: logs.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => Center(child: Text('$e')),
              data: (all) {
                final list = _filter == null
                    ? all
                    : all.where((l) => l.level == _filter).toList();
                if (list.isEmpty) {
                  return const Center(child: Text('Kayıt yok'));
                }
                return RefreshIndicator(
                  onRefresh: () async => ref.invalidate(logsProvider),
                  child: ListView.separated(
                    itemCount: list.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (_, i) =>
                        LogTile(entry: list[i], showDate: true),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _chip(LogLevel? level, String label) => Padding(
        padding: const EdgeInsets.only(right: 8),
        child: ChoiceChip(
          label: Text(label),
          selected: _filter == level,
          onSelected: (_) => setState(() => _filter = level),
        ),
      );
}
