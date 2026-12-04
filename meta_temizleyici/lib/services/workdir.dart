import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Uygulamanın çalışma klasörü (önbellek). Sistem gerekirse temizler.
Future<Directory> workDir(String name) async {
  final base = await getTemporaryDirectory();
  final dir = Directory(p.join(base.path, name));
  if (!await dir.exists()) await dir.create(recursive: true);
  return dir;
}

/// Aynı adda dosya varsa sonuna sayı ekler.
String uniquePath(Directory dir, String fileName) {
  final base = p.basenameWithoutExtension(fileName);
  final ext = p.extension(fileName);
  var candidate = p.join(dir.path, fileName);
  var i = 1;
  while (File(candidate).existsSync()) {
    candidate = p.join(dir.path, '${base}_$i$ext');
    i++;
  }
  return candidate;
}
