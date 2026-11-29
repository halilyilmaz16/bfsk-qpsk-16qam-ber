function test_ee451_app
%TEST_EE451_APP Exercise the unified GUI through its real callbacks.
%   Checks: all three schemes run, 16-QAM defaults reproduce qam16_gui.m,
%   measured BER stays close to theory, invalid settings are reported and
%   the buttons recover, scheme switching keeps per-scheme settings, and the
%   app file depends only on MATLAB.
    root = fileparts(fileparts(mfilename('fullpath')));
    addpath(fullfile(root, 'gui'));
    f = ee451_ber_app(struct('Visible', 'off', 'AutoRun', true));
    cleanup = onCleanup(@() close(f)); %#ok<NASGU>

    data = getappdata(f, 'EE451Results');
    assert(numel(data.bfsk) == 3 && numel(data.qpsk) == 3 && numel(data.qam16) == 3);
    assert(isequal([data.qam16.nErr], [5629 1105 4]), ...
        '16-QAM defaults must match qam16_gui.m / qam16_experiment.m.');
    assert(isequal(data.bfsk(1).bits, data.bfsk(3).bits), 'Same bits at every Eb/N0.');
    for name = {'bfsk', 'qpsk', 'qam16'}
        r = data.(name{1});
        hit = [r.nErr] >= 400;   % about 5% standard error or better
        ratio = [r(hit).BER] ./ [r(hit).theory];
        assert(all(abs(ratio - 1) < 0.15), '%s BER is far from theory.', name{1});
    end

    find1 = @(tag) findall(f, 'Tag', tag);
    run = find1('EE451Run');  status = find1('EE451Status');
    bits = find1('EE451Bits'); fc = find1('EE451Fc');
    tbl = find1('EE451Table'); cmp = find1('EE451Compare');
    assert(size(tbl.Data, 1) == 3 && size(cmp.Data, 1) == 3);

    % Switch to 16-QAM, break the bit count, then the carrier.
    q = find1('EE451Scheme_qam16'); q.ButtonPushedFcn(q, []);
    assert(bits.Value == 40000);
    bits.Value = 42; run.ButtonPushedFcn(run, []);
    assert(startsWith(status.Text, 'Error:') && strcmp(run.Enable, 'on'));
    bits.Value = 400; fc.Value = 4.3; run.ButtonPushedFcn(run, []);
    assert(startsWith(status.Text, 'Error:') && strcmp(run.Enable, 'on'));
    fc.Value = 4;
    for j = 1:3
        e = find1(sprintf('EE451DB%d', j)); e.Value = 30;
    end
    run.ButtonPushedFcn(run, []);
    data = getappdata(f, 'EE451Results');
    assert(all([data.qam16.nErr] == 0) && contains(tbl.Data{1, 7}, 'bound'));

    % Settings are kept per scheme.
    b = find1('EE451Scheme_bfsk'); b.ButtonPushedFcn(b, []);
    assert(bits.Value == 10000);
    q.ButtonPushedFcn(q, []);
    assert(bits.Value == 400);

    dd = find1('EE451Select'); dd.Value = 3; dd.ValueChangedFcn(dd, []);
    [files, products] = matlab.codetools.requiredFilesAndProducts( ...
        fullfile(root, 'gui', 'ee451_ber_app.m'));
    assert(numel(files) == 1 && numel(products) == 1 && strcmp(products.Name, 'MATLAB'));
    fprintf('PASS: unified GUI runs all schemes, reproduces 16-QAM counts, recovers from bad input,\n');
    fprintf('      keeps per-scheme settings and depends only on base MATLAB.\n');
end
