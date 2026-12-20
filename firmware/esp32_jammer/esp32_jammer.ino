// esp32_jammer.ino - ESP32 C (bozucu / jammer): noise or interference on DAC1.
//
// Only for the 3-board setup (hardware/fritzing/esp32_modem_jammer.fzz).
// Board: "ESP32 Dev Module" (classic ESP32, ESP-32S). See firmware/README.md.
//
// Pins:
//   GPIO25 DAC1  noise / interference -> R2 10k -> node -> B GPIO34 (A's signal comes in
//                through R1 10k; passive summer, no op-amp)
//   GPIO32       UART RX from ESP32 A GPIO17 (TX2), 115200 baud
//   GPIO2        onboard LED: on while lines from A arrive
//   GND          to the breadboard GND rail (common ground with A and B)
// C is powered from its own USB cable. Do not connect its VIN or 3V3 to the rails.
//
// Once per frame A sends "J,<mode>,<Eb/N0 dB>,<sigma>" (sigma = noise std in DAC
// codes that A's DAC2 would use). C makes interference with the SAME average power,
// so the Eb/N0 shown on A / in the GUI stays correct (as a signal-to-interference
// ratio for the tone and burst types). K shifts the level relative to A.
//
// Serial (USB, 115200 baud), commands end with a newline:
//   G        Gaussian noise (default), std = sigma
//   T1500    sine tone at 1500 Hz (1..3999), rms = sigma
//   B        burst noise: on for 1 symbol out of 4, std = 2*sigma (same average power)
//   O        off (DAC at mid scale)
//   K3       level +3 dB relative to A (Eb/N0 3 dB lower than A reports); K0 = same as A
//   S20      fixed sigma = 20 DAC codes, ignore A (for use without the UART wire); S-1 = follow A again
// Output, once per second:  C,<type G/T/B/O>,<sigma used>,<effective Eb/N0 dB>,<link 0/1>
#include "esp_random.h"

const int PIN_OUT = 25, PIN_RX = 32, PIN_LED = 2;
const int FS = 8000, SPS = 32;
const float LEVEL_MAX = 110.0f;     // keep peaks inside 0..255 most of the time

char type = 'G';
float toneHz = 1500.0f, phase = 0.0f;
float offsetDb = 0.0f, fixedSigma = -1.0f;
float sigmaA = 0.0f, ebn0A = 99.0f;
int modeA = 0;
uint32_t lastLine = 0, lastReport = 0, tNext, sampleNo = 0;
uint8_t nextOut = 128;
char rxBuf[48]; int rxLen = 0;
char cmd[24]; int cmdLen = 0;

float gauss() {                       // Box-Muller from the hardware RNG (same as esp32_tx)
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

bool linkOk() { return lastLine != 0 && millis() - lastLine < 3000; }

float sigmaNow() {
    float s = fixedSigma >= 0 ? fixedSigma : (linkOk() ? sigmaA : 0.0f);
    return fminf(s * powf(10.0f, offsetDb / 20.0f), LEVEL_MAX);
}

void handleLineFromA() {              // "J,<mode>,<ebn0>,<sigma>"
    rxBuf[rxLen] = 0; rxLen = 0;
    int m; float e, s;
    if (sscanf(rxBuf, "J,%d,%f,%f", &m, &e, &s) == 3) {
        modeA = m; ebn0A = e; sigmaA = s; lastLine = millis();
    }
}

void handleCommand() {
    cmd[cmdLen] = 0; cmdLen = 0;
    switch (cmd[0]) {
        case 'G': case 'B': case 'O': type = cmd[0]; break;
        case 'T': { float f = atof(cmd + 1); if (f >= 1 && f < FS / 2) { toneHz = f; type = 'T'; } } break;
        case 'K': offsetDb = atof(cmd + 1); break;
        case 'S': fixedSigma = atof(cmd + 1); break;
    }
}

void prepareNextSample() {
    float s = sigmaNow(), v = 128.0f;
    switch (type) {
        case 'G': v += s * gauss(); break;
        case 'B': if ((sampleNo / SPS) % 4 == 0) v += 2.0f * s * gauss(); break;
        case 'T':
            v += 1.41421356f * s * sinf(phase);
            phase += 2.0f * (float)M_PI * toneHz / FS;
            if (phase > 2.0f * (float)M_PI) phase -= 2.0f * (float)M_PI;
            break;
        default: break;              // 'O'
    }
    nextOut = clip8(v);
    sampleNo++;

    // Serial work spread over the samples, a few bytes at a time.
    int n = sampleNo % SPS;
    if (n == 1) {
        while (Serial2.available()) {
            char c = Serial2.read();
            if (c == '\n' || c == '\r') { if (rxLen) handleLineFromA(); }
            else if (rxLen < (int)sizeof(rxBuf) - 1) rxBuf[rxLen++] = c;
        }
    } else if (n == 2) {
        while (Serial.available()) {
            char c = Serial.read();
            if (c == '\n' || c == '\r') { if (cmdLen) handleCommand(); }
            else if (cmdLen < (int)sizeof(cmd) - 1) cmd[cmdLen++] = c;
        }
    } else if (n == 3 && millis() - lastReport >= 1000) {
        lastReport = millis();
        float eff = (fixedSigma >= 0 || type == 'O') ? NAN : ebn0A - offsetDb;
        Serial.printf("C,%c,%.2f,%.1f,%d\n", type, type == 'O' ? 0.0f : s, eff, linkOk() ? 1 : 0);
        digitalWrite(PIN_LED, linkOk());
    }
}

void setup() {
    Serial.setTxBufferSize(512);
    Serial.begin(115200);
    Serial2.begin(115200, SERIAL_8N1, PIN_RX, -1);
    pinMode(PIN_LED, OUTPUT);
    dacWrite(PIN_OUT, 128);
    delay(200);
    prepareNextSample();
    tNext = micros() + 1000;
}

void loop() {
    while ((int32_t)(micros() - tNext) < 0) { }
    dacWrite(PIN_OUT, nextOut);
    tNext += 1000000 / FS;                         // 125 us
    prepareNextSample();
    if ((int32_t)(micros() - tNext) > 500) tNext = micros() + 125;
}
