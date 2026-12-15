%ESP32_PARAMS Parameters for the ESP32 modem Simulink models, all schemes.
%   Set MOD = 'bfsk' | 'qpsk' | 'qam16' (default 'bfsk') and EbN0_dB before
%   calling. Same hardware numbers as bfsk_params.m; only the noise std
%   changes with the scheme, because Eb depends on bits per symbol (K) and
%   on the average symbol power (PAVG, with the peak fixed at A_DAC).
%
%   Per sample: signal power A^2*PAVG/2, Eb = SPS*A^2*PAVG/(2K),
%   real noise variance s^2 gives N0 = 2 s^2  =>  s = A*sqrt(SPS*PAVG/(4*K*Eb/N0)).

if ~exist('MOD', 'var'),     MOD = 'bfsk'; end
if ~exist('EbN0_dB', 'var'), EbN0_dB = 10; end
if ~exist('NBITS', 'var'),   NBITS = 10000; end

FS = 8000; SPS = 32; TS = 1/FS;
A_DAC = 48; VREF = 3.3; VMID = 1.65; ADC_MID = 2048;
OPAMP_HI = 5 - 1.5;     % LM358 on 5 V: output tops out ~1.5 V below VCC
FC_LPF = 1/(2*pi*10e3*3.3e-9);

switch lower(MOD)
    case 'bfsk',  K = 1; PAVG = 1;       THEORY = 'bfsk';
    case 'qpsk',  K = 2; PAVG = 1;       THEORY = 'qpsk';
    case 'qam16', K = 4; PAVG = 10/18;   THEORY = 'qam16';   % corners at |s| = 1
    otherwise, error('esp32_params: MOD must be bfsk, qpsk or qam16');
end
NTR = 32 * (~strcmpi(MOD, 'bfsk'));      % training symbols in qpsk_rx / qam16_rx

SIGMA_DAC = A_DAC * sqrt(SPS * PAVG / (4 * K * 10^(EbN0_dB/10)));
T_STOP = (ceil(NBITS / K) + NTR + 1) * SPS / FS;
BER_WIN = 4 * FS;        % live BER display window: last 4 s of simulated time
