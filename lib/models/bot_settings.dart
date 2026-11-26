import 'dart:convert';

import '../services/persona.dart';

class BotSettings {
  final String model;
  final int minDelaySec;
  final int maxDelaySec;
  final int dailyRequestLimit;
  final int dailyReplyLimit;
  final bool onlyRequests;
  final ToneLevel tone;
  final int pollIntervalSec;
  final String telegramLink;

  /// İlk cevaba "(otomatik yanıt)" notu eklensin mi?
  final bool discloseOnFirstReply;

  const BotSettings({
    this.model = 'grok-4.3',
    this.minDelaySec = 8,
    this.maxDelaySec = 40,
    this.dailyRequestLimit = 30,
    this.dailyReplyLimit = 100,
    this.onlyRequests = false,
    this.tone = ToneLevel.dengeli,
    this.pollIntervalSec = 90,
    this.telegramLink = '',
    this.discloseOnFirstReply = true,
  });

  BotSettings copyWith({
    String? model,
    int? minDelaySec,
    int? maxDelaySec,
    int? dailyRequestLimit,
    int? dailyReplyLimit,
    bool? onlyRequests,
    ToneLevel? tone,
    int? pollIntervalSec,
    String? telegramLink,
    bool? discloseOnFirstReply,
  }) =>
      BotSettings(
        model: model ?? this.model,
        minDelaySec: minDelaySec ?? this.minDelaySec,
        maxDelaySec: maxDelaySec ?? this.maxDelaySec,
        dailyRequestLimit: dailyRequestLimit ?? this.dailyRequestLimit,
        dailyReplyLimit: dailyReplyLimit ?? this.dailyReplyLimit,
        onlyRequests: onlyRequests ?? this.onlyRequests,
        tone: tone ?? this.tone,
        pollIntervalSec: pollIntervalSec ?? this.pollIntervalSec,
        telegramLink: telegramLink ?? this.telegramLink,
        discloseOnFirstReply: discloseOnFirstReply ?? this.discloseOnFirstReply,
      );

  Map<String, dynamic> toJson() => {
        'model': model,
        'minDelaySec': minDelaySec,
        'maxDelaySec': maxDelaySec,
        'dailyRequestLimit': dailyRequestLimit,
        'dailyReplyLimit': dailyReplyLimit,
        'onlyRequests': onlyRequests,
        'tone': tone.name,
        'pollIntervalSec': pollIntervalSec,
        'telegramLink': telegramLink,
        'discloseOnFirstReply': discloseOnFirstReply,
      };

  factory BotSettings.fromJson(Map<String, dynamic> j) {
    const d = BotSettings();
    return BotSettings(
      model: j['model'] as String? ?? d.model,
      minDelaySec: j['minDelaySec'] as int? ?? d.minDelaySec,
      maxDelaySec: j['maxDelaySec'] as int? ?? d.maxDelaySec,
      dailyRequestLimit: j['dailyRequestLimit'] as int? ?? d.dailyRequestLimit,
      dailyReplyLimit: j['dailyReplyLimit'] as int? ?? d.dailyReplyLimit,
      onlyRequests: j['onlyRequests'] as bool? ?? d.onlyRequests,
      tone: ToneLevel.values.firstWhere(
        (t) => t.name == j['tone'],
        orElse: () => d.tone,
      ),
      pollIntervalSec: j['pollIntervalSec'] as int? ?? d.pollIntervalSec,
      telegramLink: j['telegramLink'] as String? ?? d.telegramLink,
      discloseOnFirstReply:
          j['discloseOnFirstReply'] as bool? ?? d.discloseOnFirstReply,
    );
  }

  String encode() => jsonEncode(toJson());
  static BotSettings decode(String? s) =>
      s == null ? const BotSettings() : BotSettings.fromJson(jsonDecode(s));
}
