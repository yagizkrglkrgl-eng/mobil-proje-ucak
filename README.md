# 3D Uçuş Simülatörü + ESP32-S3 Kablosuz Uçuş Kontrolcüsü (Flutter + iPhone 11)

Mobil Uygulamalar dersi final projesi için geliştirilen **%100 saf Flutter/Dart 3D uçuş simülasyonu** ve **ESP32-S3 + ADXL345 (GY-291) + Gaz Butonu** Wi-Fi WebSocket haberleşme sistemi.

---

## Klasör Yapısı

```text
D:\MOBIL PROJE UCAK\
├── flight_sim_app\                              # %100 Saf Flutter/Dart 3D mobil uygulama
│   ├── lib\
│   │   ├── engine\                              # 3D projeksiyon, şehir haritası, uçuş fiziği, CustomPainter renderer
│   │   ├── models\                              # Telemetri ve uçuş durum modelleri
│   │   ├── services\                            # ESP32 Wi-Fi WebSocket istemcisi (çift yönlü)
│   │   ├── screens\                             # Bağlantı/Ana Menü ekranı ve 3D Uçuş ekranı
│   │   └── widgets\                             # Yapay Ufuk, Mini Radar, Canlı Telemetri Çubuğu
│   ├── ios\Runner\Info.plist                    # iPhone 11 yerel ağ (ws://) izinleri hazır
│   └── test\                                    # Fizik, çarpışma ve protokol birim testleri
├── esp32_firmware\
│   └── esp32_flight_controller\
│       └── esp32_flight_controller.ino          # ESP32-S3 + ADXL345 + Gaz Butonu Arduino kodu
├── tools\
│   └── mock_esp32_server.py                     # Devre olmadan PC'de gerçek WebSocket testi
└── .github\workflows\ios-build.yml              # Mac olmadan ücretsiz iPhone .ipa derleyici
```

---

## 1. Donanım Bağlantı Şeması (ESP32-S3 + ADXL345 GY-291 + 1 Buton)

### ADXL345 (GY-291) — I2C Bağlantısı
| ADXL345 (GY-291) Pini | ESP32-S3 Pini | Not |
| :--- | :--- | :--- |
| **VCC** | **3.3V** | 5V vermeyin, 3.3V güvenli seviyedir |
| **GND** | **GND** | Ortak toprak |
| **SDA** | **GPIO 8** | Kodun başından değiştirilebilir |
| **SCL** | **GPIO 9** | Kodun başından değiştirilebilir |
| **CS** | **3.3V** | **ÖNEMLİ:** I2C modunu aktif tutar |
| **SDO** | **GND** | I2C adresini `0x53` sabitler |

### Gaz Butonu (1 Adet Push Button)
| Buton Bacağı | ESP32-S3 Pini | Not |
| :--- | :--- | :--- |
| **1. Bacak** | **GPIO 4** | Dahili `INPUT_PULLUP` aktif (harici direnç gerekmez) |
| **2. Bacak** | **GND** | Basıldığında `LOW` → `g: 1` (Gaz açık) |

---

## 2. ESP32-S3 Kodunu Arduino IDE ile Yükleme

1. Arduino IDE'yi açın.
2. **ESP32 Kart Paketi** yüklü değilse:
   - `Dosya → Tercihler → Ek Kart Yöneticisi URL'leri` alanına ekleyin:
     `https://espressif.github.io/arduino-esp32/package_esp32_index.json`
   - `Araçlar → Kart → Kart Yöneticisi` üzerinden **esp32 (by Espressif Systems)** paketini yükleyin.
3. **Gerekli Tek Kütüphaneyi Yükleyin:**
   - `Taslak → Include Library → Manage Libraries` açın.
   - **`WebSockets` (by Markus Sattler)** kütüphanesini arayıp kurun. *(ADXL345 doğrudan yerleşik `Wire.h` ile sürüldüğü için başka kütüphane gerekmez!)*
4. `esp32_firmware/esp32_flight_controller/esp32_flight_controller.ino` dosyasını açın.
5. `Araçlar → Kart` menüsünden ESP32-S3 kartınızı (örn. **ESP32S3 Dev Module**) ve COM portunu seçin.
   - *Not:* Serial Monitor çıktısı görmek için `Araçlar → USB CDC On Boot → Enabled` seçeneğini açabilirsiniz.
6. **Yükle (Upload)** butonuna basın ve Serial Monitor'ü (`115200 baud`) açın.
7. Ekranda şunu göreceksiniz:
   - `[ADXL345] Sensor bulundu! I2C Adresi: 0x53`
   - `Ag Adi (SSID): FlightESP32`, `Sifre: 12345678`, `WebSocket URL: ws://192.168.4.1:81`

---

## 3. Bilgisayarda (Windows 11) Hızlı Test

### A) Uygulamayı Tarayıcıda (Chrome/Edge) Çalıştırma
PowerShell veya CMD açın:
```powershell
cd "D:\MOBIL PROJE UCAK\flight_sim_app"
flutter run -d chrome
```
*(Uygulama içinde **Simülasyon / Dokunmatik-Klavye Modu** bulunduğu için ESP32 takılı olmadan da hemen uçabilirsiniz: `W/S` burun, `A/D` yatış, `SPACE` gaz, `R` yeniden başlat.)*

