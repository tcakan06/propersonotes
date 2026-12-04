import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

/// Herkese açık Instagram Reels / gönderi videolarının adresini bulur.
///
/// Instagram resmi bir indirme API'si sunmaz. Burada tarayıcının yaptığı
/// isteklerin aynısı yapılır ve sayfadaki video adresi okunur. Instagram
/// sayfa yapısını değiştirirse bu kısım güncellenmelidir; bu yüzden üç
/// farklı yöntem sırayla denenir.
class InstagramFetcher {
  InstagramFetcher({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  static const _desktopUa =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';
  static const _appId = '936619743392459';

  /// GraphQL sorgu kimliği. Instagram bunu zaman zaman değiştirir.
  static const _docId = '8845758582119845';

  static final _shortcodeRe = RegExp(
      r'instagram\.com/(?:[A-Za-z0-9_.]+/)?(?:reels?|p|tv)/([A-Za-z0-9_-]{5,})');

  /// Bağlantıdan gönderi kodunu çıkarır. Örn. `/reel/C9abcDEF/` → `C9abcDEF`.
  static String? shortcodeOf(String text) =>
      _shortcodeRe.firstMatch(text)?.group(1);

  /// Bir metnin içindeki ilk Instagram bağlantısı.
  static String? findLink(String text) {
    final m = RegExp(r'https?://(?:www\.)?instagram\.com/\S+').firstMatch(text);
    return m?[0];
  }

  Future<InstaPost> fetch(String url) async {
    final code = shortcodeOf(url);
    if (code == null) {
      throw const InstaException(
          'Geçerli bir Instagram Reels / gönderi bağlantısı değil.');
    }
    final errors = <String>[];

    // 1) Gönderi sayfası: hem videoyu hem de GraphQL için gereken
    //    token'ları içerebilir.
    String? lsd;
    String cookies = '';
    try {
      final r = await _client
          .get(Uri.parse('https://www.instagram.com/reel/$code/'), headers: {
        'User-Agent': _desktopUa,
        'Accept': 'text/html,application/xhtml+xml',
        'Accept-Language': 'tr-TR,tr;q=0.9,en;q=0.8',
        'Sec-Fetch-Mode': 'navigate',
      }).timeout(const Duration(seconds: 20));
      _checkStatus(r.statusCode);
      cookies = _cookiesFrom(r.headers['set-cookie']);
      lsd = RegExp(r'"LSD",\[\],\{"token":"([^"]+)"').firstMatch(r.body)?[1];
      final fromPage = parseHtml(r.body, code);
      if (fromPage != null) return fromPage;
    } on InstaException {
      rethrow;
    } catch (e) {
      errors.add('sayfa: $e');
    }

    // 2) GraphQL
    try {
      final post = await _graphql(code, lsd ?? 'AVqbxe3J_YA', cookies);
      if (post != null) return post;
    } on InstaException {
      rethrow;
    } catch (e) {
      errors.add('graphql: $e');
    }

    // 3) Gömülü (embed) sayfa
    try {
      final r = await _client.get(
          Uri.parse('https://www.instagram.com/p/$code/embed/captioned/'),
          headers: {
            'User-Agent': _desktopUa,
            'Accept': 'text/html',
          }).timeout(const Duration(seconds: 20));
      _checkStatus(r.statusCode);
      final fromEmbed = parseHtml(r.body, code);
      if (fromEmbed != null) return fromEmbed;
    } on InstaException {
      rethrow;
    } catch (e) {
      errors.add('embed: $e');
    }

    throw InstaException(
      'Video bulunamadı. Gönderi gizli ya da silinmiş olabilir, '
      'veya Instagram sayfa yapısını değiştirmiş olabilir.',
      details: errors.join('\n'),
    );
  }

  Future<InstaPost?> _graphql(String code, String lsd, String cookies) async {
    final variables = jsonEncode({
      'shortcode': code,
      'fetch_tagged_user_count': null,
      'hoisted_comment_id': null,
      'hoisted_reply_id': null,
    });
    final r = await _client.post(
      Uri.parse('https://www.instagram.com/graphql/query'),
      headers: {
        'User-Agent': _desktopUa,
        'Content-Type': 'application/x-www-form-urlencoded',
        'X-IG-App-ID': _appId,
        'X-FB-LSD': lsd,
        'X-ASBD-ID': '129477',
        'X-FB-Friendly-Name': 'PolarisPostActionLoadPostQueryQuery',
        'Origin': 'https://www.instagram.com',
        'Referer': 'https://www.instagram.com/reel/$code/',
        'Sec-Fetch-Site': 'same-origin',
        if (cookies.isNotEmpty) 'Cookie': cookies,
        if (RegExp(r'csrftoken=([^;]+)').firstMatch(cookies) case final m?)
          'X-CSRFToken': m[1]!,
      },
      body: {
        'lsd': lsd,
        'variables': variables,
        'doc_id': _docId,
      },
    ).timeout(const Duration(seconds: 20));
    _checkStatus(r.statusCode);
    return parseGraphql(r.body, code);
  }

  static void _checkStatus(int code) {
    if (code == 429) {
      throw const InstaException(
          'Instagram çok fazla istek algıladı. Birkaç dakika sonra tekrar dene.');
    }
    if (code >= 400) throw HttpException('HTTP $code');
  }

  static String _cookiesFrom(String? setCookie) {
    if (setCookie == null) return '';
    final out = <String>[];
    for (final m in RegExp(r'(csrftoken|mid|ig_did|datr|ig_nrcb)=([^;,\s]+)')
        .allMatches(setCookie)) {
      out.add('${m[1]}=${m[2]}');
    }
    return out.join('; ');
  }

  /// GraphQL cevabını çözer. Video yoksa null döner.
  static InstaPost? parseGraphql(String body, String code) {
    final dynamic json;
    try {
      json = jsonDecode(body);
    } catch (_) {
      return null;
    }
    final media = json is Map
        ? (json['data']?['xdt_shortcode_media'] ?? json['data']?['shortcode_media'])
        : null;
    if (media is! Map) return null;

    final items = <InstaMedia>[];
    void add(Map node) {
      final video = node['video_url'];
      if (video is String && video.isNotEmpty) {
        items.add(InstaMedia(video, isVideo: true));
      } else if (node['display_url'] is String) {
        items.add(InstaMedia(node['display_url'] as String, isVideo: false));
      }
    }

    final sidecar = media['edge_sidecar_to_children']?['edges'];
    if (sidecar is List && sidecar.isNotEmpty) {
      for (final e in sidecar) {
        if (e is Map && e['node'] is Map) add(e['node'] as Map);
      }
    } else {
      add(media);
    }
    if (items.isEmpty) return null;

    String? caption;
    final edges = media['edge_media_to_caption']?['edges'];
    if (edges is List && edges.isNotEmpty) {
      caption = edges.first?['node']?['text'] as String?;
    }
    return InstaPost(
      shortcode: code,
      media: items,
      owner: media['owner']?['username'] as String?,
      caption: caption,
      thumbnail: media['display_url'] as String?,
    );
  }

  /// HTML içinden (sayfa veya embed) video adresini çıkarır. JSON içinde
  /// birkaç kat kaçışlanmış (\\\/) adresleri de çözer.
  static InstaPost? parseHtml(String html, String code) {
    final urls = <String>[];
    final patterns = [
      RegExp(r'video_url\\*"\s*:\s*\\*"(https?:[^"]+?)\\*"'),
      RegExp(
          r'video_versions\\*"\s*:\s*\[\s*\{[^\]]*?\\*"url\\*"\s*:\s*\\*"(https?:[^"]+?)\\*"'),
      RegExp(r'''<meta[^>]+property=["']og:video(?::secure_url)?["'][^>]+content=["']([^"']+)'''),
    ];
    for (final re in patterns) {
      for (final m in re.allMatches(html)) {
        final u = unescapeUrl(m[1]!);
        if (!urls.contains(u)) urls.add(u);
      }
      if (urls.isNotEmpty) break;
    }
    if (urls.isEmpty) return null;

    String? thumb;
    final og = RegExp(r'''<meta[^>]+property=["']og:image["'][^>]+content=["']([^"']+)''')
        .firstMatch(html);
    if (og != null) thumb = unescapeUrl(og[1]!);
    final owner = RegExp(r'username\\*"\s*:\s*\\*"([A-Za-z0-9_.]+)\\*"')
        .firstMatch(html)?[1];

    return InstaPost(
      shortcode: code,
      media: [for (final u in urls) InstaMedia(u, isVideo: true)],
      owner: owner,
      thumbnail: thumb,
    );
  }

  static String unescapeUrl(String raw) => raw
      .replaceAll(RegExp(r'\\+/'), '/')
      .replaceAllMapped(RegExp(r'\\+u([0-9a-fA-F]{4})'),
          (m) => String.fromCharCode(int.parse(m[1]!, radix: 16)))
      .replaceAll('&amp;', '&')
      .replaceAll(r'\', '');

  /// [url]'deki dosyayı [target]'a indirir.
  Future<void> download(
    String url,
    File target, {
    void Function(int received, int? total)? onProgress,
  }) async {
    final req = http.Request('GET', Uri.parse(url))
      ..headers.addAll({
        'User-Agent': _desktopUa,
        'Referer': 'https://www.instagram.com/',
        'Accept': '*/*',
      });
    final res = await _client.send(req).timeout(const Duration(seconds: 30));
    if (res.statusCode >= 400) {
      throw InstaException('İndirme başarısız (HTTP ${res.statusCode}).');
    }
    final total = res.contentLength;
    var received = 0;
    final sink = target.openWrite();
    try {
      await for (final chunk in res.stream) {
        sink.add(chunk);
        received += chunk.length;
        onProgress?.call(received, total);
      }
    } finally {
      await sink.close();
    }
  }

  void close() => _client.close();
}

class InstaMedia {
  const InstaMedia(this.url, {required this.isVideo});
  final String url;
  final bool isVideo;
}

class InstaPost {
  const InstaPost({
    required this.shortcode,
    required this.media,
    this.owner,
    this.caption,
    this.thumbnail,
  });
  final String shortcode;
  final List<InstaMedia> media;
  final String? owner;
  final String? caption;
  final String? thumbnail;
}

class InstaException implements Exception {
  const InstaException(this.message, {this.details});
  final String message;
  final String? details;
  @override
  String toString() => message;
}
