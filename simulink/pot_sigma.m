function sigma = pot_sigma(ebn0_dB, K, PAVG)
%POT_SIGMA  Eb/N0 knob (the B10K pot on GPIO35) -> noise std in DAC codes.
%   Same formula as SIGMA_DAC in esp32_params.m and as the firmware will use:
%   sigma = A*sqrt(SPS*PAVG/(4*K*Eb/N0)), A = 48 codes, SPS = 32.
%#codegen
    sigma = 48 * sqrt(32 * PAVG / (4 * K * 10^(ebn0_dB/10)));
end
