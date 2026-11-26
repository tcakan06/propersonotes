import 'dart:convert';

import 'package:http/http.dart' as http;

/// Instagram'ın RESMİ Messaging API'si ("Instagram API with Instagram Login").
///
/// Neden resmi API?
///  - Kullanıcı adı/şifre ile giriş yapan gayriresmi "private API" kütüphaneleri
///    Instagram kullanım koşullarına aykırıdır; hesaplar kısa sürede checkpoint'e
///    düşer veya kapatılır. Resmi API ise uzun ömürlü ve stabildir.
///
/// Gereksinimler (README'de adım adım anlatılıyor):
///  - Instagram hesabı Business veya Creator (profesyonel) olmalı.
///  - developers.facebook.com'da bir uygulama ve
///    `instagram_business_basic` + `instagram_business_manage_messages` izinleri.
///  - Uzun ömürlü (60 gün) Instagram User Access Token.
///
/// ⚠️ Bilinen kısıtlar:
///  - 24 saat kuralı: Kullanıcının SON mesajından itibaren 24 saat içinde cevap
///    verilebilir. Bot sadece yeni gelen mesajlara cevap verdiği için sorun olmaz.
///  - Resmi API'de "isteği onayla" diye ayrı bir uç nokta YOKTUR. Mesaj
///    isteğine API üzerinden cevap vermek, konuşmayı fiilen kabul etmiş olur.
///  - Bir konuşmanın "mesaj isteği" olup olmadığı API'de doğrudan bir alan
///    olarak gelmez. Kullanıcı profilindeki `is_business_follow_user` alanını
///    kullanıyoruz: takip etmediğin biri yazıyorsa Instagram bunu istek
///    klasörüne koyar. Bu bir YAKLAŞIMDIR, %100 kesin değildir.
///  - Rate limit: Saatlik çağrı sınırı vardır; tarama aralığını çok kısa tutma.
class InstagramApi {
  static const apiVersion = 'v23.0';
  static const _host = 'graph.instagram.com';

  final String accessToken;
  final http.Client _client;

  InstagramApi(this.accessToken, {http.Client? client})
      : _client = client ?? http.Client();

  Uri _uri(String path, [Map<String, String>? query]) =>
      Uri.https(_host, '/$apiVersion/$path', query);

  Map<String, String> get _headers => {
        'Authorization': 'Bearer $accessToken',
        'Content-Type': 'application/json',
      };

  Future<Map<String, dynamic>> _get(String path,
      [Map<String, String>? query]) async {
    final res = await _client
        .get(_uri(path, query), headers: _headers)
        .timeout(const Duration(seconds: 30));
    return _decode(res);
  }

  Map<String, dynamic> _decode(http.Response res) {
    final body = res.body.isEmpty ? <String, dynamic>{} : jsonDecode(res.body);
    if (res.statusCode >= 400 || (body is Map && body['error'] != null)) {
      final err = body is Map ? body['error'] : null;
      throw InstagramApiException(
        err is Map ? (err['message']?.toString() ?? res.body) : res.body,
        statusCode: res.statusCode,
        code: err is Map ? err['code'] as int? : null,
      );
    }
    return Map<String, dynamic>.from(body as Map);
  }

  /// Token'ı doğrular ve hesap bilgisini döner.
  Future<IgAccount> me() async {
    final j = await _get('me', {'fields': 'id,user_id,username'});
    return IgAccount(
      // Mesajlaşmada "from.id" olarak görünen kimlik user_id'dir.
      id: (j['user_id'] ?? j['id']).toString(),
      appScopedId: j['id'].toString(),
      username: j['username']?.toString() ?? '',
    );
  }

  /// Son konuşmaları ve her birinin son birkaç mesajını getirir.
  Future<List<IgConversation>> conversations({int limit = 20}) async {
    final j = await _get('me/conversations', {
      'platform': 'instagram',
      'limit': '$limit',
      // Field expansion: her konuşmanın son 5 mesajı tek çağrıda gelir.
      'fields':
          'id,updated_time,participants,messages.limit(5){id,from,message,created_time}',
    });
    final data = (j['data'] as List?) ?? const [];
    return data
        .map((c) => IgConversation.fromJson(Map<String, dynamic>.from(c)))
        .toList();
  }

