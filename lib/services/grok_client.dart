import 'package:openai_dart/openai_dart.dart';

/// xAI Grok istemcisi. Grok, OpenAI uyumlu bir API sunduğu için
/// `openai_dart` paketini yalnızca baseUrl'i değiştirerek kullanıyoruz.
class GrokClient {
  static const baseUrl = 'https://api.x.ai/v1';

  final OpenAIClient _client;

  GrokClient(String apiKey)
      : _client = OpenAIClient(
          config: OpenAIConfig(
            authProvider: ApiKeyProvider(apiKey),
            baseUrl: baseUrl,
            timeout: const Duration(seconds: 60),
            retryPolicy: const RetryPolicy(maxRetries: 2),
          ),
        );

  /// [history]: en eskiden en yeniye; `isMine` true ise bizim gönderdiğimiz mesaj.
  Future<String> reply({
    required String model,
    required String systemPrompt,
    required List<({bool isMine, String text})> history,
  }) async {
    final res = await _client.chat.completions.create(
      ChatCompletionCreateRequest(
        model: model,
        temperature: 0.9,
        maxCompletionTokens: 200,
        messages: [
          ChatMessage.system(systemPrompt),
          for (final m in history)
            if (m.text.trim().isNotEmpty)
              m.isMine
                  ? ChatMessage.assistant(content: m.text)
                  : ChatMessage.user(m.text),
        ],
      ),
    );
    final text = res.text?.trim() ?? '';
    if (text.isEmpty) throw StateError('Grok boş cevap döndü');
    // Instagram DM metin sınırı 1000 karakter.
    return text.length > 1000 ? text.substring(0, 1000) : text;
  }

  /// Giriş ekranında API anahtarını doğrulamak için.
  Future<void> ping(String model) async {
    await reply(
      model: model,
      systemPrompt: 'Sadece "tamam" yaz.',
      history: [(isMine: false, text: 'test')],
    );
  }

  void close() => _client.close();
}
