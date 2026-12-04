import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:meta_temizleyici/core/jpeg_cleaner.dart';
import 'package:meta_temizleyici/core/media_cleaner.dart';
import 'package:meta_temizleyici/core/meta_item.dart';
import 'package:meta_temizleyici/core/mp4_cleaner.dart';
import 'package:meta_temizleyici/core/png_cleaner.dart';
import 'package:meta_temizleyici/core/tiff_exif.dart';
import 'package:meta_temizleyici/core/webp_cleaner.dart';

Uint8List fixture(String name) =>
    File('test/fixtures/$name').readAsBytesSync();

bool containsAscii(Uint8List b, String s) =>
    latin1.decode(b, allowInvalid: true).contains(s);

String? valueOf(List<MetaItem> items, String label) {
  for (final i in items) {
    if (i.label == label) return i.value;
  }
  return null;
}

/// Temizlenen dosyalar elle kontrol için build/test_out içine yazılır.
void keep(String name, Uint8List b) {
  final dir = Directory('build/test_out')..createSync(recursive: true);
  File('${dir.path}/$name').writeAsBytesSync(b);
}

void main() {
  group('Biçim tespiti', () {
    test('ilk baytlardan tanır', () {
      expect(detectFormat(fixture('foto.jpg')), MediaFormat.jpeg);
      expect(detectFormat(fixture('resim.png')), MediaFormat.png);
      expect(detectFormat(fixture('resim.webp')), MediaFormat.webp);
      expect(detectFormat(fixture('video.mp4')), MediaFormat.mp4);
      expect(detectFormat(fixture('video_apple.mov')), MediaFormat.mp4);
      final heic = Uint8List.fromList(
          [0, 0, 0, 24, ...ascii.encode('ftypheic'), 0, 0, 0, 0]);
      expect(detectFormat(heic), MediaFormat.heif);
      expect(detectFormat(Uint8List.fromList([1, 2, 3])), MediaFormat.unknown);
    });
  });

  group('JPEG', () {
    test('metadata okunur', () {
      final r = inspectJpeg(fixture('foto.jpg'));
      expect(r.orientation, 6);
      expect(valueOf(r.items, 'Konum (GPS)'), '41.008200, 28.978400');
      expect(valueOf(r.items, 'Kamera markası'), 'Samsung');
      expect(valueOf(r.items, 'Kamera modeli'), 'SM-S918B');
      expect(valueOf(r.items, 'Çekim tarihi'), '2026:11:30 14:05:11');
      expect(valueOf(r.items, 'Gövde seri numarası'), 'R5CW12345XY');
      expect(valueOf(r.items, 'Yorum'), 'gizli yorum');
      expect(r.items.any((i) => i.label == 'XMP verisi'), isTrue);
    });

    for (final name in ['foto.jpg', 'foto_progressive.jpg', 'foto_trailer.jpg']) {
      test('$name temizlenir, sadece yönlendirme kalır', () {
        final cleaned = cleanJpeg(fixture(name));
        keep(name, cleaned);
        final r = inspectJpeg(cleaned);
        expect(r.orientation, 6);
        expect(r.items.where((i) => i.label != 'EXIF bloğu'), isEmpty,
            reason: r.items.join('\n'));
        for (final s in ['Samsung', 'SM-S918B', 'gizli yorum', 'xmpmeta',
          'R5CW12345XY', 'MotionPhoto']) {
          expect(containsAscii(cleaned, s), isFalse, reason: s);
        }
        expect(cleaned.sublist(cleaned.length - 2), [0xFF, 0xD9]);
      });
    }

    test('yönlendirme korunmazsa EXIF tamamen gider', () {
      final cleaned = cleanJpeg(fixture('foto.jpg'), keepOrientation: false);
      final r = inspectJpeg(cleaned);
      expect(r.orientation, isNull);
      expect(r.items, isEmpty);
      expect(containsAscii(cleaned, 'Exif'), isFalse);
    });

    test('bozuk dosya FormatException verir', () {
      expect(() => cleanJpeg(Uint8List.fromList([0xFF, 0xD8, 0x00, 0x01])),
          throwsFormatException);
    });
  });

  group('PNG', () {
    test('metin ve EXIF parçaları okunur ve silinir', () {
      final items = inspectPng(fixture('resim.png'));
      expect(valueOf(items, 'Metin: Author'), 'Ali Veli');
      expect(valueOf(items, 'Metin: parameters'), 'prompt: secret stuff');
      expect(valueOf(items, 'Metin: Description'), 'Türkçe açıklama');
      expect(valueOf(items, 'Konum (GPS)'), isNotNull);

      final cleaned = cleanPng(fixture('resim.png'));
      keep('resim.png', cleaned);
      expect(inspectPng(cleaned), isEmpty);
      expect(containsAscii(cleaned, 'Ali Veli'), isFalse);
      expect(containsAscii(cleaned, 'Samsung'), isFalse);
    });
  });

  group('WebP', () {
    test('EXIF ve XMP silinir, VP8X bayrakları düzelir', () {
      final items = inspectWebp(fixture('resim.webp'));
      expect(valueOf(items, 'Kamera modeli'), 'SM-S918B');
      expect(items.any((i) => i.label == 'XMP verisi'), isTrue);

      final cleaned = cleanWebp(fixture('resim.webp'));
      keep('resim.webp', cleaned);
      expect(inspectWebp(cleaned), isEmpty);
      final riffSize = ByteData.sublistView(cleaned).getUint32(4, Endian.little);
      expect(riffSize, cleaned.length - 8);
      final vp8x = latin1.decode(cleaned).indexOf('VP8X');
      if (vp8x >= 0) expect(cleaned[vp8x + 8] & 0x0C, 0);
    });
  });

  group('MP4 / MOV', () {
    test('ffmpeg/Android tarzı (loci) konum ve tarih okunur ve silinir', () async {
      final bytes = Uint8List.fromList(fixture('video.mp4'));
      final items = await inspectMp4(BytesAccess(bytes));
      // 'loci' kutusu 16.16 sabit noktalı sayı kullanır.
      expect(valueOf(items, 'Konum (GPS)'), matches(r'^41\.0081\d+, 28\.9783\d+$'));
      expect(valueOf(items, 'Oluşturma tarihi'), '2026-11-30 14:05 (UTC)');

      final before = bytes.length;
      await cleanMp4InPlace(BytesAccess(bytes));
      keep('video.mp4', bytes);
      expect(bytes.length, before);
      final after = await inspectMp4(BytesAccess(bytes));
      expect(after, isEmpty, reason: after.join('\n'));
      expect(containsAscii(bytes, '+41.0082'), isFalse);
      expect(containsAscii(bytes, 'Lavf'), isFalse);
    });

    test('Apple tarzı (meta/keys) konum ve cihaz okunur ve silinir', () async {
      final bytes = Uint8List.fromList(fixture('video_apple.mov'));
      final items = await inspectMp4(BytesAccess(bytes));
      expect(valueOf(items, 'Konum (GPS)'), '41.008200, 28.978400');
      expect(valueOf(items, 'Cihaz markası'), 'Apple');
      expect(valueOf(items, 'Cihaz modeli'), 'iPhone 16 Pro');

      await cleanMp4InPlace(BytesAccess(bytes));
      keep('video_apple.mov', bytes);
      expect(await inspectMp4(BytesAccess(bytes)), isEmpty);
      expect(containsAscii(bytes, 'iPhone'), isFalse);
    });

    test('dosya üzerinde temizleme ve sondaki ek verinin kesilmesi', () async {
      final dir = await Directory.systemTemp.createTemp('mt');
      final path = '${dir.path}/v.mp4';
      final original = fixture('video.mp4');
      File(path).writeAsBytesSync([...original, ...ascii.encode('SEFT_trailer')]);
      await cleanFile(path, '${dir.path}/out.mp4');
      final out = File('${dir.path}/out.mp4').readAsBytesSync();
      expect(out.length, original.length);
      expect(containsAscii(out, 'SEFT'), isFalse);
      expect((await analyzeFile('${dir.path}/out.mp4')).items, isEmpty);
      // Orijinal dosya değişmemeli.
      expect(File(path).lengthSync(), original.length + 12);
      await dir.delete(recursive: true);
    });
  });

  test('minimal EXIF geri okunabilir', () {
    final info = parseExif(minimalOrientationExif(8));
    expect(info.orientation, 8);
    expect(info.tagCount, 1);
  });
}
