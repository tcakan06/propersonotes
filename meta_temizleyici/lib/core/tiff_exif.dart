import 'dart:convert';
import 'dart:typed_data';

import 'meta_item.dart';

/// EXIF (TIFF yapısı) okuyucu. Sadece okumak içindir; temizleme işlemi
/// EXIF bloğunun tamamını atarak yapılır.
class ExifInfo {
  ExifInfo(this.items, this.orientation, this.tagCount);

  final List<MetaItem> items;

  /// 1..8 arası EXIF Orientation değeri (yoksa null).
  final int? orientation;

  /// Bulunan toplam etiket sayısı.
  final int tagCount;
}

class _Entry {
  _Entry(this.type, this.count, this.valueOffset);
  final int type;
  final int count;
  final int valueOffset;
}

const _typeSizes = {1: 1, 2: 1, 3: 2, 4: 4, 5: 8, 6: 1, 7: 1, 8: 2, 9: 4, 10: 8};

const _ifd0Labels = {
  0x010E: 'Açıklama',
  0x010F: 'Kamera markası',
  0x0110: 'Kamera modeli',
  0x0131: 'Yazılım',
  0x0132: 'Değiştirme tarihi',
  0x013B: 'Sanatçı / yazar',
  0x8298: 'Telif hakkı',
};

const _exifLabels = {
  0x9003: 'Çekim tarihi',
  0x9004: 'Dijitalleştirme tarihi',
  0x9010: 'Saat dilimi',
  0xA420: 'Benzersiz resim kimliği',
  0xA430: 'Kamera sahibi',
  0xA431: 'Gövde seri numarası',
  0xA433: 'Lens markası',
  0xA434: 'Lens modeli',
  0xA435: 'Lens seri numarası',
  0x9286: 'Kullanıcı yorumu',
};

const _sensitiveTags = {0x013B, 0x8298, 0xA420, 0xA430, 0xA431, 0xA435};

