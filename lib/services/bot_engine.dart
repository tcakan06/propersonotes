import 'dart:math';

import '../models/bot_settings.dart';
import '../models/log_entry.dart';
import 'grok_client.dart';
import 'instagram_api.dart';
import 'persona.dart';
import 'storage.dart';

typedef Logger = Future<void> Function(LogLevel level, String message);

/// Botun tek bir tarama turunu yürüten çekirdek mantık.
/// UI'dan bağımsızdır; arka plan isolate'inde çalışır.
class BotEngine {
  final Storage storage;
  final Logger log;
  final bool Function() shouldStop;
  final Random _rnd = Random();

  /// Rate limit'e takılınca bu zamana kadar tarama yapılmaz.
  DateTime? _pausedUntil;

  /// Aynı limit uyarısını gün içinde bir kez yazmak için.
  final Set<String> _warnedToday = {};

  BotEngine({
    required this.storage,
    required this.log,
    required this.shouldStop,
  });

  /// Bir tur çalıştırır. Kimlik hatasında [BotFatalError] fırlatır.
  Future<void> runCycle() async {
    if (_pausedUntil != null && DateTime.now().isBefore(_pausedUntil!)) return;

    final token = await storage.igToken;
    final grokKey = await storage.grokKey;
    final myId = await storage.igUserId;
    if (token == null || grokKey == null || myId == null) {
      throw BotFatalError('Giriş bilgileri bulunamadı. Lütfen tekrar giriş yap.');
    }

    final settings = await storage.loadSettings();
    final ig = InstagramApi(await _maybeRefreshToken(token));
    final grok = GrokClient(grokKey);

    try {
      final me = await ig.me();
      final convs = await ig.conversations();
      final handled = await storage.loadHandled();
      final accepted = await storage.loadAcceptedConversations();

      for (final conv in convs) {
        if (shouldStop()) return;

        final latest = conv.messages.isEmpty ? null : conv.messages.first;
        if (latest == null || me.isMe(latest.fromId)) continue;
        if (handled[conv.id] == latest.id) continue;

        // 24 saat kuralı: daha eski mesajlara API cevap vermeye izin vermez.
        if (DateTime.now().difference(latest.createdTime).inHours >= 23) {
          await storage.markHandled(conv.id, latest.id);
          continue;
        }

        final stats = await storage.loadStats();
        if (stats.replied >= settings.dailyReplyLimit) {
          await _warnOnce('reply-${stats.day}',
              'Günlük cevap limiti (${settings.dailyReplyLimit}) doldu. Yarın devam edilecek.');
          return;
        }

        final profile = await _profileOrNull(ig, latest.fromId);
        final who = profile?.display ?? latest.fromId;
        final wasRequest = accepted.contains(conv.id);
        // ⚠️ YAKLAŞIM: Takip etmediğin birinden gelen ve daha önce
        // cevaplanmamış konuşmayı "mesaj isteği" sayıyoruz.
        final isNewRequest = !wasRequest &&
            profile != null &&
            !profile.youFollow &&
            !conv.messages.any((m) => me.isMe(m.fromId));

        if (settings.onlyRequests && !isNewRequest && !wasRequest) {
          await storage.markHandled(conv.id, latest.id);
          continue;
        }

        if (isNewRequest && stats.accepted >= settings.dailyRequestLimit) {
          await _warnOnce('accept-${stats.day}',
              'Günlük istek onaylama limiti (${settings.dailyRequestLimit}) doldu.');
          continue; // işaretlemiyoruz: yarın hâlâ 24 saat içindeyse ele alınır
        }

        await log(LogLevel.info,
            '${isNewRequest ? "Mesaj isteği" : "Yeni mesaj"} • $who: "${_short(latest.text)}"');

        final reply = await grok.reply(
          model: settings.model,
          systemPrompt: buildSystemPrompt(
            tone: settings.tone,
            telegramLink: settings.telegramLink,
          ),
          history: [
            for (final m in conv.messages.reversed)
              (isMine: me.isMe(m.fromId), text: m.text),
          ],
        );

        final isFirstReply = !conv.messages.any((m) => me.isMe(m.fromId));
        final text = isFirstReply && settings.discloseOnFirstReply
            ? '$reply\n\n(otomatik yanıt)'
            : reply;

        // İnsan benzeri ve hesabı koruyan rastgele bekleme.
        final wait = _randomDelay(settings);
        await log(LogLevel.info, '$who için ${wait.inSeconds} sn bekleniyor…');
        if (!await _sleep(wait)) return;

        await ig.sendText(latest.fromId, text);
        await storage.markHandled(conv.id, latest.id);
        await storage.incReplied();

        if (isNewRequest) {
          // Resmi API'de isteğe cevap vermek = isteği kabul etmek.
          await storage.addAcceptedConversation(conv.id);
          accepted.add(conv.id);
          await storage.incAccepted();
          await log(LogLevel.success, 'İstek onaylandı: $who');
        }
        await log(LogLevel.success, 'Cevap gönderildi → $who: "${_short(reply)}"');
      }
    } on InstagramApiException catch (e) {
      if (e.isAuthError) {
        throw BotFatalError(
            'Instagram token geçersiz veya süresi dolmuş. Yeniden giriş yap.');
      }
      if (e.isRateLimit) {
        _pausedUntil = DateTime.now().add(const Duration(minutes: 20));
        await log(LogLevel.warning,
            'Instagram hız sınırına ulaşıldı, 20 dk ara veriliyor.');
        return;
      }
      rethrow;
    } finally {
      ig.close();
      grok.close();
    }
  }

  Future<String> _maybeRefreshToken(String token) async {
    final at = await storage.tokenRefreshedAt;
    if (at != null && DateTime.now().difference(at).inDays < 7) return token;
    try {
      final api = InstagramApi(token);
      final fresh = await api.refreshToken();
      api.close();
      await storage.updateIgToken(fresh);
      await log(LogLevel.info, 'Instagram token yenilendi (60 gün).');
      return fresh;
    } catch (e) {
      await log(LogLevel.warning, 'Token yenilenemedi: $e');
      return token;
    }
  }

  Future<IgUserProfile?> _profileOrNull(InstagramApi ig, String id) async {
    try {
      return await ig.userProfile(id);
    } on InstagramApiException catch (e) {
      if (e.isAuthError || e.isRateLimit) rethrow;
      return null; // Profil izni yoksa normal DM gibi davran.
    }
  }

  Duration _randomDelay(BotSettings s) {
    final lo = min(s.minDelaySec, s.maxDelaySec);
    final hi = max(s.minDelaySec, s.maxDelaySec);
    return Duration(seconds: lo + _rnd.nextInt(hi - lo + 1));
  }

  /// Durdurma isteğine duyarlı bekleme. Durdurulduysa false döner.
  Future<bool> _sleep(Duration d) async {
    final end = DateTime.now().add(d);
    while (DateTime.now().isBefore(end)) {
      if (shouldStop()) return false;
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
    return !shouldStop();
  }

  Future<void> _warnOnce(String key, String msg) async {
    if (_warnedToday.add(key)) await log(LogLevel.warning, msg);
  }

  static String _short(String s) {
    final t = s.replaceAll('\n', ' ');
    return t.length > 60 ? '${t.substring(0, 60)}…' : t;
  }
}

class BotFatalError implements Exception {
  final String message;
  BotFatalError(this.message);
  @override
  String toString() => message;
}
