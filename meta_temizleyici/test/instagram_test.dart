import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:meta_temizleyici/core/instagram.dart';

void main() {
  group('Bağlantı çözümleme', () {
    test('farklı bağlantı biçimlerinden kod çıkar', () {
      const cases = {
        'https://www.instagram.com/reel/C9mVxBzOq2s/?igsh=abc': 'C9mVxBzOq2s',
        'https://instagram.com/reels/DAbc_12-xy/': 'DAbc_12-xy',
        'https://www.instagram.com/p/CxYz123AbC/': 'CxYz123AbC',
        'https://www.instagram.com/tv/B1234567/': 'B1234567',
        'https://www.instagram.com/kullanici/reel/C9mVxBzOq2s/': 'C9mVxBzOq2s',
      };
      cases.forEach((url, code) {
        expect(InstagramFetcher.shortcodeOf(url), code, reason: url);
      });
      expect(InstagramFetcher.shortcodeOf('https://www.instagram.com/kullanici/'),
          isNull);
      expect(InstagramFetcher.shortcodeOf('merhaba'), isNull);
    });

    test('paylaşılan metnin içinden bağlantıyı bulur', () {
      expect(
        InstagramFetcher.findLink(
            'Şu videoya bak https://www.instagram.com/reel/C9mVxBzOq2s/?igsh=x güzel'),
        'https://www.instagram.com/reel/C9mVxBzOq2s/?igsh=x',
      );
    });
  });

  group('Video adresi çıkarma', () {
    test('GraphQL cevabı', () {
      final body = jsonEncode({
        'data': {
          'xdt_shortcode_media': {
            'shortcode': 'ABC',
            'is_video': true,
            'video_url': 'https://cdn.example/v.mp4?a=1&b=2',
            'display_url': 'https://cdn.example/t.jpg',
            'owner': {'username': 'deneme'},
            'edge_media_to_caption': {
              'edges': [
                {'node': {'text': 'Açıklama'}}
              ]
            },
          }
        }
      });
      final post = InstagramFetcher.parseGraphql(body, 'ABC')!;
      expect(post.media.single.url, 'https://cdn.example/v.mp4?a=1&b=2');
      expect(post.media.single.isVideo, isTrue);
      expect(post.owner, 'deneme');
      expect(post.caption, 'Açıklama');
    });

    test('GraphQL çoklu gönderi (carousel)', () {
      final body = jsonEncode({
        'data': {
          'xdt_shortcode_media': {
            'display_url': 'https://cdn.example/1.jpg',
            'edge_sidecar_to_children': {
              'edges': [
                {'node': {'video_url': 'https://cdn.example/1.mp4', 'display_url': 'x'}},
                {'node': {'display_url': 'https://cdn.example/2.jpg'}},
              ]
            },
          }
        }
      });
      final post = InstagramFetcher.parseGraphql(body, 'X')!;
      expect(post.media.length, 2);
      expect(post.media[0].isVideo, isTrue);
      expect(post.media[1].isVideo, isFalse);
    });

    test('boş / hatalı GraphQL cevabı null döner', () {
      expect(InstagramFetcher.parseGraphql('{"data":{"xdt_shortcode_media":null}}', 'X'), isNull);
      expect(InstagramFetcher.parseGraphql('<html>', 'X'), isNull);
    });

    test('embed sayfasındaki çift kaçışlı adres', () {
      const html = r'''<script>"contextJSON":"{\"gql_data\":{\"shortcode_media\":{\"owner\":{\"username\":\"kisi_1\"},\"video_url\":\"https:\\\/\\\/scontent.cdninstagram.com\\\/v\\\/t50\\\/a.mp4?efg=x\\u0026oh=1\\u0026oe=2\"}}}"</script>''';
      final post = InstagramFetcher.parseHtml(html, 'X')!;
      expect(post.media.single.url,
          'https://scontent.cdninstagram.com/v/t50/a.mp4?efg=x&oh=1&oe=2');
      expect(post.owner, 'kisi_1');
    });

    test('og:video etiketi', () {
      const html = '<meta property="og:image" content="https://cdn/t.jpg" />'
          '<meta property="og:video" content="https://cdn/v.mp4?x=1&amp;y=2" />';
      final post = InstagramFetcher.parseHtml(html, 'X')!;
      expect(post.media.single.url, 'https://cdn/v.mp4?x=1&y=2');
      expect(post.thumbnail, 'https://cdn/t.jpg');
    });

    test('video_versions dizisi', () {
      const html = r'{"video_versions":[{"type":101,"url":"https:\/\/cdn\/v.mp4","width":720}]}';
      expect(InstagramFetcher.parseHtml(html, 'X')!.media.single.url,
          'https://cdn/v.mp4');
    });

    test('video yoksa null', () {
      expect(InstagramFetcher.parseHtml('<html>login</html>', 'X'), isNull);
    });
  });

  group('Akış', () {
    test('sayfada yoksa GraphQL ile bulur ve indirir', () async {
      final requests = <String>[];
      final client = MockClient((req) async {
        requests.add('${req.method} ${req.url.path}');
        if (req.url.path == '/graphql/query') {
          expect(req.bodyFields['doc_id'], isNotEmpty);
          expect(req.bodyFields['lsd'], 'TOKEN123');
          return http.Response(
              jsonEncode({
                'data': {
                  'xdt_shortcode_media': {'video_url': 'https://cdn.test/v.mp4'}
                }
              }),
              200);
        }
        if (req.url.host == 'cdn.test') {
          return http.Response.bytes(List.filled(1000, 7), 200);
        }
        return http.Response('<html>"LSD",[],{"token":"TOKEN123"}</html>', 200,
            headers: {'set-cookie': 'csrftoken=abc; Path=/'});
      });
      final f = InstagramFetcher(client: client);
      final post = await f.fetch('https://www.instagram.com/reel/C9mVxBzOq2s/');
      expect(post.media.single.url, 'https://cdn.test/v.mp4');
      expect(requests, ['GET /reel/C9mVxBzOq2s/', 'POST /graphql/query']);

      final dir = await Directory.systemTemp.createTemp('ig');
      final target = File('${dir.path}/v.mp4');
      var last = 0;
      await f.download(post.media.single.url, target,
          onProgress: (r, _) => last = r);
      expect(await target.length(), 1000);
      expect(last, 1000);
      await dir.delete(recursive: true);
    });

    test('hiçbir yöntem işe yaramazsa anlaşılır hata', () async {
      final f = InstagramFetcher(
          client: MockClient((_) async => http.Response('<html></html>', 200)));
      expect(
        () => f.fetch('https://www.instagram.com/reel/C9mVxBzOq2s/'),
        throwsA(isA<InstaException>()
            .having((e) => e.message, 'message', contains('bulunamadı'))),
      );
    });

    test('429 olursa bekleme uyarısı', () async {
      final f = InstagramFetcher(
          client: MockClient((_) async => http.Response('', 429)));
      expect(
        () => f.fetch('https://www.instagram.com/reel/C9mVxBzOq2s/'),
        throwsA(isA<InstaException>()
            .having((e) => e.message, 'message', contains('Birkaç dakika'))),
      );
    });
  });
}
