function [bit_hat, nerr, nbits] = bfsk_rx(x)
%BFSK_RX  ESP32 B (alici): one call = one ADC sample (x = ADC code - 2048).
%   Paste this into the "BFSK RX" MATLAB Function block.
%   Noncoherent correlator bank, same rule as src/bfsk_demod.m:
%   bit = |z1| > |z0|, z_k = sum x[n]*exp(-j*2*pi*f_k*n/fs) over 32 samples.
%   The RX runs its own PRBS9 (same seed as the TX) and counts bit errors,
%   exactly like the firmware will.
%   bit_hat : last decided bit (held for one symbol)
%   nerr    : bit errors so far
%   nbits   : bits decided so far
%#codegen
    persistent n I0 Q0 I1 Q1 lfsr bh ne nb
    if isempty(n)
        n = 0; I0 = 0; Q0 = 0; I1 = 0; Q1 = 0;
        lfsr = uint16(511); bh = 0; ne = 0; nb = 0;
    end
    FS = 8000; SPS = 32; F0 = 1000; F1 = 2000;

    ph0 = 2*pi*F0*n/FS;  ph1 = 2*pi*F1*n/FS;
    I0 = I0 + x*cos(ph0);  Q0 = Q0 - x*sin(ph0);
    I1 = I1 + x*cos(ph1);  Q1 = Q1 - x*sin(ph1);
    n = n + 1;

    if n >= SPS                              % end of symbol: decide
        bh = double(I1^2 + Q1^2 > I0^2 + Q0^2);
        [ref, lfsr] = prbs9_next(lfsr);
        nb = nb + 1;
        ne = ne + double(bh ~= ref);
        n = 0; I0 = 0; Q0 = 0; I1 = 0; Q1 = 0;
    end
    bit_hat = bh; nerr = ne; nbits = nb;
end

function [nb, s] = prbs9_next(s)
    nb = double(bitxor(bitget(s, 9), bitget(s, 5)));
    s  = bitand(bitor(bitshift(s, 1), uint16(nb)), uint16(511));
end
