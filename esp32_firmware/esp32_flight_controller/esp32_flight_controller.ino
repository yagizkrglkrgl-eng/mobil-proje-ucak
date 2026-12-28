/*
 * ESP32-S3 + ADXL345 (GY-291) + Gaz Butonu — Kablosuz Ucus Kontrolcusu
 * Mobil Uygulamalar Dersi Final Projesi
 *
 * Gerekli Harici Kutuphane (Arduino IDE Library Manager'dan sadece 1 tane):
 *   - "WebSockets" by Markus Sattler
 *
 * Donanim Baglantisi (I2C Modu):
 *   ADXL345 (GY-291)      ESP32-S3
 *   ----------------      --------
 *   VCC               ->  3.3V
 *   GND               ->  GND
 *   SDA               ->  GPIO 8   (asagidan degistirebilirsiniz)
 *   SCL               ->  GPIO 9   (asagidan degistirebilirsiniz)
 *   CS                ->  3.3V     (I2C modunu aktif etmek icin onemli!)
 *   SDO               ->  GND      (I2C adresini 0x53 sabitler)
 *
 *   Gaz Butonu            ESP32-S3
 *   ----------            --------
 *   1. Bacak          ->  GPIO 4   (dahili pull-up aktif, harici direnc gerekmez)
 *   2. Bacak          ->  GND
 *
 *   Ates Butonu           ESP32-S3
 *   -----------           --------
 *   1. Bacak          ->  GPIO 5   (dahili pull-up aktif, harici direnc gerekmez)
 *   2. Bacak          ->  GND
 *
 * Wi-Fi Baglantisi (Varsayilan Access Point Modu):
 *   Ag Adi (SSID) : FlightESP32
 *   Sifre         : 12345678
 *   WebSocket URL : ws://192.168.4.1:81
 */

#include <WiFi.h>
#include <Wire.h>
#include <WebSocketsServer.h>
#include <math.h>

// ===================== KULLANICI AYARLARI =====================
// true  = ESP32-S3 kendi Wi-Fi agini acar (sinifta / sunumda internet gerekmez)
// false = Mevcut bir Wi-Fi agina (ev modemi veya telefon hotspot'u) baglanir
#define USE_AP_MODE       true

const char* AP_SSID       = "FlightESP32";
const char* AP_PASS       = "12345678";

// USE_AP_MODE false yapilirsa kullanilir:
const char* STA_SSID      = "WIFI_ADINIZ";
const char* STA_PASS      = "WIFI_SIFRENIZ";

// Pin Tanimlari (ESP32-S3)
#define I2C_SDA_PIN       8
#define I2C_SCL_PIN       9
#define GAS_BUTTON_PIN    4
#define FIRE_BUTTON_PIN   5

// Veri Gonderme Hizi: 25 ms = 40 Hz (akici ucus kontrolu)
#define SEND_INTERVAL_MS  25
// Low-pass filtre katsayisi (0.10 = cok yumusak, 0.35 = daha hizli tepki)
#define FILTER_ALPHA      0.22f
// ==============================================================

// ADXL345 Register Adresleri
#define ADXL_ADDR_PRIMARY    0x53  // SDO -> GND
#define ADXL_ADDR_ALT        0x1D  // SDO -> 3.3V
#define ADXL_REG_DEVID       0x00  // Beklenen deger: 0xE5
#define ADXL_REG_BW_RATE     0x2C
#define ADXL_REG_POWER_CTL   0x2D
#define ADXL_REG_DATA_FORMAT 0x31
#define ADXL_REG_DATAX0      0x32

WebSocketsServer webSocket(81);

uint8_t adxlAddress = 0;
bool adxlReady = false;

// Filtrelenmis aci ve kalibrasyon offset degerleri
float filteredPitch = 0.0f;
float filteredRoll  = 0.0f;
float pitchOffset   = 0.0f;
float rollOffset    = 0.0f;
float lastAx = 0.0f, lastAy = 0.0f, lastAz = 1.0f;

// Buton debounce (Gaz + Ates)
int stableGasState = 0;
int lastRawGasState = 0;
unsigned long lastGasDebounceTime = 0;

int stableFireState = 0;
int lastRawFireState = 0;
unsigned long lastFireDebounceTime = 0;
int lastSentGasState = -1;
int lastSentFireState = -1;
const unsigned long DEBOUNCE_DELAY_MS = 12;

// Zamanlayicilar ve LED uyarisi (cift yonlu haberlesme)
unsigned long lastSendMs  = 0;
unsigned long lastLogMs   = 0;
unsigned long lastRetryMs = 0;
unsigned long crashLedUntilMs = 0;

