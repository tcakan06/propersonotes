import 'dart:convert';

enum LogLevel { info, success, warning, error }

class LogEntry {
  final DateTime time;
  final LogLevel level;
  final String message;

  LogEntry(this.level, this.message, {DateTime? time})
      : time = time ?? DateTime.now();

  Map<String, dynamic> toJson() => {
        't': time.toIso8601String(),
        'l': level.name,
        'm': message,
      };

  factory LogEntry.fromJson(Map<String, dynamic> j) => LogEntry(
        LogLevel.values.firstWhere((l) => l.name == j['l'],
            orElse: () => LogLevel.info),
        j['m'] as String,
        time: DateTime.tryParse(j['t'] as String? ?? '') ?? DateTime.now(),
      );

  String encode() => jsonEncode(toJson());
  static LogEntry decode(String s) => LogEntry.fromJson(jsonDecode(s));
}

class DailyStats {
  final String day; // yyyy-MM-dd
  final int accepted;
  final int replied;

  const DailyStats(this.day, this.accepted, this.replied);

  static String today() {
    final n = DateTime.now();
    return '${n.year.toString().padLeft(4, '0')}-'
        '${n.month.toString().padLeft(2, '0')}-'
        '${n.day.toString().padLeft(2, '0')}';
  }
}