  /// Mesajı gönderen kişinin profil bilgisi (takip durumu dahil).
  Future<IgUserProfile> userProfile(String igsid) async {
    final j = await _get(igsid, {
      'fields': 'name,username,is_user_follow_business,is_business_follow_user',
    });
    return IgUserProfile(
      id: igsid,
      username: j['username']?.toString() ?? '',
      name: j['name']?.toString() ?? '',
      followsYou: j['is_user_follow_business'] == true,
      youFollow: j['is_business_follow_user'] == true,
    );
  }

  Future<void> sendText(String recipientId, String text) async {
    final res = await _client
        .post(
          _uri('me/messages'),
          headers: _headers,
          body: jsonEncode({
            'recipient': {'id': recipientId},
            'message': {'text': text},
          }),
        )
        .timeout(const Duration(seconds: 30));
    _decode(res);
  }

  /// Uzun ömürlü token'ı 60 gün daha uzatır (token en az 24 saatlik olmalı).
  Future<String> refreshToken() async {
    final res = await _client.get(Uri.https(_host, '/refresh_access_token', {
      'grant_type': 'ig_refresh_token',
      'access_token': accessToken,
    })).timeout(const Duration(seconds: 30));
    final j = _decode(res);
    return j['access_token'] as String;
  }

  void close() => _client.close();
}

class InstagramApiException implements Exception {
  final String message;
  final int statusCode;
  final int? code;
  InstagramApiException(this.message, {required this.statusCode, this.code});

  /// 190 = token geçersiz / süresi dolmuş.
  bool get isAuthError => code == 190 || statusCode == 401;

  /// 4, 17, 32, 613 = rate limit.
  bool get isRateLimit => const {4, 17, 32, 613}.contains(code);

  @override
  String toString() => 'Instagram API hatası ($statusCode/$code): $message';
}

class IgAccount {
  final String id;
  final String appScopedId;
  final String username;
  IgAccount({required this.id, required this.appScopedId, required this.username});

  bool isMe(String id) => id == this.id || id == appScopedId;
}

class IgUserProfile {
  final String id;
  final String username;
  final String name;
  final bool followsYou;
  final bool youFollow;
  IgUserProfile({
    required this.id,
    required this.username,
    required this.name,
    required this.followsYou,
    required this.youFollow,
  });

  String get display => username.isNotEmpty ? '@$username' : id;
}

class IgMessage {
  final String id;
  final String fromId;
  final String text;
  final DateTime createdTime;
  IgMessage(this.id, this.fromId, this.text, this.createdTime);

  factory IgMessage.fromJson(Map<String, dynamic> j) => IgMessage(
        j['id'].toString(),
        (j['from'] as Map?)?['id']?.toString() ?? '',
        j['message']?.toString() ?? '',
        DateTime.tryParse(j['created_time']?.toString() ?? '') ??
            DateTime.fromMillisecondsSinceEpoch(0),
      );
}

class IgConversation {
  final String id;
  final List<String> participantIds;

  /// En yeni mesaj en başta.
  final List<IgMessage> messages;

  IgConversation(this.id, this.participantIds, this.messages);

  factory IgConversation.fromJson(Map<String, dynamic> j) {
    final parts = ((j['participants'] as Map?)?['data'] as List?) ?? const [];
    final msgs = ((j['messages'] as Map?)?['data'] as List?) ?? const [];
    return IgConversation(
      j['id'].toString(),
      parts.map((p) => (p as Map)['id'].toString()).toList(),
      msgs
          .map((m) => IgMessage.fromJson(Map<String, dynamic>.from(m)))
          .toList()
        ..sort((a, b) => b.createdTime.compareTo(a.createdTime)),
    );
  }
}
