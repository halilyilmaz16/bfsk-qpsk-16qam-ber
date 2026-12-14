function [dac_code, bit] = bfsk_tx()
%BFSK_TX  ESP32 A (verici): one call = one DAC sample at fs = 8 kHz.
%   Paste this into the "BFSK TX" MATLAB Function block (or call it from
%   there). Set the block's sample time to TS (1/8000).
%   dac_code : DAC1 code before rounding, 128 + 48*cos(2*pi*f*n/fs)
%   bit      : bit being sent (PRBS9, x^9 + x^5 + 1, seed 511)
%#codegen
    persistent n lfsr b
    if isempty(n)
        n = 0; lfsr = uint16(511); b = 0;
    end
    FS = 8000; SPS = 32; A = 48; F0 = 1000; F1 = 2000;

    if n == 0                                % new bit at the start of a symbol
        [b, lfsr] = prbs9_next(lfsr);
    end
    if b == 1, f = F1; else, f = F0; end
    dac_code = 128 + A*cos(2*pi*f*n/FS);
    bit = b;

    n = n + 1;
    if n >= SPS, n = 0; end
end

function [nb, s] = prbs9_next(s)
    nb = double(bitxor(bitget(s, 9), bitget(s, 5)));
    s  = bitand(bitor(bitshift(s, 1), uint16(nb)), uint16(511));
end