// --------------------- LED YARDIMCILARI -----------------------
void setStatusLed(bool crashActive, bool fireActive, bool hasClients) {
#if defined(RGB_BUILTIN)
  if (crashActive) {
    neopixelWrite(RGB_BUILTIN, 90, 0, 0);        // Kaza: Kirmizi
  } else if (fireActive) {
    neopixelWrite(RGB_BUILTIN, 70, 50, 0);       // Ates: Sari/Turuncu
  } else if (hasClients) {
    neopixelWrite(RGB_BUILTIN, 0, 45, 15);       // Bagli: Yesil
  } else {
    neopixelWrite(RGB_BUILTIN, 0, 12, 45);       // Bekliyor: Mavi
  }
#elif defined(LED_BUILTIN)
  if (crashActive) {
    digitalWrite(LED_BUILTIN, (millis() / 80) % 2 ? HIGH : LOW);
  } else {
    digitalWrite(LED_BUILTIN, (hasClients || fireActive) ? HIGH : LOW);
  }
#else
  (void)crashActive;
  (void)fireActive;
  (void)hasClients;
#endif
}

// --------------------- ADXL345 I2C SURUCUSU -------------------
void adxlWriteRegister(uint8_t addr, uint8_t reg, uint8_t value) {
  Wire.beginTransmission(addr);
  Wire.write(reg);
  Wire.write(value);
  Wire.endTransmission();
}

uint8_t adxlReadRegister(uint8_t addr, uint8_t reg) {
  Wire.beginTransmission(addr);
  Wire.write(reg);
  if (Wire.endTransmission(false) != 0) {
    return 0;
  }
  Wire.requestFrom((int)addr, 1);
  if (Wire.available()) {
    return Wire.read();
  }
  return 0;
}

void scanI2CBus() {
  // Elektriksel hat testi (GY-291 uzerindeki dahili pull-up direncleri algilaniyor mu?)
  Wire.end();
  pinMode(I2C_SDA_PIN, INPUT_PULLDOWN);
  pinMode(I2C_SCL_PIN, INPUT_PULLDOWN);
  delay(2);
  int sdaPd = digitalRead(I2C_SDA_PIN);
  int sclPd = digitalRead(I2C_SCL_PIN);

  pinMode(I2C_SDA_PIN, INPUT_PULLUP);
  pinMode(I2C_SCL_PIN, INPUT_PULLUP);
  delay(2);
  int sdaPu = digitalRead(I2C_SDA_PIN);
  int sclPu = digitalRead(I2C_SCL_PIN);

  Wire.begin(I2C_SDA_PIN, I2C_SCL_PIN);
  Wire.setClock(100000);
  delay(5);

  Serial.printf("[HAT TEST GPIO%d/%d] PullDown(SDA=%d,SCL=%d) PullUp(SDA=%d,SCL=%d)\n",
                I2C_SDA_PIN, I2C_SCL_PIN, sdaPd, sclPd, sdaPu, sclPu);

  int found = 0;
  Serial.print("[I2C TARAMA] ");
  for (uint8_t addr = 1; addr < 127; addr++) {
    Wire.beginTransmission(addr);
    if (Wire.endTransmission() == 0) {
      uint8_t devId = adxlReadRegister(addr, ADXL_REG_DEVID);
      Serial.printf("0x%02X(DEVID=0x%02X) ", addr, devId);
      found++;
    }
  }
  if (found == 0) {
    Serial.println("Hicbir I2C cihazi bulunamadi!");
  } else {
    Serial.println();
  }
}

bool initADXL345(bool runBusScan = false) {
  uint8_t candidates[2] = { ADXL_ADDR_PRIMARY, ADXL_ADDR_ALT };
  for (int i = 0; i < 2; i++) {
    uint8_t devId = adxlReadRegister(candidates[i], ADXL_REG_DEVID);
    if (devId == 0xE5) {
      adxlAddress = candidates[i];
      // 100 Hz veri hizi
      adxlWriteRegister(adxlAddress, ADXL_REG_BW_RATE, 0x0A);
      // Full resolution, +/- 2g araligi (3.9 mg/LSB)
      adxlWriteRegister(adxlAddress, ADXL_REG_DATA_FORMAT, 0x08);
      // Olcum modunu ac (Measure bit = 1)
      adxlWriteRegister(adxlAddress, ADXL_REG_POWER_CTL, 0x08);
      Serial.printf("[ADXL345] Sensor bulundu! I2C Adresi: 0x%02X (DEVID=0xE5)\n", adxlAddress);
      return true;
    }
  }
  if (runBusScan) {
    Serial.println("[HATA] ADXL345 bulunamadi!");
    scanI2CBus();
  }
  return false;
}

