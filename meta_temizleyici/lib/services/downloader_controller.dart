import 'dart:io';

import 'package:flutter/foundation.dart';

import '../core/instagram.dart';
import '../core/media_cleaner.dart';
import 'gallery.dart';
import 'workdir.dart';

enum DownloadStage { idle, searching, downloading, done, error }

class DownloadedFile {
  DownloadedFile(this.path, {required this.isVideo});
  final String path;
  final bool isVideo;
}

class DownloadJob {
  DownloadJob(this.url);
  final String url;
  DownloadStage stage = DownloadStage.searching;
  InstaPost? post;
  double? progress;
  String? error;
  String? errorDetails;
  final files = <DownloadedFile>[];
  bool saved = false;
}

class DownloaderController extends ChangeNotifier {
  DownloaderController({InstagramFetcher? fetcher})
      : _fetcher = fetcher ?? InstagramFetcher();

  final InstagramFetcher _fetcher;
  final jobs = <DownloadJob>[];
  bool cleanMetadata = true;
  bool saveToGalleryAfter = true;

  bool get busy => jobs.any((j) =>
      j.stage == DownloadStage.searching || j.stage == DownloadStage.downloading);

  void setCleanMetadata(bool v) {
    cleanMetadata = v;
    notifyListeners();
  }

  void setSaveToGallery(bool v) {
    saveToGalleryAfter = v;
    notifyListeners();
  }

  void removeJob(DownloadJob j) {
    jobs.remove(j);
    notifyListeners();
  }

  Future<void> start(String input) async {
    final url = InstagramFetcher.findLink(input) ?? input.trim();
    final job = DownloadJob(url);
    jobs.insert(0, job);
    notifyListeners();
    try {
      final post = await _fetcher.fetch(url);
      job.post = post;
      job.stage = DownloadStage.downloading;
      job.progress = 0;
      notifyListeners();

      final dir = await workDir('downloads');
      final count = post.media.length;
      for (var i = 0; i < count; i++) {
        final m = post.media[i];
        final suffix = count > 1 ? '_${i + 1}' : '';
        final ext = m.isVideo ? 'mp4' : 'jpg';
        final path = uniquePath(dir, 'reel_${post.shortcode}$suffix.$ext');
        await _fetcher.download(m.url, File(path), onProgress: (r, t) {
          final part = t == null || t == 0 ? 0.0 : r / t;
          job.progress = (i + part) / count;
          notifyListeners();
        });
        if (cleanMetadata) {
          final format = await detectFileFormat(File(path));
          if (format.supported) await cleanFile(path, path);
        }
        job.files.add(DownloadedFile(path, isVideo: m.isVideo));
      }
      if (saveToGalleryAfter) {
        for (final f in job.files) {
          await saveToGallery(f.path, isVideo: f.isVideo);
        }
        job.saved = true;
      }
      job.progress = 1;
      job.stage = DownloadStage.done;
    } on InstaException catch (e) {
      job.stage = DownloadStage.error;
      job.error = e.message;
      job.errorDetails = e.details;
    } catch (e) {
      job.stage = job.files.isNotEmpty ? DownloadStage.done : DownloadStage.error;
      job.error = e is SocketException
          ? 'İnternet bağlantısı yok ya da Instagram\'a ulaşılamadı.'
          : e.toString();
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _fetcher.close();
    super.dispose();
  }
}
