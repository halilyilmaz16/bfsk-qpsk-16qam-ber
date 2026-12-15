// modem.h - shared BFSK / QPSK / 16-QAM modem core for the ESP32 link.
// The SAME file is in esp32_tx/ and esp32_rx/ (Arduino only compiles files
// inside the sketch folder). Keep both copies identical.
//
// Plain C++ (no Arduino calls), so it can also be tested on a PC:
// firmware/test/host_test.cpp runs TX -> DAC -> LM358 -> ADC -> RX.
//
// Numbers match hardware/README.md and simulink/esp32_params.m:
//   fs = 8 kHz, 32 samples/symbol (250 baud), carrier 1 kHz,
//   BFSK tones 1 kHz / 2 kHz, DAC 128 +- 48 codes, PRBS9 (x^9+x^5+1, seed 511).
//
// Frame = NTR training symbols + data symbols, FRAME symbols in total,
// then one GAP symbol (no clock edge, DAC at mid scale) so the RX has time
// to print its report. The PRBS restarts at every frame. The RX knows the
// PRBS, so it estimates the channel (gain + phase, the LM358 inverts) from
// the training block and counts bit errors on the data block.
//
// Symbol clock wire (TX GPIO18 -> RX GPIO19): high for the first 16 samples
// of every symbol. On the first symbol of a frame it stays high longer and
// the length tells the RX the scheme: 20 + 4*mode samples.
#pragma once
#include <stdint.h>
#include <math.h>

namespace modem {

const int   FS = 8000;
const int   SPS = 32;
const int   NTR = 32;          // training symbols per frame
const int   FRAME = 256;       // symbols per frame (training + data)
const float A = 48.0f;         // tone amplitude in DAC codes
const int   MAXZ = 32;         // data points per frame sent for the constellation

enum Mode { BFSK = 0, QPSK = 1, QAM16 = 2 };

inline int   bits_per_symbol(int mode) { return mode == BFSK ? 1 : (mode == QPSK ? 2 : 4); }
inline float avg_power(int mode)       { return mode == QAM16 ? 10.0f / 18.0f : 1.0f; }

// Noise std in DAC codes for a given Eb/N0 (same formula as SIGMA_DAC).
inline float sigma_for(float ebn0_dB, int mode) {
    if (ebn0_dB >= 40.0f) return 0.0f;   // "noise off"
    return A * sqrtf(SPS * avg_power(mode) /
                     (4.0f * bits_per_symbol(mode) * powf(10.0f, ebn0_dB / 10.0f)));
}

struct Prbs9 {
    uint16_t s = 511;
    void reset() { s = 511; }
    int next() {
        int nb = ((s >> 8) ^ (s >> 4)) & 1;
        s = (uint16_t)(((s << 1) | nb) & 511);
        return nb;
    }
};

struct Sym { float I, Q; int v; };   // v = bits packed MSB first

// Gray mapping, same as src/qpsk_mod.m and src/qam16_mod.m. QAM corners at |s| = 1.
inline Sym next_symbol(Prbs9 &p, int mode) {
    Sym s;
    if (mode == BFSK) {
        int b = p.next();
        s.I = 1.0f; s.Q = 0.0f; s.v = b;
    } else if (mode == QPSK) {
        int b1 = p.next(), b2 = p.next();
        s.I = (1 - 2 * b1) * 0.70710678f;
        s.Q = (1 - 2 * b2) * 0.70710678f;
        s.v = 2 * b1 + b2;
    } else {
        static const float lut[4] = {-3.f, -1.f, 3.f, 1.f};
        int b1 = p.next(), b2 = p.next(), b3 = p.next(), b4 = p.next();
        const float k = 1.0f / (3.0f * 1.41421356f);
        s.I = lut[2 * b1 + b2] * k;
        s.Q = lut[2 * b3 + b4] * k;
        s.v = 8 * b1 + 4 * b2 + 2 * b3 + b4;
    }
    return s;
}

// cos/sin tables for 1 kHz and 2 kHz at fs = 8 kHz, n = 0..31
struct Tables {
    float c1[SPS], s1[SPS], c2[SPS], s2[SPS];
    Tables() {
        for (int n = 0; n < SPS; n++) {
            float w1 = 2.0f * (float)M_PI * 1000.0f * n / FS;
            float w2 = 2.0f * (float)M_PI * 2000.0f * n / FS;
            c1[n] = cosf(w1); s1[n] = sinf(w1);
            c2[n] = cosf(w2); s2[n] = sinf(w2);
        }
    }
};

// Length (in samples) of the clock-high pulse on symbol k of a frame.
inline int clock_high_samples(int k, int mode) {
    if (k == 0) return 20 + 4 * mode;     // frame start, encodes the scheme
    if (k < FRAME) return 16;
    return 0;                             // gap symbol: no edge
}
// RX side: clock level read at samples 17, 21 and 25 of a symbol.
// Returns -1 for an ordinary symbol, else the scheme of the new frame.
inline int decode_frame_start(bool c17, bool c21, bool c25) {
    if (!c17) return -1;
    return (c21 ? 1 : 0) + (c25 ? 1 : 0);
}

// ------------------------------------------------------------------ TX
struct Tx {
    Tables t;
    Prbs9 prbs;
    int mode = BFSK, pending_mode = BFSK;
    float ebn0 = 10.0f, pending_ebn0 = 10.0f;
    float sigma = 0.0f;
    int k = 0, n = 0;          // symbol index in frame (0..FRAME, FRAME = gap), sample index
    Sym cur{1.0f, 0.0f, 0};
    bool frame_started = false;   // true for one step when a new frame begins

