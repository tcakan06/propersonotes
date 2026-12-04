import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../core/media_cleaner.dart';
import '../core/meta_item.dart';
import 'gallery.dart';
import 'workdir.dart';

enum EntryStatus { analyzing, ready, cleaning, done, error }

class CleanEntry {
  CleanEntry(this.name, this.path);
  final String name;
  final String path;
  Analysis? analysis;
  EntryStatus status = EntryStatus.analyzing;
  String? error;
  String? cleanedPath;
  int removedCount = 0;
  bool savedToGallery = false;

  MediaFormat get format => analysis?.format ?? MediaFormat.unknown;
  List<MetaItem> get items => analysis?.items ?? const [];
  bool get canClean =>
      status == EntryStatus.ready && format.supported;
}

class CleanerController extends ChangeNotifier {
  final entries = <CleanEntry>[];
  bool keepOrientation = true;
  bool saveToGalleryAfterClean = true;
  bool busy = false;

  bool get hasCleanable => entries.any((e) => e.canClean);

  void setKeepOrientation(bool v) {
    keepOrientation = v;
    notifyListeners();
  }

  void setSaveToGallery(bool v) {
    saveToGalleryAfterClean = v;
    notifyListeners();
  }

  Future<void> pick() async {
    final picked = await FilePicker.pickFiles(type: FileType.media);
    if (picked.isEmpty) return;
    final dir = await workDir('input');
    final paths = <(String, String)>[];
    for (final f in picked) {
      final target = uniquePath(dir, f.name);
      final local = f.path;
      if (local != null) {
        await File(local).copy(target);
      } else {
        final sink = File(target).openWrite();
        await sink.addStream(f.readAsByteStream());
        await sink.close();
      }
      paths.add((f.name, target));
    }
    await addFiles(paths);
  }

  /// Paylaşım ile gelen dosyalar (önbellekte hazır).
  Future<void> addPaths(List<String> files) =>
      addFiles([for (final f in files) (p.basename(f), f)]);

  Future<void> addFiles(List<(String name, String path)> files) async {
    final added = [for (final (n, path) in files) CleanEntry(n, path)];
    entries.insertAll(0, added);
    notifyListeners();
    for (final e in added) {
      try {
        e.analysis = await analyzeFile(e.path);
        e.status = EntryStatus.ready;
      } catch (err) {
        e.status = EntryStatus.error;
        e.error = 'Dosya okunamadı: ${_msg(err)}';
      }
      notifyListeners();
    }
  }

  void remove(CleanEntry e) {
    entries.remove(e);
    notifyListeners();
  }

  void clear() {
    entries.removeWhere((e) => e.status != EntryStatus.cleaning);
    notifyListeners();
  }

  Future<void> cleanAll() async {
    if (busy) return;
    busy = true;
    notifyListeners();
    try {
      for (final e in entries.where((e) => e.canClean).toList()) {
        await clean(e);
      }
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<void> clean(CleanEntry e) async {
    if (!e.canClean) return;
    e.status = EntryStatus.cleaning;
    notifyListeners();
    try {
      final dir = await workDir('cleaned');
      final base = p.basenameWithoutExtension(e.name);
      final out = uniquePath(dir, '${base}_temiz.${e.format.extension}');
      await cleanFile(e.path, out, keepOrientation: keepOrientation);
      final after = await analyzeFile(out);
      e.cleanedPath = out;
      e.removedCount = e.items.length - after.items.length;
      if (saveToGalleryAfterClean) {
        await saveToGallery(out, isVideo: e.format.isVideo);
        e.savedToGallery = true;
      }
      e.status = EntryStatus.done;
    } catch (err) {
      e.status = e.cleanedPath != null ? EntryStatus.done : EntryStatus.error;
      e.error = _msg(err);
    }
    notifyListeners();
  }

  static String _msg(Object err) =>
      err is FormatException ? err.message : err.toString();
}
