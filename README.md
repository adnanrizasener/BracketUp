# BracketUp

Okullar için ücretsiz turnuva yönetimi ve satranç eşleştirme uygulaması.

BracketUp ile arkadaşlar arası maçları, okul liglerini ve satranç turnuvalarını
kolayca oluşturup takip edebilirsiniz. Uygulama tamamen çevrimdışı çalışır:
hesap, sunucu veya internet bağlantısı gerekmez; tüm veriler cihazınızda
(web sürümünde tarayıcınızda) kalır.

- **Web sürümü:** https://adnanrizasener.github.io/BracketUp/
- **Android APK:** [BracketUp-v1.0.0.apk](https://github.com/adnanrizasener/BracketUp/releases/download/v1.0.0/BracketUp-v1.0.0.apk)
  ([tüm sürümler](https://github.com/adnanrizasener/BracketUp/releases))

## Özellikler

- **Oyunlar:** Futbol, basketbol, satranç ve kendi tanımladığınız özel oyunlar
- **Formatlar:** Lig, round robin, eleme, sezon takibi ve serbest oyun
- **Satranç İsviçre sistemi:** Puan gruplarına göre eşleştirme, renk dengesi,
  Elo veya kura ile başlangıç sırası, Buchholz ve Sonneborn-Berger
  eşitlik bozucuları
- **Doğru bay sistemi:** Tek sayıda oyuncu veya takımda bay'lar adil dağıtılır;
  aynı oyuncu listesi her zaman aynı fikstürü üretir
- **Otomatik puan durumu:** Sıralama, girilen maç sonuçlarından her seferinde
  yeniden hesaplanır
- **Çevrimdışı çalışma:** İnternet gerekmez
- **Yedekleme:** Ayarlar → Dışa/İçe Aktar ile turnuvaları JSON dosyası olarak
  yedekleyip geri yükleyebilirsiniz
- **Açık ve koyu tema**

## APK kurulumu (Android)

1. [BracketUp-v1.0.0.apk](https://github.com/adnanrizasener/BracketUp/releases/download/v1.0.0/BracketUp-v1.0.0.apk)
   dosyasını telefonunuza indirin.
2. İndirilen dosyaya dokunun.
3. "Bilinmeyen uygulamaları yükle" izni istenirse, dosyayı açtığınız
   uygulamaya (ör. tarayıcı veya Dosyalar) izin verin.
4. **Yükle**'ye dokunun ve kurulum bitince BracketUp'ı açın.

## Ekip

- Adnan Rıza Şener ([@adnanrizasener](https://github.com/adnanrizasener))
- Gökhan Demir ([@gokhandemirr](https://github.com/gokhandemirr))
- Berat Fatih Ekmekçi ([@yakupoguzekmekci](https://github.com/yakupoguzekmekci))

## Geliştiriciler için

Gereksinim: [Flutter](https://docs.flutter.dev/get-started/install) (stable
kanal). Android için Android SDK, web için Chrome gerekir.

```sh
flutter pub get                          # bağımlılıkları kur
flutter run                              # bağlı Android cihazda/emülatörde çalıştır
flutter run -d chrome --web-port 8080    # tarayıcıda çalıştır
flutter test                             # testleri çalıştır
```

Web'de veriler tarayıcının IndexedDB'sinde, adres (port dahil) bazında tutulur;
verilerinizi kaybetmemek için hep aynı portu kullanın.

Diğer komutlar:

```sh
flutter analyze                # lint kontrolü
dart format lib test           # kod biçimlendirme
flutter build apk --release    # Android APK
flutter build web              # web derlemesi
```

Mimari ve veri katmanı ayrıntıları için [`docs/`](docs/) klasörüne bakın.
`main` dalına yapılan her push, GitHub Actions ile test edilip web sürümü
olarak GitHub Pages'e yayınlanır.
