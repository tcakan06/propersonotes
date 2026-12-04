import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../core/media_cleaner.dart';
import '../core/meta_item.dart';
import '../services/cleaner_controller.dart';

class CleanerScreen extends StatelessWidget {
  const CleanerScreen({super.key, required this.controller});

  final CleanerController controller;

  Future<void> _pick(BuildContext context) async {
    try {
      await controller.pick();
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Dosya seçilemedi: $e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final c = controller;
        return Scaffold(
          appBar: AppBar(
            title: const Text('Metadata Temizle'),
            actions: [
              if (c.entries.isNotEmpty)
                IconButton(
                  tooltip: 'Listeyi temizle',
                  onPressed: c.busy ? null : c.clear,
                  icon: const Icon(Icons.clear_all),
                ),
            ],
          ),
          floatingActionButton: c.entries.isEmpty
              ? null
              : FloatingActionButton(
                  tooltip: 'Dosya ekle',
                  onPressed: () => _pick(context),
                  child: const Icon(Icons.add_photo_alternate_outlined),
                ),
          body: c.entries.isEmpty
              ? _EmptyState(onPick: () => _pick(context))
              : ListView(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 96),
                  children: [
                    _OptionsCard(controller: c),
                    const SizedBox(height: 8),
                    FilledButton.icon(
                      onPressed: c.hasCleanable && !c.busy ? c.cleanAll : null,
                      icon: c.busy
                          ? const SizedBox.square(
                              dimension: 18,
                              child: CircularProgressIndicator(strokeWidth: 2))
                          : const Icon(Icons.cleaning_services_outlined),
                      label: Text(c.busy
                          ? 'Temizleniyor…'
                          : 'Hepsini temizle${c.saveToGalleryAfterClean ? ' ve kaydet' : ''}'),
                      style: FilledButton.styleFrom(
                          minimumSize: const Size.fromHeight(52)),
                    ),
                    const SizedBox(height: 12),
                    for (final e in c.entries)
                      _EntryCard(entry: e, controller: c),
                  ],
                ),
        );
      },
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.onPick});
  final VoidCallback onPick;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.shield_outlined, size: 88, color: t.colorScheme.primary),
            const SizedBox(height: 16),
            Text('Fotoğraf ve videolarındaki gizli bilgileri sil',
                textAlign: TextAlign.center, style: t.textTheme.titleLarge),
            const SizedBox(height: 8),
            Text(
              'Konum (GPS), cihaz modeli, çekim tarihi, seri numarası, '
              'yazılım bilgisi ve gömülü küçük resimler kaldırılır. '
              'Görüntü kalitesi değişmez.',
              textAlign: TextAlign.center,
              style: t.textTheme.bodyMedium
                  ?.copyWith(color: t.colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: onPick,
              icon: const Icon(Icons.add_photo_alternate_outlined),
              label: const Text('Fotoğraf / video seç'),
              style: FilledButton.styleFrom(minimumSize: const Size(240, 52)),
            ),
            const SizedBox(height: 12),
            Text('JPEG · PNG · WebP · MP4 · MOV',
                style: t.textTheme.labelMedium
                    ?.copyWith(color: t.colorScheme.outline)),
          ],
        ),
      ),
    );
  }
}

class _OptionsCard extends StatelessWidget {
  const _OptionsCard({required this.controller});
  final CleanerController controller;

  @override
  Widget build(BuildContext context) {
    return Card.outlined(
      child: Column(
        children: [
          SwitchListTile(
            title: const Text('Yönlendirmeyi koru'),
            subtitle: const Text(
                'Fotoğraf yan dönmesin diye sadece döndürme bilgisi kalır'),
            value: controller.keepOrientation,
            onChanged: controller.busy ? null : controller.setKeepOrientation,
          ),
          SwitchListTile(
            title: const Text('Galeriye kaydet'),
            subtitle: const Text('"Meta Temizleyici" albümüne'),
            value: controller.saveToGalleryAfterClean,
            onChanged: controller.busy ? null : controller.setSaveToGallery,
          ),
        ],
      ),
    );
  }
}

class _EntryCard extends StatefulWidget {
  const _EntryCard({required this.entry, required this.controller});
  final CleanEntry entry;
  final CleanerController controller;

  @override
  State<_EntryCard> createState() => _EntryCardState();
}