bool readADXL345(float& ax, float& ay, float& az) {
  if (!adxlReady) return false;

  Wire.beginTransmission(adxlAddress);
  Wire.write(ADXL_REG_DATAX0);
  if (Wire.endTransmission(false) != 0) {
    return false;
  }

  uint8_t count = Wire.requestFrom((int)adxlAddress, 6);
  if (count != 6) {
    return false;
  }

  uint8_t x0 = Wire.read();
  uint8_t x1 = Wire.read();
  uint8_t y0 = Wire.read();
  uint8_t y1 = Wire.read();
  uint8_t z0 = Wire.read();
  uint8_t z1 = Wire.read();

  int16_t rawX = (int16_t)((x1 << 8) | x0);
  int16_t rawY = (int16_t)((y1 << 8) | y0);
  int16_t rawZ = (int16_t)((z1 << 8) | z0);

  // Full-res modda 1 LSB = 3.9 mg (0.0039 g)
  const float scale = 0.0039f;
  ax = rawX * scale;
  ay = rawY * scale;
  az = rawZ * scale;
  return true;
}

void updateSensorAndAngles() {
  float ax = 0.0f, ay = 0.0f, az = 1.0f;
  if (!readADXL345(ax, ay, az)) {
    return;
  }

  lastAx = ax;
  lastAy = ay;
  lastAz = az;

  // Yer cekimi vektorunden Pitch ve Roll acisi (derece)
  float rawRoll  = atan2f(ay, az) * 57.2957795f;
  float rawPitch = atan2f(-ax, sqrtf(ay * ay + az * az)) * 57.2957795f;

  // Kucuk titresimleri temizleyen Exponential Moving Average (Low-Pass) filtre
  filteredPitch = filteredPitch + FILTER_ALPHA * (rawPitch - filteredPitch);
  filteredRoll  = filteredRoll  + FILTER_ALPHA * (rawRoll  - filteredRoll);
}

void updateButtons() {
  // INPUT_PULLUP -> butona basilinca LOW (0) olur, 1 olarak doner
  unsigned long now = millis();

  int rawGas = (digitalRead(GAS_BUTTON_PIN) == LOW) ? 1 : 0;
  if (rawGas != lastRawGasState) {
    lastGasDebounceTime = now;
    lastRawGasState = rawGas;
  }
  if ((now - lastGasDebounceTime) >= DEBOUNCE_DELAY_MS) {
    stableGasState = rawGas;
  }

  int rawFire = (digitalRead(FIRE_BUTTON_PIN) == LOW) ? 1 : 0;
  if (rawFire != lastRawFireState) {
    lastFireDebounceTime = now;
    lastRawFireState = rawFire;
  }
  if ((now - lastFireDebounceTime) >= DEBOUNCE_DELAY_MS) {
    stableFireState = rawFire;
  }
}

// --------------------- WEBSOCKET OLAYLARI ---------------------
void onWebSocketEvent(uint8_t clientNum, WStype_t type, uint8_t* payload, size_t length) {
  switch (type) {
    case WStype_CONNECTED: {
      IPAddress ip = webSocket.remoteIP(clientNum);
      Serial.printf("[WS] Istemci #%u baglandi (%d.%d.%d.%d)\n", clientNum, ip[0], ip[1], ip[2], ip[3]);
      String welcome = "{\"event\":\"connected\",\"device\":\"ESP32-S3-ADXL345\"}";
      webSocket.sendTXT(clientNum, welcome);
      break;
    }

    case WStype_DISCONNECTED:
      Serial.printf("[WS] Istemci #%u ayrildi.\n", clientNum);
      break;

    case WStype_TEXT: {
      String msg = String((const char*)payload, length);
      if (msg.indexOf("crash") >= 0) {
        // Telefondan kaza bildirimi geldi -> LED'i 700ms kirmizi/yanip sonen uyariya al
        crashLedUntilMs = millis() + 700;
        Serial.println("[WS] Kaza geri bildirimi alindi -> LED uyarisi aktif!");
      } else if (msg.indexOf("cal") >= 0) {
        pitchOffset = filteredPitch;
        rollOffset  = filteredRoll;
        Serial.printf("[WS] Kalibrasyon sifirlandi (P_off=%.1f, R_off=%.1f)\n", pitchOffset, rollOffset);
        webSocket.sendTXT(clientNum, "{\"event\":\"calibrated\"}");
      } else if (msg.indexOf("ping") >= 0) {
        webSocket.sendTXT(clientNum, "{\"pong\":1}");
      }
      break;
    }

    default:
      break;
  }
}

