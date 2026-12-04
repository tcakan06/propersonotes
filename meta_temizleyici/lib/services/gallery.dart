import 'package:gal/gal.dart';

const albumName = 'Meta Temizleyici';

/// Dosyayı telefonun galerisine "Meta Temizleyici" albümüne kaydeder.
Future<void> saveToGallery(String path, {required bool isVideo}) async {
  if (!await Gal.hasPermission(toAlbum: true)) {
    final ok = await Gal.requestPermission(toAlbum: true);
    if (!ok) throw const GalleryException('Galeri izni verilmedi.');
  }
  try {
    if (isVideo) {
      await Gal.putVideo(path, album: albumName);
    } else {
      await Gal.putImage(path, album: albumName);
    }
  } on GalException catch (e) {
    throw GalleryException(switch (e.type) {
      GalExceptionType.permissionDenied => 'Galeri izni verilmedi.',
      GalExceptionType.notEnoughSpace => 'Telefonda yeterli boş alan yok.',
      GalExceptionType.notSupportedFormat =>
        'Bu dosya biçimi galeri tarafından desteklenmiyor.',
      _ => 'Galeriye kaydedilemedi.',
    });
  }
}

class GalleryException implements Exception {
  const GalleryException(this.message);
  final String message;
  @override
  String toString() => message;
}
