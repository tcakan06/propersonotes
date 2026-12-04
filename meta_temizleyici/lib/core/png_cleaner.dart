import 'dart:convert';
import 'dart:io' show zlib;
import 'dart:typed_data';

import 'meta_item.dart';
import 'tiff_exif.dart';

const _pngSig = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];

/// Görüntünün doğru gösterilmesi için gereken parçalar. Geri kalan her şey
/// (tEXt, zTXt, iTXt, eXIf, tIME, üreticiye özel parçalar) silinir.
const _keepChunks = {
  'IHDR', 'PLTE', 'IDAT', 'IEND', 'tRNS', 'cHRM', 'gAMA', 'iCCP', 'sBIT',
  'sRGB', 'cICP', 'mDCV', 'cLLI', 'bKGD', 'pHYs', 'hIST', 'sPLT',
  'acTL', 'fcTL', 'fdAT', // APNG
};

class _Chunk {
  _Chunk(this.type, this.start, this.dataStart, this.dataLength);
  final String type;
  final int start;
  final int dataStart;
  final int dataLength;
  int get end => dataStart + dataLength + 4; // + CRC
}

List<_Chunk> _chunks(Uint8List b) {
  for (var i = 0; i < 8; i++) {
    if (b.length < 8 || b[i] != _pngSig[i]) {
      throw const FormatException('Geçerli bir PNG değil');
    }
  }
  final bd = ByteData.sublistView(b);
  final out = <_Chunk>[];
  var pos = 8;
  while (pos + 12 <= b.length) {
    final len = bd.getUint32(pos);
    final type = latin1.decode(b.sublist(pos + 4, pos + 8));
    final c = _Chunk(type, pos, pos + 8, len);
    if (c.end > b.length) throw const FormatException('Kesik PNG');
    out.add(c);
    pos = c.end;
    if (type == 'IEND') break;
  }
  return out;
}

List<MetaItem> inspectPng(Uint8List b) {
  final items = <MetaItem>[];
  for (final c in _chunks(b)) {
    if (_keepChunks.contains(c.type)) continue;
    final data = Uint8List.sublistView(b, c.dataStart, c.dataStart + c.dataLength);
    switch (c.type) {
      case 'tEXt':
        final z = data.indexOf(0);
        final key = latin1.decode(data.sublist(0, z < 0 ? data.length : z));
        final val = z < 0 ? '' : latin1.decode(data.sublist(z + 1));
        items.add(MetaItem('Metin: $key', shorten(val)));
      case 'zTXt':
        final z = data.indexOf(0);
        final key = latin1.decode(data.sublist(0, z < 0 ? data.length : z));
        var val = '(sıkıştırılmış)';
        try {
          val = latin1.decode(zlib.decode(data.sublist(z + 2)));
        } catch (_) {}
        items.add(MetaItem('Metin: $key', shorten(val)));
      case 'iTXt':
        final z = data.indexOf(0);
        final key = utf8.decode(data.sublist(0, z < 0 ? data.length : z),
            allowMalformed: true);
        if (key == 'XML:com.adobe.xmp') {
          items.add(MetaItem('XMP verisi', formatBytes(data.length)));
          break;
        }
        var val = '';
        try {
          final compressed = data[z + 1] == 1;
          var p = z + 3;
          p = data.indexOf(0, p) + 1; // dil etiketi
          p = data.indexOf(0, p) + 1; // çevrilmiş anahtar
          final raw = data.sublist(p);
          val = utf8.decode(compressed ? zlib.decode(raw) : raw,
              allowMalformed: true);
        } catch (_) {}
        items.add(MetaItem('Metin: $key', shorten(val)));
      case 'eXIf':
        final exif = parseExif(data);
        items.addAll(exif.items);
        items.add(MetaItem('EXIF bloğu', '${exif.tagCount} etiket'));
      case 'tIME':
        if (data.length >= 7) {
          final y = (data[0] << 8) | data[1];
          String two(int v) => v.toString().padLeft(2, '0');
          items.add(MetaItem('Son değişiklik zamanı',
              '$y-${two(data[2])}-${two(data[3])} ${two(data[4])}:${two(data[5])}'));
        }
      default:
        items.add(MetaItem('Ek parça (${c.type})', formatBytes(data.length)));
    }
  }
  return items;
}

/// Metadata parçaları atılmış PNG. Piksel verisi aynen korunur.
Uint8List cleanPng(Uint8List b) {
  final out = BytesBuilder(copy: false)..add(_pngSig);
  for (final c in _chunks(b)) {
    if (_keepChunks.contains(c.type)) {
      out.add(Uint8List.sublistView(b, c.start, c.end));
    }
  }
  return out.toBytes();
}
