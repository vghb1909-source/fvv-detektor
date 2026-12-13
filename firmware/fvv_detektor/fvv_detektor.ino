// =====================================================================
//  FVV Detektor — 1-bosqich proshivkasi
//  Plata:      ESP32-S3 DevKitC-1 (Arduino core 2.x yoki 3.x)
//  Kutubxona:  NimBLE-Arduino 2.x  (h2zero/NimBLE-Arduino)
//  RF modul:   AD8317 (yoki AD8318 — RF_SLOPE ni 25 ga o'zgartiring)
//
//  Vazifalari:
//   1) RF signal kuchini 1000 marta/soniya o'lchaydi, telefonga 10 Hz da yuboradi
//   2) Wi-Fi tarmoqlarni PASSIV skanerlaydi (efirga hech narsa uzatmaydi)
//   3) Bluetooth qurilmalarni PASSIV skanerlaydi
//   4) Buzzer bilan "chiqillash" (signal kuchaysa tezlashadi) — telefonsiz ham ishlaydi
//   5) Telefon bilan BLE orqali, internetsiz ishlaydi
// =====================================================================

#include <Arduino.h>
#include <WiFi.h>
#include <NimBLEDevice.h>
#include <Preferences.h>
#include <algorithm>

#define FW_VERSION "0.1.0"
#define DEVICE_NAME "FVV-D1"   // qisqa nom: reklama paketi 31 baytga sig'ishi uchun

// ---------------- Pinlar ----------------
static const int PIN_RF  = 4;   // AD8317 VOUT  -> GPIO4 (ADC1)
static const int PIN_BAT = 5;   // Batareya +   -> 100k/100k bo'luvchi -> GPIO5 (ADC1)
static const int PIN_BUZ = 17;  // Passiv buzzer (+) -> GPIO17
static const int PIN_LED = 16;  // LED (220 Om orqali) -> GPIO16

// ---------------- RF sozlamalari ----------------
// AD8317 ~22 mV/dB, AD8318 ~25 mV/dB.
// DIQQAT: signal KUCHAYSA chiqish kuchlanishi KAMAYADI.
static const float RF_SLOPE_MV_PER_DB = 22.0f;
static const int   RF_SAMPLES         = 100;    // 100 o'lchov ~ 100 ms
static const float CLICK_THRESHOLD_DB = 3.0f;   // fon ustidan 3 dB dan boshlab chiqillaydi
static const int   CAL_READINGS       = 20;     // kalibrovka: 20 x 100 ms = 2 soniya
static const uint32_t BLE_SCAN_MS     = 8000;   // Bluetooth skan davomiyligi

// ---------------- BLE UUID lar ----------------
#define SVC_UUID     "7a3e1000-4c2b-4f8e-9d1a-2b6c5e8f0a01"
#define CH_RF_UUID   "7a3e1001-4c2b-4f8e-9d1a-2b6c5e8f0a01"   // NOTIFY, 8 bayt
#define CH_DEV_UUID  "7a3e1002-4c2b-4f8e-9d1a-2b6c5e8f0a01"   // NOTIFY, JSON
#define CH_CTRL_UUID "7a3e1003-4c2b-4f8e-9d1a-2b6c5e8f0a01"   // WRITE, matn buyruq
#define CH_STAT_UUID "7a3e1004-4c2b-4f8e-9d1a-2b6c5e8f0a01"   // READ+NOTIFY, JSON

// ---------------- Umumiy holat ----------------
struct __attribute__((packed)) RfPacket {
  uint16_t medMv;    // median kuchlanish (doimiy signal)
  uint16_t peakMv;   // eng past kuchlanish = eng kuchli lahzali signal
  int16_t  medDb10;  // fon ustidan dB x10 (median)
  int16_t  peakDb10; // fon ustidan dB x10 (cho'qqi)
};

struct DevMsg { char s[180]; };
struct CmdMsg { char s[16]; };

static portMUX_TYPE rfMux = portMUX_INITIALIZER_UNLOCKED;
static RfPacket rfNow = {0, 0, 0, 0};
static volatile bool rfFresh = false;
static volatile uint16_t baselineMv = 0;

