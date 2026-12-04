import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'jpeg_cleaner.dart';
import 'meta_item.dart';
import 'mp4_cleaner.dart';
import 'png_cleaner.dart';
import 'webp_cleaner.dart';

enum MediaFormat {
  jpeg('JPEG', isVideo: false),
  png('PNG', isVideo: false),
  webp('WebP', isVideo: false),
  mp4('MP4 / MOV', isVideo: true),
  heif('HEIC / AVIF', isVideo: false, supported: false),
  unknown('Bilinmiyor', isVideo: false, supported: false);

  const MediaFormat(this.label, {required this.isVideo, this.supported = true});
  final String label;
  final bool isVideo;
  final bool supported;

  String get extension => switch (this) {
        jpeg => 'jpg',
        png => 'png',
        webp => 'webp',
        mp4 => 'mp4',
        _ => 'bin',
      };
}

/// Dosya türünü uzantıya değil, ilk baytlara bakarak belirler.
MediaFormat detectFormat(Uint8List head) {
  bool at(int o, String s) {
    if (o + s.length > head.length) return false;
    for (var i = 0; i < s.length; i++) {
      if (head[o + i] != s.codeUnitAt(i)) return false;
    }
    return true;
  }

  if (head.length >= 3 && head[0] == 0xFF && head[1] == 0xD8 && head[2] == 0xFF) {
    return MediaFormat.jpeg;
  }
  if (head.length >= 8 && head[0] == 0x89 && at(1, 'PNG')) return MediaFormat.png;
  if (at(0, 'RIFF') && at(8, 'WEBP')) return MediaFormat.webp;
  if (at(4, 'ftyp')) {
    const heifBrands = {'heic', 'heix', 'hevc', 'hevx', 'heim', 'heis', 'mif1', 'msf1', 'avif', 'avis'};
    final brand = head.length >= 12 ? String.fromCharCodes(head.sublist(8, 12)) : '';
    return heifBrands.contains(brand) ? MediaFormat.heif : MediaFormat.mp4;
  }
  for (final t in const ['moov', 'mdat', 'wide', 'free', 'skip']) {
    if (at(4, t)) return MediaFormat.mp4;
  }
  return MediaFormat.unknown;
}

class Analysis {
  Analysis(this.format, this.items, this.size);
  final MediaFormat format;
  final List<MetaItem> items;
  final int size;
}

Future<MediaFormat> detectFileFormat(File f) async {
  final raf = await f.open();
  try {
    return detectFormat(await raf.read(32));
  } finally {
    await raf.close();
  }
}

/// Dosyadaki metadata'yı okur (dosyayı değiştirmez).
Future<Analysis> analyzeFile(String path) async {
  final f = File(path);
  final size = await f.length();
  final format = await detectFileFormat(f);
  switch (format) {
    case MediaFormat.jpeg || MediaFormat.png || MediaFormat.webp:
      final items = await Isolate.run(() {
        final b = File(path).readAsBytesSync();
        return switch (format) {
          MediaFormat.jpeg => inspectJpeg(b).items,
          MediaFormat.png => inspectPng(b),
          _ => inspectWebp(b),
        };
      });
      return Analysis(format, items, size);
    case MediaFormat.mp4:
      final acc = await FileAccess.open(f);
      try {
        return Analysis(format, await inspectMp4(acc), size);
      } finally {
        await acc.close();
      }
    case MediaFormat.heif || MediaFormat.unknown:
      return Analysis(format, const [], size);
  }
}

/// [inputPath] dosyasını temizleyip [outputPath]'e yazar. Orijinal dosyaya
/// dokunulmaz.
Future<void> cleanFile(
  String inputPath,
  String outputPath, {
  bool keepOrientation = true,
}) async {
  final format = await detectFileFormat(File(inputPath));
  switch (format) {
    case MediaFormat.jpeg || MediaFormat.png || MediaFormat.webp:
      await Isolate.run(() {
        final b = File(inputPath).readAsBytesSync();
        final out = switch (format) {
          MediaFormat.jpeg => cleanJpeg(b, keepOrientation: keepOrientation),
          MediaFormat.png => cleanPng(b),
          _ => cleanWebp(b),
        };
        File(outputPath).writeAsBytesSync(out, flush: true);
      });
    case MediaFormat.mp4:
      if (inputPath != outputPath) await File(inputPath).copy(outputPath);
      await cleanMp4File(outputPath);
    case MediaFormat.heif || MediaFormat.unknown:
      throw UnsupportedError('${format.label} biçimi desteklenmiyor');
  }
}

/// MP4/MOV dosyasını yerinde temizler.
Future<void> cleanMp4File(String path) async {
  final acc = await FileAccess.open(File(path), writable: true);
  try {
    final trailing = await cleanMp4InPlace(acc);
    if (trailing != null) await acc.raf.truncate(trailing);
    await acc.raf.flush();
  } finally {
    await acc.close();
  }
}