    // One sample. Outputs the signal DAC code (not yet rounded) and the clock level.
    float step(bool &clk) {
        frame_started = false;
        if (n == 0) {
            if (k == 0) {                       // new frame: apply pending settings
                mode = pending_mode; ebn0 = pending_ebn0;
                sigma = sigma_for(ebn0, mode);
                prbs.reset();
                frame_started = true;
            }
            if (k < FRAME) cur = next_symbol(prbs, mode);
        }
        clk = n < clock_high_samples(k, mode);
        float v = 128.0f;
        if (k < FRAME) {
            if (mode == BFSK) v += A * (cur.v ? t.c2[n] : t.c1[n]);
            else              v += A * (cur.I * t.c1[n] - cur.Q * t.s1[n]);
        }
        if (++n >= SPS) { n = 0; if (++k > FRAME) k = 0; }
        return v;
    }
    bool in_gap() const { return k == FRAME; }
};

// ------------------------------------------------------------------ RX
struct Rx {
    Tables t;
    Prbs9 prbs;
    int mode = BFSK;
    // per-symbol correlators, filled sample by sample
    float i1 = 0, q1 = 0, i2 = 0, q2 = 0;
    // training
    float hr = 0, hi = 0, pacc = 0;
    float bs = 0, bo = 0;          // BFSK training: energy in the sent / the other tone
    int nt = 0; bool trained = false;
    float tzr[NTR], tzi[NTR], tsr[NTR], tsi[NTR];
    float ebn0_meas = 0;
    // frame results
    long nerr = 0, nbits = 0;
    int nz = 0; float zr[MAXZ], zi[MAXZ];
    int last_v = 0;