/// [data], "II" veya "MM" ile başlayan TIFF verisidir. "Exif\0\0" ön eki
/// varsa otomatik atlanır.
ExifInfo parseExif(Uint8List data) {
  var d = data;
  if (d.length >= 6 &&
      d[0] == 0x45 && // E
      d[1] == 0x78 &&
      d[2] == 0x69 &&
      d[3] == 0x66 &&
      d[4] == 0 &&
      d[5] == 0) {
    d = Uint8List.sublistView(d, 6);
  }
  final items = <MetaItem>[];
  if (d.length < 8) return ExifInfo(items, null, 0);

  final Endian endian;
  if (d[0] == 0x49 && d[1] == 0x49) {
    endian = Endian.little;
  } else if (d[0] == 0x4D && d[1] == 0x4D) {
    endian = Endian.big;
  } else {
    return ExifInfo(items, null, 0);
  }
  final bd = ByteData.sublistView(d);
  int u16(int o) => bd.getUint16(o, endian);
  int u32(int o) => bd.getUint32(o, endian);

  var tagCount = 0;
  final visited = <int>{};

  Map<int, _Entry> readIfd(int offset) {
    final out = <int, _Entry>{};
    if (offset <= 0 || offset + 2 > d.length || !visited.add(offset)) {
      return out;
    }
    final n = u16(offset);
    for (var i = 0; i < n; i++) {
      final e = offset + 2 + i * 12;
      if (e + 12 > d.length) break;
      final tag = u16(e);
      final type = u16(e + 2);
      final count = u32(e + 4);
      final size = (_typeSizes[type] ?? 1) * count;
      final valueOffset = size <= 4 ? e + 8 : u32(e + 8);
      if (valueOffset < 0 || valueOffset + size > d.length) continue;
      out[tag] = _Entry(type, count, valueOffset);
    }
    tagCount += out.length;
    return out;
  }

  int nextIfdOffset(int offset) {
    if (offset <= 0 || offset + 2 > d.length) return 0;
    final p = offset + 2 + u16(offset) * 12;
    return p + 4 <= d.length ? u32(p) : 0;
  }

  String? str(_Entry? e) {
    if (e == null) return null;
    if (e.type == 2 || e.type == 7 || e.type == 1) {
      var bytes = d.sublist(e.valueOffset, e.valueOffset + e.count);
      // UserComment: 8 baytlık karakter seti ön eki
      if (e.type == 7 && bytes.length > 8) {
        final head = latin1.decode(bytes.sublist(0, 8), allowInvalid: true);
        if (head.startsWith('ASCII') ||
            head.startsWith('UNICODE') ||
            head.startsWith('\x00')) {
          bytes = bytes.sublist(8);
        }
      }
      final s = utf8.decode(bytes, allowMalformed: true)
          .replaceAll('\x00', '')
          .trim();
      return s.isEmpty ? null : s;
    }
    if (e.type == 3) return u16(e.valueOffset).toString();
    if (e.type == 4) return u32(e.valueOffset).toString();
    return null;
  }

  int? intVal(_Entry? e) {
    if (e == null) return null;
    if (e.type == 3) return u16(e.valueOffset);
    if (e.type == 4) return u32(e.valueOffset);
    return null;
  }

  List<double> rationals(_Entry? e) {
    if (e == null || (e.type != 5 && e.type != 10)) return const [];
    return [
      for (var i = 0; i < e.count; i++)
        () {
          final num = u32(e.valueOffset + i * 8);
          final den = u32(e.valueOffset + i * 8 + 4);
          return den == 0 ? 0.0 : num / den;
        }(),
    ];
  }

  void addLabelled(Map<int, _Entry> ifd, Map<int, String> labels) {
    labels.forEach((tag, label) {
      final v = str(ifd[tag]);
      if (v != null) {
        items.add(MetaItem(label, shorten(v),
            sensitive: _sensitiveTags.contains(tag)));
      }
    });
  }

  final first = u32(4);
  final ifd0 = readIfd(first);
  addLabelled(ifd0, _ifd0Labels);
  final orientation = intVal(ifd0[0x0112]);

  final exifPtr = intVal(ifd0[0x8769]);
  if (exifPtr != null) addLabelled(readIfd(exifPtr), _exifLabels);

  final gpsPtr = intVal(ifd0[0x8825]);
  if (gpsPtr != null) {
    final gps = readIfd(gpsPtr);
    final lat = rationals(gps[2]);
    final lon = rationals(gps[4]);
    if (lat.length == 3 && lon.length == 3) {
      var la = lat[0] + lat[1] / 60 + lat[2] / 3600;
      var lo = lon[0] + lon[1] / 60 + lon[2] / 3600;
      if (str(gps[1]) == 'S') la = -la;
      if (str(gps[3]) == 'W') lo = -lo;
      if (la != 0 || lo != 0) {
        items.insert(
          0,
          MetaItem('Konum (GPS)',
              '${la.toStringAsFixed(6)}, ${lo.toStringAsFixed(6)}',
              sensitive: true),
        );
      }
    }
    final alt = rationals(gps[6]);
    if (alt.isNotEmpty && alt[0] != 0) {
      items.add(MetaItem('Rakım', '${alt[0].toStringAsFixed(1)} m',
          sensitive: true));
    }
    if (gps.isNotEmpty && lat.length != 3) {
      items.add(const MetaItem('GPS bölümü', 'var (koordinat yok)'));
    }
  }

  final ifd1 = readIfd(nextIfdOffset(first));
  if (ifd1.containsKey(0x0201)) {
    final len = intVal(ifd1[0x0202]);
    items.add(MetaItem(
      'Gömülü küçük resim',
      len == null ? 'var' : formatBytes(len),
      sensitive: true,
    ));
  }

  return ExifInfo(items, orientation, tagCount);
}

/// Sadece Orientation etiketini içeren en küçük EXIF bloğu
/// ("Exif\0\0" + big-endian TIFF, 1 etiketli IFD0).
Uint8List minimalOrientationExif(int orientation) {
  final b = BytesBuilder();
  b.add(const [0x45, 0x78, 0x69, 0x66, 0, 0]); // Exif\0\0
  b.add(const [0x4D, 0x4D, 0x00, 0x2A]); // MM, 42
  b.add(const [0, 0, 0, 8]); // IFD0 ofseti
  b.add(const [0, 1]); // 1 etiket
  b.add(const [0x01, 0x12, 0x00, 0x03, 0, 0, 0, 1]); // Orientation, SHORT, 1
  b.add([0, orientation & 0xFF, 0, 0]); // değer + dolgu
  b.add(const [0, 0, 0, 0]); // sonraki IFD yok
  return b.toBytes();
}
