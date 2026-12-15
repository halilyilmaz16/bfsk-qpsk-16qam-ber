%BFSK_PARAMS Parameters for the BFSK ESP32 Simulink model (bfsk_esp32_sim.slx).
%   Run this before opening/simulating the model. The values match
%   hardware/README.md (fs = 8 kHz, 250 baud, tones 1 kHz / 2 kHz,
%   DAC 128 +- 48 codes, LM358 summer (5 V) with fc ~ 4.8 kHz, 12-bit ADC).

FS     = 8000;          % sample rate [Hz] (DAC update and ADC sampling)
SPS    = 32;            % samples per bit -> 250 bit/s
TS     = 1/FS;          % sample time used by every discrete block
A_DAC  = 48;            % tone amplitude in DAC codes (128 +- 48 ~ +-0.62 V)
VREF   = 3.3;           % DAC/ADC full scale [V]
VMID   = 1.65;          % op-amp reference (R6/R7 divider + U1B follower)
OPAMP_HI = 5 - 1.5;     % LM358 on 5 V: output tops out ~1.5 V below VCC
FC_LPF = 1/(2*pi*10e3*3.3e-9);   % Rf = 10k, Cf = 3.3 nF -> ~4.82 kHz
ADC_MID = 2048;         % ADC code at 1.65 V, subtracted before the correlators

if ~exist('EbN0_dB', 'var'), EbN0_dB = 10; end   % sweep script overrides this
if ~exist('NBITS', 'var'),   NBITS   = 10000; end

% Noise std in DAC codes. Per sample: signal power A^2/2, Eb = SPS*A^2/2,
% real AWGN with variance s^2 has N0 = 2*s^2  =>  s = A*sqrt(SPS/(4*Eb/N0)).
SIGMA_DAC = A_DAC * sqrt(SPS / (4 * 10^(EbN0_dB/10)));

T_STOP = NBITS * SPS / FS;   % simulation stop time [s]
