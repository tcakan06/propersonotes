import 'dart:convert';
import 'dart:typed_data';

import 'meta_item.dart';
import 'tiff_exif.dart';

class _Segment {
  _Segment(this.marker, this.start, this.end);
  final int marker;
  final int start; // 0xFF baytının konumu
  final int end; // hariç
}

class _ParsedJpeg {
  _ParsedJpeg(this.segments, this.trailingStart);
  final List<_Segment> segments;

  /// EOI'den sonra kalan verinin başladığı yer (yoksa dosya uzunluğu).
  final int trailingStart;
}

bool _startsWith(Uint8List b, int offset, String ascii) {
  if (offset + ascii.length > b.length) return false;
  for (var i = 0; i < ascii.length; i++) {
    if (b[offset + i] != ascii.codeUnitAt(i)) return false;
  }
  return true;
}

_ParsedJpeg _parse(Uint8List b) {
  if (b.length < 4 || b[0] != 0xFF || b[1] != 0xD8) {
    throw const FormatException('Geçerli bir JPEG değil');
  }
  final segs = <_Segment>[];
  var pos = 2;
  var trailing = b.length;
  while (pos < b.length) {
    if (b[pos] != 0xFF) throw const FormatException('Bozuk JPEG yapısı');
    final start = pos;
    while (pos < b.length && b[pos] == 0xFF) {
      pos++;
    }
    if (pos >= b.length) break;
    final marker = b[pos++];

    if (marker == 0xD9) {
      segs.add(_Segment(marker, start, pos));
      trailing = pos;
      break;
    }
    if ((marker >= 0xD0 && marker <= 0xD7) || marker == 0x01) {
      segs.add(_Segment(marker, start, pos));
      continue;
    }
    if (pos + 2 > b.length) throw const FormatException('Kesik JPEG');
    final len = (b[pos] << 8) | b[pos + 1];
    final end = pos + len;
    if (len < 2 || end > b.length) {
      throw const FormatException('Bozuk JPEG segmenti');
    }
    if (marker == 0xDA) {
      // SOS: başlıktan sonra sıkıştırılmış veri gelir, bir sonraki
      // gerçek işaretçiye kadar ilerle.
      var p = end;
      while (p < b.length - 1) {
        if (b[p] != 0xFF) {
          p++;
          continue;
        }
        final n = b[p + 1];
        if (n == 0x00 || (n >= 0xD0 && n <= 0xD7)) {
          p += 2;
        } else if (n == 0xFF) {
          p++;
        } else {
          break;
        }
      }
      if (p >= b.length - 1) p = b.length;
      segs.add(_Segment(marker, start, p));
      pos = p;
      continue;
    }
    segs.add(_Segment(marker, start, end));
    pos = end;
  }
  return _ParsedJpeg(segs, trailing);
}

/// JPEG içindeki metadata'yı listeler.
({List<MetaItem> items, int? orientation}) inspectJpeg(Uint8List b) {
  final parsed = _parse(b);
  final items = <MetaItem>[];
  int? orientation;
  for (final s in parsed.segments) {
    final p = s.start + 4; // payload başlangıcı
    final payload = s.end > p ? Uint8List.sublistView(b, p, s.end) : null;
    switch (s.marker) {
      case 0xE1:
        if (_startsWith(b, p, 'Exif\x00')) {
          final exif = parseExif(payload!);
          orientation ??= exif.orientation;
          items.addAll(exif.items);
          items.add(MetaItem('EXIF bloğu',
              '${exif.tagCount} etiket, ${formatBytes(payload.length)}'));
        } else if (_startsWith(b, p, 'http://ns.adobe.com/')) {
          items.add(MetaItem('XMP verisi', formatBytes(payload!.length)));
        } else {
          items.add(MetaItem('APP1 verisi', formatBytes(payload!.length)));
        }
      case 0xE2:
        if (_startsWith(b, p, 'MPF\x00')) {
          items.add(const MetaItem('Çoklu resim (MPF) bilgisi', 'var'));
        } else if (!_startsWith(b, p, 'ICC_PROFILE\x00')) {
          items.add(MetaItem('APP2 verisi', formatBytes(payload!.length)));
        }
      case 0xED:
        items.add(MetaItem('IPTC / Photoshop verisi',
            formatBytes(payload!.length)));
      case 0xFE:
        final text = latin1.decode(payload!, allowInvalid: true);
        items.add(MetaItem('Yorum', shorten(text)));
      case >= 0xE3 && <= 0xEF && != 0xEE:
        final tag = latin1
            .decode(payload!.take(12).toList(), allowInvalid: true)
            .split('\x00')
            .first;
        items.add(MetaItem(
            'APP${s.marker - 0xE0} verisi${tag.isNotEmpty ? ' ($tag)' : ''}',
            formatBytes(payload.length)));
      case 0xE0:
        if (!_startsWith(b, p, 'JFIF\x00')) {
          items.add(MetaItem('APP0 verisi', formatBytes(payload!.length)));
        }
    }
  }
  final trailing = b.length - parsed.trailingStart;
  if (trailing > 0) {
    items.add(MetaItem(
      'Dosya sonunda ek veri',
      '${formatBytes(trailing)} (hareketli fotoğraf videosu, üretici verisi vb.)',
      sensitive: true,
    ));
  }
  return (items: items, orientation: orientation);
}

/// Metadata'sı temizlenmiş JPEG döndürür. Görüntü verisine dokunulmaz,
/// yeniden sıkıştırma yapılmaz (kalite kaybı yoktur).
///
/// Korunanlar: JFIF başlığı, ICC renk profili, Adobe renk bilgisi ve
/// [keepOrientation] açıksa yalnızca yönlendirme etiketi.
Uint8List cleanJpeg(Uint8List b, {bool keepOrientation = true}) {
  final parsed = _parse(b);
  final orientation =
      keepOrientation ? inspectJpeg(b).orientation : null;
  final out = BytesBuilder(copy: false);
  out.add(const [0xFF, 0xD8]);

  var orientationWritten = !(orientation != null && orientation > 1 && orientation <= 8);
  void writeOrientation() {
    if (orientationWritten) return;
    final exif = minimalOrientationExif(orientation!);
    final len = exif.length + 2;
    out.add([0xFF, 0xE1, len >> 8, len & 0xFF]);
    out.add(exif);
    orientationWritten = true;
  }

  for (final s in parsed.segments) {
    final p = s.start + 4;
    final m = s.marker;
    bool keep;
    if (m == 0xE0) {
      keep = _startsWith(b, p, 'JFIF\x00');
    } else if (m == 0xE2) {
      keep = _startsWith(b, p, 'ICC_PROFILE\x00');
    } else if (m == 0xEE) {
      keep = _startsWith(b, p, 'Adobe');
    } else if ((m >= 0xE1 && m <= 0xEF) || m == 0xFE) {
      keep = false;
    } else {
      keep = true;
    }
    if (!keep) continue;
    // JFIF varsa ondan hemen sonra, yoksa ilk APP dışı segmentten önce.
    if (m != 0xE0) writeOrientation();
    out.add(Uint8List.sublistView(b, s.start, s.end));
    if (m == 0xE0) writeOrientation();
  }
  return out.toBytes();
}
