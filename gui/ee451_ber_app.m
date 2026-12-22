function fig = ee451_ber_app(options)
%EE451_BER_APP One window for the BFSK, QPSK and 16-QAM BER experiments.
%
%   ee451_ber_app            opens the app (or run start_app from the root).
%   fig = ee451_ber_app(opts) with an options struct:
%       .Scheme     'bfsk' (default), 'qpsk' or 'qam16'
%       .Visible    'on' (default) or 'off'
%       .AutoRun    true runs all three schemes once at start (default false)
%       .ExportDir  folder for PNG snapshots after AutoRun (default '')
%   Results: getappdata(fig,'EE451Results') -> struct with fields
%   bfsk, qpsk, qam16 (each a 1x3 struct array, one entry per Eb/N0).
%   Monte Carlo sweep: getappdata(fig,'EE451MonteCarlo') -> struct array with
%   one entry per scheme (dB, nErr, nBits, ber, theory vectors).
%
%   Self-contained: one file, base MATLAB only (no toolboxes, no src/).
%   Every scheme uses the same idea:
%       bits -> real passband transmitter -> AWGN channel
%            -> correlator receiver -> decision -> bit errors -> BER
%   BFSK : two tones f1 = 9 Hz (bit 1), f2 = 3 Hz (bit 0), coherent
%          correlators, d = z1 - z2 > 0 -> 1. Same chain as ber_gui.m.
%   QPSK : Gray I/Q, I*cos(2*pi*fc*t) - Q*sin(2*pi*fc*t), sign decisions.
%   16QAM: Gray 4-PAM per axis, same carrier and correlators, thresholds
%          -2, 0, +2. Same chain and random streams as qam16_experiment.m,
%          so the default 16-QAM run reproduces qam16_gui.m exactly.
%   Each scheme's three experiments use the same bits and the same standard
%   noise samples (seeded RandStream); only the noise amplitude changes.
%   The Monte Carlo tab instead draws new bits and new noise at every Eb/N0
%   point (default step 0.01 dB), so its points are independent trials.

    if nargin < 1, options = struct(); end
    options = app_options(options);

    C = palette();
    S = scheme_list(C);
    settings = {S.defaults};
    results = {[], [], []};
    sel = [1 1 1];
    stripFirst = 1;     % first bit shown in the error strip
    cur = find(strcmp({S.key}, options.Scheme));
    mc = [];            % last Monte Carlo sweep (one struct per scheme)
    mcStop = false;     % set by the Stop button, read inside the sweep

    % ======================= WINDOW =======================
    fig = uifigure('Name', 'EE451 BER Lab: BFSK, QPSK, 16-QAM', ...
        'Position', [40 40 1440 880], 'Visible', options.Visible, ...
        'Color', C.bg, 'Tag', 'EE451Figure');
    if isprop(fig, 'Theme')
        try
            fig.Theme = 'light';   % the custom palette below is a light design
        catch
        end
    end
    publish_results();

    root = uigridlayout(fig, [2 1]);
    root.RowHeight = {72, '1x'};
    root.Padding = [0 0 0 0];
    root.RowSpacing = 0;
    set_bg(root, C.bg);

    % ---------- header ----------
    header = uipanel(root, 'BorderType', 'none', 'BackgroundColor', C.header);
    header.Layout.Row = 1;
    H = uigridlayout(header, [2 2]);
    H.ColumnWidth = {'1x', 420};
    H.RowHeight = {30, 20};
    H.Padding = [22 9 22 9];
    H.RowSpacing = 2;
    set_bg(H, C.header);
    lb = uilabel(H, 'Text', 'EE451 Digital Modulation Lab', 'FontSize', 22, ...
        'FontWeight', 'bold', 'FontColor', [1 1 1]);
    lb.Layout.Row = 1; lb.Layout.Column = 1;
    lb = uilabel(H, 'FontColor', C.headerMuted, 'Text', ...
        ['BFSK · QPSK · 16-QAM over AWGN:  bits → modulator → noisy channel → ' ...
         'correlator receiver → BER']);
    lb.Layout.Row = 2; lb.Layout.Column = 1;
    lb = uilabel(H, 'Text', 'IZTECH · EE451 Communications · Fall 2026', ...
        'FontColor', [1 1 1], 'FontWeight', 'bold', 'HorizontalAlignment', 'right');
    lb.Layout.Row = 1; lb.Layout.Column = 2;
    lb = uilabel(H, 'Text', 'Halil Yılmaz (BFSK) · Atlas Ferhan (QPSK) · Emir Dündar (16-QAM)', ...
        'FontColor', C.headerMuted, 'HorizontalAlignment', 'right');
    lb.Layout.Row = 2; lb.Layout.Column = 2;

    % ---------- body: settings card + result tabs ----------
    body = uigridlayout(root, [1 2]);
    body.Layout.Row = 2;
    body.ColumnWidth = {330, '1x'};
    body.Padding = [12 12 12 12];
    body.ColumnSpacing = 12;
    set_bg(body, C.bg);

    side = uipanel(body, 'BackgroundColor', C.card, 'BorderType', 'line');
    side.Layout.Column = 1;
    L = uigridlayout(side, [14 1]);
    L.RowHeight = {18, 46, 40, 18, 28, 18, 28, 18, 50, 28, 50, 44, 38, '1x'};
    L.RowSpacing = 7;
    L.Padding = [14 12 14 12];
    set_bg(L, C.card);

    section_label(L, 1, 'MODULATION SCHEME');
    SB = uigridlayout(L, [1 3]);
    SB.Layout.Row = 2; SB.Padding = [0 0 0 0]; SB.ColumnSpacing = 6;
    set_bg(SB, C.card);
    schemeBtn = gobjects(1, 3);
    for i = 1:3
        schemeBtn(i) = uibutton(SB, 'Text', S(i).name, 'FontSize', 15, ...
            'FontWeight', 'bold', 'Tag', ['EE451Scheme_' S(i).key], ...
            'ButtonPushedFcn', @(~, ~) select_scheme(i));
    end
    descLabel = uilabel(L, 'Text', '', 'WordWrap', 'on', 'FontColor', C.muted);
    descLabel.Layout.Row = 3;

    section_label(L, 4, '1) BITS TO SEND');
    bitsEdit = uieditfield(L, 'numeric', 'Value', 1000, 'Limits', [1 4e6], ...
        'RoundFractionalValues', 'on', 'ValueDisplayFormat', '%d bits', ...
        'Tag', 'EE451Bits', 'ValueChangedFcn', @(~, ~) settings_info());
    bitsEdit.Layout.Row = 5;

    section_label(L, 6, '2) NOISE: THREE Eb/N0 VALUES (dB)');
    G3 = uigridlayout(L, [1 3]);
    G3.Layout.Row = 7; G3.Padding = [0 0 0 0]; G3.ColumnSpacing = 6;
    set_bg(G3, C.card);
    dbEdit = gobjects(1, 3);
    for k = 1:3
        dbEdit(k) = uieditfield(G3, 'numeric', 'Value', 0, 'Limits', [-10 30], ...
            'ValueDisplayFormat', '%g dB', 'Tag', sprintf('EE451DB%d', k));
    end

    section_label(L, 8, '3) SIGNAL');
    GS = uigridlayout(L, [2 3]);
    GS.Layout.Row = 9; GS.Padding = [0 0 0 0];
    GS.RowHeight = {18, 26}; GS.RowSpacing = 2; GS.ColumnSpacing = 6;
    set_bg(GS, C.card);
    tLabel = uilabel(GS, 'Text', 'Ts', 'FontColor', C.muted);
    tLabel.Layout.Row = 1; tLabel.Layout.Column = 1;
    lb = uilabel(GS, 'Text', 'fs: sample rate', 'FontColor', C.muted);
    lb.Layout.Row = 1; lb.Layout.Column = 2;
    fcLabel = uilabel(GS, 'Text', 'fc: carrier', 'FontColor', C.muted);
    fcLabel.Layout.Row = 1; fcLabel.Layout.Column = 3;
    tEdit = uieditfield(GS, 'numeric', 'Value', 1, 'Limits', [eps Inf], ...
        'ValueDisplayFormat', '%g s', 'Tag', 'EE451T', ...
        'ValueChangedFcn', @(~, ~) settings_info());
    tEdit.Layout.Row = 2; tEdit.Layout.Column = 1;
    fsEdit = uieditfield(GS, 'numeric', 'Value', 100, 'Limits', [eps Inf], ...
        'ValueDisplayFormat', '%g Hz', 'Tag', 'EE451Fs', ...
        'ValueChangedFcn', @(~, ~) settings_info());
    fsEdit.Layout.Row = 2; fsEdit.Layout.Column = 2;
    fcEdit = uieditfield(GS, 'numeric', 'Value', 4, 'Limits', [eps Inf], ...
        'ValueDisplayFormat', '%g Hz', 'Tag', 'EE451Fc', ...
        'ValueChangedFcn', @(~, ~) settings_info());
    fcEdit.Layout.Row = 2; fcEdit.Layout.Column = 3;
    toneLabel = uilabel(GS, 'Text', '', 'FontColor', C.text, 'FontWeight', 'bold');
    toneLabel.Layout.Row = 2; toneLabel.Layout.Column = 3;

    GSeed = uigridlayout(L, [1 2]);
    GSeed.Layout.Row = 10; GSeed.Padding = [0 0 0 0];
    set_bg(GSeed, C.card);
    uilabel(GSeed, 'Text', 'Random seed (same bits & noise)', 'FontColor', C.muted);
    seedEdit = uieditfield(GSeed, 'numeric', 'Value', 16, 'Limits', [0 2^32-2], ...
        'RoundFractionalValues', 'on', 'ValueDisplayFormat', '%d', 'Tag', 'EE451Seed');

    infoLabel = uilabel(L, 'Text', '', 'WordWrap', 'on', 'FontSize', 11);
    infoLabel.Layout.Row = 11;

    GB = uigridlayout(L, [1 2]);
    GB.Layout.Row = 12; GB.Padding = [0 0 0 0];
    GB.ColumnWidth = {'1x', 104}; GB.ColumnSpacing = 6;
    set_bg(GB, C.card);
    runBtn = uibutton(GB, 'Text', 'Run', 'FontSize', 15, 'FontWeight', 'bold', ...
        'FontColor', [1 1 1], 'Tag', 'EE451Run', 'ButtonPushedFcn', @(~, ~) run_current());
    runAllBtn = uibutton(GB, 'Text', 'Run all 3', 'FontSize', 13, ...
        'FontWeight', 'bold', 'BackgroundColor', C.header, 'FontColor', [1 1 1], ...
        'Tag', 'EE451RunAll', 'ButtonPushedFcn', @(~, ~) run_all());

    status = uilabel(L, 'Text', 'Pick a scheme, check the settings, press Run.', ...
        'WordWrap', 'on', 'FontColor', C.muted, 'Tag', 'EE451Status');
    status.Layout.Row = 13;
    helpArea = uitextarea(L, 'Editable', 'off', 'Value', {''}, ...
        'FontColor', C.text, 'BackgroundColor', C.soft);
    helpArea.Layout.Row = 14;

    % ---------- tabs ----------
    tabs = uitabgroup(body);
    tabs.Layout.Column = 2;
    tabExp = uitab(tabs, 'Title', '  Experiment  ', 'BackgroundColor', C.card);
    tabSig = uitab(tabs, 'Title', '  Signals  ', 'BackgroundColor', C.card);
    tabCmp = uitab(tabs, 'Title', '  Compare schemes  ', 'BackgroundColor', C.card);
    tabMC = uitab(tabs, 'Title', '  Monte Carlo  ', 'BackgroundColor', C.card);
    tabAbout = uitab(tabs, 'Title', '  About  ', 'BackgroundColor', C.card);

    E = uigridlayout(tabExp, [4 2]);
    E.RowHeight = {'1x', 132, 30, 84};
    E.Padding = [10 10 10 10];
    set_bg(E, C.card);
    axBer = uiaxes(E); axBer.Layout.Row = 1; axBer.Layout.Column = 1;
    axDiag = uiaxes(E); axDiag.Layout.Row = 1; axDiag.Layout.Column = 2;
    tbl = uitable(E, 'ColumnName', {'Eb/N0 (dB)', 'Bits sent', 'Bit errors', ...
        'Measured BER', 'Theory BER', 'SER', 'Interpretation'}, ...
        'ColumnWidth', {85, 90, 80, 105, 100, 95, 'auto'}, 'RowName', {}, ...
        'Tag', 'EE451Table');
    tbl.Layout.Row = 2; tbl.Layout.Column = [1 2];
    GD = uigridlayout(E, [1 10]);
    GD.Layout.Row = 3; GD.Layout.Column = [1 2];
    GD.Padding = [0 0 0 0]; GD.ColumnSpacing = 6;
    GD.ColumnWidth = {130, 170, '1x', 128, 80, 40, 72, 34, 34, 96};
    set_bg(GD, C.card);
    lb = uilabel(GD, 'Text', 'Inspect experiment:', 'FontWeight', 'bold', ...
        'HorizontalAlignment', 'right');
    lb.Layout.Column = 1;
    dd = uidropdown(GD, 'Items', {'(press Run first)'}, 'Enable', 'off', ...
        'Tag', 'EE451Select', 'ValueChangedFcn', @(src, ~) show_experiment(src.Value));
    dd.Layout.Column = 2;
    % Error strip window: start bit, length, page back/forward, jump to next error.
    lb = uilabel(GD, 'Text', 'Error strip from bit:', 'FontWeight', 'bold', ...
        'HorizontalAlignment', 'right');
    lb.Layout.Column = 4;
    stripStart = uieditfield(GD, 'numeric', 'Value', 1, 'Limits', [1 4e6], ...
        'RoundFractionalValues', 'on', 'ValueDisplayFormat', '%d', 'Enable', 'off', ...
        'Tag', 'EE451StripStart', 'ValueChangedFcn', @(src, ~) strip_show(src.Value));
    stripStart.Layout.Column = 5;
    lb = uilabel(GD, 'Text', 'show', 'HorizontalAlignment', 'right');
    lb.Layout.Column = 6;
    stripLen = uidropdown(GD, 'Items', {'50', '100', '200', '500', '1000'}, ...
        'ItemsData', [50 100 200 500 1000], 'Value', 200, 'Enable', 'off', ...
        'Tag', 'EE451StripLength', 'ValueChangedFcn', @(~, ~) strip_page(0));
    stripLen.Layout.Column = 7;
    stripPrev = uibutton(GD, 'Text', '◀', 'Enable', 'off', 'Tag', 'EE451StripPrev', ...
        'Tooltip', 'previous bits', 'ButtonPushedFcn', @(~, ~) strip_page(-1));
    stripPrev.Layout.Column = 8;
    stripNext = uibutton(GD, 'Text', '▶', 'Enable', 'off', 'Tag', 'EE451StripNext', ...
        'Tooltip', 'next bits', 'ButtonPushedFcn', @(~, ~) strip_page(1));
    stripNext.Layout.Column = 9;
    stripErr = uibutton(GD, 'Text', 'Next error ▶|', 'Enable', 'off', ...
        'Tag', 'EE451StripNextError', 'Tooltip', 'jump to the next wrong bit after this window', ...
        'ButtonPushedFcn', @(~, ~) strip_next_error());
    stripErr.Layout.Column = 10;
    axStrip = uiaxes(E); axStrip.Layout.Row = 4; axStrip.Layout.Column = [1 2];

    G = uigridlayout(tabSig, [2 2]);
    G.RowHeight = {'1x', '1x'};
    G.Padding = [10 10 10 10];
    set_bg(G, C.card);
    axA = uiaxes(G); axA.Layout.Row = 1; axA.Layout.Column = 1;
    axB = uiaxes(G); axB.Layout.Row = 1; axB.Layout.Column = 2;
    axWave = uiaxes(G); axWave.Layout.Row = 2; axWave.Layout.Column = [1 2];

    K = uigridlayout(tabCmp, [3 3]);
    K.RowHeight = {'1x', 190, 118};
    K.Padding = [10 10 10 10];
    set_bg(K, C.card);
    axCmp = uiaxes(K); axCmp.Layout.Row = 1; axCmp.Layout.Column = [1 3];
    axSpace = gobjects(1, 3);
    for i = 1:3
        axSpace(i) = uiaxes(K);
        axSpace(i).Layout.Row = 2; axSpace(i).Layout.Column = i;
    end
    cmpTbl = uitable(K, 'ColumnName', {'Scheme', 'Bits/symbol', ...
        'Eb/N0 for BER = 1e-3 (theory)', 'vs QPSK', 'Last run (middle Eb/N0)'}, ...
        'ColumnWidth', {150, 90, 190, 80, 'auto'}, 'RowName', {}, 'Tag', 'EE451Compare');
    cmpTbl.Layout.Row = 3; cmpTbl.Layout.Column = [1 3];

    M = uigridlayout(tabMC, [4 1]);
    M.RowHeight = {50, 22, '1x', 118};
    M.Padding = [10 10 10 10];
    set_bg(M, C.card);
    MF = uigridlayout(M, [2 9]);
    MF.Layout.Row = 1; MF.Padding = [0 0 0 0];
    MF.RowHeight = {18, 26}; MF.RowSpacing = 2; MF.ColumnSpacing = 6;
    MF.ColumnWidth = {110, 72, 72, 72, 100, 110, '1x', 62, 72};
    set_bg(MF, C.card);
    mcNames = {'Schemes', 'from (dB)', 'to (dB)', 'step (dB)', 'min. errors', 'max. bits/point'};
    for i = 1:6
        lb = uilabel(MF, 'Text', mcNames{i}, 'FontColor', C.muted);
        lb.Layout.Row = 1; lb.Layout.Column = i;
    end
    mcScheme = uidropdown(MF, 'Items', [{'All three'}, {S.name}], 'ItemsData', 0:3, ...
        'Value', 0, 'Tag', 'EE451MCScheme');
    mcScheme.Layout.Row = 2; mcScheme.Layout.Column = 1;
    mcFrom = mc_field(2, 0, [-10 30], '%g', 'EE451MCFrom', 'off');
    mcTo = mc_field(3, 12, [-10 30], '%g', 'EE451MCTo', 'off');
    mcStep = mc_field(4, 0.01, [0.001 10], '%g', 'EE451MCStep', 'off');
    mcMinErr = mc_field(5, 200, [1 1e6], '%d', 'EE451MCMinErrors', 'on');
    mcMaxBits = mc_field(6, 1e6, [100 1e9], '%d', 'EE451MCMaxBits', 'on');
    mcRunBtn = uibutton(MF, 'Text', 'Run Monte Carlo', 'FontWeight', 'bold', ...
        'BackgroundColor', C.header, 'FontColor', [1 1 1], 'Tag', 'EE451MCRun', ...
        'ButtonPushedFcn', @(~, ~) run_monte_carlo());
    mcRunBtn.Layout.Row = 2; mcRunBtn.Layout.Column = 7;
    mcStopBtn = uibutton(MF, 'Text', 'Stop', 'Enable', 'off', 'Tag', 'EE451MCStop', ...
        'ButtonPushedFcn', @(~, ~) stop_monte_carlo());
    mcStopBtn.Layout.Row = 2; mcStopBtn.Layout.Column = 8;
    mcSaveBtn = uibutton(MF, 'Text', 'Save...', 'Enable', 'off', 'Tag', 'EE451MCSave', ...
        'Tooltip', 'save the points as CSV and the plot as PNG', ...
        'ButtonPushedFcn', @(~, ~) save_monte_carlo());
    mcSaveBtn.Layout.Row = 2; mcSaveBtn.Layout.Column = 9;
    mcInfo = uilabel(M, 'FontColor', C.muted, 'Tag', 'EE451MCInfo', 'Text', ...
        ['Each point: new random bits + new noise → count errors until "min. errors" ' ...
         'or "max. bits" → BER = errors / bits.']);
    mcInfo.Layout.Row = 2;
    axMC = uiaxes(M); axMC.Layout.Row = 3;
    mcTbl = uitable(M, 'ColumnName', {'Scheme', 'Points', 'Bits simulated', 'Bit errors', ...
        'Errors / expected by theory', 'Points with 0 errors', ...
        'Eb/N0 at BER = 1e-3: simulated', 'theory'}, 'RowName', {}, 'Tag', 'EE451MCTable');
    mcTbl.Layout.Row = 4;

    A = uigridlayout(tabAbout, [1 1]);
    A.Padding = [14 14 14 14];
    set_bg(A, C.card);
    uitextarea(A, 'Editable', 'off', 'FontSize', 13, 'Value', about_text(), ...
        'BackgroundColor', C.card, 'FontColor', C.text);

    % ---------- initial state ----------
    for i = 1:3
        draw_signal_space(axSpace(i), S(i), C);
    end
    apply_scheme();
    draw_compare();
    draw_monte_carlo();

    if options.AutoRun
        run_all();
        if ~isempty(options.ExportDir)
            export_snapshots();
        end
    end

    % ======================= CALLBACKS =======================
    function select_scheme(i)
        if i == cur, return; end
        store_fields();
        cur = i;
        apply_scheme();
    end

    function apply_scheme()
        s = S(cur);
        for j = 1:3
            if j == cur
                schemeBtn(j).BackgroundColor = S(j).accent;
                schemeBtn(j).FontColor = [1 1 1];
            else
                schemeBtn(j).BackgroundColor = C.soft;
                schemeBtn(j).FontColor = C.text;
            end
        end
        descLabel.Text = s.tagline;
        p = settings{cur};
        bitsEdit.Value = p.N;
        for j = 1:3
            dbEdit(j).Value = p.dB(j);
        end
        tEdit.Value = p.T;
        fsEdit.Value = p.Fs;
        fcEdit.Value = p.Fc;
        seedEdit.Value = p.Seed;
        if strcmp(s.key, 'bfsk')
            tLabel.Text = 'Tb: bit time';
            fcLabel.Text = 'tones f1 / f2';
            fcEdit.Visible = 'off';
            toneLabel.Visible = 'on';
            toneLabel.Text = sprintf('%g / %g Hz', s.f1, s.f2);
        else
            tLabel.Text = 'Ts: symbol time';
            fcLabel.Text = 'fc: carrier';
            fcEdit.Visible = 'on';
            toneLabel.Visible = 'off';
        end
        runBtn.BackgroundColor = s.accent;
        runBtn.Text = ['Run ' s.name];
        helpArea.Value = s.help;
        settings_info();
        if isempty(results{cur})
            empty_views();
        else
            draw_results();
        end
    end

    function store_fields()
        p = settings{cur};
        p.N = bitsEdit.Value;
        p.dB = [dbEdit.Value];
        p.T = tEdit.Value;
        p.Fs = fsEdit.Value;
        p.Fc = fcEdit.Value;
        p.Seed = seedEdit.Value;
        settings{cur} = p;
    end

    function settings_info()
        store_fields();
        try
            p = check_settings(S(cur), settings{cur});
            s = S(cur);
            if strcmp(s.key, 'bfsk')
                [ortho, rho] = tone_orthogonality(s, p);
                if ortho
                    infoLabel.FontColor = C.good;
                    infoLabel.Text = sprintf(['✓ %d samples/bit, %g and %g tone cycles per bit. ' ...
                        'Tones orthogonal: theory curve is exact.'], p.L, s.f1*p.T, s.f2*p.T);
                else
                    infoLabel.FontColor = C.warn;
                    infoLabel.Text = sprintf(['⚠ (f1 ± f2)·Tb is not an integer: tones are not ' ...
                        'orthogonal (ρ = %.2f). Measured BER may differ from theory.'], rho);
                end
            else
                infoLabel.FontColor = C.good;
                infoLabel.Text = sprintf(['✓ %d samples and %g carrier cycles per symbol. ' ...
                    'Es = %g, Eb = %g; I/Q correlators orthogonal.'], ...
                    p.L, p.Fc*p.T, p.T/2, p.T/(2*s.k));
            end
        catch err
            infoLabel.FontColor = C.bad;
            infoLabel.Text = ['✗ ' err.message];
        end
    end

    function run_current()
        set_busy(true);
        restore = onCleanup(@() set_busy(false)); %#ok<NASGU>
        try
            store_fields();
            run_scheme(cur);
            draw_results();
            draw_compare();
            n = settings{cur}.N;
            set_status(sprintf('Done: %s, 3 experiments × %d bits (same bits, shared noise samples).', ...
                S(cur).name, n), C.good);
            tabs.SelectedTab = tabExp;
        catch err
            report_error(err);
        end
    end

    function run_all()
        set_busy(true);
        restore = onCleanup(@() set_busy(false)); %#ok<NASGU>
        try
            store_fields();
            for i2 = 1:3
                run_scheme(i2);
            end
            draw_results();
            draw_compare();
            set_status('Done: all three schemes ran with their own settings. See "Compare schemes".', C.good);
            tabs.SelectedTab = tabCmp;
        catch err
            report_error(err);
        end
    end

    function run_scheme(i)
        s = S(i);
        p = check_settings(s, settings{i});
        pending = cell(1, 3);
        for j = 1:3
            set_status(sprintf('%s: experiment %d/3 at %g dB  (transmitter → channel → receiver)...', ...
                s.name, j, p.dB(j)), C.muted);
            drawnow;
            if strcmp(s.key, 'bfsk')
                one = run_bfsk(s, p, p.dB(j));
            else
                one = run_iq(s, p, p.dB(j));
            end
            one.label = sprintf('%d) %g dB', j, p.dB(j));
            pending{j} = one;
            if ~isvalid(fig), return; end
        end
        results{i} = [pending{:}];
        sel(i) = 1;
        publish_results();
    end

    function set_busy(busy)
        if ~isvalid(fig), return; end
        state = 'on';
        if busy, state = 'off'; end
        runBtn.Enable = state;
        runAllBtn.Enable = state;
        mcRunBtn.Enable = state;
        for j = 1:3
            schemeBtn(j).Enable = state;
        end
    end

    function set_status(text, color)
        if ~isvalid(fig), return; end
        status.Text = text;
        status.FontColor = color;
    end

    function report_error(err)
        if ~isvalid(fig), return; end
        set_status(['Error: ' err.message], C.bad);
        if strcmp(fig.Visible, 'on')
            uialert(fig, err.message, 'Experiment not run');
        end
    end

    function publish_results()
        out = struct('bfsk', {results{1}}, 'qpsk', {results{2}}, 'qam16', {results{3}});
        setappdata(fig, 'EE451Results', out);
        fig.UserData = struct('results', out, 'settings', {settings});
    end

    % ======================= DRAWING =======================
    function empty_views()
        s = S(cur);
        reset_axes(axBer, C);
        axBer.YScale = 'log'; axBer.YLim = [1e-6 1]; axBer.XLim = [-4 16];
        x = linspace(-4, 16, 300);
        plot(axBer, x, theory_ber(s.theory, x), '-', 'Color', s.accent, ...
            'LineWidth', 2, 'DisplayName', s.theoryName);
        legend(axBer, 'Location', 'southwest');
        xlabel(axBer, 'E_b/N_0 (dB)   →   less noise');
        ylabel(axBer, 'BER (bit error rate)');
        title(axBer, sprintf('%s: theory (press Run to add measured points)', s.name));
        reset_axes(axDiag, C);
        if strcmp(s.key, 'bfsk')
            title(axDiag, 'Why does the receiver make errors?');
        else
            title(axDiag, 'Received constellation');
        end
        reset_axes(axStrip, C);
        axStrip.XTick = []; axStrip.YTick = [];
        title(axStrip, 'Where are the errors? (choose the bit range above)');
        strip_enable('off');
        tbl.Data = cell(0, 7);
        dd.ItemsData = [];
        dd.Items = {'(press Run first)'};
        dd.Enable = 'off';
        reset_axes(axA, C); reset_axes(axB, C); reset_axes(axWave, C);
        title(axA, s.sigTitles{1});
        title(axB, s.sigTitles{2});
        title(axWave, 'Transmitter and channel: first 4 symbols');
    end

    function draw_results()
        R = results{cur};
        if isempty(R)
            empty_views();
            return
        end
        s = S(cur);
        draw_ber(R, s);
        data = cell(3, 7);
        for j = 1:3
            one = R(j);
            if one.nErr == 0
                measured = '0';
                meaning = sprintf('no errors seen; 95%% bound: BER < %.2g', one.upper95);
            else
                measured = sprintf('%.3e', one.BER);
                meaning = sprintf('about 1 error every %d bits', max(1, round(one.nBits/one.nErr)));
            end
            data(j, :) = {one.EbN0dB, sprintf('%d', one.nBits), sprintf('%d', one.nErr), ...
                measured, sprintf('%.3e', one.theory), sprintf('%.3e', one.SER), meaning};
        end
        tbl.Data = data;
        dd.Items = {R.label};
        dd.ItemsData = 1:numel(R);
        dd.Enable = 'on';
        dd.Value = sel(cur);
        strip_enable('on');
        show_experiment(sel(cur));
    end

    function draw_ber(R, s)
        ax = axBer;
        reset_axes(ax, C);
        dBs = [R.EbN0dB];
        n = R(1).nBits;
        xl = [min(-4, min(dBs)-1), max(16, max(dBs)+1)];
        ax.YScale = 'log';
        ax.XLim = xl;
        x = linspace(xl(1), xl(2), 300);
        for o = 1:3
            if o ~= cur
                plot(ax, x, theory_ber(S(o).theory, x), '-', 'LineWidth', 1.1, ...
                    'Color', blend(S(o).accent, 0.6), 'DisplayName', [S(o).name ' theory']);
            end
        end
        plot(ax, x, theory_ber(s.theory, x), '-', 'Color', s.accent, ...
            'LineWidth', 2.4, 'DisplayName', s.theoryName);
        ys = zeros(1, 3);
        for j = 1:3
            one = R(j);
            if one.nErr == 0
                ys(j) = one.upper95;
                plot(ax, one.EbN0dB, ys(j), 'v', 'MarkerSize', 11, 'LineWidth', 1.6, ...
                    'MarkerEdgeColor', C.text, 'MarkerFaceColor', [1 1 1], 'HandleVisibility', 'off');
            else
                ys(j) = one.BER;
                plot(ax, one.EbN0dB, ys(j), 'o', 'MarkerSize', 10, 'LineWidth', 1.4, ...
                    'MarkerFaceColor', C.measured, 'MarkerEdgeColor', C.text, 'HandleVisibility', 'off');
            end
            text(ax, one.EbN0dB, min(0.7, ys(j)*2.6), sprintf('%d/%d', one.nErr, n), ...
                'HorizontalAlignment', 'center', 'FontSize', 10, 'FontWeight', 'bold', ...
                'Color', C.text);
            xline(ax, one.EbN0dB, ':', 'Color', C.muted, 'HandleVisibility', 'off');
        end
        plot(ax, NaN, NaN, 'o', 'MarkerFaceColor', C.measured, 'MarkerEdgeColor', C.text, ...
            'DisplayName', 'measured (errors/sent)');
        plot(ax, NaN, NaN, 'v', 'MarkerEdgeColor', C.text, 'MarkerFaceColor', [1 1 1], ...
            'DisplayName', '0 errors: 95% upper bound');
        ax.YLim = [min([1e-6, ys/3]), 1];
        legend(ax, 'Location', 'southwest', 'FontSize', 10);
        xlabel(ax, 'E_b/N_0 (dB)   →   less noise');
        ylabel(ax, 'BER (bit error rate)');
        title(ax, {sprintf('%s: theory (line) vs experiment (points)', s.name), ...
            sprintf('%d bits per point', n)});
    end

    function show_experiment(j)
        R = results{cur};
        if isempty(R), return; end
        if ~isnumeric(j) || isempty(j), j = 1; end
        sel(cur) = j;
        one = R(j);
        s = S(cur);
        if strcmp(s.key, 'bfsk')
            draw_decision_histogram(axDiag, one, s, C);
            draw_bfsk_space(axA, one, s, C);
            draw_decision_stems(axB, one, s, C);
        else
            draw_constellation(axDiag, one, s, C);
            draw_level_histogram(axA, real(one.rx), 'I', one, s, C);
            draw_level_histogram(axB, imag(one.rx), 'Q', one, s, C);
        end
        strip_show(stripFirst);
        draw_wave(axWave, one, s, C);
    end

    function strip_show(first)
        R = results{cur};
        if isempty(R), return; end
        one = R(sel(cur));
        len = stripLen.Value;
        first = min(max(1, round(first)), max(1, one.nBits - len + 1));
        stripFirst = first;
        stripStart.Value = first;
        draw_strip(axStrip, one, C, first, len);
    end

    function strip_page(direction)
    % Read stripFirst here: an anonymous callback would keep its initial value.
        strip_show(stripFirst + direction*stripLen.Value);
    end

    function strip_next_error()
        R = results{cur};
        if isempty(R), return; end
        one = R(sel(cur));
        wrong = find(one.bits ~= one.bits_hat);
        if isempty(wrong)
            set_status(sprintf('No bit errors at %g dB: nothing to jump to.', one.EbN0dB), C.muted);
            return
        end
        kk = wrong(find(wrong > stripFirst + stripLen.Value - 1, 1));
        if isempty(kk)
            kk = wrong(1);   % past the last error: wrap to the first one
            set_status('Last error reached; jumped back to the first error.', C.muted);
        end
        strip_show(kk - min(10, floor(stripLen.Value/10)));
    end

    function strip_enable(state)
        stripStart.Enable = state;
        stripLen.Enable = state;
        stripPrev.Enable = state;
        stripNext.Enable = state;
        stripErr.Enable = state;
    end

    function draw_compare()
        ax = axCmp;
        reset_axes(ax, C);
        ax.YScale = 'log';
        x = linspace(-2, 16, 400);
        plot(ax, x, theory_ber('bfsk_nc', x), '--', 'Color', C.muted, 'LineWidth', 1.2, ...
            'DisplayName', 'BFSK noncoherent (reference only)');
        for i2 = 1:3
            plot(ax, x, theory_ber(S(i2).theory, x), '-', 'Color', S(i2).accent, ...
                'LineWidth', 2.4, 'DisplayName', S(i2).theoryName);
        end
        for i2 = 1:3
            R = results{i2};
            if isempty(R), continue; end
            hit = [R.nErr] > 0;
            if any(hit)
                plot(ax, [R(hit).EbN0dB], [R(hit).BER], 'o', 'MarkerSize', 10, ...
                    'LineWidth', 1.4, 'MarkerFaceColor', S(i2).accent, ...
                    'MarkerEdgeColor', C.text, 'DisplayName', [S(i2).name ' measured']);
            end
            if any(~hit)
                plot(ax, [R(~hit).EbN0dB], [R(~hit).upper95], 'v', 'MarkerSize', 10, ...
                    'LineWidth', 1.4, 'MarkerEdgeColor', S(i2).accent, ...
                    'MarkerFaceColor', [1 1 1], 'HandleVisibility', 'off');
            end
        end
        yline(ax, 1e-3, ':', 'BER = 10^{-3}', 'Color', C.text, 'LineWidth', 1, ...
            'HandleVisibility', 'off', 'LabelHorizontalAlignment', 'left');
        ax.XLim = [-2 16];
        ax.YLim = [1e-6 0.5];
        legend(ax, 'Location', 'southwest', 'FontSize', 10);
        xlabel(ax, 'E_b/N_0 (dB)   →   less noise');
        ylabel(ax, 'BER (bit error rate)');
        if all(cellfun(@isempty, results))
            title(ax, {'All three schemes over the same AWGN channel', ...
                'press "Run all 3" to add measured points'});
        else
            title(ax, {'All three schemes over the same AWGN channel', ...
                'lines: theory · points: our simulations (triangle: 0 errors, 95% bound)'});
        end

        need = zeros(1, 3);
        for i2 = 1:3
            need(i2) = ebn0_for_ber(S(i2).theory, 1e-3);
        end
        rows = cell(3, 5);
        for i2 = 1:3
            R = results{i2};
            if isempty(R)
                last = 'not run yet';
            else
                one = R(2);
                if one.nErr == 0
                    last = sprintf('%g dB: 0 errors in %d bits (theory %.2e)', ...
                        one.EbN0dB, one.nBits, one.theory);
                else
                    last = sprintf('%g dB: BER %.2e (theory %.2e)', ...
                        one.EbN0dB, one.BER, one.theory);
                end
            end
            rows(i2, :) = {S(i2).theoryName, S(i2).k, sprintf('%.2f dB', need(i2)), ...
                sprintf('%+.2f dB', need(i2) - need(2)), last};
        end
        cmpTbl.Data = rows;
    end

    % ======================= MONTE CARLO SWEEP =======================
    function h = mc_field(col, value, limits, fmt, tag, whole)
        h = uieditfield(MF, 'numeric', 'Value', value, 'Limits', limits, ...
            'RoundFractionalValues', whole, 'ValueDisplayFormat', fmt, 'Tag', tag);
        h.Layout.Row = 2; h.Layout.Column = col;
    end

    function run_monte_carlo()
        set_busy(true);
        mcStop = false;
        mcStopBtn.Enable = 'on';
        mcSaveBtn.Enable = 'off';
        restore = onCleanup(@() finish_monte_carlo()); %#ok<NASGU>
        try
            dB = mc_grid(mcFrom.Value, mcTo.Value, mcStep.Value);
            which = mcScheme.Value;
            if which == 0, which = 1:3; end
            minErr = mcMinErr.Value;
            maxBits = mcMaxBits.Value;
            [bitStream, noiseStream] = make_streams(seedEdit.Value);
            mc = repmat(mc_empty(S(1), dB), 1, numel(which));
            for q = 1:numel(which)
                mc(q) = mc_empty(S(which(q)), dB);
            end
            lines = draw_monte_carlo();
            tabs.SelectedTab = tabMC;
            total = numel(which)*numel(dB);
            clock = tic; shown = 0;
            for q = 1:numel(which)
                for j = 1:numel(dB)
                    [mc(q).nErr(j), mc(q).nBits(j)] = mc_point(mc(q).key, dB(j), ...
                        minErr, maxBits, bitStream, noiseStream);
                    mc(q).ber(j) = mc(q).nErr(j) / mc(q).nBits(j);
                    if toc(clock) - shown > 0.3
                        shown = toc(clock);
                        update_line(lines(q), mc(q));
                        done = (q-1)*numel(dB) + j;
                        mcInfo.Text = sprintf('%s at %.2f dB: point %d of %d (%.0f s)', ...
                            mc(q).name, dB(j), done, total, shown);
                        drawnow;                    % also lets the Stop button run
                        if ~isvalid(fig), return; end
                        if mcStop, break; end
                    end
                end
                if mcStop, break; end
            end
            draw_monte_carlo();
            setappdata(fig, 'EE451MonteCarlo', mc);
            word = 'Done';
            if mcStop, word = 'Stopped'; end
            mcInfo.Text = sprintf('%s: %d of %d points, %.3g bits in %.0f s, step %g dB.', ...
                word, nnz([mc.nBits]), total, sum([mc.nBits]), toc(clock), mcStep.Value);
            set_status([word ': Monte Carlo sweep. See the "Monte Carlo" tab.'], C.good);
        catch err
            report_error(err);
        end
    end

    function stop_monte_carlo()
        mcStop = true;
    end

    function finish_monte_carlo()
        if ~isvalid(fig), return; end
        mcStopBtn.Enable = 'off';
        if ~isempty(mc) && any([mc.nBits] > 0), mcSaveBtn.Enable = 'on'; end
        set_busy(false);
    end

    function lines = draw_monte_carlo()
        ax = axMC;
        reset_axes(ax, C);
        ax.YScale = 'log';
        xlabel(ax, 'E_b/N_0 (dB)');
        ylabel(ax, 'BER (bit error rate)');
        lines = gobjects(1, numel(mc));
        if isempty(mc)
            ax.XLim = [0 12]; ax.YLim = [1e-6 1];
            title(ax, 'Monte Carlo BER curve: press "Run Monte Carlo"');
            mcTbl.Data = cell(0, 8);
            return
        end
        dB = mc(1).dB;
        for q = 1:numel(mc)
            color = S(strcmp({S.key}, mc(q).key)).accent;
            lines(q) = plot(ax, NaN, NaN, '.-', 'Color', blend(color, 0.35), ...
                'MarkerSize', 5, 'DisplayName', [mc(q).name ' Monte Carlo (points joined)']);
            update_line(lines(q), mc(q));
        end
        for q = 1:numel(mc)
            color = S(strcmp({S.key}, mc(q).key)).accent;
            plot(ax, dB, mc(q).theory, '--', 'Color', 0.55*color, 'LineWidth', 1.6, ...
                'DisplayName', [mc(q).name ' theory']);
        end
        if numel(dB) > 1, ax.XLim = dB([1 end]); end
        ax.YLim = [1e-6 1];
        legend(ax, 'Location', 'southwest', 'FontSize', 10);
        if numel(dB) > 1
            spacing = sprintf('every %g dB', round((dB(2) - dB(1))*1e6)/1e6);
        else
            spacing = 'single point';
        end
        title(ax, sprintf('Monte Carlo BER, %d E_b/N_0 points per scheme (%s)', ...
            numel(dB), spacing));
        mcTbl.Data = mc_summary(mc, S);
    end

    function update_line(h, one)
        y = one.ber;
        y(one.nErr == 0) = NaN;         % a log axis cannot show BER = 0
        h.XData = one.dB;
        h.YData = y;
    end

    function save_monte_carlo()
        [file, folder] = uiputfile('*.csv', 'Save Monte Carlo results', 'monte_carlo_ber.csv');
        if isequal(file, 0), return; end
        try
            target = fullfile(folder, file);
            mc_write_csv(target, mc);
            [~, base] = fileparts(file);
            exportgraphics(axMC, fullfile(folder, [base '.png']), 'Resolution', 200);
            mcInfo.Text = ['Saved ' target ' and ' base '.png'];
        catch err
            report_error(err);
        end
    end

    function export_snapshots()
        if ~isfolder(options.ExportDir)
            mkdir(options.ExportDir);
        end
        names = {'ee451_app_experiment.png', 'ee451_app_signals.png', 'ee451_app_compare.png'};
        tabList = [tabExp tabSig tabCmp];
        for j = 1:3
            tabs.SelectedTab = tabList(j);
            drawnow; pause(0.3);
            exportapp(fig, fullfile(options.ExportDir, names{j}));
        end
    end
