%BER_SWEEP_ALL Run the three ESP32 models over Eb/N0 and plot BER vs theory.
%   Builds any missing model with build_esp32_model first.

here = fileparts(mfilename('fullpath'));
addpath(here, fullfile(here, '..', 'src'));

mods = {'bfsk', 'qpsk', 'qam16'};
EbN0_list = 0:2:12;
NBITS = 20000;
ber = nan(numel(mods), numel(EbN0_list));

for m = 1:numel(mods)
    MOD = mods{m};
    mdl = [MOD '_esp32_sim'];
    if ~exist(fullfile(here, [mdl '.slx']), 'file'), build_esp32_model(MOD); end
    load_system(fullfile(here, [mdl '.slx']));
    for k = 1:numel(EbN0_list)
        EbN0_dB = EbN0_list(k);
        esp32_params;
        in = Simulink.SimulationInput(mdl);
        in = in.setVariable('SIGMA_DAC', SIGMA_DAC);
        in = in.setVariable('EbN0_dB', EbN0_dB);      % drives the Eb/N0 pot block
        in = in.setModelParameter('StopTime', num2str(T_STOP));
        out = sim(in);
        ber(m, k) = out.nerr_out(end) / out.nbits_out(end);
        fprintf('%-5s Eb/N0 = %4.1f dB : BER = %.3g (%d bits)\n', MOD, EbN0_dB, ber(m, k), out.nbits_out(end));
    end
end

f = 0:0.1:12; c = lines(3);
figure; hold on; grid on; set(gca, 'YScale', 'log');
for m = 1:numel(mods)
    semilogy(f, ber_theory(mods{m}, f), '-', 'Color', c(m,:), 'HandleVisibility', 'off');
    semilogy(EbN0_list, ber(m,:), 'o', 'Color', c(m,:), 'MarkerFaceColor', c(m,:), ...
        'DisplayName', upper(mods{m}));
end
xlabel('E_b/N_0 [dB]'); ylabel('BER'); ylim([1e-5 1]);
legend('Location', 'southwest');
title('ESP32 donanim modeli (noktalar) ve teori (cizgiler)');
