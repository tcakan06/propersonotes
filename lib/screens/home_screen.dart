import 'dart:async';

import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../providers.dart';
import '../widgets/log_tile.dart';
import 'logs_screen.dart';
import 'settings_screen.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  Timer? _timer;
  bool _toggling = false;

  void _onTaskData(Object data) {
    if (!mounted) return;
    _refresh();
  }

  void _refresh() {
    ref.invalidate(statsProvider);
    ref.invalidate(logsProvider);
    ref.read(runningProvider.notifier).refresh();
  }

  @override
  void initState() {
    super.initState();
    FlutterForegroundTask.addTaskDataCallback(_onTaskData);
    // Servis başka bir isolate'te çalıştığından yedek olarak periyodik yenile.
    _timer = Timer.periodic(const Duration(seconds: 5), (_) => _refresh());
  }

  @override
  void dispose() {
    FlutterForegroundTask.removeTaskDataCallback(_onTaskData);
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _toggle(bool running) async {
    setState(() => _toggling = true);
    final n = ref.read(runningProvider.notifier);
    if (running) {
      await n.stop();
    } else {
      final ok = await n.start();
      if (!ok && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Servis başlatılamadı. Bildirim iznini kontrol et.')));
      }
    }
    if (mounted) setState(() => _toggling = false);
    _refresh();
  }

  Future<void> _logout() async {
    await ref.read(runningProvider.notifier).stop();
    await ref.read(storageProvider).logout();
    ref.invalidate(loggedInProvider);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final running = ref.watch(runningProvider);
    final stats = ref.watch(statsProvider).value;
    final logs = ref.watch(logsProvider).value ?? const [];
    final settings = ref.watch(settingsProvider).value;
    final username = ref.watch(usernameProvider).value;

    return Scaffold(
      appBar: AppBar(
        title: Text(username == null ? 'DM Asistanı' : '@$username'),
        actions: [
          IconButton(
            tooltip: 'Loglar',
            icon: const Icon(Icons.receipt_long_rounded),
            onPressed: () => Navigator.push(context,
                MaterialPageRoute(builder: (_) => const LogsScreen())),
          ),
          IconButton(
            tooltip: 'Ayarlar',
            icon: const Icon(Icons.tune_rounded),
            onPressed: () => Navigator.push(context,
                MaterialPageRoute(builder: (_) => const SettingsScreen())),
          ),
          PopupMenuButton<String>(
            onSelected: (v) => v == 'logout' ? _logout() : null,
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'logout', child: Text('Çıkış yap')),
            ],
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async => _refresh(),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            const SizedBox(height: 12),
            Center(
              child: _PowerButton(
                running: running,
                busy: _toggling,
                onTap: () => _toggle(running),
              ),
            ),
            const SizedBox(height: 16),
            Center(
              child: Chip(
                avatar: Icon(Icons.circle,
                    size: 12, color: running ? Colors.green : cs.outline),
                label: Text(running ? 'Çalışıyor' : 'Durduruldu'),
              ),
            ),
            if (settings?.onlyRequests == true)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text('Sadece mesaj isteklerine cevap veriliyor',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12)),
              ),
            const SizedBox(height: 24),
            Row(
              children: [
                Expanded(
                  child: _StatCard(
                    icon: Icons.person_add_alt_1_rounded,
                    label: 'Onaylanan istek',
                    value: stats?.accepted ?? 0,
                    limit: settings?.dailyRequestLimit,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _StatCard(
                    icon: Icons.send_rounded,
                    label: 'Cevaplanan mesaj',
                    value: stats?.replied ?? 0,
                    limit: settings?.dailyReplyLimit,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 24),
            Row(
              children: [
                Text('Son işlemler',
                    style: Theme.of(context).textTheme.titleMedium),
                const Spacer(),
                TextButton(
                  onPressed: () => Navigator.push(context,
                      MaterialPageRoute(builder: (_) => const LogsScreen())),
                  child: const Text('Tümü'),
                ),
              ],
            ),
            Card(
              margin: EdgeInsets.zero,
              child: logs.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.all(24),
                      child: Center(child: Text('Henüz kayıt yok')),
                    )
                  : Column(
                      children: [
                        for (final l in logs.take(10)) LogTile(entry: l),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PowerButton extends StatelessWidget {
  final bool running;
  final bool busy;
  final VoidCallback onTap;

  const _PowerButton(
      {required this.running, required this.busy, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final bg = running ? cs.error : cs.primary;
    final fg = running ? cs.onError : cs.onPrimary;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 300),
      width: 180,
      height: 180,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: bg,
        boxShadow: [
          BoxShadow(
            color: bg.withValues(alpha: 0.35),
            blurRadius: 30,
            spreadRadius: 4,
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: busy ? null : onTap,
          child: Center(
            child: busy
                ? CircularProgressIndicator(color: fg)
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                          running
                              ? Icons.stop_rounded
                              : Icons.play_arrow_rounded,
                          size: 64,
                          color: fg),
                      Text(running ? 'DURDUR' : 'ÇALIŞTIR',
                          style: TextStyle(
                              color: fg,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 1.2)),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

class _StatCard extends StatelessWidget {
  final IconData icon;
  final String label;
  final int value;
  final int? limit;

  const _StatCard(
      {required this.icon,
      required this.label,
      required this.value,
      this.limit});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final progress =
        (limit == null || limit == 0) ? 0.0 : (value / limit!).clamp(0.0, 1.0);
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: cs.primary),
            const SizedBox(height: 10),
            Text('$value',
                style: Theme.of(context)
                    .textTheme
                    .headlineMedium
                    ?.copyWith(fontWeight: FontWeight.w700)),
            Text(label, style: TextStyle(color: cs.onSurfaceVariant)),
            const SizedBox(height: 10),
            LinearProgressIndicator(
                value: progress, borderRadius: BorderRadius.circular(4)),
            const SizedBox(height: 4),
            Text('Bugün • limit ${limit ?? '-'}',
                style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant)),
          ],
        ),
      ),
    );
  }
}