end

% ======================= SCHEMES & SETTINGS =======================
function S = scheme_list(C)
    base = struct('N', 0, 'dB', [0 4 8], 'T', 1, 'Fs', 100, 'Fc', 4, 'Seed', 16);

    S(1).key = 'bfsk';
    S(1).name = 'BFSK';
    S(1).k = 1;
    S(1).accent = C.bfsk;
    S(1).theory = 'bfsk';
    S(1).theoryName = 'BFSK coherent: Q(√(E_b/N_0))';
    S(1).f1 = 9; S(1).f2 = 3;
    S(1).tagline = '1 bit per symbol. Bit 1 → 9 Hz tone, bit 0 → 3 Hz tone; two correlators decide.';
    S(1).defaults = base; S(1).defaults.N = 10000;
    S(1).sigTitles = {'Signal space: (z_1, z_2) per bit', 'Decision variable d for the first bits'};
    S(1).help = { ...
        'HOW TO READ BFSK', '', ...
        '• Each bit is one tone: 1 → f1 = 9 Hz, 0 → f2 = 3 Hz, for Tb seconds.', ...
        '• The receiver correlates r(t) with both tones: z1 = ∫ r·cos(2πf1t) dt, z2 = ∫ r·cos(2πf2t) dt. d = z1 − z2 > 0 → "1", otherwise "0".', ...
        '• Histogram: without noise all 1s sit at +Eb and all 0s at −Eb. Noise spreads them; red bars fell on the wrong side of the threshold = bit errors.', ...
        '• BER = wrong bits / sent bits. 0.01 = 1 error in every 100 bits.', ...
        '• Changing Tb or fs does not change BER while the tones stay orthogonal: only Eb/N0 matters. If (f1 ± f2)·Tb is not an integer the tones overlap (ρ ≠ 0) and a warning appears.', ...
        '• A white triangle means 0 errors: BER is below the 95% bound shown; send more bits to measure it.'};

    S(2).key = 'qpsk';
    S(2).name = 'QPSK';
    S(2).k = 2;
    S(2).accent = C.qpsk;
    S(2).theory = 'qpsk';
    S(2).theoryName = 'QPSK Gray: Q(√(2E_b/N_0))';
    S(2).f1 = NaN; S(2).f2 = NaN;
    S(2).tagline = '2 bits per symbol. First bit → I (cos), second bit → Q (−sin); sign decisions.';
    S(2).defaults = base; S(2).defaults.N = 20000;
    S(2).sigTitles = {'I correlator output', 'Q correlator output'};
    S(2).help = { ...
        'HOW TO READ QPSK', '', ...
        '• Bits are taken in pairs [b1 b2]: I = (1 − 2·b1)/√2, Q = (1 − 2·b2)/√2. Gray labels: neighbours differ in one bit.', ...
        '• Transmitter: s(t) = I·cos(2πfc·t) − Q·sin(2πfc·t). The channel adds white Gaussian noise.', ...
        '• Receiver: two correlators recover I and Q; a negative value means bit 1, otherwise 0.', ...
        '• Constellation: coloured points are correct symbols, red points are symbol errors. Dashed lines are the decision thresholds (the axes).', ...
        '• QPSK has the same BER as BPSK for the same Eb/N0 but carries 2 bits per symbol.', ...
        '• A white triangle means 0 errors: BER is below the 95% bound shown.'};

    S(3).key = 'qam16';
    S(3).name = '16-QAM';
    S(3).k = 4;
    S(3).accent = C.qam16;
    S(3).theory = 'qam16';
    S(3).theoryName = '16-QAM Gray (exact)';
    S(3).f1 = NaN; S(3).f2 = NaN;
    S(3).tagline = '4 bits per symbol. Gray 4-PAM on I and on Q: 16 points; nearest-point decisions.';
    S(3).defaults = base; S(3).defaults.N = 40000; S(3).defaults.dB = [0 6 12];
    S(3).sigTitles = {'I level distribution', 'Q level distribution'};
    S(3).help = { ...
        'HOW TO READ 16-QAM', '', ...
        '• Every 4 bits pick one of 16 points. b1b2 → I level, b3b4 → Q level, Gray order 00, 01, 11, 10 → −3, −1, +1, +3 (÷√10 so Es = 1).', ...
        '• Transmitter: I·cos(2πfc·t) − Q·sin(2πfc·t). Receiver: two correlators, then each axis is sliced at −2, 0, +2.', ...
        '• Constellation: red = symbol errors. Most errors move to a neighbour point, and Gray coding makes that cost only one bit.', ...
        '• The theory curve is exact Gray 16-QAM: Pb = ¼[3Q(x) + 2Q(3x) − Q(5x)], x = √(4Eb/5N0).', ...
        '• 16-QAM needs about 3.7 dB more Eb/N0 than QPSK at BER = 10⁻³ but carries twice the bits per symbol.', ...
        '• Default settings and seed reproduce qam16_gui.m exactly (5629, 1105 and 4 bit errors).'};
