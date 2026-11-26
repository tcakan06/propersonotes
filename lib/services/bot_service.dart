import 'package:flutter_foreground_task/flutter_foreground_task.dart';

import '../models/log_entry.dart';
import 'bot_engine.dart';
import 'storage.dart';

/// Arka plan (foreground service) yönetimi.
///
/// Android'de ekran kapalıyken de çalışabilmesi için bot, kalıcı bildirimli
/// bir "foreground service" içinde koşar. Tür olarak `remoteMessaging`
/// kullanıyoruz: Android 15'te `dataSync` türüne getirilen 6 saat/gün sınırı
/// bu türde yoktur.
///
/// ⚠️ Bazı üreticiler (Xiaomi, Huawei, Oppo, Samsung) agresif pil yönetimi
/// uygular. Ayarlar > Pil > "Kısıtlama yok" seçilmezse servis yine de
/// öldürülebilir. Uygulama ilk çalıştırmada pil optimizasyonu muafiyeti ister.
class BotService {
  static const _serviceId = 4242;

  static void init() {
    FlutterForegroundTask.init(
      androidNotificationOptions: AndroidNotificationOptions(
        channelId: 'gul_bot_service',
        channelName: 'DM Asistanı',
        channelDescription: 'Otomatik cevap servisi çalışırken görünür.',
        onlyAlertOnce: true,
      ),
      iosNotificationOptions: const IOSNotificationOptions(
        showNotification: false,
        playSound: false,
      ),
      foregroundTaskOptions: ForegroundTaskOptions(
        // Her 15 sn'de bir "tik" — asıl tarama aralığı ayarlardan gelir.
        eventAction: ForegroundTaskEventAction.repeat(15000),
        autoRunOnBoot: false,
        autoRunOnMyPackageReplaced: false,
        allowWakeLock: true,
        allowWifiLock: true,
      ),
    );
  }

  static Future<void> requestPermissions() async {
    if (await FlutterForegroundTask.checkNotificationPermission() !=
        NotificationPermission.granted) {
      await FlutterForegroundTask.requestNotificationPermission();
    }
    if (!await FlutterForegroundTask.isIgnoringBatteryOptimizations) {
      await FlutterForegroundTask.requestIgnoreBatteryOptimization();
    }
  }

  static Future<bool> get isRunning => FlutterForegroundTask.isRunningService;

  static Future<bool> start() async {
    await requestPermissions();
    if (await isRunning) return true;
    final r = await FlutterForegroundTask.startService(
      serviceId: _serviceId,
      serviceTypes: const [ForegroundServiceTypes.remoteMessaging],
      notificationTitle: 'DM Asistanı çalışıyor',
      notificationText: 'Yeni mesajlar kontrol ediliyor…',
      notificationButtons: const [
        NotificationButton(id: 'stop', text: 'Durdur'),
      ],
      notificationInitialRoute: '/',
      callback: startBotCallback,
    );
    return r is ServiceRequestSuccess;
  }

  static Future<void> stop() async {
    await FlutterForegroundTask.stopService();
  }
}

@pragma('vm:entry-point')
void startBotCallback() {
  FlutterForegroundTask.setTaskHandler(BotTaskHandler());
}

class BotTaskHandler extends TaskHandler {
  final _storage = Storage.instance;
  late final BotEngine _engine;
  bool _busy = false;
  bool _stopping = false;
  DateTime _nextRun = DateTime.fromMillisecondsSinceEpoch(0);

  Future<void> _log(LogLevel level, String msg) async {
    await _storage.addLog(LogEntry(level, msg));
    FlutterForegroundTask.sendDataToMain({'type': 'update'});
  }

  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {
    _engine = BotEngine(
      storage: _storage,
      log: _log,
      shouldStop: () => _stopping,
    );
    await _log(LogLevel.info, 'Bot başlatıldı.');
    _tick();
  }

  @override
  void onRepeatEvent(DateTime timestamp) => _tick();

  Future<void> _tick() async {
    if (_busy || _stopping || DateTime.now().isBefore(_nextRun)) return;
    _busy = true;
    try {
      await _engine.runCycle();
      final stats = await _storage.loadStats();
      FlutterForegroundTask.updateService(
        notificationTitle: 'DM Asistanı çalışıyor',
        notificationText:
            'Bugün: ${stats.accepted} istek onaylandı • ${stats.replied} cevap',
      );
    } on BotFatalError catch (e) {
      await _log(LogLevel.error, e.message);
      _stopping = true;
      await FlutterForegroundTask.stopService();
    } catch (e) {
      await _log(LogLevel.error, 'Hata: $e');
    } finally {
      final s = await _storage.loadSettings();
      _nextRun = DateTime.now().add(Duration(seconds: s.pollIntervalSec));
      _busy = false;
    }
  }

  @override
  void onNotificationButtonPressed(String id) {
    if (id == 'stop') {
      _stopping = true;
      FlutterForegroundTask.stopService();
    }
  }

  @override
  void onNotificationPressed() => FlutterForegroundTask.launchApp('/');

  @override
  Future<void> onDestroy(DateTime timestamp, bool isTimeout) async {
    _stopping = true;
    await _log(LogLevel.info, 'Bot durduruldu.');
    FlutterForegroundTask.sendDataToMain({'type': 'stopped'});
  }
}
