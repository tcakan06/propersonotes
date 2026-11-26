import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/bot_settings.dart';
import '../models/log_entry.dart';

/// Kalıcı depolama.
///
/// ÖNEMLİ: Bot arka planda AYRI bir isolate'te (foreground service) çalışır.
/// Bu yüzden önbellek tutmayan [SharedPreferencesAsync] kullanıyoruz; böylece
/// UI ve arka plan servisi her zaman diskteki güncel değeri okur.
class Storage {
  Storage._();
  static final Storage instance = Storage._();

  final SharedPreferencesAsync _prefs = SharedPreferencesAsync();
  final FlutterSecureStorage _secure = const FlutterSecureStorage();

  static const _kIgToken = 'ig_token';
  static const _kGrokKey = 'grok_key';
  static const _kIgUsername = 'ig_username';
  static const _kIgUserId = 'ig_user_id';
  static const _kTokenRefreshedAt = 'ig_token_refreshed_at';
  static const _kSettings = 'settings';
  static const _kLogs = 'logs';
  static const _kStatsDay = 'stats_day';
  static const _kStatsAccepted = 'stats_accepted';
  static const _kStatsReplied = 'stats_replied';
  static const _kHandled = 'handled_messages';
  static const _kAcceptedConvs = 'accepted_conversations';

  static const maxLogs = 500;

  // ---------- Kimlik bilgileri (şifreli) ----------
  Future<String?> get igToken => _secure.read(key: _kIgToken);
  Future<String?> get grokKey => _secure.read(key: _kGrokKey);

  Future<void> saveCredentials({
    required String igToken,
    required String grokKey,
    required String igUsername,
    required String igUserId,
  }) async {
    await _secure.write(key: _kIgToken, value: igToken);
    await _secure.write(key: _kGrokKey, value: grokKey);
    await _prefs.setString(_kIgUsername, igUsername);
    await _prefs.setString(_kIgUserId, igUserId);
    await _prefs.setInt(
        _kTokenRefreshedAt, DateTime.now().millisecondsSinceEpoch);
  }

  Future<void> updateIgToken(String token) async {
    await _secure.write(key: _kIgToken, value: token);
    await _prefs.setInt(
        _kTokenRefreshedAt, DateTime.now().millisecondsSinceEpoch);
  }

  Future<DateTime?> get tokenRefreshedAt async {
    final ms = await _prefs.getInt(_kTokenRefreshedAt);
    return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
  }

  Future<String?> get igUsername => _prefs.getString(_kIgUsername);
  Future<String?> get igUserId => _prefs.getString(_kIgUserId);

  Future<bool> get isLoggedIn async =>
      (await igToken)?.isNotEmpty == true &&
      (await grokKey)?.isNotEmpty == true;

  Future<void> logout() async {
    await _secure.delete(key: _kIgToken);
    await _secure.delete(key: _kGrokKey);
    await _prefs.remove(_kIgUsername);
    await _prefs.remove(_kIgUserId);
  }

  // ---------- Ayarlar ----------
  Future<BotSettings> loadSettings() async =>
      BotSettings.decode(await _prefs.getString(_kSettings));

  Future<void> saveSettings(BotSettings s) =>
      _prefs.setString(_kSettings, s.encode());

  // ---------- Loglar ----------
  Future<List<LogEntry>> loadLogs() async {
    final raw = await _prefs.getStringList(_kLogs) ?? const [];
    return raw.map(LogEntry.decode).toList();
  }

  /// En yeni log en başta tutulur.
  Future<void> addLog(LogEntry e) async {
    final raw = await _prefs.getStringList(_kLogs) ?? <String>[];
    raw.insert(0, e.encode());
    if (raw.length > maxLogs) raw.removeRange(maxLogs, raw.length);
    await _prefs.setStringList(_kLogs, raw);
  }

  Future<void> clearLogs() => _prefs.remove(_kLogs);

  // ---------- Günlük sayaçlar ----------
  Future<DailyStats> loadStats() async {
    final today = DailyStats.today();
    final day = await _prefs.getString(_kStatsDay);
    if (day != today) {
      await _prefs.setString(_kStatsDay, today);
      await _prefs.setInt(_kStatsAccepted, 0);
      await _prefs.setInt(_kStatsReplied, 0);
      return DailyStats(today, 0, 0);
    }
    return DailyStats(
      today,
      await _prefs.getInt(_kStatsAccepted) ?? 0,
      await _prefs.getInt(_kStatsReplied) ?? 0,
    );
  }

  Future<void> incAccepted() async {
    final s = await loadStats();
    await _prefs.setInt(_kStatsAccepted, s.accepted + 1);
  }

  Future<void> incReplied() async {
    final s = await loadStats();
    await _prefs.setInt(_kStatsReplied, s.replied + 1);
  }

  // ---------- İşlenmiş mesajlar ----------
  /// conversationId -> en son cevaplanan (veya görülen) mesaj id'si
  Future<Map<String, String>> loadHandled() async {
    final s = await _prefs.getString(_kHandled);
    if (s == null) return {};
    return Map<String, String>.from(jsonDecode(s) as Map);
  }

  Future<void> markHandled(String conversationId, String messageId) async {
    final m = await loadHandled();
    m[conversationId] = messageId;
    await _prefs.setString(_kHandled, jsonEncode(m));
  }

  Future<Set<String>> loadAcceptedConversations() async =>
      (await _prefs.getStringList(_kAcceptedConvs) ?? const []).toSet();

  Future<void> addAcceptedConversation(String id) async {
    final s = await loadAcceptedConversations();
    s.add(id);
    await _prefs.setStringList(_kAcceptedConvs, s.toList());
  }
}