class _EntryCardState extends State<_EntryCard> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final e = widget.entry;
    final t = Theme.of(context);
    final cs = t.colorScheme;
    final a = e.analysis;
    final sensitive = e.items.where((i) => i.sensitive).length;
    final visible = _expanded ? e.items : e.items.take(5).toList();

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  e.format.isVideo ? Icons.movie_outlined : Icons.image_outlined,
                  color: cs.primary,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(e.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: t.textTheme.titleSmall),
                      if (a != null)
                        Text('${a.format.label} · ${formatBytes(a.size)}',
                            style: t.textTheme.bodySmall
                                ?.copyWith(color: cs.onSurfaceVariant)),
                    ],
                  ),
                ),
                if (e.status != EntryStatus.cleaning)
                  IconButton(
                    tooltip: 'Listeden çıkar',
                    onPressed: () => widget.controller.remove(e),
                    icon: const Icon(Icons.close),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            if (e.status == EntryStatus.analyzing ||
                e.status == EntryStatus.cleaning)
              const Padding(
                padding: EdgeInsets.only(right: 8),
                child: LinearProgressIndicator(),
              )
            else if (a != null && !a.format.supported)
              _Note(
                icon: Icons.block,
                color: cs.error,
                text: a.format == MediaFormat.heif
                    ? 'HEIC/AVIF desteklenmiyor. Kamera ayarlarından '
                        '"Yüksek verimli fotoğraf" seçeneğini kapatıp JPEG çekebilirsin.'
                    : 'Bu dosya biçimi desteklenmiyor.',
              )
            else if (e.items.isEmpty && e.status != EntryStatus.done)
              _Note(
                icon: Icons.verified_outlined,
                color: Colors.green,
                text: 'Önemli bir metadata bulunamadı.',
              )
            else if (e.status != EntryStatus.done) ...[
              Text(
                '${e.items.length} metadata kaydı bulundu'
                '${sensitive > 0 ? ' · $sensitive tanesi hassas' : ''}',
                style: t.textTheme.labelLarge?.copyWith(
                    color: sensitive > 0 ? cs.error : cs.onSurface),
              ),
              const SizedBox(height: 6),
              for (final item in visible) _MetaRow(item: item),
              if (e.items.length > 5)
                TextButton(
                  onPressed: () => setState(() => _expanded = !_expanded),
                  child: Text(_expanded
                      ? 'Daha az göster'
                      : '+${e.items.length - 5} kayıt daha'),
                ),
            ],
            if (e.status == EntryStatus.done && e.cleanedPath != null) ...[
              _Note(
                icon: Icons.check_circle,
                color: Colors.green,
                text: [
                  'Temizlendi',
                  if (e.removedCount > 0) '${e.removedCount} kayıt silindi',
                  if (e.savedToGallery) 'galeriye kaydedildi',
                ].join(' · '),
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => SharePlus.instance.share(
                      ShareParams(files: [XFile(e.cleanedPath!)])),
                  icon: const Icon(Icons.share_outlined),
                  label: const Text('Temiz dosyayı paylaş'),
                ),
              ),
            ],
            if (e.error != null)
              _Note(icon: Icons.error_outline, color: cs.error, text: e.error!),
            if (e.canClean)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: widget.controller.busy
                      ? null
                      : () => widget.controller.clean(e),
                  icon: const Icon(Icons.cleaning_services_outlined),
                  label: const Text('Bunu temizle'),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _MetaRow extends StatelessWidget {
  const _MetaRow({required this.item});
  final MetaItem item;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final color =
        item.sensitive ? t.colorScheme.error : t.colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(item.sensitive ? Icons.warning_amber_rounded : Icons.circle,
              size: item.sensitive ? 16 : 6, color: color),
          SizedBox(width: item.sensitive ? 6 : 10),
          Expanded(
            child: Text.rich(
              TextSpan(children: [
                TextSpan(
                    text: '${item.label}: ',
                    style: const TextStyle(fontWeight: FontWeight.w600)),
                TextSpan(text: item.value),
              ]),
              style: t.textTheme.bodySmall?.copyWith(
                  color: item.sensitive ? color : t.colorScheme.onSurface),
            ),
          ),
        ],
      ),
    );
  }
}

class _Note extends StatelessWidget {
  const _Note({required this.icon, required this.color, required this.text});
  final IconData icon;
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 4, right: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 8),
          Expanded(
              child: Text(text, style: Theme.of(context).textTheme.bodySmall)),
        ],
      ),
    );
  }
}