### B) ESP32-S3 Olmadan Gerçek WebSocket Testi
Yeni bir terminalde sahte ESP32-S3 sunucusunu başlatın:
```powershell
cd "D:\MOBIL PROJE UCAK\tools"
python mock_esp32_server.py
```
Flutter uygulamasında bağlantı adresini `ws://127.0.0.1:81` yapıp **Bağlan ve Uç** butonuna basın!

### C) Gerçek ESP32-S3 ile Windows'tan Test
1. Windows Wi-Fi listesinden **`FlightESP32`** ağına bağlanın (şifre: `12345678`).
2. Flutter uygulamasında varsayılan `ws://192.168.4.1:81` adresiyle **Bağlan ve Uç** butonuna basın.

---

## 4. Windows 11'den iPhone 11'e Yükleme (Mac Olmadan — Ücretsiz)

Windows'ta Xcode olmadığı için projeye hazır **GitHub Actions (macOS)** derleme hattı eklendi:

### Adım 1 — Projeyi GitHub'a Yükleyip `.ipa` Üretin
1. GitHub'da yeni bir repository oluşturun (örn. `mobil-proje-ucak`).
2. `D:\MOBIL PROJE UCAK` klasörünü bu repo'ya push edin:
   ```powershell
   cd "D:\MOBIL PROJE UCAK"
   git init
   git add .
   git commit -m "Initial commit: ESP32-S3 3D Flight Simulator"
   git branch -M main
   git remote add origin https://github.com/KULLANICI_ADINIZ/mobil-proje-ucak.git
   git push -u origin main
   ```
3. GitHub'da **Actions** sekmesine girin → **"Build iOS IPA (iPhone 11 / Sideloadly)"** işinin tamamlanmasını bekleyin (~4–6 dk).
4. İş bitince sayfanın altındaki **Artifacts** bölümünden **`UcakSim-iOS-IPA`** zip dosyasını indirip içindeki `UcakSim-iOS-Unsigned.ipa` dosyasını çıkarın.

### Adım 2 — Sideloadly ile iPhone 11'e Kurun
1. Windows 11'e **[Sideloadly](https://sideloadly.io/)** uygulamasını (ve Apple'ın resmi web sitesinden Microsoft Store **dışı** iTunes + iCloud sürümlerini) kurun.
2. iPhone 11'i Lightning kablosu ile bilgisayara bağlayın ve ekranda **"Bu Bilgisayara Güven"** deyin.
3. Sideloadly'yi açın:
   - `UcakSim-iOS-Unsigned.ipa` dosyasını sürükleyip bırakın.
   - Kendi ücretsiz **Apple ID** e-postanızı girin ve **Start**'a basın.
4. Kurulum bitince iPhone 11'de:
   - `Ayarlar → Genel → VPN ve Aygıt Yönetimi` → Apple ID'nize dokunup **Güven** deyin.
   - `Ayarlar → Gizlilik ve Güvenlik → Geliştirici Modu` seçeneğini aktif edin (cihaz yeniden başlar).
5. *Not:* Ücretsiz Apple ID ile uygulama **7 gün** geçerlidir; sunumdan önce Sideloadly'den tekrar Start'a basarak 10 saniyede yenileyebilirsiniz.

### Adım 3 — iPhone 11 ile ESP32-S3'e Bağlanıp Uçun!
1. ESP32-S3'e güç verin (USB powerbank veya bilgisayar USB'si).
2. iPhone 11'de `Ayarlar → Wi-Fi` → **`FlightESP32`** ağına bağlanın (şifre: `12345678`).
3. **Uçak Sim** uygulamasını açın → iOS **"Yerel Ağ Erişimi"** sorarsa **İzin Ver** deyin.
4. `ws://192.168.4.1:81` seçiliyken **ESP32'ye Bağlan ve Uç** butonuna basın!
5. Kartı rahat tutuş açınızda sabit tutarken ekrandaki **Kalibre Et** butonuna bir kez dokunun, gaz butonuna basın ve şehir binalarının arasında uçun!

---

## Haberleşme Protokolü Özeti (Sunum İçin)

* **Fiziksel Katman:** Wi-Fi 802.11 b/g/n (ESP32-S3 SoftAP: `192.168.4.1`)
* **Uygulama Katmanı:** WebSocket (TCP Port `81`, ~40 Hz çift yönlü JSON)
* **ESP32-S3 → iPhone 11 (40 Hz Telemetri):**
  ```json
  {"p": -8.45, "r": 14.20, "g": 1, "ax": 0.15, "ay": 0.24, "az": 0.96, "ok": 1}
  ```
  - `p`: Pitch açısı (derece, burun aşağı/yukarı)
  - `r`: Roll açısı (derece, sağa/sola yatış)
  - `g`: Gaz butonu (`1` = basılı, `0` = bırakıldı)
  - `ax, ay, az`: Ham ivmeölçer eksenleri (`g` birimi)
  - `ok`: ADXL345 sensör sağlık durumu (`1` = aktif)
* **iPhone 11 → ESP32-S3 (Komutlar & Geri Bildirim):**
  - `{"cmd":"cal"}` → ESP32-S3 mevcut açıyı sıfır noktası kabul eder
  - `{"cmd":"crash"}` → Binaya çarpınca ESP32-S3 üzerindeki LED uyarı verir
  - `{"cmd":"ping"}` → Gecikme (ms) ölçümü (`{"pong":1}`)