static NimBLECharacteristic *chRf, *chDev, *chCtrl, *chStat;
static volatile bool bleConnected = false;
static QueueHandle_t devQueue, cmdQueue;
static Preferences prefs;
static bool muted = false;

enum ScanState { SCAN_IDLE, SCAN_WIFI, SCAN_BLE };
static ScanState scanState = SCAN_IDLE;
static bool scanWantBle = false;
static volatile bool bleScanDone = false;

static int calCount = -1;      // -1 = kalibrovka yo'q
static uint32_t calSum = 0;

// Nomlardagi xavfli belgilarni tozalash (JSON buzilmasligi uchun)
static void sanitize(const char* in, char* out, size_t outLen) {
  size_t j = 0;
  for (size_t i = 0; in[i] && j < outLen - 1; i++) {
    char c = in[i];
    out[j++] = (c < 32 || c > 126 || c == '"' || c == '\\') ? '_' : c;
  }
  out[j] = 0;
}

static void pushDev(const char* json) {
  DevMsg m;
  strncpy(m.s, json, sizeof(m.s) - 1);
  m.s[sizeof(m.s) - 1] = 0;
  xQueueSend(devQueue, &m, 0);   // navbat to'lsa — tashlab yuboriladi
}

// ---------------- RF o'lchash vazifasi ----------------
// Median — doimiy uzatuvchilarni ko'rsatadi va qurilmaning o'z BLE
// signalidagi qisqa portlashlarni chiqarib tashlaydi.
// Cho'qqi (peak) — GSM "jiyron" kabi portlab uzatuvchilarni ushlaydi.
static void rfTask(void*) {
  static uint16_t buf[RF_SAMPLES];
  for (;;) {
    uint16_t minMv = 0xFFFF;
    for (int i = 0; i < RF_SAMPLES; i++) {
      uint16_t v = analogReadMilliVolts(PIN_RF);
      buf[i] = v;
      if (v < minMv) minMv = v;
      vTaskDelay(1);
    }
    std::nth_element(buf, buf + RF_SAMPLES / 2, buf + RF_SAMPLES);
    uint16_t med = buf[RF_SAMPLES / 2];
    float base = baselineMv ? (float)baselineMv : (float)med;

    portENTER_CRITICAL(&rfMux);
    rfNow.medMv    = med;
    rfNow.peakMv   = minMv;
    rfNow.medDb10  = (int16_t)((base - med)   / RF_SLOPE_MV_PER_DB * 10.0f);
    rfNow.peakDb10 = (int16_t)((base - minMv) / RF_SLOPE_MV_PER_DB * 10.0f);
    rfFresh = true;
    portEXIT_CRITICAL(&rfMux);
  }
}

// ---------------- BLE qayta chaqiruvlar ----------------
class ServerCB : public NimBLEServerCallbacks {
  void onConnect(NimBLEServer*, NimBLEConnInfo&) override { bleConnected = true; }
  void onDisconnect(NimBLEServer*, NimBLEConnInfo&, int) override {
    bleConnected = false;
    NimBLEDevice::startAdvertising();
  }
};

class CtrlCB : public NimBLECharacteristicCallbacks {
  void onWrite(NimBLECharacteristic* c, NimBLEConnInfo&) override {
    auto v = c->getValue();
    CmdMsg m = {};
    size_t n = std::min((size_t)v.length(), sizeof(m.s) - 1);
    memcpy(m.s, v.data(), n);
    xQueueSend(cmdQueue, &m, 0);
  }
};

class ScanCB : public NimBLEScanCallbacks {
  void onResult(const NimBLEAdvertisedDevice* d) override {
    char name[33] = {0};
    if (d->haveName()) sanitize(d->getName().c_str(), name, sizeof(name));
    int mf = -1;  // ishlab chiqaruvchi kodi (masalan Apple = 76 / 0x004C -> AirTag)
    if (d->haveManufacturerData()) {
      std::string md = d->getManufacturerData();
      if (md.size() >= 2) mf = (uint8_t)md[0] | ((uint8_t)md[1] << 8);
    }
    char js[180];
    snprintf(js, sizeof(js), "{\"t\":\"b\",\"m\":\"%s\",\"r\":%d,\"n\":\"%s\",\"mf\":%d}",
             d->getAddress().toString().c_str(), d->getRSSI(), name, mf);
    pushDev(js);
  }
  void onScanEnd(const NimBLEScanResults&, int) override { bleScanDone = true; }
};