    void start_frame(int m) {
        mode = m; prbs.reset();
        hr = hi = pacc = 0; bs = bo = 0; nt = 0; trained = false;
        nerr = nbits = 0; nz = 0; ebn0_meas = 0;
    }
    void sample(int n, float x) {     // x = ADC code (DC does not matter: whole cycles)
        i1 += x * t.c1[n]; q1 -= x * t.s1[n];
        i2 += x * t.c2[n]; q2 -= x * t.s2[n];
    }
    // Call after the 32 samples of symbol k (0 .. FRAME-1). Returns true when the frame is done.
    bool end_symbol(int k) {
        Sym ref = next_symbol(prbs, mode);
        float zr_, zi_;                     // correlator of the "useful" branch
        if (mode == BFSK) { zr_ = ref.v ? i2 : i1; zi_ = ref.v ? q2 : q1; }
        else              { zr_ = i1; zi_ = q1; }

        if (k < NTR) {
            tzr[nt] = zr_; tzi[nt] = zi_; tsr[nt] = ref.I; tsi[nt] = ref.Q; nt++;
            // h += z * conj(s)
            hr += zr_ * ref.I + zi_ * ref.Q;
            hi += zi_ * ref.I - zr_ * ref.Q;
            pacc += ref.I * ref.I + ref.Q * ref.Q;
            if (mode == BFSK) {
                float e1 = i1 * i1 + q1 * q1, e2 = i2 * i2 + q2 * q2;
                bs += ref.v ? e2 : e1;
                bo += ref.v ? e1 : e2;     // the other tone holds noise only
            }
            last_v = ref.v;
        } else {
            if (!trained) finish_training();
            int v;
            float h2 = hr * hr + hi * hi + 1e-12f;
            float ur, ui;
            if (mode == BFSK) {
                float e1 = i1 * i1 + q1 * q1, e2 = i2 * i2 + q2 * q2;
                v = e2 > e1 ? 1 : 0;                         // noncoherent |z1| vs |z0|
                ur = sqrtf(e1 / h2); ui = sqrtf(e2 / h2);   // signal space point
            } else {
                // u = z / h = z * conj(h) / |h|^2
                ur = (zr_ * hr + zi_ * hi) / h2;
                ui = (zi_ * hr - zr_ * hi) / h2;
                v = slice(ur, ui);
            }
            int K = bits_per_symbol(mode);
            int d = (v ^ ref.v) & ((1 << K) - 1);
            while (d) { nerr += d & 1; d >>= 1; }
            nbits += K;
            if (nz < MAXZ) { zr[nz] = ur; zi[nz] = ui; nz++; }
            last_v = v;
        }
        i1 = q1 = i2 = q2 = 0;
        return k == FRAME - 1;
    }
    // A symbol the RX missed (late clock edge): keep the PRBS in step.
    void skip_symbol() { next_symbol(prbs, mode); }
    // Throw away the samples of the current symbol.
    void clear() { i1 = q1 = i2 = q2 = 0; }

    void finish_training() {
        trained = true;
        if (nt == 0) { hr = 1; hi = 0; return; }
        if (mode == BFSK) {
            // The two tones see different filter phases, so use energies:
            // E|z_sent|^2 = |h|^2 + nv, E|z_other|^2 = nv.
            float nv = bo / nt;
            float h2 = bs / nt - nv;
            if (h2 < 1e-6f) h2 = 1e-6f;
            hr = sqrtf(h2); hi = 0;
            ebn0_meas = 10.0f * log10f(h2 / (nv + 1e-12f) + 1e-12f);
            return;
        }
        hr /= pacc; hi /= pacc;
        float nv = 0;
        for (int j = 0; j < nt; j++) {
            float er = tzr[j] - (hr * tsr[j] - hi * tsi[j]);
            float ei = tzi[j] - (hr * tsi[j] + hi * tsr[j]);
            nv += er * er + ei * ei;
        }
        nv /= nt;
        // Es/N0 = |h|^2 * Pavg / E|noise|^2 ; Eb/N0 = Es/N0 / K
        float esn0 = (hr * hr + hi * hi) * avg_power(mode) / (nv + 1e-12f);
        ebn0_meas = 10.0f * log10f(esn0 / bits_per_symbol(mode) + 1e-12f);
    }
    int slice(float ur, float ui) const {
        if (mode == QPSK) return 2 * (ur < 0) + (ui < 0);
        const float s = 3.0f * 1.41421356f;
        return 4 * pam4(ur * s) + pam4(ui * s);
    }
    static int pam4(float v) {          // inverse of lut = {-3, -1, 3, 1}
        if (v < -2) return 0;
        if (v < 0)  return 1;
        if (v < 2)  return 3;
        return 2;
    }
};

}  // namespace modem