// --------------------- KURULUM (SETUP) ------------------------
void setup() {
  Serial.begin(115200);
  delay(400);
  Serial.println("\n=== ESP32-S3 Ucus Kontrolcusu Baslatiliyor ===");

  pinMode(GAS_BUTTON_PIN, INPUT_PULLUP);
  pinMode(FIRE_BUTTON_PIN, INPUT_PULLUP);
#if defined(LED_BUILTIN) && !defined(RGB_BUILTIN)
  pinMode(LED_BUILTIN, OUTPUT);
#endif

  // I2C ve ADXL345 baslat (100 kHz: breadboard ve jumper kablolar icin en stabil hiz)
  Wire.begin(I2C_SDA_PIN, I2C_SCL_PIN);
  Wire.setClock(100000);
  delay(50);
  adxlReady = initADXL345(true);

  // Baslangicta kisa kalibrasyon (kart duz tutuluyorsa baslangic acisini al)
  if (adxlReady) {
    for (int i = 0; i < 25; i++) {
      updateSensorAndAngles();
      delay(8);
    }
    pitchOffset = filteredPitch;
    rollOffset  = filteredRoll;
    Serial.printf("[KALIBRASYON] Baslangic sifir noktasi: Pitch=%.1f, Roll=%.1f\n", pitchOffset, rollOffset);
  }

  // Wi-Fi baslat (uyku modunu kapat -> WebSocket her zaman <10ms hizli kalsin)
  WiFi.setSleep(false);
#if USE_AP_MODE
  WiFi.mode(WIFI_AP);
  WiFi.softAP(AP_SSID, AP_PASS);
  delay(150);
  IPAddress myIP = WiFi.softAPIP();
  Serial.println("[WIFI] Access Point (AP) Modu Aktif");
  Serial.printf("  Ag Adi (SSID) : %s\n", AP_SSID);
  Serial.printf("  Sifre         : %s\n", AP_PASS);
  Serial.printf("  WebSocket URL : ws://%s:81\n", myIP.toString().c_str());
#else
  WiFi.mode(WIFI_STA);
  WiFi.begin(STA_SSID, STA_PASS);
  Serial.printf("[WIFI] %s agina baglaniliyor", STA_SSID);
  while (WiFi.status() != WL_CONNECTED) {
    delay(300);
    Serial.print(".");
  }
  Serial.println("\n[WIFI] Baglandi!");
  Serial.printf("  WebSocket URL : ws://%s:81\n", WiFi.localIP().toString().c_str());
#endif

  // WebSocket Sunucusunu Baslat (Port 81)
  webSocket.begin();
  webSocket.onEvent(onWebSocketEvent);
  Serial.println("[WS] WebSocket sunucusu 81 portunda dinliyor...");
}

// --------------------- ANA DONGU (LOOP) -----------------------
void loop() {
  webSocket.loop();
  updateButtons();

  unsigned long now = millis();

  // Buton durumu degistigi AN (0 ms beklemeden) veya her 25 ms'de bir paket gonder
  bool buttonChanged = (stableGasState != lastSentGasState) || (stableFireState != lastSentFireState);
  if (buttonChanged || (now - lastSendMs >= SEND_INTERVAL_MS)) {
    lastSendMs = now;
    lastSentGasState = stableGasState;
    lastSentFireState = stableFireState;
    if (adxlReady) {
      updateSensorAndAngles();
    }

    float pitch = constrain(filteredPitch - pitchOffset, -85.0f, 85.0f);
    float roll  = constrain(filteredRoll  - rollOffset,  -85.0f, 85.0f);

    if (webSocket.connectedClients() > 0) {
      char jsonBuf[144];
      snprintf(
        jsonBuf,
        sizeof(jsonBuf),
        "{\"p\":%.2f,\"r\":%.2f,\"g\":%d,\"f\":%d,\"ax\":%.2f,\"ay\":%.2f,\"az\":%.2f,\"ok\":%d}",
        pitch,
        roll,
        stableGasState,
        stableFireState,
        lastAx,
        lastAy,
        lastAz,
        adxlReady ? 1 : 0
      );
      webSocket.broadcastTXT(jsonBuf);
    }
  }

  // LED durumunu guncelle
  setStatusLed(now < crashLedUntilMs, stableFireState == 1, webSocket.connectedClients() > 0);

  // Serial Monitor'de yarim saniyede bir canli durum yazdir
  if (now - lastLogMs >= 500) {
    lastLogMs = now;
    float pitch = filteredPitch - pitchOffset;
    float roll  = filteredRoll  - rollOffset;
    Serial.printf(
      "Istemci:%d | Sensor:%s | Pitch:%6.1f | Roll:%6.1f | Gaz:%d | Ates:%d\n",
      webSocket.connectedClients(),
      adxlReady ? "OK" : "YOK",
      pitch,
      roll,
      stableGasState,
      stableFireState
    );
  }
}