static ServerCB serverCB;
static CtrlCB ctrlCB;
static ScanCB scanCB;

// ---------------- Yordamchi funksiyalar ----------------
static uint16_t batteryMv() { return analogReadMilliVolts(PIN_BAT) * 2; }

static void sendStatus() {
  char js[120];
  snprintf(js, sizeof(js), "{\"v\":\"%s\",\"bat\":%u,\"base\":%u,\"mute\":%d,\"scan\":%d,\"cal\":%d}",
           FW_VERSION, batteryMv(), (unsigned)baselineMv, muted ? 1 : 0, (int)scanState,
           calCount >= 0 ? 1 : 0);
  chStat->setValue((uint8_t*)js, strlen(js));
  if (bleConnected) chStat->notify();
}

static void startScan(bool wifi, bool ble) {
  if (scanState != SCAN_IDLE) return;
  scanWantBle = ble;
  if (wifi) {
    // async=true, hidden=true, passive=true (efirga so'rov yubormaydi), 200 ms/kanal
    WiFi.scanNetworks(true, true, true, 200);
    scanState = SCAN_WIFI;
  } else if (ble) {
    bleScanDone = false;
    NimBLEDevice::getScan()->start(BLE_SCAN_MS, false);   // 2.x: millisekund
    scanState = SCAN_BLE;
  }
  sendStatus();
}

static void handleCommand(const char* c) {
  if      (!strcmp(c, "SCAN"))  startScan(true, true);
  else if (!strcmp(c, "SCANW")) startScan(true, false);
  else if (!strcmp(c, "SCANB")) startScan(false, true);
  else if (!strcmp(c, "CAL"))   { calCount = 0; calSum = 0; }
  else if (!strcmp(c, "MUTE1")) { muted = true;  prefs.putBool("mute", true); }
  else if (!strcmp(c, "MUTE0")) { muted = false; prefs.putBool("mute", false); }
  sendStatus();
}

static void updateScan() {
  if (scanState == SCAN_WIFI) {
    int n = WiFi.scanComplete();
    if (n == WIFI_SCAN_RUNNING) return;
    for (int i = 0; i < n; i++) {
      char ssid[33];
      sanitize(WiFi.SSID(i).c_str(), ssid, sizeof(ssid));
      char js[180];
      snprintf(js, sizeof(js), "{\"t\":\"w\",\"m\":\"%s\",\"r\":%d,\"c\":%d,\"e\":%d,\"s\":\"%s\"}",
               WiFi.BSSIDstr(i).c_str(), WiFi.RSSI(i), WiFi.channel(i),
               (int)WiFi.encryptionType(i), ssid);
      pushDev(js);
    }
    WiFi.scanDelete();
    pushDev("{\"t\":\"end\",\"k\":\"w\"}");
    if (scanWantBle) {
      bleScanDone = false;
      NimBLEDevice::getScan()->start(BLE_SCAN_MS, false);
      scanState = SCAN_BLE;
    } else {
      scanState = SCAN_IDLE;
    }
    sendStatus();
  } else if (scanState == SCAN_BLE && bleScanDone) {
    pushDev("{\"t\":\"end\",\"k\":\"b\"}");
    scanState = SCAN_IDLE;
    sendStatus();
  }
}

