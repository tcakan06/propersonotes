/// Bir dosyada bulunan tek bir metadata kaydı.
class MetaItem {
  const MetaItem(this.label, this.value, {this.sensitive = false});

  /// Kullanıcıya gösterilen ad ("Konum (GPS)", "Kamera modeli" ...).
  final String label;

  /// Okunabilir değer.
  final String value;

  /// Konum, seri numarası gibi kişiyi doğrudan ele verebilecek bilgiler.
  final bool sensitive;

  @override
  String toString() => '$label: $value';
}

String shorten(String s, [int max = 90]) {
  final clean = s.replaceAll(RegExp(r'[\x00-\x08\x0B-\x1F]'), '').trim();
  return clean.length <= max ? clean : '${clean.substring(0, max)}…';
}

String formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  if (bytes < 1024 * 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
  return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
}
