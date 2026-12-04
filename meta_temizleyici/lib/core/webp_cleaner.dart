import 'dart:convert';
import 'dart:typed_data';

import 'meta_item.dart';
import 'tiff_exif.dart';

class _RiffChunk {
  _RiffChunk(this.fourcc, this.start, this.size);
  final String fourcc;
  final int start;
  final int size;
  int get dataStart => start + 8;
  int get end => dataStart + size + (size.isOdd ? 1 : 0);
}

List<_RiffChunk> _chunks(Uint8List b) {
  if (b.length < 12 ||
      latin1.decode(b.sublist(0, 4)) != 'RIFF' ||
      latin1.decode(b.sublist(8, 12)) != 'WEBP') {
    throw const FormatException('Geçerli bir WebP değil');
  }
  final bd = ByteData.sublistView(b);
  final out = <_RiffChunk>[];
  var pos = 12;
  while (pos + 8 <= b.length) {
    final c = _RiffChunk(latin1.decode(b.sublist(pos, pos + 4)), pos,
        bd.getUint32(pos + 4, Endian.little));
    if (c.dataStart + c.size > b.length) {
      throw const FormatException('Kesik WebP');
    }
    out.add(c);
    pos = c.end;
  }
  return out;
}

List<MetaItem> inspectWebp(Uint8List b) {
  final items = <MetaItem>[];
  for (final c in _chunks(b)) {
    final data = Uint8List.sublistView(b, c.dataStart, c.dataStart + c.size);
    if (c.fourcc == 'EXIF') {
      final exif = parseExif(data);
      items.addAll(exif.items);
      items.add(MetaItem('EXIF bloğu', '${exif.tagCount} etiket'));
    } else if (c.fourcc == 'XMP ') {
      items.add(MetaItem('XMP verisi', formatBytes(c.size)));
    }
  }
  return items;
}

/// EXIF ve XMP parçaları atılmış WebP. Görüntü verisi korunur.
Uint8List cleanWebp(Uint8List b) {
  final body = BytesBuilder(copy: false);
  for (final c in _chunks(b)) {
    if (c.fourcc == 'EXIF' || c.fourcc == 'XMP ') continue;
    final bytes = Uint8List.fromList(
        b.sublist(c.start, c.end > b.length ? b.length : c.end));
    if (c.fourcc == 'VP8X' && bytes.length > 8) {
      bytes[8] &= ~0x0C; // EXIF (0x08) ve XMP (0x04) bayraklarını kapat
    }
    body.add(bytes);
  }
  final payload = body.toBytes();
  final size = payload.length + 4;
  return (BytesBuilder(copy: false)
        ..add(ascii.encode('RIFF'))
        ..add([size & 0xFF, (size >> 8) & 0xFF, (size >> 16) & 0xFF, size >> 24])
        ..add(ascii.encode('WEBP'))
        ..add(payload))
      .toBytes();
}
