import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'meta_item.dart';

/// MP4/MOV dosyasına rastgele erişim. Büyük videoların tamamı belleğe
/// alınmasın diye dosya üzerinde doğrudan çalışılır.
abstract class RandomAccess {
  int get length;
  Future<Uint8List> read(int offset, int length);
  Future<void> write(int offset, List<int> data);
}

class BytesAccess implements RandomAccess {
  BytesAccess(this.bytes);
  final Uint8List bytes;
  @override
  int get length => bytes.length;
  @override
  Future<Uint8List> read(int offset, int length) async =>
      Uint8List.sublistView(bytes, offset, offset + length);
  @override
  Future<void> write(int offset, List<int> data) async =>
      bytes.setRange(offset, offset + data.length, data);
}

class FileAccess implements RandomAccess {
  FileAccess(this.raf, this.length);
  final RandomAccessFile raf;
  @override
  final int length;

  static Future<FileAccess> open(File f, {bool writable = false}) async {
    final raf = await f.open(mode: writable ? FileMode.append : FileMode.read);
    return FileAccess(raf, await raf.length());
  }

  @override
  Future<Uint8List> read(int offset, int length) async {
    await raf.setPosition(offset);
    return raf.read(length);
  }

  @override
  Future<void> write(int offset, List<int> data) async {
    await raf.setPosition(offset);
    await raf.writeFrom(data);
  }

  Future<void> close() => raf.close();
}

class _Box {
  _Box(this.type, this.start, this.headerSize, this.size);
  final String type;
  final int start;
  final int headerSize;
  final int size;
  int get payloadStart => start + headerSize;
  int get end => start + size;
  int get payloadSize => size - headerSize;
}

Future<List<_Box>> _children(RandomAccess a, int start, int end) async {
  final out = <_Box>[];
  var pos = start;
  while (pos + 8 <= end) {
    final h = await a.read(pos, 8);
    final bd = ByteData.sublistView(h);
    var size = bd.getUint32(0);
    final type = latin1.decode(h.sublist(4, 8));
    var header = 8;
    if (size == 1) {
      if (pos + 16 > end) break;
      final ext = await a.read(pos + 8, 8);
      size = ByteData.sublistView(ext).getUint64(0);
      header = 16;
    } else if (size == 0) {
      size = end - pos;
    }
    if (size < header || pos + size > end) break;
    out.add(_Box(type, pos, header, size));
    pos += size;
  }
  return out;
}

const _udtaLabels = {
  '©xyz': 'Konum (GPS)',
  '©mak': 'Cihaz markası',
  '©mod': 'Cihaz modeli',
  '©swr': 'Yazılım',
  '©too': 'Kodlayıcı',
  '©day': 'Tarih',
  '©nam': 'Başlık',
  '©ART': 'Sanatçı',
  '©cmt': 'Yorum',
  '©des': 'Açıklama',
};

String _labelForKey(String key) {
  final k = key.toLowerCase();
  if (k.contains('location') || k.contains('xyz')) return 'Konum (GPS)';
  if (k.endsWith('.make') || k.endsWith('manufacturer')) return 'Cihaz markası';
  if (k.endsWith('.model')) return 'Cihaz modeli';
  if (k.endsWith('.software')) return 'Yazılım';
  if (k.contains('creationdate')) return 'Çekim tarihi';
  return _udtaLabels[key] ?? 'Etiket: $key';
}

bool _isSensitive(String label) =>
    label.startsWith('Konum') || label.contains('seri');

final _iso6709 = RegExp(r'[+-]\d{1,2}\.\d+[+-]\d{1,3}\.\d+');

String _prettyLocation(String raw) {
  final m = RegExp(r'([+-]\d{1,2}\.\d+)([+-]\d{1,3}\.\d+)').firstMatch(raw);
  if (m == null) return raw;
  return '${double.parse(m[1]!).toStringAsFixed(6)}, '
      '${double.parse(m[2]!).toStringAsFixed(6)}';
}

