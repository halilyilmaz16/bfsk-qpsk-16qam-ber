// esp32_rx.ino - ESP32 B (alici): ADC -> correlators -> decisions -> BER.
//
// Board: "ESP32 Dev Module" (classic ESP32, ESP-32S). See firmware/README.md.
//
// Pins (hardware/README.md):
//   GPIO34       ADC1_CH6, LM358 output through R8 1k (+ 1N5819 clamp to 3V3)
//   GPIO19       symbol clock from TX GPIO18 (frame start encodes the scheme)
//   GPIO4,16,17,5  LEDs: bits of the last decided symbol
//   GPIO2        onboard LED: on if the last frame had bit errors
//
// The scheme follows the TX automatically (read from the clock wire).
// Serial (921600 baud), once per frame:
//   R,<mode>,<frame>,<bit errors>,<bits>,<measured Eb/N0 dB>
//   Z,<mode>,x1,y1,x2,y2,...   up to 32 received data points (constellation;
//                              for BFSK: |z0|, |z1| normalized)
#include "modem.h"

const int PIN_ADC = 34, PIN_CLK = 19, PIN_ERR = 2;
const int PIN_LEDS[4] = {5, 17, 16, 4};       // bit 0 (LSB) .. bit 3
const uint32_t SAMPLE_US = 1000000 / modem::FS;   // 125 us
const uint32_t SYMBOL_US = SAMPLE_US * modem::SPS; // 4 ms
const uint32_t ADC_DELAY_US = 40;             // let the RC filter settle after the DAC step

modem::Rx rx;
bool synced = false;
int rxk = 0;                 // next symbol index the RX expects
uint32_t tFrame = 0;
unsigned long frameNo = 0;
char line[900];

void report() {
    frameNo++;
    Serial.printf("R,%d,%lu,%ld,%ld,%.2f\n", rx.mode, frameNo, rx.nerr, rx.nbits, rx.ebn0_meas);
    int p = snprintf(line, sizeof(line), "Z,%d", rx.mode);
    for (int j = 0; j < rx.nz && p < (int)sizeof(line) - 24; j++)
        p += snprintf(line + p, sizeof(line) - p, ",%.2f,%.2f", rx.zr[j], rx.zi[j]);
    line[p++] = '\n'; line[p] = 0;
    Serial.print(line);
    digitalWrite(PIN_ERR, rx.nerr > 0);
    for (int b = 0; b < 4; b++) digitalWrite(PIN_LEDS[b], (rx.last_v >> b) & 1);
}

void setup() {
    Serial.setTxBufferSize(4096);
    Serial.begin(921600);
    pinMode(PIN_CLK, INPUT);
    pinMode(PIN_ERR, OUTPUT);
    for (int b = 0; b < 4; b++) pinMode(PIN_LEDS[b], OUTPUT);
    analogReadResolution(12);
    analogSetPinAttenuation(PIN_ADC, ADC_11db);
}

void loop() {
    // 1. rising edge of the symbol clock = start of a symbol
    while (digitalRead(PIN_CLK)) { }
    while (!digitalRead(PIN_CLK)) { }
    uint32_t t0 = micros();

    // 2. 32 ADC samples, half way between DAC updates; read the clock at 17, 21, 25
    bool c17 = false, c21 = false, c25 = false;
    for (int n = 0; n < modem::SPS; n++) {
        uint32_t target = t0 + ADC_DELAY_US + n * SAMPLE_US;
        while ((int32_t)(micros() - target) < 0) { }
        rx.sample(n, (float)analogRead(PIN_ADC));
        if (n == 17) c17 = digitalRead(PIN_CLK);
        else if (n == 21) c21 = digitalRead(PIN_CLK);
        else if (n == 25) c25 = digitalRead(PIN_CLK);
    }

    // 3. which symbol of the frame was it?
    int fm = modem::decode_frame_start(c17, c21, c25);
    int k;
    if (fm >= 0) {
        rx.start_frame(fm); synced = true; tFrame = t0; rxk = 0; k = 0;
    } else if (synced) {
        k = (int)(((t0 - tFrame) + SYMBOL_US / 2) / SYMBOL_US);
        if (k >= modem::FRAME || k < rxk) { synced = false; rx.clear(); return; }
        while (rxk < k) { rx.skip_symbol(); rxk++; }       // missed an edge: keep PRBS in step
    } else {
        rx.clear();                                        // wait for a frame start
        return;
    }

    // 4. decide, count errors; at the end of the frame report (during the TX gap symbol)
    bool done = rx.end_symbol(k);
    rxk = k + 1;
    if (done) { report(); synced = false; }
}
