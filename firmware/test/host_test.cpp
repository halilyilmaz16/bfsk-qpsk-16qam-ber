// Host test for modem.h: TX -> DAC1/DAC2 -> LM358 summer + RC low-pass -> ADC -> RX.
// Build: g++ -O2 -std=c++17 -I../esp32_tx host_test.cpp -o host_test && ./host_test
#include <cstdio>
#include <cmath>
#include <random>
#include "modem.h"
using namespace modem;

static double Qf(double x) { return 0.5 * std::erfc(x / std::sqrt(2.0)); }
static double theory(int mode, double ebn0_dB) {
    double g = std::pow(10.0, ebn0_dB / 10.0);
    if (mode == BFSK) return 0.5 * std::exp(-g / 2);
    if (mode == QPSK) return Qf(std::sqrt(2 * g));
    double x = std::sqrt(4 * g / 5);
    return (3 * Qf(x) + 2 * Qf(3 * x) - Qf(5 * x)) / 4;
}

int main() {
    std::mt19937 rng(1);
    std::normal_distribution<float> gauss(0.f, 1.f);
    const int OS = 40;                          // analog sub-steps per sample (3.125 us)
    const double dt = 1.0 / (FS * OS);
    const double a = std::exp(-2 * M_PI * 4823.0 * dt);
    const int adc_off = 13;                     // RX samples 40 us (~13 sub-steps) after the DAC update
    const char *names[] = {"BFSK", "QPSK", "16-QAM"};
    int fails = 0;
    for (int mode = 0; mode < 3; mode++) {
        for (float eb : {4.f, 8.f, 10.f}) {
            Tx tx; Rx rx;
            tx.pending_mode = (mode + 1) % 3;   // start in the "wrong" scheme: RX must follow the clock code
            tx.pending_ebn0 = eb;
            double y = 1.65;
            long ne = 0, nb = 0; double meas = 0; int frames = 0;
            int rx_k = -1; bool c17 = 0, c21 = 0, c25 = 0;
            float xs[SPS];
            for (long step = 0; frames < 60; step++) {
                int n = tx.n, k = tx.k;
                bool clk;
                float v = tx.step(clk);
                if (tx.frame_started && step > 0) tx.pending_mode = mode;   // switch after 1st frame
                int d1 = (int)std::lround(v); d1 = d1 < 0 ? 0 : (d1 > 255 ? 255 : d1);
                float nz = 128.f + tx.sigma * gauss(rng);
                if (k == FRAME) nz = 128.f;
                int d2 = (int)std::lround(nz); d2 = d2 < 0 ? 0 : (d2 > 255 ? 255 : d2);
                double vin = 1.65 - (d1 * 3.3 / 255 - 1.65) - (d2 * 3.3 / 255 - 1.65);
                double adc_v = 0;
                for (int s = 0; s < OS; s++) {
                    y = a * y + (1 - a) * vin;
                    double yc = y < 0 ? 0 : (y > 3.5 ? 3.5 : y);
                    if (s == adc_off) adc_v = yc;
                }
                int code = (int)std::lround(adc_v / 3.3 * 4095); code = code < 0 ? 0 : (code > 4095 ? 4095 : code);
                // RX
                if (n == 17) c17 = clk;
                if (n == 21) c21 = clk;
                if (n == 25) c25 = clk;
                xs[n] = (float)code;
                if (n == SPS - 1 && k < FRAME) {
                    int fm = decode_frame_start(c17, c21, c25);
                    if (fm >= 0) { rx.start_frame(fm); rx_k = 0; }
                    if (rx_k >= 0) {
                        for (int j = 0; j < SPS; j++) rx.sample(j, xs[j]);
                        if (rx.end_symbol(rx_k)) {
                            if (rx.mode == mode) { frames++; ne += rx.nerr; nb += rx.nbits; meas += rx.ebn0_meas; }
                            rx_k = -1;
                        } else rx_k++;
                    }
                }
            }
            double ber = (double)ne / nb, th = theory(mode, eb);
            printf("%-6s Eb/N0 set %4.1f  meas %5.2f dB  BER %.2e  theory %.2e  (%ld bits)\n",
                   names[mode], eb, meas / frames, ber, th, nb);
            if (ber > 2.0 * th + 3.0 / nb || ber < 0.4 * th - 3.0 / nb) { printf("   ^ FAIL\n"); fails++; }
        }
    }
    printf(fails ? "FAILED\n" : "all ok\n");
    return fails != 0;
}
