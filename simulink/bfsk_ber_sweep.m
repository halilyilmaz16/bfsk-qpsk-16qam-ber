%BFSK_BER_SWEEP Run bfsk_esp32_sim.slx over Eb/N0 and plot BER vs theory.
%   Needs the model built as described in simulink/README.md, with the RX
%   block's nerr and nbits outputs going to "To Workspace" blocks named
%   nerr_out and nbits_out (Save format: Array, Limit data points: 1).

model = 'bfsk_esp32_sim';
here  = fileparts(mfilename('fullpath'));
addpath(here, fullfile(here, '..', 'src'));

EbN0_list = 0:2:12;
NBITS = 10000;
ber = nan(size(EbN0_list));

load_system(model);
for k = 1:numel(EbN0_list)
    EbN0_dB = EbN0_list(k);
    bfsk_params;                                   % recomputes SIGMA_DAC, T_STOP
    in = Simulink.SimulationInput(model);
    in = in.setVariable('SIGMA_DAC', SIGMA_DAC);
    in = in.setVariable('EbN0_dB', EbN0_dB);
    in = in.setModelParameter('StopTime', num2str(T_STOP));
    out = sim(in);
    ne = out.nerr_out(end); nb = out.nbits_out(end);
    ber(k) = ne / nb;
    fprintf('Eb/N0 = %4.1f dB : %6d / %6d errors, BER = %.3g\n', EbN0_dB, ne, nb, ber(k));
end

EbN0_fine = 0:0.1:12;
figure; semilogy(EbN0_fine, ber_theory('bfsk', EbN0_fine), 'k-', 'LineWidth', 1.2); hold on;
semilogy(EbN0_list, ber, 'o', 'MarkerFaceColor', 'auto');
grid on; xlabel('E_b/N_0 [dB]'); ylabel('BER'); ylim([1e-5 1]);
legend('Teori: 0.5 e^{-E_b/2N_0}', 'Simulink (DAC + MCP6002 + ADC)', 'Location', 'southwest');
title('BFSK, ESP32 donanim modeli');
