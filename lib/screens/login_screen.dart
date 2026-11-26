import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../providers.dart';
import '../services/grok_client.dart';
import '../services/instagram_api.dart';

/// Giriş ekranı.
///
/// NOT: Kullanıcı adı + şifre yerine Instagram'ın resmi API'sinin verdiği
/// erişim token'ı kullanılır. Şifreyle giriş yapan gayriresmi yöntemler
/// hesabın kilitlenmesine/kapatılmasına yol açar.
class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _form = GlobalKey<FormState>();
  final _token = TextEditingController();
  final _grok = TextEditingController();
  bool _loading = false;
  bool _hideToken = true;
  bool _hideGrok = true;
  String? _error;

  @override
  void dispose() {
    _token.dispose();
    _grok.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    final ig = InstagramApi(_token.text.trim());
    final grok = GrokClient(_grok.text.trim());
    try {
      final me = await ig.me();
      final model = (await ref.read(settingsProvider.future)).model;
      try {
        await grok.ping(model);
      } catch (e) {
        throw Exception('Grok API anahtarı doğrulanamadı: $e');
      }
      await ref.read(storageProvider).saveCredentials(
            igToken: _token.text.trim(),
            grokKey: _grok.text.trim(),
            igUsername: me.username,
            igUserId: me.id,
          );
      ref.invalidate(usernameProvider);
      ref.invalidate(loggedInProvider);
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      ig.close();
      grok.close();
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Form(
                key: _form,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    CircleAvatar(
                      radius: 40,
                      backgroundColor: cs.primaryContainer,
                      child: Icon(Icons.chat_bubble_rounded,
                          size: 40, color: cs.onPrimaryContainer),
                    ),
                    const SizedBox(height: 16),
                    Text('Gül DM Asistanı',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.headlineSmall),
                    const SizedBox(height: 6),
                    Text(
                      'Instagram Business/Creator hesabın için otomatik cevap',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: cs.onSurfaceVariant),
                    ),
                    const SizedBox(height: 28),
                    TextFormField(
                      controller: _token,
                      obscureText: _hideToken,
                      decoration: InputDecoration(
                        labelText: 'Instagram Erişim Token\'ı',
                        helperText:
                            'Meta Developer panelinden alınan uzun ömürlü token',
                        prefixIcon: const Icon(Icons.key_rounded),
                        suffixIcon: IconButton(
                          icon: Icon(_hideToken
                              ? Icons.visibility
                              : Icons.visibility_off),
                          onPressed: () =>
                              setState(() => _hideToken = !_hideToken),
                        ),
                      ),
                      validator: (v) => (v == null || v.trim().length < 20)
                          ? 'Geçerli bir token gir'
                          : null,
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: _grok,
                      obscureText: _hideGrok,
                      decoration: InputDecoration(
                        labelText: 'Grok API Key',
                        helperText: 'console.x.ai üzerinden (xai-...)',
                        prefixIcon: const Icon(Icons.auto_awesome_rounded),
                        suffixIcon: IconButton(
                          icon: Icon(_hideGrok
                              ? Icons.visibility
                              : Icons.visibility_off),
                          onPressed: () =>
                              setState(() => _hideGrok = !_hideGrok),
                        ),
                      ),
                      validator: (v) => (v == null || v.trim().length < 10)
                          ? 'Geçerli bir API anahtarı gir'
                          : null,
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: 16),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: cs.errorContainer,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(_error!,
                            style: TextStyle(color: cs.onErrorContainer)),
                      ),
                    ],
                    const SizedBox(height: 24),
                    FilledButton(
                      onPressed: _loading ? null : _login,
                      style: FilledButton.styleFrom(
                          minimumSize: const Size.fromHeight(52)),
                      child: _loading
                          ? const SizedBox(
                              width: 22,
                              height: 22,
                              child:
                                  CircularProgressIndicator(strokeWidth: 2.5))
                          : const Text('Giriş Yap'),
                    ),
                    const SizedBox(height: 12),
                    TextButton.icon(
                      onPressed: () => showDialog<void>(
                        context: context,
                        builder: (_) => const _TokenHelpDialog(),
                      ),
                      icon: const Icon(Icons.help_outline_rounded),
                      label: const Text('Token nasıl alınır?'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TokenHelpDialog extends StatelessWidget {
  const _TokenHelpDialog();

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Instagram token\'ı alma'),
      content: const SingleChildScrollView(
        child: Text(
          '1. Instagram hesabını Profesyonel (Business veya Creator) hesaba çevir.\n\n'
          '2. developers.facebook.com → Uygulama oluştur → "Instagram" ürününü ekle '
          '("API setup with Instagram login").\n\n'
          '3. İzinler: instagram_business_basic ve instagram_business_manage_messages.\n\n'
          '4. "Generate access tokens" bölümünden hesabını ekle ve token üret. '
          'Bu token 60 gün geçerlidir; uygulama onu haftada bir otomatik yeniler.\n\n'
          '5. Uygulaman geliştirme modundaysa, botun cevap vereceği hesaplar '
          'uygulamaya test kullanıcısı olarak eklenmelidir. Herkese açık kullanım için '
          'Meta App Review gerekir.',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Tamam'),
        ),
      ],
    );
  }
}
