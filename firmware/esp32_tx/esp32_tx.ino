// esp32_tx.ino - ESP32 A (verici): BFSK / QPSK / 16-QAM on DAC1, noise on DAC2.
//
// Board: "ESP32 Dev Module" (classic ESP32, ESP-32S). See firmware/README.md.
//
// Pins (hardware/README.md):
//   GPIO25 DAC1  modulated signal -> LM358 summer
//   GPIO26 DAC2  Gaussian noise   -> LM358 summer (std set by Eb/N0)
//   GPIO18       symbol clock     -> RX GPIO19 (frame start encodes the scheme)
//   GPIO35       B10K pot wiper   -> Eb/N0 knob, 0..12 dB in 0.5 dB steps
//   GPIO2        onboard LED, toggles every frame
//   GPIO17 (TX2) jammer link     -> ESP32 C GPIO32 (only in the 3-board setup,
//                hardware/fritzing/esp32_modem_jammer.fzz). Once per frame A sends
//                "J,<mode>,<Eb/N0 dB>,<sigma>" at 115200 baud, so the jammer board
//                makes noise with the same std. Harmless when nothing is connected.
//
// Serial (921600 baud), commands end with a newline:
//   M0 / M1 / M2   scheme: BFSK / QPSK / 16-QAM (applied at the next frame)
//   E8.5           Eb/N0 = 8.5 dB from the PC (pot ignored)
//   P              Eb/N0 from the pot again
//   N              noise off
// Output, once per frame:  T,<mode>,<Eb/N0 dB>,<source 0=pot 1=PC>
#include "modem.h"
#include "esp_random.h"

const int PIN_SIG = 25, PIN_NOISE = 26, PIN_CLK = 18, PIN_POT = 35, PIN_LED = 2;
const int PIN_JAM_TX = 17, PIN_JAM_RX = 16;   // UART2 to the jammer board
const float POT_MAX_DB = 12.0f;

modem::Tx tx;
bool potMode = true;
uint32_t tNext;
uint8_t nextSig = 128, nextNoise = 128;
bool nextClk = false, led = false;
char cmd[24]; int cmdLen = 0;

float gauss() {                       // Box-Muller from the hardware RNG
    static bool has = false; static float spare;
    if (has) { has = false; return spare; }
    double u1 = ((double)esp_random() + 1.0) / 4294967297.0;
    double u2 = (double)esp_random() / 4294967296.0;
    double r = sqrt(-2.0 * log(u1));
    spare = (float)(r * sin(2 * M_PI * u2)); has = true;
    return (float)(r * cos(2 * M_PI * u2));
}

uint8_t clip8(float v) {
    long c = lroundf(v);
    return (uint8_t)(c < 0 ? 0 : (c > 255 ? 255 : c));
}

void handleCommand() {
    cmd[cmdLen] = 0;
    switch (cmd[0]) {
        case 'M': { int m = atoi(cmd + 1); if (m >= 0 && m <= 2) tx.pending_mode = m; } break;
        case 'E': potMode = false; tx.pending_ebn0 = atof(cmd + 1); break;
        case 'P': potMode = true; break;
        case 'N': potMode = false; tx.pending_ebn0 = 99.0f; break;
    }
    cmdLen = 0;
}

void prepareNextSample() {
    int k = tx.k, n = tx.n;
    bool clk;
    float v = tx.step(clk);
    nextSig = clip8(v);
    nextNoise = (k == modem::FRAME) ? 128 : clip8(128.0f + tx.sigma * gauss());
    nextClk = clk;

    if (tx.frame_started) {
        Serial.printf("T,%d,%.1f,%d\n", tx.mode, tx.ebn0, potMode ? 0 : 1);
        Serial2.printf("J,%d,%.1f,%.3f\n", tx.mode, tx.ebn0, tx.sigma);   // ~20 bytes, fits the UART FIFO
        led = !led; digitalWrite(PIN_LED, led);
    }
    if (n == 1 && potMode) {          // pot: once per symbol, used from the next frame
        // 0.5 dB steps with a little hysteresis, so ADC noise does not
        // make the setting flicker (the PC only counts frames at one setting).
        static float potDb = -1.0f;
        float db = POT_MAX_DB * analogRead(PIN_POT) / 4095.0f;
        if (potDb < 0 || fabsf(db - potDb) > 0.35f) potDb = roundf(db * 2.0f) / 2.0f;
        tx.pending_ebn0 = potDb;
    }
    if (n == 2) {
        while (Serial.available()) {
            char c = Serial.read();
            if (c == '\n' || c == '\r') { if (cmdLen) handleCommand(); }
            else if (cmdLen < (int)sizeof(cmd) - 1) cmd[cmdLen++] = c;
        }
    }
}

void setup() {
    Serial.setTxBufferSize(1024);
    Serial.begin(921600);
    Serial2.begin(115200, SERIAL_8N1, PIN_JAM_RX, PIN_JAM_TX);
    pinMode(PIN_CLK, OUTPUT);
    pinMode(PIN_LED, OUTPUT);
    analogReadResolution(12);
    analogSetPinAttenuation(PIN_POT, ADC_11db);
    dacWrite(PIN_SIG, 128);
    dacWrite(PIN_NOISE, 128);
    delay(200);
    prepareNextSample();
    tNext = micros() + 1000;
}

void loop() {
    // Wait for the sample tick, then update the outputs first so they are on time.
    while ((int32_t)(micros() - tNext) < 0) { }
    digitalWrite(PIN_CLK, nextClk);
    dacWrite(PIN_SIG, nextSig);
    dacWrite(PIN_NOISE, nextNoise);
    tNext += 1000000 / modem::FS;                  // 125 us
    prepareNextSample();
    if ((int32_t)(micros() - tNext) > 500) tNext = micros() + 125;   // fell behind: resync
}
