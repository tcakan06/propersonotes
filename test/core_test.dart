import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:gul_dm_asistan/models/bot_settings.dart';
import 'package:gul_dm_asistan/services/instagram_api.dart';
import 'package:gul_dm_asistan/services/persona.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('BotSettings JSON gidiş-dönüş', () {
    const s = BotSettings(
        model: 'grok-4', minDelaySec: 10, onlyRequests: true,
        tone: ToneLevel.enerjik);
    final back = BotSettings.decode(s.encode());
    expect(back.model, 'grok-4');
    expect(back.minDelaySec, 10);
    expect(back.onlyRequests, isTrue);
    expect(back.tone, ToneLevel.enerjik);
    expect(BotSettings.decode(null).model, 'grok-4.3');
  });

  test('Persona dürüstlük ve güvenlik kurallarını içerir', () {
    final p = buildSystemPrompt(tone: ToneLevel.dengeli, telegramLink: 't.me/x');
    expect(p, contains('DÜRÜST'));
    expect(p, contains('18'));
    expect(p, contains('t.me/x'));
    expect(buildSystemPrompt(tone: ToneLevel.sakin), isNot(contains('kanalından')));
  });

  test('Konuşmalar ayrıştırılır, mesajlar yeniden eskiye sıralanır', () async {
    final client = MockClient((req) async {
      expect(req.headers['Authorization'], 'Bearer TOKEN');
      expect(req.url.path, '/${InstagramApi.apiVersion}/me/conversations');
      return http.Response(
          jsonEncode({
            'data': [
              {
                'id': 'c1',
                'participants': {
                  'data': [
                    {'id': '1'},
                    {'id': '2'}
                  ]
                },
                'messages': {
                  'data': [
                    {
                      'id': 'm1',
                      'from': {'id': '2'},
                      'message': 'eski',
                      'created_time': '2026-01-01T10:00:00+0000'
                    },
                    {
                      'id': 'm2',
                      'from': {'id': '2'},
                      'message': 'yeni',
                      'created_time': '2026-01-01T11:00:00+0000'
                    },
                  ]
                }
              }
            ]
          }),
          200);
    });
    final convs = await InstagramApi('TOKEN', client: client).conversations();
    expect(convs.single.messages.first.text, 'yeni');
    expect(convs.single.participantIds, ['1', '2']);
  });

  test('Token hatası tanınır', () async {
    final client = MockClient((_) async => http.Response(
        jsonEncode({
          'error': {'message': 'expired', 'code': 190}
        }),
        400));
    expect(
      () => InstagramApi('T', client: client).me(),
      throwsA(isA<InstagramApiException>()
          .having((e) => e.isAuthError, 'isAuthError', true)),
    );
  });
}
