import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../core/instagram.dart';
import '../services/downloader_controller.dart';

class DownloaderScreen extends StatefulWidget {
  const DownloaderScreen({super.key, required this.controller});

  final DownloaderController controller;

  @override
  State<DownloaderScreen> createState() => DownloaderScreenState();
}

class DownloaderScreenState extends State<DownloaderScreen> {
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text ?? '';
    if (text.isEmpty) return;
    _text.text = InstagramFetcher.findLink(text) ?? text.trim();
  }

  void _start() {
    final value = _text.text.trim();
    if (InstagramFetcher.shortcodeOf(value) == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Bir Instagram Reels bağlantısı yapıştır.')));
      return;
    }
    FocusScope.of(context).unfocus();
    widget.controller.start(value);
    _text.clear();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final c = widget.controller;
        return Scaffold(
          appBar: AppBar(title: const Text('Reels İndir')),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: [
              TextField(
                controller: _text,
                keyboardType: TextInputType.url,
                textInputAction: TextInputAction.go,
                onSubmitted: (_) => _start(),
                decoration: InputDecoration(
                  labelText: 'Instagram bağlantısı',
                  hintText: 'https://www.instagram.com/reel/…',
                  prefixIcon: const Icon(Icons.link),
                  suffixIcon: IconButton(
                    tooltip: 'Yapıştır',
                    onPressed: _paste,
                    icon: const Icon(Icons.content_paste),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: _start,
                icon: const Icon(Icons.download),
                label: const Text('İndir'),
                style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(52)),
              ),
              const SizedBox(height: 8),
              Card.outlined(
                child: Column(
                  children: [
                    SwitchListTile(
                      title: const Text('Metadata\'yı temizle'),
                      subtitle: const Text('İndirilen videodaki tarih ve '
                          'üretici bilgilerini sil'),
                      value: c.cleanMetadata,
                      onChanged: c.setCleanMetadata,
                    ),
                    SwitchListTile(
                      title: const Text('Galeriye kaydet'),
                      value: c.saveToGalleryAfter,
                      onChanged: c.setSaveToGallery,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'İpucu: Instagram\'da Reels\'in altındaki Paylaş → '
                '"Meta Temizleyici" ile de doğrudan indirebilirsin. '
                'Yalnızca herkese açık gönderiler indirilebilir. Başkalarının '
                'içeriğini izinsiz yeniden yayınlama.',
                style: t.textTheme.bodySmall
                    ?.copyWith(color: t.colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: 16),
              for (final job in c.jobs) _JobCard(job: job, controller: c),
            ],
          ),
        );
      },
    );
  }
}

class _JobCard extends StatelessWidget {
  const _JobCard({required this.job, required this.controller});
  final DownloadJob job;
  final DownloaderController controller;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final cs = t.colorScheme;
    final post = job.post;
    final code = post?.shortcode ?? InstagramFetcher.shortcodeOf(job.url) ?? '';

    final String status;
    switch (job.stage) {
      case DownloadStage.searching:
        status = 'Video aranıyor…';
      case DownloadStage.downloading:
        status = 'İndiriliyor… %${((job.progress ?? 0) * 100).round()}';
      case DownloadStage.done:
        status = job.saved ? 'İndirildi · galeriye kaydedildi' : 'İndirildi';
      case DownloadStage.error:
        status = 'Hata';
      case DownloadStage.idle:
        status = '';
    }

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 4, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: SizedBox(
                    width: 64,
                    height: 86,
                    child: post?.thumbnail != null
                        ? Image.network(
                            post!.thumbnail!,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) => _thumbFallback(cs),
                          )
                        : _thumbFallback(cs),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(post?.owner != null ? '@${post!.owner}' : code,
                          style: t.textTheme.titleSmall),
                      if (post?.caption != null && post!.caption!.isNotEmpty)
                        Text(post.caption!,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: t.textTheme.bodySmall),
                      const SizedBox(height: 6),
                      Text(status,
                          style: t.textTheme.labelLarge?.copyWith(
                              color: job.stage == DownloadStage.error
                                  ? cs.error
                                  : job.stage == DownloadStage.done
                                      ? Colors.green
                                      : cs.primary)),
                    ],
                  ),
                ),
                if (job.stage == DownloadStage.done ||
                    job.stage == DownloadStage.error)
                  IconButton(
                    tooltip: 'Kaldır',
                    onPressed: () => controller.removeJob(job),
                    icon: const Icon(Icons.close),
                  ),
              ],
            ),
            if (job.stage == DownloadStage.searching ||
                job.stage == DownloadStage.downloading)
              Padding(
                padding: const EdgeInsets.only(top: 10, right: 8),
                child: LinearProgressIndicator(
                    value: job.stage == DownloadStage.downloading
                        ? job.progress
                        : null),
              ),
            if (job.error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8, right: 8),
                child: Text(job.error!,
                    style: t.textTheme.bodySmall?.copyWith(color: cs.error)),
              ),
            if (job.files.isNotEmpty)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: () => SharePlus.instance.share(ShareParams(
                      files: [for (final f in job.files) XFile(f.path)])),
                  icon: const Icon(Icons.share_outlined),
                  label: Text(job.files.length > 1
                      ? '${job.files.length} dosyayı paylaş'
                      : 'Paylaş'),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _thumbFallback(ColorScheme cs) => ColoredBox(
        color: cs.surfaceContainerHighest,
        child: Icon(Icons.movie_outlined, color: cs.onSurfaceVariant),
      );
}