/// udta veya meta kutusunun içeriğinden okunabilir kayıtlar çıkarır.
List<MetaItem> _parseTextBoxes(Uint8List p, {required bool isMeta}) {
  final items = <MetaItem>[];
  final bd = ByteData.sublistView(p);

  List<(String, int, int)> kids(int start, int end) {
    final out = <(String, int, int)>[];
    var pos = start;
    while (pos + 8 <= end) {
      final size = bd.getUint32(pos);
      if (size < 8 || pos + size > end) break;
      out.add((latin1.decode(p.sublist(pos + 4, pos + 8)), pos + 8, pos + size));
      pos += size;
    }
    return out;
  }

  if (isMeta) {
    // QuickTime 'meta' tam kutu başlığı içermez, ISO 'meta' içerir (4 bayt).
    var list = kids(0, p.length);
    if (list.isEmpty || list.first.$1 != 'hdlr') {
      list = p.length > 4 ? kids(4, p.length) : const [];
    }
    final keys = <String>[];
    for (final (type, s, e) in list) {
      if (type == 'keys' && e - s >= 8) {
        var pos = s + 8;
        while (pos + 8 <= e) {
          final size = bd.getUint32(pos);
          if (size < 8 || pos + size > e) break;
          keys.add(utf8.decode(p.sublist(pos + 8, pos + size),
              allowMalformed: true));
          pos += size;
        }
      }
    }
    for (final (type, s, e) in list) {
      if (type != 'ilst') continue;
      for (final (itemType, is_, ie) in kids(s, e)) {
        final idx = ByteData.sublistView(
                Uint8List.fromList(latin1.encode(itemType)))
            .getUint32(0);
        final name = (idx >= 1 && idx <= keys.length)
            ? keys[idx - 1]
            : itemType;
        for (final (dt, ds, de) in kids(is_, ie)) {
          if (dt != 'data' || de - ds < 8) continue;
          final valueType = bd.getUint32(ds) & 0xFFFFFF;
          if (valueType != 1) continue; // sadece UTF-8 metin
          final value = utf8.decode(p.sublist(ds + 8, de), allowMalformed: true);
          final label = _labelForKey(name);
          items.add(MetaItem(
            label,
            shorten(label.startsWith('Konum') ? _prettyLocation(value) : value),
            sensitive: _isSensitive(label),
          ));
        }
      }
    }
  } else {
    for (final (type, s, e) in kids(0, p.length)) {
      if (type == 'meta') {
        items.addAll(_parseTextBoxes(p.sublist(s, e), isMeta: true));
        continue;
      }
      if (type == 'loci') {
        final loc = _parseLoci(p, s, e);
        if (loc != null) {
          items.add(MetaItem('Konum (GPS)', loc, sensitive: true));
          continue;
        }
      }
      if (!type.startsWith('©')) {
        items.add(MetaItem('Üretici verisi ($type)', formatBytes(e - s)));
        continue;
      }
      if (e - s < 4) continue;
      final len = bd.getUint16(s);
      final strEnd = (s + 4 + len) <= e ? s + 4 + len : e;
      final value = utf8.decode(p.sublist(s + 4, strEnd), allowMalformed: true);
      final label = _udtaLabels[type] ?? 'Etiket: $type';
      items.add(MetaItem(
        label,
        shorten(label.startsWith('Konum') ? _prettyLocation(value) : value),
        sensitive: _isSensitive(label),
      ));
    }
  }

  // Tanınmayan yerlerde duran konum bilgisini de yakala.
  if (!items.any((i) => i.label.startsWith('Konum'))) {
    final m = _iso6709.firstMatch(latin1.decode(p, allowInvalid: true));
    if (m != null) {
      items.insert(0,
          MetaItem('Konum (GPS)', _prettyLocation(m[0]!), sensitive: true));
    }
  }
  return items;
}

/// 3GPP 'loci' kutusu: sürüm/bayrak, dil, ad, rol, boylam, enlem (16.16).
String? _parseLoci(Uint8List p, int s, int e) {
  var pos = s + 6;
  final nameEnd = p.indexOf(0, pos);
  if (nameEnd < 0 || nameEnd + 1 + 8 > e) return null;
  pos = nameEnd + 2; // ad + rol
  final bd = ByteData.sublistView(p);
  final lon = bd.getInt32(pos) / 65536;
  final lat = bd.getInt32(pos + 4) / 65536;
  if (lat == 0 && lon == 0) return null;
  return '${lat.toStringAsFixed(6)}, ${lon.toStringAsFixed(6)}';
}

final _epoch1904 = DateTime.utc(1904);