// ---------------- setup ----------------
void setup() {
  Serial.begin(115200);
  pinMode(PIN_LED, OUTPUT);
  analogReadResolution(12);

  prefs.begin("det", false);
  baselineMv = prefs.getUShort("base", 0);
  muted      = prefs.getBool("mute", false);

  devQueue = xQueueCreate(64, sizeof(DevMsg));
  cmdQueue = xQueueCreate(8, sizeof(CmdMsg));

  WiFi.mode(WIFI_STA);
  WiFi.disconnect();

  NimBLEDevice::init(DEVICE_NAME);
  NimBLEDevice::setMTU(247);

  NimBLEServer* server = NimBLEDevice::createServer();
  server->setCallbacks(&serverCB);
  NimBLEService* svc = server->createService(SVC_UUID);
  chRf   = svc->createCharacteristic(CH_RF_UUID,   NIMBLE_PROPERTY::NOTIFY);
  chDev  = svc->createCharacteristic(CH_DEV_UUID,  NIMBLE_PROPERTY::NOTIFY);
  chCtrl = svc->createCharacteristic(CH_CTRL_UUID, NIMBLE_PROPERTY::WRITE | NIMBLE_PROPERTY::WRITE_NR);
  chStat = svc->createCharacteristic(CH_STAT_UUID, NIMBLE_PROPERTY::READ | NIMBLE_PROPERTY::NOTIFY);
  chCtrl->setCallbacks(&ctrlCB);
  svc->start();

  NimBLEAdvertising* adv = NimBLEDevice::getAdvertising();
  adv->addServiceUUID(SVC_UUID);
  adv->setName(DEVICE_NAME);
  adv->start();

  NimBLEScan* sc = NimBLEDevice::getScan();
  sc->setScanCallbacks(&scanCB, false);
  sc->setActiveScan(false);      // PASSIV: so'rov yubormaydi, faqat tinglaydi
  sc->setInterval(100);
  sc->setWindow(90);
  sc->setDuplicateFilter(true);
  sc->setMaxResults(0);          // natijalarni xotirada saqlamaydi

  xTaskCreatePinnedToCore(rfTask, "rf", 4096, nullptr, 1, nullptr, 1);
  sendStatus();
  Serial.println("FVV Detektor " FW_VERSION " tayyor");
}

// ---------------- loop ----------------
void loop() {
  static uint32_t lastRfSend = 0, lastDevSend = 0, lastStat = 0, lastClick = 0, lastBlink = 0;
  uint32_t now = millis();

  // 1) Buyruqlar
  CmdMsg cmd;
  while (xQueueReceive(cmdQueue, &cmd, 0) == pdTRUE) handleCommand(cmd.s);

  // 2) RF qiymatini olish
  RfPacket p;
  bool fresh = false;
  portENTER_CRITICAL(&rfMux);
  p = rfNow;
  if (rfFresh) { fresh = true; rfFresh = false; }
  portEXIT_CRITICAL(&rfMux);

  // 3) Kalibrovka ("toza joy" foni)
  if (fresh && calCount >= 0) {
    calSum += p.medMv;
    if (++calCount >= CAL_READINGS) {
      baselineMv = calSum / CAL_READINGS;
      prefs.putUShort("base", baselineMv);
      calCount = -1;
      sendStatus();
    }
  }

  // 4) RF ni telefonga yuborish (10 Hz)
  if (bleConnected && fresh && now - lastRfSend >= 100) {
    chRf->setValue((uint8_t*)&p, sizeof(p));
    chRf->notify();
    lastRfSend = now;
  }

  // 5) Topilgan qurilmalarni yuborish (har 15 ms da bittadan)
  if (now - lastDevSend >= 15) {
    DevMsg m;
    if (xQueueReceive(devQueue, &m, 0) == pdTRUE && bleConnected) {
      chDev->setValue((uint8_t*)m.s, strlen(m.s));
      chDev->notify();
    }
    lastDevSend = now;
  }

  // 6) Skan holatini kuzatish
  updateScan();

  // 7) Buzzer: Geyger hisoblagichi kabi chiqillash
  float db = p.medDb10 / 10.0f;
  if (!muted && baselineMv && db >= CLICK_THRESHOLD_DB) {
    uint32_t interval = (uint32_t)constrain(1000.0f - db * 33.0f, 30.0f, 1000.0f);
    if (now - lastClick >= interval) {
      tone(PIN_BUZ, 3000, 4);
      lastClick = now;
    }
  }

  // 8) LED: ulangan — doim yonadi, ulanmagan — sekin miltillaydi
  if (bleConnected) digitalWrite(PIN_LED, HIGH);
  else if (now - lastBlink >= 1000) { digitalWrite(PIN_LED, !digitalRead(PIN_LED)); lastBlink = now; }

  // 9) Holat (har 5 soniya)
  if (now - lastStat >= 5000) { sendStatus(); lastStat = now; }

  delay(2);
}
