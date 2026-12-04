import 'dart:async';

import 'package:flutter/services.dart';

/// Başka bir uygulamadan "Paylaş" ile gelen içerik.
class SharedPayload {
  const SharedPayload({this.text, this.files = const []});
  final String? text;
  final List<String> files;
}

/// Android tarafındaki MainActivity ile konuşur.
class ShareReceiver {
  static const _channel = MethodChannel('meta_temizleyici/share');
  static final _controller = StreamController<SharedPayload>.broadcast();
  static bool _initialized = false;

  static Stream<SharedPayload> get stream => _controller.stream;

  static SharedPayload _decode(Object? raw) {
    final map = (raw as Map?) ?? const {};
    return SharedPayload(
      text: map['text'] as String?,
      files: [for (final f in (map['files'] as List?) ?? const []) f as String],
    );
  }

  static void init() {
    if (_initialized) return;
    _initialized = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onShare') _controller.add(_decode(call.arguments));
    });
  }

  /// Uygulama bir paylaşım ile açıldıysa o içerik.
  static Future<SharedPayload?> initial() async {
    try {
      final raw = await _channel.invokeMethod<Object?>('getInitialShare');
      return raw == null ? null : _decode(raw);
    } on MissingPluginException {
      return null;
    }
  }
}
