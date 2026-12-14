function [dac_code, sym] = qam16_tx()
%QAM16_TX  ESP32 A, 16-QAM: one call = one DAC sample at fs = 8 kHz.
%   Paste into the TX MATLAB Function block (sample time TS).
%   s(n) = 128 + A*(I*cos(w n) - Q*sin(w n)), carrier 1 kHz, 32 samples
%   (4 carrier cycles) per symbol, 4 PRBS9 bits per symbol.
%   Peak amplitude is A = 48 codes for every symbol.
%   dac_code : DAC1 code before rounding
%   sym      : symbol index 0..15 (bits packed MSB first)
%#codegen
    persistent n lfsr I Q sy
    if isempty(n)
        n = 0; lfsr = uint16(511); I = 0; Q = 0; sy = 0;
    end
    FS = 8000; SPS = 32; A = 48; FC = 1000;

    if n == 0
        [I, Q, sy, lfsr] = next_symbol(lfsr);
    end
    w = 2*pi*FC*n/FS;
    dac_code = 128 + A*(I*cos(w) - Q*sin(w));
    sym = sy;

    n = n + 1;
    if n >= SPS, n = 0; end
end

function [I, Q, sy, s] = next_symbol(s)
%   Gray 16-QAM as src/qam16_mod.m: (b1 b2) -> I, (b3 b4) -> Q with
%   00 -> -3, 01 -> -1, 10 -> +3, 11 -> +1. Scaled by 1/(3*sqrt(2)) so the
%   corner points have |s| = 1 (DAC peak stays at 128 +- 48).
    lut = [-3 -1 3 1];
    [b1, s] = prbs9_next(s);  [b2, s] = prbs9_next(s);
    [b3, s] = prbs9_next(s);  [b4, s] = prbs9_next(s);
    I = lut(2*b1 + b2 + 1) / (3*sqrt(2));
    Q = lut(2*b3 + b4 + 1) / (3*sqrt(2));
    sy = 8*b1 + 4*b2 + 2*b3 + b4;
end

function [nb, s] = prbs9_next(s)
    nb = double(bitxor(bitget(s, 9), bitget(s, 5)));
    s  = bitand(bitor(bitshift(s, 1), uint16(nb)), uint16(511));
end
