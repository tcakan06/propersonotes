import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../models/bot_settings.dart';
import '../providers.dart';
import '../services/persona.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  static const _models = [
    'grok-4.3',
    'grok-4',
    'grok-4-fast',
    'grok-3',
    'grok-3-mini',
  ];

  BotSettings? _s;
  final _model = TextEditingController();
  final _reqLimit = TextEditingController();
  final _replyLimit = TextEditingController();
  final _telegram = TextEditingController();

  @override
  void dispose() {
    _model.dispose();
    _reqLimit.dispose();
    _replyLimit.dispose();
    _telegram.dispose();
    super.dispose();
  }

  void _load(BotSettings s) {
    _s = s;
    _model.text = s.model;
    _reqLimit.text = '${s.dailyRequestLimit}';
    _replyLimit.text = '${s.dailyReplyLimit}';
    _telegram.text = s.telegramLink;
  }

  Future<void> _save() async {
    final s = _s!.copyWith(
      model: _model.text.trim().isEmpty ? 'grok-4.3' : _model.text.trim(),
      dailyRequestLimit: int.tryParse(_reqLimit.text) ?? _s!.dailyRequestLimit,
      dailyReplyLimit: int.tryParse(_replyLimit.text) ?? _s!.dailyReplyLimit,
      telegramLink: _telegram.text.trim(),
    );
    await ref.read(settingsProvider.notifier).save(s);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Ayarlar kaydedildi. Bir sonraki turda uygulanır.')));
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(settingsProvider);
    if (_s == null && async.hasValue) _load(async.value!);
    final s = _s;
    final cs = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Ayarlar')),
      floatingActionButton: s == null
          ? null
          : FloatingActionButton.extended(
              onPressed: _save,
              icon: const Icon(Icons.save_rounded),
              label: const Text('Kaydet'),
            ),
      body: s == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
              children: [
                _section('Yapay zeka'),
                DropdownMenu<String>(
                  controller: _model,
                  expandedInsets: EdgeInsets.zero,
                  label: const Text('Grok modeli'),
                  helperText: 'Listede yoksa model adını elle yazabilirsin',
                  enableFilter: false,
                  requestFocusOnTap: true,
                  initialSelection: s.model,
                  dropdownMenuEntries: [
                    for (final m in {..._models, s.model})
                      DropdownMenuEntry(value: m, label: m),
                  ],
                ),
                const SizedBox(height: 20),
                Text('Konuşma tonu: ${s.tone.label}'),
                Slider(
                  value: s.tone.index.toDouble(),
                  min: 0,
                  max: (ToneLevel.values.length - 1).toDouble(),
                  divisions: ToneLevel.values.length - 1,
                  label: s.tone.label,
                  onChanged: (v) => setState(
                      () => _s = s.copyWith(tone: ToneLevel.values[v.round()])),
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    for (final t in ToneLevel.values)
                      Text(t.label,
                          style: TextStyle(
                              fontSize: 12, color: cs.onSurfaceVariant)),
                  ],
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _telegram,
                  decoration: const InputDecoration(
                    labelText: 'Telegram kanal linki (opsiyonel)',
                    hintText: 'https://t.me/kanalin',
                    prefixIcon: Icon(Icons.link_rounded),
                  ),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('İlk cevaba "(otomatik yanıt)" ekle'),
                  subtitle: const Text(
                      'Karşı tarafın otomatik cevapla konuştuğunu bilmesini sağlar'),
                  value: s.discloseOnFirstReply,
                  onChanged: (v) =>
                      setState(() => _s = s.copyWith(discloseOnFirstReply: v)),
                ),
                _section('Bekleme süresi'),
                Text(
                    'Her işlem öncesi rastgele bekleme: ${s.minDelaySec}–${s.maxDelaySec} sn'),
                RangeSlider(
                  values: RangeValues(
                      s.minDelaySec.toDouble(), s.maxDelaySec.toDouble()),
                  min: 3,
                  max: 120,
                  divisions: 117,
                  labels: RangeLabels(
                      '${s.minDelaySec} sn', '${s.maxDelaySec} sn'),
                  onChanged: (r) => setState(() => _s = s.copyWith(
                        minDelaySec: r.start.round(),
                        maxDelaySec: r.end.round(),
                      )),
                ),
                Text('Mesaj kontrol aralığı: ${s.pollIntervalSec} sn'),
                Slider(
                  value: s.pollIntervalSec.toDouble(),
                  min: 30,
                  max: 600,
                  divisions: 19,
                  label: '${s.pollIntervalSec} sn',
                  onChanged: (v) => setState(
                      () => _s = s.copyWith(pollIntervalSec: v.round())),
                ),
                _section('Günlük limitler'),
                Row(
                  children: [
                    Expanded(
                        child: _numField(_reqLimit, 'Max istek onaylama')),
                    const SizedBox(width: 12),
                    Expanded(child: _numField(_replyLimit, 'Max cevap')),
                  ],
                ),
                const SizedBox(height: 8),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Sadece Mesaj İsteklerine cevap ver'),
                  subtitle: const Text(
                      'Gelen kutusundaki normal DM\'ler atlanır'),
                  value: s.onlyRequests,
                  onChanged: (v) =>
                      setState(() => _s = s.copyWith(onlyRequests: v)),
                ),
              ],
            ),
    );
  }

  Widget _section(String t) => Padding(
        padding: const EdgeInsets.only(top: 20, bottom: 12),
        child: Text(t,
            style: Theme.of(context)
                .textTheme
                .titleSmall
                ?.copyWith(color: Theme.of(context).colorScheme.primary)),
      );

  Widget _numField(TextEditingController c, String label) => TextField(
        controller: c,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        decoration: InputDecoration(labelText: label),
      );
}
