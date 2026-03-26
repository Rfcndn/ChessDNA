# Satranç Analiz ve Karşılaştırma Arenası

Bu uygulama, satranç oyuncularının oyun stillerini ve taş kullanma becerilerini derinlemesine analiz eden ve karşılaştıran gelişmiş bir mobil uygulamadır.

## 🎯 Ne İşe Yarar?
Lichess üzerindeki kullanıcıların oyun verilerini (analiz edilmiş oyunlar) çekerek, yapay zeka destekli bir "Güç Haritası" oluşturur. Bu sayede bir oyuncunun hangi taşları (Vezir, At, Fil vb.) ne kadar etkili kullandığını, hangi açılışlarda daha başarılı olduğunu ve oyun sonlarındaki performansını matematiksel verilerle ortaya koyar.

## ✨ Temel Özellikler

### 📊 İnteraktif Radar Grafiği
Oyuncuların taş bazlı güçlerini görselleştiren dinamik bir radar grafiği sunar.
- **Mutlak (Absolute) Mod:** Oyuncunun ham gücünü gösterir.
- **Oransal (Relative) Mod:** Oyuncunun kendi standartlarına göre hangi taşta uzmanlaştığını gösterir.
- **Etkileşimli İpuçları:** Grafiğe dokunarak hassas puanları görebilirsiniz.

### ⚔️ Gladyatör ve Kurban Analizi (En'ler)
Sıradan istatistiklerin ötesine geçerek oyun karakteristiğini analiz eder:
- **Gladyatör**: En çok taş yiyen ve rakibi domine eden taşınız.
- **Kurban**: En sık feda edilen veya kaybedilen taşınız.
- **Maratoncu**: En çok hamle yapan ve oyunda en aktif olan taşınız.

### 🤖 Akıllı Veri İşleme
- **Stokfish Analizi**: Oyunlardaki "Hata Payı" (ACPL) verilerini işleyerek oyuncunun kesinliğini ölçer.
- **Oyun Sonu Algoritması**: Oyun sonuna (Endgame) kalan taşların performansını ayrı olarak değerlendirir.

### ⚡ Kullanıcı Deneyimi
- **Neon Dark Mod**: Satranç tutkunları için özel olarak tasarlanmış, göz yormayan modern ve şık arayüz.
- **Arka Planda Analiz**: Siz uygulamayı kullanırken (geçmişe bakarken veya grafik incelerken) yeni analizler arka planda sessizce yüklenir.
- **Geçmiş ve Favoriler**: Sık incelediğiniz rakipleri favorilere ekleyebilir veya geçmiş analizlerinize internet yokken bile erişebilirsiniz.

## 🚀 Teknolojiler
- **Flutter & Dart**: Yüksek performanslı çapraz platform mimarisi.
- **Lichess API**: Gerçek zamanlı oyun verisi entegrasyonu.
- **fl_chart**: Gelişmiş veri görselleştirme kütüphanesi.
- **Özel Hesaplama Motoru**: ACPL ve Eval değerlerini puana dönüştüren özelleştirilmiş Dart algoritması.
