function ber = win_ber(nerr, nbits, nerr_old, nbits_old)
%WIN_BER  BER over a sliding window: errors and bits counted since the
%   delayed copies (BER_WIN samples ago), so the display follows the knob.
%#codegen
    d = nbits - nbits_old;
    if d < 1
        ber = 0;
    else
        ber = (nerr - nerr_old) / d;
    end
end
