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

    % Error strip range: start bit, length, paging, next error.
    b.ButtonPushedFcn(b, []);                       % BFSK, 10000 bits
    start = find1('EE451StripStart'); len = find1('EE451StripLength');
    dd.Value = 1; dd.ValueChangedFcn(dd, []);
    len.Value = 100; len.ValueChangedFcn(len, []);
    start.Value = 5000; start.ValueChangedFcn(start, []);
    ax = findall(f, 'Type', 'axes'); strip = [];
    for j = 1:numel(ax)
        if contains(strjoin(cellstr(ax(j).Title.String)), 'Where are the errors'), strip = ax(j); end
    end
    assert(isequal(strip.XLim, [4999.5 5099.5]) && contains(strip.Title.String, 'bits 5000–5099'));
    nxt = find1('EE451StripNext'); nxt.ButtonPushedFcn(nxt, []);
    assert(start.Value == 5100);
    prv = find1('EE451StripPrev'); prv.ButtonPushedFcn(prv, []);
    assert(start.Value == 5000);
    len.Value = 200; len.ValueChangedFcn(len, []);
    assert(start.Value == 5000, 'Changing the length must keep the start bit.');
    len.Value = 100; len.ValueChangedFcn(len, []);
    start.Value = 1e6; start.ValueChangedFcn(start, []);
    assert(start.Value == 9901, 'Start must be clamped to the last full window.');
    data = getappdata(f, 'EE451Results'); one = data.bfsk(1);
    wrong = find(one.bits ~= one.bits_hat);
    start.Value = 1; start.ValueChangedFcn(start, []);
    ne = find1('EE451StripNextError'); ne.ButtonPushedFcn(ne, []);
    k = wrong(find(wrong > 100, 1));
    assert(start.Value <= k && k <= start.Value + 99, 'Next error must be inside the window.');

    % Monte Carlo tab: 0.01 dB grid, close to theory, bad range recovers.
    set1 = @(tag, v) set(find1(tag), 'Value', v);
    set1('EE451MCFrom', 0); set1('EE451MCTo', 2); set1('EE451MCStep', 0.01);
    set1('EE451MCMaxBits', 20000);
    go = find1('EE451MCRun'); go.ButtonPushedFcn(go, []);
    m = getappdata(f, 'EE451MonteCarlo');
    assert(numel(m) == 3 && all(arrayfun(@(o) numel(o.dB), m) == 201));
    assert(max(abs(diff(m(1).dB) - 0.01)) < 1e-9 && all([m.nBits] > 0));
    for j = 1:3
        ratio = sum(m(j).nErr) / sum(m(j).nBits .* m(j).theory);
        assert(abs(ratio - 1) < 0.02, '%s Monte Carlo is far from theory.', m(j).name);
    end
    stop = find1('EE451MCStop'); save1 = find1('EE451MCSave');
    assert(strcmp(go.Enable, 'on') && strcmp(stop.Enable, 'off') && strcmp(save1.Enable, 'on'));
    set1('EE451MCTo', -5); go.ButtonPushedFcn(go, []);
    assert(startsWith(status.Text, 'Error:') && strcmp(go.Enable, 'on'));

    [files, products] = matlab.codetools.requiredFilesAndProducts( ...
        fullfile(root, 'gui', 'ee451_ber_app.m'));
    assert(numel(files) == 1 && numel(products) == 1 && strcmp(products.Name, 'MATLAB'));
    fprintf('PASS: unified GUI runs all schemes, reproduces 16-QAM counts, recovers from bad input,\n');
    fprintf('      keeps per-scheme settings, moves the error strip window and depends only on base MATLAB.\n');
end