/// mvhd / tkhd / mdhd içindeki oluşturma ve değiştirme zamanlarının konumu.
Future<(int offset, int width)> _timesOf(RandomAccess a, _Box box) async {
  final version = (await a.read(box.payloadStart, 1))[0];
  return (box.payloadStart + 4, version == 1 ? 8 : 4);
}

const _maxTextBox = 2 * 1024 * 1024;

class Mp4Visitor {
  Mp4Visitor(this.access, {required this.clean});
  final RandomAccess access;
  final bool clean;
  final items = <MetaItem>[];

  /// Son kutudan sonra gelen artık verinin başlangıcı (yoksa null).
  int? trailingStart;

  Future<void> _neutralize(_Box box) async {
    // Kutunun boyutu değişmez; türü 'free' yapılıp içi sıfırlanır.
    // Böylece video verisinin konumları (stco/co64) bozulmaz.
    await access.write(box.start + 4, latin1.encode('free'));
    const chunk = 64 * 1024;
    final zeros = Uint8List(chunk);
    for (var p = box.payloadStart; p < box.end; p += chunk) {
      final n = (box.end - p) < chunk ? box.end - p : chunk;
      await access.write(p, n == chunk ? zeros : Uint8List(n));
    }
  }

  Future<void> _readText(_Box box, {required bool isMeta}) async {
    if (box.payloadSize <= 0) return;
    if (box.payloadSize > _maxTextBox) {
      items.add(MetaItem('Büyük metadata kutusu (${box.type})',
          formatBytes(box.payloadSize)));
      return;
    }
    final p = await access.read(box.payloadStart, box.payloadSize);
    items.addAll(_parseTextBoxes(p, isMeta: isMeta));
  }

  Future<void> _timeBox(_Box box, {bool report = false}) async {
    if (box.payloadSize < 4 + 16) return;
    final (offset, width) = await _timesOf(access, box);
    if (report) {
      final raw = await access.read(offset, width);
      final bd = ByteData.sublistView(raw);
      final secs = width == 8 ? bd.getUint64(0) : bd.getUint32(0);
      if (secs > 0) {
        final dt = _epoch1904.add(Duration(seconds: secs));
        items.add(MetaItem('Oluşturma tarihi',
            '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')} '
            '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')} (UTC)'));
      }
    }
    if (clean) await access.write(offset, Uint8List(width * 2));
  }

  Future<void> _container(_Box parent, int depth) async {
    for (final box in await _children(access, parent.payloadStart, parent.end)) {
      switch (box.type) {
        case 'mvhd':
          await _timeBox(box, report: true);
        case 'tkhd' || 'mdhd':
          await _timeBox(box);
        case 'trak' || 'mdia':
          if (depth < 4) await _container(box, depth + 1);
        case 'udta' || 'meta':
          await _readText(box, isMeta: box.type == 'meta');
          if (clean) await _neutralize(box);
      }
    }
  }

  Future<void> run() async {
    final top = await _children(access, 0, access.length);
    if (top.isEmpty ||
        !const {'ftyp', 'moov', 'mdat', 'wide', 'free', 'skip'}
            .contains(top.first.type)) {
      throw const FormatException('Geçerli bir MP4/MOV değil');
    }
    for (final box in top) {
      switch (box.type) {
        case 'moov':
          await _container(box, 0);
        case 'meta' || 'udta':
          await _readText(box, isMeta: box.type == 'meta');
          if (clean) await _neutralize(box);
        case 'uuid':
          // Genellikle XMP (Adobe, Sony vb.) veya üretici verisi.
          items.add(MetaItem('UUID kutusu (XMP / üretici verisi)',
              formatBytes(box.payloadSize)));
          if (clean) await _neutralize(box);
      }
    }
    final last = top.last;
    if (last.end < access.length) {
      trailingStart = last.end;
      items.add(MetaItem('Dosya sonunda ek veri',
          formatBytes(access.length - last.end)));
    }
  }
}

Future<List<MetaItem>> inspectMp4(RandomAccess a) async {
  final v = Mp4Visitor(a, clean: false);
  await v.run();
  return v.items;
}

/// [a] üzerinde yerinde temizlik yapar. Dosya sonunda kutu dışı veri varsa
/// kesilmesi gereken konumu döndürür.
Future<int?> cleanMp4InPlace(RandomAccess a) async {
  final v = Mp4Visitor(a, clean: true);
  await v.run();
  return v.trailingStart;
}
