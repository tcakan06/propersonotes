# Gül DM Asistanı

Instagram Business/Creator hesapları için Flutter ile yazılmış bir Android uygulaması. Gelen DM'lere ve mesaj isteklerine xAI Grok ile otomatik cevap verir.

- **Instagram:** Resmi *Instagram API with Instagram Login* (Messaging API) kullanılır. Şifreyle giriş yapılmaz, bu yüzden hesap kilitlenme riski yoktur.
- **Yapay zeka:** xAI Grok, `openai_dart` paketiyle kullanılır (`baseUrl: https://api.x.ai/v1`). Varsayılan model `grok-4.3`.
- **State management:** Riverpod 3.
- **Arka plan:** `flutter_foreground_task` ile kalıcı bildirimli bir foreground service. Ekran kapalıyken de çalışır.

## Özellikler

| Ekran | İçerik |
|---|---|
| Giriş | Instagram erişim token'ı, Grok API key. İkisi de doğrulanır ve şifreli olarak saklanır |
| Ana ekran | Çalıştır/Durdur butonu, durum, bugün onaylanan istek ve cevaplanan mesaj sayıları, son 10 log |
| Ayarlar | Model seçimi, 8–40 sn rastgele bekleme (ayarlanabilir), kontrol aralığı, günlük limitler, "Sadece mesaj istekleri" anahtarı, konuşma tonu, Telegram linki, "(otomatik yanıt)" notu |
| Loglar | Tüm işlemler; tarih/saat bilgisiyle, filtrelenebilir |

## Persona

`lib/services/persona.dart` dosyasındaki Gül şeffaf bir asistandır. Sıcak, samimi ve özgüvenli konuşur, Telegram kanalından doğal bir şekilde bahsedebilir. Ancak:

- Cinsel içerik üretmez.
- Biri ciddi olarak "bot musun?" diye sorarsa dürüst cevap verir.
- Karşıdaki kişinin reşit olmadığına dair bir işaret görürse tonunu nötr tutar.

## Kurulum

### 1. Instagram token'ı

1. Instagram hesabını **Profesyonel** (Business veya Creator) hesaba çevir.
2. [developers.facebook.com](https://developers.facebook.com) üzerinde bir uygulama oluştur ve **Instagram → API setup with Instagram login** ürününü ekle.
3. İzinler: `instagram_business_basic`, `instagram_business_manage_messages`.
4. "Generate access tokens" bölümünde hesabını ekle ve token üret. Token 60 gün geçerlidir; uygulama onu haftada bir otomatik yeniler.
5. Uygulama *Development* modundayken yalnızca uygulamaya rol olarak eklenmiş hesaplarla çalışır. Herkese açık kullanım için Meta **App Review** gerekir.

### 2. Grok API key

[console.x.ai](https://console.x.ai) üzerinden bir anahtar oluştur.

### 3. APK

- **GitHub Actions:** Her push'ta `Build APK` workflow'u çalışır. Actions → ilgili çalıştırma → *Artifacts* → `gul-dm-asistan-apk`.
- **Yerelde** (Flutter 3.50+, Android SDK, JDK 17):

```bash
flutter pub get
```

```bash
flutter build apk --release
```

Çıktı: `build/app/outputs/flutter-apk/app-release.apk`

> Release derlemesi şu an debug anahtarıyla imzalanır, telefona doğrudan yüklenebilir. Play Store'a yüklemek için kendi keystore'unu `android/app/build.gradle.kts` dosyasına eklemen gerekir.

## Nasıl çalışır

Her kontrol turunda (varsayılan 90 sn):

1. Son 20 konuşma ve her birinin son 5 mesajı alınır.
2. Son mesajı karşı taraf yazdıysa ve daha önce işlenmediyse ele alınır.
3. Takip etmediğin birinden gelen ilk konuşma **mesaj isteği** sayılır (aşağıdaki kısıtlara bak).
4. Günlük limitler ve "sadece istekler" ayarı kontrol edilir.
5. Grok son mesajlara bakarak bir cevap üretir.
6. 8–40 sn arası rastgele beklenir, sonra cevap gönderilir. Mesaj isteklerinde bu cevap isteğin onaylanması anlamına gelir.

## ⚠️ Bilinen kısıtlar ve riskli kısımlar

Bunlar kodda yorum satırlarıyla da işaretlendi:

- **"İsteği onayla" uç noktası yok.** Resmi API'de bir mesaj isteğine cevap vermek konuşmayı kabul etmek demektir. "Onaylanan istek" sayacı bunu sayar.
- **İstek tespiti yaklaşıktır.** API, konuşmanın istek klasöründe olup olmadığını doğrudan söylemez. Bunun yerine `is_business_follow_user` alanı kullanılır (`bot_engine.dart`).
- **24 saat kuralı.** Kişinin son mesajından itibaren 24 saat içinde cevap verilebilir; daha eski mesajlar atlanır.
- **Hız sınırları.** Instagram rate limit hatası dönerse bot 20 dakika ara verir. Kontrol aralığını çok kısa tutma.
- **Pil optimizasyonu.** Xiaomi, Huawei, Oppo ve Samsung gibi üreticiler servisi kapatabilir. Uygulamanın pil ayarını *Kısıtlama yok* yap.
- **Meta politikaları.** Otomatik mesajlaşma Meta'nın [Platform Kuralları](https://developers.facebook.com/terms)'na tabidir. Spam ve yanıltıcı içerik hesabın ve uygulamanın kapatılmasına yol açar.

## Proje yapısı

```
lib/
  main.dart                 Uygulama girişi, tema, yönlendirme
  providers.dart            Riverpod provider'ları
  models/                   BotSettings, LogEntry, DailyStats
  services/
    instagram_api.dart      Resmi Instagram Messaging API istemcisi
    grok_client.dart        xAI Grok (OpenAI uyumlu) istemcisi
    persona.dart            Gül sistem prompt'u ve ton seviyeleri
    bot_engine.dart         Tek tur tarama/cevap mantığı
    bot_service.dart        Foreground service + TaskHandler
    storage.dart            SharedPreferencesAsync + şifreli depolama
  screens/                  Giriş, Ana ekran, Ayarlar, Loglar
test/core_test.dart         Birim testleri
```
