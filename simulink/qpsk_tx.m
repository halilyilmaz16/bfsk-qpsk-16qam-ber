function [dac_code, sym] = qpsk_tx()
%QPSK_TX  ESP32 A, QPSK: one call = one DAC sample at fs = 8 kHz.
%   Paste into the TX MATLAB Function block (sample time TS).
%   s(n) = 128 + A*(I*cos(w n) - Q*sin(w n)), carrier 1 kHz, 32 samples
%   (4 carrier cycles) per symbol, 2 PRBS9 bits per symbol.
%   Peak amplitude is A = 48 codes for every symbol.
%   dac_code : DAC1 code before rounding
%   sym      : symbol index 0..3 (bits packed MSB first)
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
%   Gray QPSK as src/qpsk_mod.m: bit 0 -> +1, bit 1 -> -1, scaled to |s| = 1.
    [b1, s] = prbs9_next(s);
    [b2, s] = prbs9_next(s);
    I = (1 - 2*b1)/sqrt(2);  Q = (1 - 2*b2)/sqrt(2);
    sy = 2*b1 + b2;
end

function [nb, s] = prbs9_next(s)
    nb = double(bitxor(bitget(s, 9), bitget(s, 5)));
    s  = bitand(bitor(bitshift(s, 1), uint16(nb)), uint16(511));
end
