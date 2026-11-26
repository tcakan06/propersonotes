import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'models/bot_settings.dart';
import 'models/log_entry.dart';
import 'services/bot_service.dart';
import 'services/storage.dart';

final storageProvider = Provider<Storage>((ref) => Storage.instance);

final loggedInProvider = FutureProvider<bool>(
    (ref) => ref.watch(storageProvider).isLoggedIn);

final usernameProvider = FutureProvider<String?>(
    (ref) => ref.watch(storageProvider).igUsername);

final statsProvider = FutureProvider<DailyStats>(
    (ref) => ref.watch(storageProvider).loadStats());

final logsProvider = FutureProvider<List<LogEntry>>(
    (ref) => ref.watch(storageProvider).loadLogs());

class SettingsNotifier extends AsyncNotifier<BotSettings> {
  @override
  Future<BotSettings> build() => ref.watch(storageProvider).loadSettings();

  Future<void> save(BotSettings s) async {
    await ref.read(storageProvider).saveSettings(s);
    state = AsyncData(s);
  }
}

final settingsProvider =
    AsyncNotifierProvider<SettingsNotifier, BotSettings>(SettingsNotifier.new);

class RunningNotifier extends Notifier<bool> {
  @override
  bool build() {
    refresh();
    return false;
  }

  Future<void> refresh() async => state = await BotService.isRunning;

  Future<bool> start() async {
    final ok = await BotService.start();
    await refresh();
    return ok;
  }

  Future<void> stop() async {
    await BotService.stop();
    state = false;
  }
}

final runningProvider =
    NotifierProvider<RunningNotifier, bool>(RunningNotifier.new);
