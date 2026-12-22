# ChessDNA – Google Play yayın rehberi

Son denetim: 10 Aralık 2026, sürüm `1.0.0+1`, paket adı `com.chessdna.app`.

## 1. Depoda hazır olanlar

| Konu | Durum |
| --- | --- |
| Kod kalitesi | `flutter analyze` temiz, 128 test geçiyor (mantık, ağ katmanı, ana ekranlar ve paylaşım kartı) |
| Sürüm paketi | `flutter build appbundle --release` → `build/app/outputs/bundle/release/app-release.aab` (63 MB; kullanıcıya inen boyut cihaz başına yaklaşık 12 MB) |
| İmza | Yükleme anahtarı `android/app/upload-keystore.jks`, sertifika 2054'e kadar geçerli |
| Play teknik şartları | Hedef API 36, en düşük API 24, yerel kütüphaneler 16 KB sayfa hizalı |
| İzinler | Yalnızca `INTERNET` ve `ACCESS_NETWORK_STATE`; bulut yedeği ve cihazlar arası aktarım kapalı (veriler cihazda kalır) |
| Simge | Uyarlanabilir (adaptive) simge; yeniden üretmek için `dart run flutter_launcher_icons` |
| Mağaza metinleri | `fastlane/metadata/android/{tr-TR,en-US}/` (başlık, kısa ve tam açıklama, sürüm notu) |
| Mağaza görselleri | Aynı klasörde `images/icon.png` (512×512), `images/featureGraphic.png` (1024×500) ve `images/phoneScreenshots/` altında Türkçe ve İngilizce 5'er ekran görüntüsü (1080×1920) |
| Gizlilik politikası | `docs/privacy-policy.md` (GitHub Pages açılınca yayında olur) |
| Lisans | GPL v3; uygulamanın Hakkında sayfasında kaynak kod ve lisans bağlantıları var |

## 2. Senin yapman gerekenler (sırayla)

### 2.1 Anahtarı yedekle
`android/app/upload-keystore.jks` ve `android/key.properties` dosyalarını depo
dışında iki ayrı yere (ör. parola yöneticisi ve harici disk) kopyala. Bu
dosyalar git'e girmiyor; kaybedersen güncelleme yüklemek için Google'dan
anahtar sıfırlama istemen gerekir.

### 2.2 Depoyu herkese aç ve GitHub Pages'i etkinleştir
GPL gereği kaynak kodun erişilebilir olması, Play'in de çalışan bir gizlilik
politikası adresi görmesi gerekiyor.

1. GitHub → Rfcndn/ChessDNA → Settings → General → Change visibility → Public
2. Settings → Pages → Source: "Deploy from a branch", Branch: `main`, klasör: `/docs`
3. Birkaç dakika sonra şu adresin açıldığını doğrula:
   <https://rfcndn.github.io/ChessDNA/privacy-policy>

### 2.3 İletişim e-postası
`chessdnaofficial@gmail.com` adresinin gerçekten sana ait ve okunan bir kutu
olduğundan emin ol; mağaza kaydında, gizlilik politikasında ve uygulamada bu
adres geçiyor.

### 2.4 Gerçek telefonda sürüm derlemesini dene
```sh
flutter build apk --release
flutter install --release
```
Kontrol et: Lichess ve Chess.com hesabı ekleme, Stil DNA, Taş DNA, oyun
incelemede canlı analiz (Stockfish) ve tahtada hamle yaparak varyant deneme,
Stil sekmesinde "Stil kartımı paylaş" (kartın görsel olarak paylaşılması), Hakkında sayfasındaki bağlantılar, internet yokken açılış.
Stockfish telefon işlemcisinde (arm64) yalnızca gerçek cihazda denenebilir;
emülatör testleri bunu kapsamıyor.

### 2.5 Ekran görüntüleri
Hazır: `fastlane/metadata/android/tr-TR/images/phoneScreenshots/` ve
`en-US/...` klasörlerinde beşer görüntü var (Stil DNA, paylaşım kartı, taş
radarı, canlı analizli inceleme, ana ekran). Play en az 2, en fazla 8 ister.

Yüklemeden önce bak: görüntülerde kendi kullanıcı adların ve puanların,
`4_review` ile `5_home` görüntülerinde ayrıca son rakibinin herkese açık
kullanıcı adı görünüyor. İstemezsen bu ikisini yükleme ya da başka bir
oyunla yeniden çek.

### 2.6 Play Console'da uygulamayı oluştur
1. "Uygulama oluştur": ad `ChessDNA`, varsayılan dil Türkçe, tür **Uygulama**
   veya **Oyun** (aşağıdaki nota bak), **Ücretsiz**.