end

function p = check_settings(s, p)
    n = p.N;
    if ~isfinite(n) || n ~= fix(n) || n < s.k || mod(n, s.k) ~= 0
        error('ee451:Bits', 'Bit count must be a positive multiple of %d for %s.', s.k, s.name);
    end
    if any(~isfinite(p.dB))
        error('ee451:EbN0', 'All three Eb/N0 values must be finite.');
    end
    p.dB = sort(p.dB(:).');
    if ~isfinite(p.T) || ~isfinite(p.Fs) || p.T <= 0 || p.Fs <= 0
        error('ee451:Signal', 'Duration and sample rate must be positive and finite.');
    end
    if ~isfinite(p.Seed) || p.Seed ~= fix(p.Seed) || p.Seed < 0 || p.Seed > 2^32-2
        error('ee451:Seed', 'Seed must be an integer from 0 to 2^32−2.');
    end
    sps = p.Fs*p.T;
    L = round(sps);
    if abs(sps - L) > 1e-8*max(1, L)
        error('ee451:Sampling', 'fs·T must be an integer (whole samples per symbol).');
    end
    if strcmp(s.key, 'bfsk')
        if L < 4 || L > 1e5
            error('ee451:Sampling', 'fs·Tb must be from 4 to 100000 samples per bit.');
        end
        if p.Fs <= 2*s.f1
            error('ee451:Sampling', 'fs must be above 2·f1 = %g Hz.', 2*s.f1);
        end
    else
        if L < 8 || L > 1e5
            error('ee451:Sampling', 'fs·Ts must be from 8 to 100000 samples per symbol.');
        end
        if ~isfinite(p.Fc) || p.Fc <= 0
            error('ee451:Carrier', 'Carrier frequency must be positive.');
        end
        cycles = p.Fc*p.T;
        if abs(cycles - round(cycles)) > 1e-9*max(1, cycles) || round(cycles) < 1
            error('ee451:Carrier', 'fc·Ts must be a positive integer (orthogonal I/Q carriers).');
        end
        if p.Fs <= 2*p.Fc
            error('ee451:Carrier', 'Sampling requires fs > 2·fc.');
        end
    end
    if n/s.k*L > 2e7
        error('ee451:TooBig', ['Too many samples: (bits/%d)·fs·T = %.3g exceeds 2·10^7. ' ...
            'Reduce bits, T or fs.'], s.k, n/s.k*L);
    end
    p.L = L;
end

function [ortho, rho] = tone_orthogonality(s, p)
    ortho = abs((s.f1-s.f2)*p.T - round((s.f1-s.f2)*p.T)) < 1e-9 && ...
            abs((s.f1+s.f2)*p.T - round((s.f1+s.f2)*p.T)) < 1e-9;
    t = (0:p.L-1)/p.Fs;
    c1 = cos(2*pi*s.f1*t);
    c2 = cos(2*pi*s.f2*t);
    rho = sum(c1.*c2) / sqrt(sum(c1.^2)*sum(c2.^2));
end

% ======================= SIGNAL CHAINS =======================
function out = run_bfsk(s, p, dB)
% bits -> two-tone BFSK -> AWGN -> two coherent correlators -> d = z1 - z2
    L = p.L; Fs = p.Fs; n = p.N;
    t = (0:L-1).'/Fs;
    c1 = cos(2*pi*s.f1*t);                      % bit 1 tone
    c2 = cos(2*pi*s.f2*t);                      % bit 0 tone
    [bitStream, noiseStream] = make_streams(p.Seed);
    bits = randi(bitStream, [0 1], n, 1);
    Eb = (sum(c1.^2) + sum(c2.^2)) / (2*Fs);    % = Tb/2 for whole cycles
    N0 = Eb / 10^(dB/10);
    sigma = sqrt(N0*Fs/2);                      % per-sample noise std
    z1 = zeros(n, 1); z2 = zeros(n, 1);
    block = max(1, floor(1e6/L));
    nPrev = min(8, n); sPrev = zeros(L, nPrev); rPrev = sPrev;
    for first = 1:block:n
        ix = first:min(first+block-1, n);
        b = bits(ix).';
        X = c1*b + c2*(1-b);                    % column k = waveform of bit k
        R = X + sigma*randn(noiseStream, size(X));
        z1(ix) = (c1.'*R).'/Fs;                 % ∫ r·cos(2πf1t) dt
        z2(ix) = (c2.'*R).'/Fs;                 % ∫ r·cos(2πf2t) dt
        pv = ix(ix <= nPrev);
        if ~isempty(pv)
            sPrev(:, pv) = X(:, 1:numel(pv));
            rPrev(:, pv) = R(:, 1:numel(pv));
        end
    end
    d = z1 - z2;
    bitsHat = double(d > 0);
    out = pack_result(s, p, dB, bits, bitsHat, Eb, N0, sPrev, rPrev);
    out.d = d; out.z1 = z1; out.z2 = z2;
end

function out = run_iq(s, p, dB)
% bits -> Gray QPSK/16-QAM -> I cos - Q sin -> AWGN -> two correlators -> slicer
% Same operations and random streams as src/qam16_experiment.m.
    L = p.L; Ts = p.T; Fs = p.Fs;
    t = (0:L-1).'/Fs;
    cI = cos(2*pi*p.Fc*t);
    cQ = -sin(2*pi*p.Fc*t);
    [bitStream, noiseStream] = make_streams(p.Seed);
    bits = randi(bitStream, [0 1], p.N, 1);
    tx = map_bits(s.key, bits);
    nSym = numel(tx);
    Es = Ts/2; Eb = Es/s.k;
    N0 = Eb / 10^(dB/10);
    sigma = sqrt(N0*Fs/2);
    rx = complex(zeros(nSym, 1));
    block = max(1, floor(1e6/L));
    nPrev = min(8, nSym); sPrev = zeros(L, nPrev); rPrev = sPrev;
    for first = 1:block:nSym
        ix = first:min(first+block-1, nSym);
        X = cI*real(tx(ix)).' + cQ*imag(tx(ix)).';
        noise = sigma*randn(noiseStream, size(X));
        R = X + noise;
        rx(ix) = (2/(Ts*Fs))*(cI.'*R + 1j*(cQ.'*R)).';
        pv = ix(ix <= nPrev);
        if ~isempty(pv)
            sPrev(:, pv) = X(:, 1:numel(pv));
            rPrev(:, pv) = R(:, 1:numel(pv));
        end
    end
    bitsHat = demap_bits(s.key, rx);
    out = pack_result(s, p, dB, bits, bitsHat, Eb, N0, sPrev, rPrev);
    out.rx = rx; out.tx = tx;
end

% ======================= MONTE CARLO =======================
function dB = mc_grid(from, to, step)
    if to < from
        error('ee451:MCRange', 'Monte Carlo: "to" must not be below "from".');
    end
    n = floor((to - from)/step + 1e-6);
    if n + 1 > 10001
        error('ee451:MCRange', 'Monte Carlo: %d points is too many (limit 10001). Use a larger step.', n + 1);
    end
    dB = round((from + (0:n)*step)*1e6)/1e6;
end

function one = mc_empty(s, dB)
    z = zeros(size(dB));
    one = struct('key', s.key, 'name', s.name, 'dB', dB, 'nErr', z, 'nBits', z, ...
        'ber', NaN(size(dB)), 'theory', theory_ber(s.theory, dB));
end

function [nErr, nBits] = mc_point(key, dB, minErr, maxBits, bitStream, noiseStream)
% One Monte Carlo point: send new random bits through new noise until minErr
% errors are counted or maxBits bits are used.
% The noise is added at the correlator outputs instead of on every waveform
% sample. For orthogonal carriers/tones the correlator turns white noise into
% exactly this Gaussian variable, so the BER is that of run_bfsk and run_iq
% with about 100 times fewer random numbers.
    g = 10^(dB/10);                             % Eb/N0, linear
    switch key
        case 'bfsk', k = 1;
        case 'qpsk', k = 2;
        case 'qam16', k = 4;
    end
    nErr = 0; nBits = 0;
    block = 20000;
    maxBits = max(k, k*floor(maxBits/k));       % whole symbols
    while nErr < minErr && nBits < maxBits
        n = min(block, maxBits - nBits);
        bits = randi(bitStream, [0 1], n, 1);
        if strcmp(key, 'bfsk')                  % d = z1 - z2, scaled so Eb = 1: var = N0
            d = (2*bits - 1) + sqrt(1/g)*randn(noiseStream, n, 1);
            bitsHat = double(d > 0);
        else                                    % Es = 1: N0/2 = 1/(2*k*g) per axis
            w = randn(noiseStream, n/k, 2);
            rx = map_bits(key, bits) + sqrt(1/(2*k*g))*(w(:, 1) + 1j*w(:, 2));
            bitsHat = demap_bits(key, rx);
        end
        nErr = nErr + sum(bits ~= bitsHat);
        nBits = nBits + n;
        block = min(2*block, 200000);           % larger blocks where errors are rare
    end
end

function rows = mc_summary(mc, S)
    rows = cell(numel(mc), 8);
    for q = 1:numel(mc)
        one = mc(q);
        ran = one.nBits > 0;
        expected = sum(one.nBits .* one.theory);
        ratio = '-';
        if expected > 0, ratio = sprintf('%.4f', sum(one.nErr)/expected); end
        x = mc_crossing(one, 1e-3);
        cross = '-';
        if ~isnan(x), cross = sprintf('%.2f dB', x); end
        s = S(strcmp({S.key}, one.key));
        rows(q, :) = {one.name, nnz(ran), sprintf('%.3g', sum(one.nBits)), ...
            sprintf('%d', sum(one.nErr)), ratio, nnz(ran & one.nErr == 0), cross, ...
            sprintf('%.2f dB', ebn0_for_ber(s.theory, 1e-3))};
    end
end

function x = mc_crossing(one, target)
% Eb/N0 where the simulated curve crosses target: quadratic fit of log10(BER)
% through all points within a factor of 5, so single-point noise averages out.
    x = NaN;
    near = one.nErr > 0 & one.ber > target/5 & one.ber < target*5;
    if nnz(near) < 5 || min(one.ber(near)) > target || max(one.ber(near)) < target
        return
    end
    mid = mean(one.dB(near));
    c = polyfit(one.dB(near) - mid, log10(one.ber(near)), 2);
    span = [min(one.dB(near)) max(one.dB(near))] - mid;
    f = @(v) polyval(c, v) - log10(target);
    if f(span(1))*f(span(2)) < 0
        x = mid + fzero(f, span);
    end
end

function mc_write_csv(file, mc)
    fid = fopen(file, 'w');
    if fid < 0, error('ee451:Save', 'Cannot write %s.', file); end
    closeFile = onCleanup(@() fclose(fid)); %#ok<NASGU>
    fprintf(fid, 'scheme,EbN0_dB,bits,errors,BER_monte_carlo,BER_theory\n');
    for q = 1:numel(mc)
        for j = find(mc(q).nBits > 0)
            fprintf(fid, '%s,%.6g,%d,%d,%.6e,%.6e\n', mc(q).key, mc(q).dB(j), ...
                mc(q).nBits(j), mc(q).nErr(j), mc(q).ber(j), mc(q).theory(j));
        end
    end
end

function out = pack_result(s, p, dB, bits, bitsHat, Eb, N0, sPrev, rPrev)
    perSymbol = sum(reshape(bits ~= bitsHat, s.k, []), 1).';
    nSym = numel(perSymbol);
    out = struct('label', '', 'scheme', s.key, 'EbN0dB', dB, ...
        'bits', bits, 'bits_hat', bitsHat, 'nBits', numel(bits), ...
        'nSymbols', nSym, 'nErr', sum(perSymbol), 'BER', sum(perSymbol)/numel(bits), ...
        'SER', mean(perSymbol > 0), 'upper95', -expm1(log(0.05)/nSym), ...
        'theory', theory_ber(s.theory, dB), 'Eb', Eb, 'N0', N0, ...
        'd', [], 'z1', [], 'z2', [], 'rx', [], 'tx', [], ...
        'wave', struct('t', (0:numel(sPrev)-1).'/p.Fs, 's', sPrev(:), 'r', rPrev(:)), ...
        'settings', p);
end

function [bitStream, noiseStream] = make_streams(seed)
% Local streams: bits and noise are repeatable and MATLAB's global RNG is untouched.
    bitStream = RandStream('mt19937ar', 'Seed', double(seed));
    noiseStream = RandStream('mt19937ar', 'Seed', double(seed) + 1);
end

function s = map_bits(key, bits)
    bits = double(bits(:));
    switch key
        case 'qpsk'     % I = 1 - 2*b1, Q = 1 - 2*b2, Es = 1
            b = reshape(bits, 2, []).';
            s = ((1 - 2*b(:, 1)) + 1j*(1 - 2*b(:, 2))) / sqrt(2);
        case 'qam16'    % Gray 4-PAM per axis: 00 -3, 01 -1, 11 +1, 10 +3; Es = 1
            b = reshape(bits, 4, []).';
            lut = [-3 -1 3 1];
            I = lut(2*b(:, 1) + b(:, 2) + 1);
            Q = lut(2*b(:, 3) + b(:, 4) + 1);
            s = (I(:) + 1j*Q(:)) / sqrt(10);
    end
end

function bits = demap_bits(key, r)
    r = r(:);
    switch key
        case 'qpsk'     % negative -> 1
            bits = double(reshape([real(r) < 0, imag(r) < 0].', [], 1));
        case 'qam16'    % thresholds -2, 0, +2 on the sqrt(10)-scaled axes
            x = sqrt(10)*real(r);
            y = sqrt(10)*imag(r);
            bits = double(reshape([x > 0, abs(x) < 2, y > 0, abs(y) < 2].', [], 1));
    end
end

function Pb = theory_ber(key, dB)
% Closed-form AWGN BER. Q(x) = 0.5*erfc(x/sqrt(2)), so no toolbox is needed.
    g = 10.^(dB/10);
    Q = @(x) 0.5*erfc(x/sqrt(2));
    switch key
        case 'bfsk'     % coherent orthogonal BFSK
            Pb = Q(sqrt(g));
        case 'bfsk_nc'  % noncoherent BFSK (reference curve only)
            Pb = 0.5*exp(-g/2);
        case 'qpsk'
            Pb = Q(sqrt(2*g));
        case 'qam16'    % exact Gray 16-QAM
            x = sqrt(4*g/5);
            Pb = (3*Q(x) + 2*Q(3*x) - Q(5*x)) / 4;
        otherwise
            error('ee451:Theory', 'Unknown scheme "%s".', key);
    end
end

function x = ebn0_for_ber(key, target)
    x = fzero(@(v) log10(theory_ber(key, v)) - log10(target), [-5 25]);
end

% ======================= PLOT HELPERS =======================
function draw_decision_histogram(ax, one, s, C)
    reset_axes(ax, C);
    hold(ax, 'on');
    d = one.d;
    lim = max(abs(d)) * 1.05;
    edges = linspace(-lim, lim, 41);            % 0 is a bin edge: bins never straddle the threshold
    err1 = one.bits == 1 & d <= 0;
    err0 = one.bits == 0 & d > 0;
    histogram(ax, d(one.bits == 1 & ~err1), edges, 'FaceColor', s.accent, ...
        'FaceAlpha', 0.75, 'EdgeColor', 'none', 'DisplayName', 'sent 1, decoded correctly');
    histogram(ax, d(one.bits == 0 & ~err0), edges, 'FaceColor', C.zero, ...
        'FaceAlpha', 0.75, 'EdgeColor', 'none', 'DisplayName', 'sent 0, decoded correctly');
    histogram(ax, d(err1 | err0), edges, 'FaceColor', C.bad, 'FaceAlpha', 0.95, ...
        'EdgeColor', 'none', 'DisplayName', 'ERROR: wrong side of threshold');
    xline(ax, 0, '-', 'Color', C.text, 'LineWidth', 2.5, 'DisplayName', 'threshold (0)');
    xline(ax, one.Eb, ':', '+E_b (ideal 1)', 'Color', C.text, 'HandleVisibility', 'off', ...
        'LabelOrientation', 'horizontal', 'LabelVerticalAlignment', 'top');
    xline(ax, -one.Eb, ':', '−E_b (ideal 0)', 'Color', C.text, 'HandleVisibility', 'off', ...
        'LabelOrientation', 'horizontal', 'LabelVerticalAlignment', 'top', ...
        'LabelHorizontalAlignment', 'left');
    xlim(ax, [-lim lim]);
    legend(ax, 'Location', 'northwest', 'FontSize', 9);
    xlabel(ax, 'd = z_1 − z_2      (left: decide "0"  |  right: decide "1")');
    ylabel(ax, 'number of bits');
    title(ax, {sprintf('Why does the receiver make errors?  (%g dB)', one.EbN0dB), ...
        sprintf('%d bits on the wrong side:  1→0: %d,  0→1: %d', ...
        nnz(err1 | err0), nnz(err1), nnz(err0))});
end

function draw_constellation(ax, one, s, C)
    reset_axes(ax, C);
    hold(ax, 'on');
    symErr = any(reshape(one.bits ~= one.bits_hat, s.k, []), 1).';
    m = min(4000, one.nSymbols);
    r = one.rx(1:m);
    e = symErr(1:m);
    scatter(ax, real(r(~e)), imag(r(~e)), 9, s.accent, 'filled', ...
        'MarkerFaceAlpha', 0.35, 'DisplayName', 'correct symbol');
    scatter(ax, real(r(e)), imag(r(e)), 16, C.bad, 'filled', ...
        'MarkerFaceAlpha', 0.7, 'DisplayName', 'symbol error');
    [pts, labels, thr] = ideal_points(s.key);
    plot(ax, real(pts), imag(pts), '+', 'Color', C.text, 'LineWidth', 1.6, ...
        'MarkerSize', 10, 'DisplayName', 'ideal point (Gray bits)');
    off = 0.06 * max(abs(real(pts)));
    for q = 1:numel(pts)
        text(ax, real(pts(q)) + off, imag(pts(q)) + 1.4*off, labels{q}, ...
            'FontSize', 9, 'FontWeight', 'bold', 'Color', C.text);
    end
    for th = thr
        xline(ax, th, '--', 'Color', C.muted, 'HandleVisibility', 'off');
        yline(ax, th, '--', 'Color', C.muted, 'HandleVisibility', 'off');
    end
    lim = max(1.35*max(abs(real(pts))), 1.05*max(abs([real(r); imag(r)])));
    axis(ax, 'equal');
    ax.XLim = [-lim lim]; ax.YLim = [-lim lim];
    legend(ax, 'Location', 'southoutside', 'Orientation', 'horizontal', 'FontSize', 9);
    xlabel(ax, 'I (correlator output)');
    ylabel(ax, 'Q (correlator output)');
    title(ax, {sprintf('Received constellation  (%g dB)', one.EbN0dB), ...
        sprintf('first %d symbols: %d errors · SER = %.3g', m, nnz(e), one.SER)});
end

function draw_bfsk_space(ax, one, s, C)
    reset_axes(ax, C);
    hold(ax, 'on');
    m = min(3000, one.nBits);
    z1 = one.z1(1:m); z2 = one.z2(1:m); b = one.bits(1:m);
    wrong = one.bits(1:m) ~= one.bits_hat(1:m);
    scatter(ax, z1(b == 1 & ~wrong), z2(b == 1 & ~wrong), 9, s.accent, 'filled', ...
        'MarkerFaceAlpha', 0.35, 'DisplayName', 'sent 1');
    scatter(ax, z1(b == 0 & ~wrong), z2(b == 0 & ~wrong), 9, C.zero, 'filled', ...
        'MarkerFaceAlpha', 0.35, 'DisplayName', 'sent 0');
    scatter(ax, z1(wrong), z2(wrong), 16, C.bad, 'filled', 'MarkerFaceAlpha', 0.8, ...
        'DisplayName', 'bit error');
    lim = 1.05*max(abs([z1; z2; one.Eb]));
    plot(ax, [-lim lim], [-lim lim], '-', 'Color', C.text, 'LineWidth', 1.8, ...
        'DisplayName', 'decision line z_1 = z_2');
    plot(ax, [one.Eb 0], [0 one.Eb], '+', 'Color', C.text, 'MarkerSize', 12, ...
        'LineWidth', 2, 'HandleVisibility', 'off');
    text(ax, one.Eb, 0, '  ideal 1', 'Color', C.text, 'FontWeight', 'bold', ...
        'VerticalAlignment', 'top');
    text(ax, 0, one.Eb, '  ideal 0', 'Color', C.text, 'FontWeight', 'bold', ...
        'VerticalAlignment', 'bottom');
    axis(ax, 'equal');
    ax.XLim = [-lim lim]; ax.YLim = [-lim lim];
    legend(ax, 'Location', 'southeast', 'FontSize', 9);
    xlabel(ax, 'z_1 = ∫ r·cos(2πf_1t) dt');
    ylabel(ax, 'z_2 = ∫ r·cos(2πf_2t) dt');
    title(ax, {sprintf('Signal space  (%g dB)', one.EbN0dB), ...
        'below the line → "1", above → "0"'});
end

function draw_decision_stems(ax, one, s, C)
    reset_axes(ax, C);
    hold(ax, 'on');
    m = min(80, one.nBits);
    idx = (1:m).';
    d = one.d(1:m);
    wrong = one.bits(1:m) ~= one.bits_hat(1:m);
    ok1 = ~wrong & one.bits(1:m) == 1;
    ok0 = ~wrong & one.bits(1:m) == 0;
    if any(ok1)
        stem(ax, idx(ok1), d(ok1), 'filled', 'Color', s.accent, 'MarkerSize', 4, ...
            'DisplayName', 'sent 1');
    end
    if any(ok0)
        stem(ax, idx(ok0), d(ok0), 'filled', 'Color', C.zero, 'MarkerSize', 4, ...
            'DisplayName', 'sent 0');
    end
    if any(wrong)
        stem(ax, idx(wrong), d(wrong), 'filled', 'Color', C.bad, 'MarkerSize', 6, ...
            'LineWidth', 1.6, 'DisplayName', 'error');
    end
    yline(ax, 0, '-', 'Color', C.text, 'LineWidth', 1.5, 'HandleVisibility', 'off');
    yline(ax, one.Eb, ':', 'Color', C.muted, 'HandleVisibility', 'off');
    yline(ax, -one.Eb, ':', 'Color', C.muted, 'HandleVisibility', 'off');
    ax.XLim = [0 m+1];
    legend(ax, 'Location', 'northeastoutside', 'FontSize', 9);
    xlabel(ax, 'bit index');
    ylabel(ax, 'd = z_1 − z_2');
    title(ax, {sprintf('Decision variable, first %d bits  (%g dB)', m, one.EbN0dB), ...
        sprintf('%d errors: red stems crossed zero', nnz(wrong))});
end

function draw_level_histogram(ax, values, axisName, one, s, C)
    reset_axes(ax, C);
    hold(ax, 'on');
    if strcmp(s.key, 'qpsk')
        scale = sqrt(2); levels = [-1 1]; thr = 0;
        note = 'ideal: −1, +1 · threshold: 0';
    else
        scale = sqrt(10); levels = [-3 -1 1 3]; thr = [-2 0 2];
        note = 'ideal: −3, −1, +1, +3 · thresholds: −2, 0, +2';
    end
    histogram(ax, scale*values, 60, 'FaceColor', s.accent, 'FaceAlpha', 0.75, ...
        'EdgeColor', 'none', 'DisplayName', 'received level');
    for th = thr
        xline(ax, th, '--', 'Color', C.text, 'LineWidth', 1.2, 'HandleVisibility', 'off');
    end
    for lv = levels
        xline(ax, lv, ':', 'Color', C.bad, 'LineWidth', 1.4, 'HandleVisibility', 'off');
    end
    xlabel(ax, sprintf('%s level (×√%d)', axisName, round(scale^2)));
    ylabel(ax, 'symbols');
    title(ax, {sprintf('%s correlator output  (%g dB)', axisName, one.EbN0dB), note});
end

function draw_strip(ax, one, C, first, len)
    reset_axes(ax, C);
    last = min(one.nBits, first + len - 1);
    idx = first:last;
    m = numel(idx);
    ok = (one.bits(idx) == one.bits_hat(idx)).';
    img = zeros(1, m, 3);
    for c = 1:3
        img(1, ok, c) = C.good(c);
        img(1, ~ok, c) = C.bad(c);
    end
    image(ax, [first last], [1 1], img);
    ax.XLim = [first-0.5 last+0.5]; ax.YLim = [0.5 1.5];
    ax.YTick = [];
    xlabel(ax, 'bit index   (green = correct, red = error)');
    title(ax, sprintf('Where are the errors?  %g dB: bits %d–%d, %d wrong · total %d errors in %d bits', ...
        one.EbN0dB, first, last, nnz(~ok), one.nErr, one.nBits));
end

function draw_wave(ax, one, s, C)
    reset_axes(ax, C);
    hold(ax, 'on');
    L = one.settings.L;
    nShow = min(4, one.nSymbols);
    m = min(nShow*L, numel(one.wave.t));
    t = one.wave.t(1:m); x = one.wave.s(1:m); r = one.wave.r(1:m);
    plot(ax, t, r, '-', 'Color', blend(C.zero, 0.25), 'LineWidth', 0.9, ...
        'DisplayName', 'channel output r(t) = s(t) + n(t)');
    plot(ax, t, x, '-', 'Color', s.accent, 'LineWidth', 2, 'DisplayName', 'transmitter s(t)');
    T = one.settings.T;
    top = max(abs([x(:); r(:)])) * 1.15;
    for q = 1:nShow
        if q > 1
            xline(ax, (q-1)*T, '--', 'Color', C.muted, 'HandleVisibility', 'off');
        end
        bitsQ = one.bits((q-1)*s.k + (1:s.k));
        bitsHatQ = one.bits_hat((q-1)*s.k + (1:s.k));
        label = sprintf('sent %s', sprintf('%d', bitsQ));
        if isequal(bitsQ, bitsHatQ)
            label = [label ' ✓']; col = C.good;
        else
            label = [label sprintf(' → got %s', sprintf('%d', bitsHatQ))]; col = C.bad;
        end
        text(ax, (q-0.5)*T, top*0.92, label, 'HorizontalAlignment', 'center', ...
            'FontWeight', 'bold', 'Color', col, 'FontSize', 11);
    end
    ax.XLim = [0 max(nShow*T, t(end))];
    ax.YLim = [-top top*1.08];
    legend(ax, 'Location', 'southoutside', 'Orientation', 'horizontal');
    xlabel(ax, 'time (s)');
    ylabel(ax, 'amplitude');
    title(ax, sprintf('%s waveform, first %d symbols  (%g dB): what the antenna would send and what arrives', ...
        s.name, nShow, one.EbN0dB));
end

function draw_signal_space(ax, s, C)
    reset_axes(ax, C);
    hold(ax, 'on');
    if strcmp(s.key, 'bfsk')
        plot(ax, [1 0], [0 1], 'o', 'MarkerSize', 11, 'MarkerFaceColor', s.accent, ...
            'MarkerEdgeColor', C.text);
        text(ax, 1, 0.18, '1 (f_1)', 'HorizontalAlignment', 'center', 'FontWeight', 'bold');
        text(ax, 0.18, 1, '0 (f_2)', 'FontWeight', 'bold');
        plot(ax, [-0.4 1.4], [-0.4 1.4], '--', 'Color', C.muted);
        lim = [-0.4 1.4];
        xlabel(ax, '\phi_1 (f_1 tone)'); ylabel(ax, '\phi_2 (f_2 tone)');
        sub = 'orthogonal tones, distance √(2E_b)';
    else
        [pts, labels, thr] = ideal_points(s.key);
        for th = thr
            xline(ax, th, '--', 'Color', C.muted);
            yline(ax, th, '--', 'Color', C.muted);
        end
        plot(ax, real(pts), imag(pts), 'o', 'MarkerSize', 8, ...
            'MarkerFaceColor', s.accent, 'MarkerEdgeColor', C.text);
        off = 0.08*max(abs(real(pts)));
        for q = 1:numel(pts)
            text(ax, real(pts(q)), imag(pts(q)) + 1.6*off, labels{q}, ...
                'HorizontalAlignment', 'center', 'FontSize', 8, 'Color', C.text);
        end
        lim = 1.4*max(abs(real(pts)))*[-1 1];
        xlabel(ax, 'I'); ylabel(ax, 'Q');
        if s.k == 2
            sub = '4 points, Gray labels';
        else
            sub = '16 points, Gray labels';
        end
    end
    axis(ax, 'equal');
    ax.XLim = lim; ax.YLim = lim;
    ax.XTickLabel = {}; ax.YTickLabel = {};
    title(ax, {sprintf('%s · %d bit%s/symbol', s.name, s.k, plural(s.k)), sub}, ...
        'Color', s.accent);
end

function [pts, labels, thr] = ideal_points(key)
    if strcmp(key, 'qpsk')
        bits = [0 0; 0 1; 1 0; 1 1];
        pts = map_bits('qpsk', reshape(bits.', [], 1));
        labels = {'00', '01', '10', '11'};
        thr = 0;
    else
        lv = [-3 -1 1 3];
        gray = {'00', '01', '11', '10'};
        pts = complex(zeros(16, 1)); labels = cell(16, 1);
        q = 0;
        for a = 1:4
            for b = 1:4
                q = q + 1;
                pts(q) = (lv(a) + 1j*lv(b))/sqrt(10);
                labels{q} = [gray{a} gray{b}];
            end
        end
        thr = [-2 0 2]/sqrt(10);
    end
end

function reset_axes(ax, C)
% Clear an axes and restore the shared look without touching its layout slot.
    legend(ax, 'off');
    cla(ax);
    hold(ax, 'off');
    axis(ax, 'normal');
    ax.XScale = 'linear'; ax.YScale = 'linear';
    ax.XLimMode = 'auto'; ax.YLimMode = 'auto';
    ax.XTickMode = 'auto'; ax.YTickMode = 'auto';
    ax.XTickLabelMode = 'auto'; ax.YTickLabelMode = 'auto';
    ax.YDir = 'normal';
    ax.Color = [1 1 1];
    ax.XColor = C.axis; ax.YColor = C.axis;
    ax.FontSize = 11;
    ax.Box = 'on';
    ax.XGrid = 'on'; ax.YGrid = 'on';
    ax.XMinorGrid = 'off'; ax.YMinorGrid = 'off';
    ax.GridAlpha = 0.12;
    title(ax, ''); xlabel(ax, ''); ylabel(ax, '');
    hold(ax, 'on');   % keep these settings: plotting must not replace the axes
end

function section_label(parent, row, text)
    lb = uilabel(parent, 'Text', text, 'FontSize', 11, 'FontWeight', 'bold', ...
        'FontColor', [0.36 0.40 0.48]);
    lb.Layout.Row = row;
end

function set_bg(h, color)
    if isprop(h, 'BackgroundColor')
        h.BackgroundColor = color;
    end
end

function c = blend(color, amount)
% Mix a colour with white: amount 0 = colour, 1 = white.
    c = color + (1 - color)*amount;
end

function str = plural(k)
    if k == 1, str = ''; else, str = 's'; end
end

function C = palette()
    C.bg = [0.945 0.953 0.965];
    C.card = [1 1 1];
    C.soft = [0.925 0.937 0.953];
    C.header = [0.106 0.157 0.267];
    C.headerMuted = [0.78 0.83 0.92];
    C.text = [0.13 0.15 0.20];
    C.muted = [0.42 0.46 0.53];
    C.axis = [0.25 0.28 0.33];
    C.bfsk = [0.000 0.447 0.741];
    C.qpsk = [0.067 0.584 0.533];
    C.qam16 = [0.494 0.184 0.556];
    C.zero = [0.929 0.569 0.129];
    C.measured = [0.98 0.80 0.18];
    C.good = [0.20 0.62 0.36];
    C.warn = [0.80 0.45 0.05];
    C.bad = [0.85 0.15 0.15];
end

function lines = about_text()
    lines = { ...
        'EE451 DIGITAL MODULATION LAB', ...
        'Modulation and demodulation of BFSK, QPSK and 16-QAM with BER analysis.', ...
        'IZTECH EE451 Communications term project, Fall 2026.', '', ...
        'TEAM', ...
        '  Halil Yılmaz: BFSK          Atlas Ferhan: QPSK          Emir Dündar: 16-QAM', '', ...
        'WHAT EVERY EXPERIMENT DOES', ...
        '  random bits → modulator → real passband signal s(t) → AWGN channel r(t) = s(t) + n(t)', ...
        '  → correlator receiver → decision → count wrong bits → BER = wrong / sent', ...
        '  The noise level is set by Eb/N0: N0 = Eb / 10^(Eb/N0 dB / 10), per-sample std = √(N0·fs/2).', '', ...
        'THEORY (AWGN, Gray mapping)', ...
        '  BFSK (coherent, orthogonal):  Pb = Q(√(Eb/N0))', ...
        '  QPSK:                         Pb = Q(√(2Eb/N0))      (same as BPSK)', ...
        '  16-QAM (exact):               Pb = ¼[3Q(x) + 2Q(3x) − Q(5x)],  x = √(4Eb/(5N0))', ...
        '  Q(x) = ½·erfc(x/√2): only base MATLAB is used, no Communications Toolbox.', '', ...
        'HOW TO USE', ...
        '  1. Pick a scheme on the left. Each scheme keeps its own settings.', ...
        '  2. Set the bit count and three Eb/N0 values, then press Run.', ...
        '  3. Experiment tab: BER curve, receiver view, table and an error strip (pick the bit range).', ...
        '  4. Signals tab: correlator outputs and the transmitted/received waveform.', ...
        '  5. "Run all 3" runs every scheme and fills the Compare schemes tab.', ...
        '  6. Monte Carlo tab: BER measured at every Eb/N0 step (0.01 dB) and joined into a curve.', '', ...
        'NOTES', ...
        '  • The same seed gives the same bits and the same standard noise samples at every Eb/N0,', ...
        '    so only the noise amplitude changes between the three experiments.', ...
        '  • Zero observed errors never mean BER = 0: a 95% upper bound 1 − 0.05^(1/Ns) is shown instead.', ...
        '  • Simulations are ideally synchronised (known carrier phase and symbol timing).', ...
        '  • 16-QAM uses the same operations as src/qam16_experiment.m; with its defaults', ...
        '    (40000 bits, 0/6/12 dB, seed 16) it reproduces qam16_gui.m exactly.', '', ...
        'FILES', ...
        '  gui/ee451_ber_app.m   this app (single file, can be copied anywhere)', ...
        '  start_app.m           launcher from the repository root', ...
        '  gui/ber_gui.m, gui/qpsk_ber_gui.m, gui/qam16_gui.m   the original per-scheme GUIs'};
end

function options = app_options(options)
    if ~isstruct(options) || ~isscalar(options)
        error('ee451:Options', 'options must be a scalar struct.');
    end
    if ~isfield(options, 'Scheme'), options.Scheme = 'bfsk'; end
    if ~isfield(options, 'Visible'), options.Visible = 'on'; end
    if ~isfield(options, 'AutoRun'), options.AutoRun = false; end
    if ~isfield(options, 'ExportDir'), options.ExportDir = ''; end
    options.Scheme = lower(char(options.Scheme));
    if ~any(strcmp(options.Scheme, {'bfsk', 'qpsk', 'qam16'}))
        error('ee451:Options', 'Scheme must be ''bfsk'', ''qpsk'' or ''qam16''.');
    end
    options.Visible = char(options.Visible);
    if ~any(strcmp(options.Visible, {'on', 'off'}))
        error('ee451:Options', 'Visible must be ''on'' or ''off''.');
    end
    options.AutoRun = logical(options.AutoRun);
    options.ExportDir = char(options.ExportDir);
end
