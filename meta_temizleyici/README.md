# Meta Temizleyici

Fotoğraf ve videolardaki gizli bilgileri (metadata) silen, içinde Instagram Reels indirici de olan bir Android uygulaması. Flutter ile yazıldı.

## Özellikler

### 1. Metadata temizleme

- Fotoğraf veya video seçersin. Uygulama önce dosyada **neler bulduğunu** listeler. Konum, seri numarası gibi hassas bilgiler kırmızıyla işaretlenir.
- **Temizle** dersin. Temiz kopya `Meta Temizleyici` albümüne kaydedilir. Orijinal dosyaya dokunulmaz.
- Galeriden veya WhatsApp gibi başka bir uygulamadan **Paylaş → Meta Temizleyici** ile de dosya gönderebilirsin.
- Görüntü ve ses/video verisi **yeniden sıkıştırılmaz**. Kalite kaybı olmaz. Testlerde pikseller ve video kareleri birebir aynı çıkıyor.

| Biçim | Silinenler | Korunanlar |
|---|---|---|
| JPEG | EXIF (GPS, cihaz, tarih, seri no, gömülü küçük resim), XMP, IPTC, yorumlar, üreticiye özel APP blokları, dosya sonundaki ek veri (hareketli fotoğraf vb.) | Renk profili (ICC), isteğe bağlı olarak yalnızca yönlendirme etiketi (fotoğraf yan dönmesin diye) |
| PNG | tEXt / zTXt / iTXt (yazar, yapay zekâ prompt'u vb.), eXIf, tIME, bilinmeyen ek parçalar | Renk ve görüntü için gereken parçalar |
| WebP | EXIF, XMP | Görüntü, animasyon, renk profili |
| MP4 / MOV | Konum (`©xyz`, `loci`, Apple `ISO6709`), cihaz markası/modeli, yazılım, `udta`/`meta` kutuları, XMP `uuid` kutuları, oluşturma/değiştirme tarihleri, dosya sonundaki ek veri | Video ve ses akışları, döndürme bilgisi |

**Desteklenmeyen:** HEIC/AVIF. Kamera ayarlarında "Yüksek verimli fotoğraf" seçeneği kapatılırsa telefon JPEG çeker.

### 2. Instagram Reels indirici

- Bağlantıyı yapıştır, **İndir**'e bas. Ya da Instagram'da Reels'in altındaki **Paylaş → Meta Temizleyici**'yi seç; indirme kendiliğinden başlar.
- Video galeriye kaydedilir. İstersen indirilen videonun metadata'sı da temizlenir.
- Çoklu gönderilerde (carousel) tüm video ve fotoğraflar indirilir.
- Sadece **herkese açık** gönderiler indirilebilir. Giriş yapılmaz, şifre istenmez.

> ⚠️ Instagram'ın resmi bir indirme API'si yok. Uygulama tarayıcının yaptığı isteklerin aynısını yapıp sayfadaki video adresini okur. Sırasıyla üç yol dener: gönderi sayfası, GraphQL ve embed sayfası. Instagram sayfa yapısını ya da GraphQL sorgu kimliğini (`lib/core/instagram.dart` → `_docId`) değiştirirse indirici çalışmayı bırakabilir ve güncelleme gerekir. Çok sık istek atılırsa Instagram geçici olarak engelleyebilir.
>
> İndirdiğin içerik başkasına aitse telif hakkına ve Instagram kullanım koşullarına dikkat et. Kişisel kullanım için indir, izinsiz yeniden yayınlama.

## APK

- **GitHub Actions:** `meta_temizleyici/` altında değişiklik olan her push'ta `Build Meta Temizleyici APK` workflow'u çalışır. APK'yı şuradan indirebilirsin: Actions → ilgili çalıştırma → *Artifacts* → `meta-temizleyici-apk`.
- **Yerelde** (Flutter 3.50+, Android SDK, JDK 17):

```bash
cd meta_temizleyici
flutter pub get
flutter test
flutter build apk --release
```

Çıktı: `build/app/outputs/flutter-apk/app-release.apk`. Release sürümü debug anahtarıyla imzalanır, telefona doğrudan kurulabilir. Play Store'a yüklemek için kendi keystore'unu eklemen gerekir.

## Proje yapısı

```
lib/
  main.dart                     Alt menü (Temizle / Reels İndir), paylaşım yönlendirme
  core/                         Flutter'dan bağımsız, test edilen mantık
    media_cleaner.dart          Biçim tespiti (ilk baytlardan), dosya düzeyinde analiz/temizlik
    jpeg_cleaner.dart           JPEG segment ayrıştırıcı ve temizleyici
    png_cleaner.dart            PNG parça temizleyici
    webp_cleaner.dart           WebP (RIFF) temizleyici
    mp4_cleaner.dart            MP4/MOV kutu ayrıştırıcı, yerinde ve boyutu değiştirmeden temizlik
    tiff_exif.dart              EXIF okuyucu (GPS, cihaz, tarih...)
    instagram.dart              Reels adresini bulma ve indirme
  services/                     Denetleyiciler, galeri, paylaşım kanalı
  screens/                      Arayüz
android/.../MainActivity.kt     "Paylaş" ile gelen bağlantı ve dosyaları alır
test/                           Birim testleri ve örnek dosyalar (tool/make_fixtures.py ile üretilir)
```

### MP4 neden yerinde temizleniyor?

Videolarda `moov` kutusu çoğu zaman video verisinden önce gelir ve veri konumlarını (`stco`/`co64`) mutlak ofset olarak tutar. Bir kutuyu silmek bu ofsetleri kaydırır. Bu yüzden metadata kutuları silinmez. Türleri `free` yapılır ve içleri sıfırlanır. Dosya boyutu ve tüm ofsetler aynı kalır, büyük videolar da belleğe alınmadan işlenir.
