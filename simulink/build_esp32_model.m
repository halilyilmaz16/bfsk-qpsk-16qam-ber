function mdl = build_esp32_model(mod, overwrite)
%BUILD_ESP32_MODEL Build <mod>_esp32_sim.slx: ESP32 A -> LM358 -> ESP32 B.
%   BUILD_ESP32_MODEL('bfsk' | 'qpsk' | 'qam16') builds the same block chain
%   as simulink/README.md (DAC1/DAC2 quantization, inverting summer with
%   first-order low-pass, 12-bit ADC) and puts <mod>_tx.m / <mod>_rx.m into
%   the TX and RX MATLAB Function blocks. Only those two blocks and the
%   noise level differ between the schemes.
%   An existing .slx is not replaced unless overwrite = true.

    if nargin < 1, mod = 'bfsk'; end
    if nargin < 2, overwrite = false; end
    mod  = lower(mod);
    here = fileparts(mfilename('fullpath'));
    mdl  = [mod '_esp32_sim'];
    file = fullfile(here, [mdl '.slx']);
    if exist(file, 'file') && ~overwrite
        error('%s exists. Call build_esp32_model(''%s'', true) to rebuild it.', file, mod);
    end

    MOD = mod; %#ok<NASGU>  read by esp32_params
    esp32_params;
    vars = {'TS','VREF','VMID','OPAMP_HI','FC_LPF','ADC_MID','SIGMA_DAC','T_STOP','EbN0_dB','MOD', ...
            'K','PAVG','BER_WIN'};
    for k = 1:numel(vars), assignin('base', vars{k}, eval(vars{k})); end

    if bdIsLoaded(mdl), close_system(mdl, 0); end
    new_system(mdl);
    set_param(mdl, 'SolverType', 'Variable-step', 'Solver', 'VariableStepAuto', ...
        'StopTime', 'T_STOP', ...
        'PreLoadFcn', sprintf('MOD = ''%s''; esp32_params;', mod));

    L = 'simulink/';
    blk = @(lib, name, varargin) add_block([L lib], [mdl '/' name], varargin{:});
    ln  = @(a, b) add_line(mdl, a, b, 'autorouting', 'on');

    % --- ESP32 A: TX + DAC1 -------------------------------------------------
    blk('User-Defined Functions/MATLAB Function', 'TX');
    set_chart(mdl, 'TX', fullfile(here, [mod '_tx.m']), 'TS');
    blk('Math Operations/Rounding Function', 'DAC1 round', 'Operator', 'round');
    blk('Discontinuities/Saturation', 'DAC1 8-bit', 'UpperLimit', '255', 'LowerLimit', '0');
    blk('Math Operations/Gain', 'DAC1 volts', 'Gain', 'VREF/255');
    ln('TX/1', 'DAC1 round/1'); ln('DAC1 round/1', 'DAC1 8-bit/1'); ln('DAC1 8-bit/1', 'DAC1 volts/1');

    % --- ESP32 A: noise DAC2 ------------------------------------------------
    blk('Sources/Random Number', 'Noise', 'Mean', '0', 'Variance', '1', 'Seed', '23341', 'SampleTime', 'TS');
    % Eb/N0 "pot": a Constant the Knob is bound to, so it can be turned while
    % the simulation runs. pot_sigma turns it into the noise std (codes).
    blk('Sources/Constant', 'EbN0 pot', 'Value', 'EbN0_dB', 'SampleTime', 'TS');
    blk('Sources/Constant', 'K', 'Value', 'K', 'SampleTime', 'TS');
    blk('Sources/Constant', 'PAVG', 'Value', 'PAVG', 'SampleTime', 'TS');
    blk('User-Defined Functions/MATLAB Function', 'Pot to sigma');
    set_chart(mdl, 'Pot to sigma', fullfile(here, 'pot_sigma.m'), '-1');
    ln('EbN0 pot/1', 'Pot to sigma/1'); ln('K/1', 'Pot to sigma/2'); ln('PAVG/1', 'Pot to sigma/3');
    blk('Math Operations/Product', 'Noise std');
    ln('Pot to sigma/1', 'Noise std/2');
    add_block('simulink_hmi_blocks/Knob', [mdl '/EbN0 knob [dB]']);
    set_param([mdl '/EbN0 knob [dB]'], 'Limits', [0 2 12]);
    bind = Simulink.HMI.ParamSourceInfo;
    % Bind to the variable, not the block: the Constant's Value is the
    % expression 'EbN0_dB', and a block-parameter binding needs a literal.
    bind.BlockPath = Simulink.BlockPath([mdl '/EbN0 pot']);
    bind.VarName = 'EbN0_dB';
    bind.WksType = 'base';
    set_param([mdl '/EbN0 knob [dB]'], 'Binding', bind);
    blk('Sinks/Display', 'EbN0 [dB]');
    ln('EbN0 pot/1', 'EbN0 [dB]/1');
    blk('Math Operations/Bias', 'DAC2 mid', 'Bias', '128');
    blk('Math Operations/Rounding Function', 'DAC2 round', 'Operator', 'round');
    blk('Discontinuities/Saturation', 'DAC2 8-bit', 'UpperLimit', '255', 'LowerLimit', '0');
    blk('Math Operations/Gain', 'DAC2 volts', 'Gain', 'VREF/255');
    ln('Noise/1', 'Noise std/1'); ln('Noise std/1', 'DAC2 mid/1'); ln('DAC2 mid/1', 'DAC2 round/1');
    ln('DAC2 round/1', 'DAC2 8-bit/1'); ln('DAC2 8-bit/1', 'DAC2 volts/1');

    % --- Channel: LM358 (5 V) inverting summer + Rf||Cf low-pass ----------------
    blk('Sources/Constant', '3 VMID', 'Value', '3*VMID');
    blk('Math Operations/Sum', 'Summer', 'Inputs', '+--');
    blk('Continuous/Transfer Fcn', 'Rf Cf LPF', 'Numerator', '1', 'Denominator', '[1/(2*pi*FC_LPF) 1]');
    blk('Discontinuities/Saturation', 'Op-amp rails', 'UpperLimit', 'OPAMP_HI', 'LowerLimit', '0');
    ln('3 VMID/1', 'Summer/1'); ln('DAC1 volts/1', 'Summer/2'); ln('DAC2 volts/1', 'Summer/3');
    ln('Summer/1', 'Rf Cf LPF/1'); ln('Rf Cf LPF/1', 'Op-amp rails/1');

    % --- ESP32 B: ADC + RX --------------------------------------------------
    blk('Discrete/Zero-Order Hold', 'ADC sample', 'SampleTime', '[TS TS/2]');
    blk('Math Operations/Gain', 'ADC scale', 'Gain', '4095/VREF');
    blk('Math Operations/Rounding Function', 'ADC round', 'Operator', 'round');
    blk('Discontinuities/Saturation', 'ADC 12-bit', 'UpperLimit', '4095', 'LowerLimit', '0');
    blk('Math Operations/Bias', 'DC offset', 'Bias', '-ADC_MID');
    blk('User-Defined Functions/MATLAB Function', 'RX');
    set_chart(mdl, 'RX', fullfile(here, [mod '_rx.m']), '-1');
    ln('Op-amp rails/1', 'ADC sample/1'); ln('ADC sample/1', 'ADC scale/1');
    ln('ADC scale/1', 'ADC round/1'); ln('ADC round/1', 'ADC 12-bit/1');
    ln('ADC 12-bit/1', 'DC offset/1'); ln('DC offset/1', 'RX/1');

    % --- Outputs ------------------------------------------------------------
    blk('Sinks/To Workspace', 'nerr_out', 'VariableName', 'nerr_out', 'SaveFormat', 'Array', 'MaxDataPoints', '1');
    blk('Sinks/To Workspace', 'nbits_out', 'VariableName', 'nbits_out', 'SaveFormat', 'Array', 'MaxDataPoints', '1');
    blk('Sinks/Display', 'Errors');
    blk('Sinks/Display', 'Bits');
    ln('RX/2', 'nerr_out/1'); ln('RX/3', 'nbits_out/1');
    ln('RX/2', 'Errors/1');   ln('RX/3', 'Bits/1');

    % Live BER over the last BER_WIN samples, so the display follows the knob
    blk('Discrete/Delay', 'nerr old', 'DelayLength', 'BER_WIN');
    blk('Discrete/Delay', 'nbits old', 'DelayLength', 'BER_WIN');
    blk('User-Defined Functions/MATLAB Function', 'Window BER');
    set_chart(mdl, 'Window BER', fullfile(here, 'win_ber.m'), '-1');
    blk('Sinks/Display', 'BER (last 4 s)', 'Format', 'short_e');
    ln('RX/2', 'nerr old/1'); ln('RX/3', 'nbits old/1');
    ln('RX/2', 'Window BER/1'); ln('RX/3', 'Window BER/2');
    ln('nerr old/1', 'Window BER/3'); ln('nbits old/1', 'Window BER/4');
    ln('Window BER/1', 'BER (last 4 s)/1');

    blk('Sinks/Scope', 'Waveforms', 'NumInputPorts', '3');
    ln('DAC1 volts/1', 'Waveforms/1'); ln('Op-amp rails/1', 'Waveforms/2'); ln('DC offset/1', 'Waveforms/3');
    blk('Discrete/Delay', 'One symbol', 'DelayLength', '32', 'SampleTime', 'TS');
    blk('Sinks/Scope', 'TX vs RX', 'NumInputPorts', '2');
    ln('TX/2', 'One symbol/1'); ln('One symbol/1', 'TX vs RX/1'); ln('RX/1', 'TX vs RX/2');

    Simulink.BlockDiagram.arrangeSystem(mdl);
    save_system(mdl, file);
    fprintf('Built %s\n', file);
end

function set_chart(mdl, name, codeFile, sampleTime)
%   Put the code of codeFile into a MATLAB Function block and set its rate.
    cfg = get_param([mdl '/' name], 'MATLABFunctionConfiguration');
    cfg.FunctionScript = fileread(codeFile);
    if strcmp(sampleTime, '-1')
        cfg.UpdateMethod = 'Inherited';
    else
        cfg.UpdateMethod = 'Discrete';      % otherwise TX runs at every solver step
        cfg.SampleTime = sampleTime;
    end
end
