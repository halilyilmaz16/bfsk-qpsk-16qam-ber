function [sym_hat, nerr, nbits] = qpsk_rx(x)
%QPSK_RX  ESP32 B, QPSK: one call = one ADC sample (x = ADC code - 2048).
%   Paste into the RX MATLAB Function block (sample time -1).
%   z = sum over a symbol of x*exp(-j*w*n) gives (A*SPS/2)*(I + jQ),
%   rotated and scaled by the channel (MCP6002 phase shift, ADC timing).
%   The first NTR symbols are a training block: the RX knows them (it runs
%   the same PRBS9 as the TX) and estimates the complex channel gain
%   h = sum(z*conj(s)) / sum(|s|^2). After that every z is divided by h and
%   sliced. Errors are counted only after training.
%#codegen
    persistent n zi zq lfsr hacc pacc h sh ne nb ns
    if isempty(n)
        n = 0; zi = 0; zq = 0; lfsr = uint16(511);
        hacc = complex(0, 0); pacc = 0; h = complex(1, 0);
        sh = 0; ne = 0; nb = 0; ns = 0;
    end
    FS = 8000; SPS = 32; FC = 1000; NTR = 32; K = 2;

    w = 2*pi*FC*n/FS;
    zi = zi + x*cos(w);
    zq = zq - x*sin(w);
    n = n + 1;

    if n >= SPS
        z = complex(zi, zq);
        [I, Q, sref, lfsr] = next_symbol(lfsr);
        s = complex(I, Q);
        ns = ns + 1;
        if ns <= NTR
            hacc = hacc + z*conj(s);
            pacc = pacc + abs(s)^2;
            h = hacc / pacc;
            sh = sref;
        else
            [sh, ~, ~] = slice(z / h);
            ne = ne + sum(double(bitget(bitxor(uint8(sh), uint8(sref)), 1:K)));
            nb = nb + K;
        end
        n = 0; zi = 0; zq = 0;
    end
    sym_hat = sh; nerr = ne; nbits = nb;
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

function [sy, I, Q] = slice(z)
    b1 = double(real(z) < 0);  b2 = double(imag(z) < 0);
    sy = 2*b1 + b2;
    I = (1 - 2*b1)/sqrt(2);  Q = (1 - 2*b2)/sqrt(2);
end