2. **Mağaza girişi**: metinleri `fastlane/metadata/android/tr-TR/` içinden
   kopyala, sonra "Çeviri ekle → İngilizce (ABD)" ile `en-US` metinlerini gir.
   Simge, öne çıkan görsel ve ekran görüntülerini yükle.
3. **Kategori**: Oyun → Tahta. Google "oyun değil" diye itiraz ederse
   Uygulama → Eğlence veya Araçlar.
4. **İletişim bilgileri**: e-posta `chessdnaofficial@gmail.com`,
   web sitesi `https://rfcndn.github.io/ChessDNA/`.

### 2.7 "Uygulama içeriği" beyanları
| Form | Cevap |
| --- | --- |
| Gizlilik politikası | `https://rfcndn.github.io/ChessDNA/privacy-policy` |
| Reklamlar | Reklam içermiyor |
| Uygulama erişimi | Tüm işlevler özel erişim olmadan kullanılabilir (giriş yok). İncelemeciye not: "Herhangi bir herkese açık Lichess kullanıcı adı girilebilir." |
| İçerik derecelendirmesi | Şiddet, kumar, konum, kullanıcılar arası içerik paylaşımı yok → Herkes / PEGI 3 |
| Hedef kitle | 13 yaş ve üzeri (çocuklara yönelik değil) |
| Veri güvenliği | "Veri toplanmıyor / paylaşılmıyor". Aktarım sırasında şifreleme: Evet (yalnızca HTTPS) |
| Reklam kimliği | Kullanılmıyor |
| Devlet uygulaması, finans, sağlık, haber | Hayır |

Veri güvenliği notu: uygulama, girilen kullanıcı adını yalnızca herkese açık
veriyi çekmek için doğrudan Lichess / Chess.com'a gönderir; geliştiriciye
hiçbir veri gitmez. Bu yüzden "toplanmıyor" cevabı savunulabilir. En temkinli
yolu seçmek istersen "Kişisel bilgiler → Kullanıcı kimlikleri"ni "uygulama
işlevselliği için, isteğe bağlı, geçici işlenir" olarak beyan edebilirsin.

### 2.8 Test ve yayın
1. **Dahili test**: Test → Dahili test → yeni sürüm → `app-release.aab` yükle.
   İlk yüklemede **Play Uygulama İmzalama**'yı kabul et (Google dağıtım
   anahtarını tutar, senin keystore'un yükleme anahtarı olur). Kendini test
   kullanıcısı olarak ekle, Play üzerinden kurup dene.
2. **Kapalı test (hesabına göre zorunlu olabilir)**: 13 Kasım 2023'ten sonra
   açılmış *kişisel* geliştirici hesaplarında üretime çıkmadan önce en az
   12 test kullanıcısının 14 gün kesintisiz kapalı teste katılmış olması
   gerekir. Play Console ana sayfasında "Üretim erişimi için başvur" adımı
   görünüyorsa bu kural sana uygulanıyor demektir. Hesabın daha eskiyse veya
   kurumsalsa bu adımı atlayabilirsin.
3. **Üretim**: Üretim → yeni sürüm → aynı paketi "sürümü yükselt" ile taşı,
   ülkeleri seç, incelemeye gönder. İlk inceleme genellikle birkaç gün sürer.

## 3. Sonraki sürümler
1. `pubspec.yaml` içinde `version:` satırını artır (ör. `1.0.1+2`); `+`
   sonrasındaki sayı her yüklemede en az 1 artmalı.
2. `flutter analyze && flutter test`
3. `flutter build appbundle --release`
4. `fastlane/metadata/android/*/changelogs/<sürüm kodu>.txt` dosyasına sürüm
   notunu yaz, Play Console'da yeni sürüme yapıştır.

## 4. Bilinmesi gerekenler
- Paket adı `com.chessdna.app` ilk yüklemeden sonra **değiştirilemez**.
- Uygulama dikey kullanıma kilitli; ekran görüntülerini dikey çek.
- Stil parametreleri klasik büyükusta oyunlarına göre ölçeklendiği için
  hızlı tempolu çevrimiçi oyuncularda bazı değerler (vezir aktivitesi, açılış
  çeşitliliği) uçlara yığılıyor. Hızlı tempolu bir büyükusta profil seti
  eklenene kadar bu bilinen bir sınırlama.
- Mağaza başlığı 30 karakter sınırında (`ChessDNA: Satranç Stil Analizi`).
  Sade olsun istersen yalnızca `ChessDNA` da yazabilirsin.
- Açıklamalarda Lichess ve Chess.com adları yalnızca tanımlayıcı olarak
  geçiyor ve "bağlantılı değildir" notu var; simge ve ekran görüntülerinde bu
  markaların logolarını öne çıkarma.
- İleride kapalı kaynak reklam SDK'sı eklemek GPL ile çelişebilir.
