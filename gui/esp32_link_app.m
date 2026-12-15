function fig = esp32_link_app(options)
%ESP32_LINK_APP Live BER measurement GUI for the two-ESP32 hardware link.
%
%   esp32_link_app              opens the app (or run start_esp32_app).
%   fig = esp32_link_app(opts)  with an options struct:
%       .Visible     'on' (default) or 'off'
%       .Demo        true: no boards, frames are simulated (default false)
%       .DemoFrames  N > 0: process N demo frames at once and return
%                    (for testing without a display; default 0)
%       .DemoSweep   true with DemoFrames: step Eb/N0 0:2:12 dB (default false)
%   Results: getappdata(fig, 'ESP32Results') -> table with one row per
%   (scheme, Eb/N0 setting): errors, bits, BER, measured Eb/N0.
%
%   The boards run firmware/esp32_tx and firmware/esp32_rx (Arduino IDE).
%   Both are connected to this PC with USB at 921600 baud:
%     TX (ESP32 A) prints  T,<mode>,<Eb/N0 dB>,<0 pot | 1 PC>   every frame
%                  accepts M0/M1/M2 (scheme), E<dB> (Eb/N0), P (pot), N (no noise)
%     RX (ESP32 B) prints  R,<mode>,<frame>,<errors>,<bits>,<measured Eb/N0>
%                  and     Z,<mode>,x1,y1,...  (received points of the frame)
%   One frame = 256 symbols (32 training + 224 data), about 1 s.
%   The first 2 frames after any change of scheme or Eb/N0 are not counted.
%
%   Base MATLAB only (serialport, uifigure). Theory curves are inline; the
%   Simulink points are the results of simulink/ber_sweep_all.m (Dec 2026).

    if nargin < 1, options = struct(); end
    opt = defaults(options);

    C.bg = [0.97 0.97 0.96]; C.panel = [1 1 1]; C.text = [0.16 0.16 0.15];
    C.mode = [0.16 0.47 0.78; 0.88 0.51 0.17; 0.23 0.60 0.36];
    MODES = {'BFSK', 'QPSK', '16-QAM'};
    K = [1 2 4];
    SIM_EB = 0:2:12;                                   % Simulink, 20 000 bits/point
    SIM_BER = [0.202 0.158 0.106 0.0573 0.0203 0.0039 2.5e-4;
               0.0528 0.0302 0.012 0.00265 2.0e-4 NaN NaN;
               0.138 0.0977 0.0584 0.0284 0.0091 0.00215 1.5e-4];

    st.tx = []; st.rx = [];
    st.mode = 0; st.ebSet = NaN; st.src = 0;          % last values reported by TX
    st.skip = 2;                                      % frames still to ignore
    st.points = zeros(0, 6);                          % mode, eb, nerr, nbits, sumMeas, frames
    st.hist = zeros(0, 3);                            % frame, BER, Eb/N0 set
    st.frame = 0;
    st.sweep = struct('on', false, 'list', [], 'idx', 0, 'bits', 0);
    st.demoEb = 10; st.demoPot = 6;
    tmr = [];

    % ============================ WINDOW ============================
    fig = uifigure('Name', 'ESP32 BER link: BFSK, QPSK, 16-QAM', ...
        'Position', [60 60 1380 820], 'Visible', opt.Visible, 'Color', C.bg);
    fig.CloseRequestFcn = @(~, ~) on_close();
    g = uigridlayout(fig, [1 2]);
    g.ColumnWidth = {320, '1x'};
    g.BackgroundColor = C.bg;

    % ----------------------------- left -----------------------------
    L = uigridlayout(g, [6 1]);
    L.RowHeight = {180, 70, 120, 150, 70, '1x'};
    L.BackgroundColor = C.bg; L.Padding = [8 8 8 8];

    p1 = uipanel(L, 'Title', 'Bağlantı (921600 baud)', 'BackgroundColor', C.panel);
    g1 = uigridlayout(p1, [5 2]); g1.ColumnWidth = {90, '1x'}; g1.RowHeight = {22, 22, 24, 22, 22};
    uilabel(g1, 'Text', 'TX (ESP32 A)');
    ddTx = uidropdown(g1, 'Items', {'-'});
    uilabel(g1, 'Text', 'RX (ESP32 B)');
    ddRx = uidropdown(g1, 'Items', {'-'});
    btnRefresh = uibutton(g1, 'Text', 'Portları yenile', 'ButtonPushedFcn', @(~, ~) refresh_ports());
    btnConnect = uibutton(g1, 'Text', 'Bağlan', 'ButtonPushedFcn', @(~, ~) toggle_connect());
    cbDemo = uicheckbox(g1, 'Text', 'Demo (kart yok, simüle veri)', 'Value', opt.Demo);
    cbDemo.Layout.Column = [1 2];
    lblConn = uilabel(g1, 'Text', 'Bağlı değil', 'FontColor', [0.6 0.2 0.1]);
    lblConn.Layout.Column = [1 2];

    p2 = uipanel(L, 'Title', 'Modülasyon', 'BackgroundColor', C.panel);
    g2 = uigridlayout(p2, [1 1]);
    ddMode = uidropdown(g2, 'Items', MODES, 'ItemsData', 0:2, 'Value', 0, ...
        'ValueChangedFcn', @(src, ~) send_tx(sprintf('M%d', src.Value)));

    p3 = uipanel(L, 'Title', 'Eb/N0 kaynağı', 'BackgroundColor', C.panel);
    g3 = uigridlayout(p3, [3 2]); g3.RowHeight = {24, 30, 24}; g3.ColumnWidth = {'1x', 70};
    ddSrc = uidropdown(g3, 'Items', {'Pot (GPIO35)', 'Bilgisayar'}, 'ItemsData', [0 1], ...
        'ValueChangedFcn', @(~, ~) src_changed());
    btnOff = uibutton(g3, 'Text', 'Gürültü yok', 'ButtonPushedFcn', @(~, ~) send_tx('N'));
    sl = uislider(g3, 'Limits', [0 12], 'Value', 10, 'MajorTicks', 0:2:12, 'Enable', 'off', ...
        'ValueChangedFcn', @(src, ~) send_tx(sprintf('E%.1f', round(src.Value * 2) / 2)));
    sl.Layout.Column = [1 2];
    lblSl = uilabel(g3, 'Text', 'Kaydırıcı sadece "Bilgisayar" modunda');
    lblSl.Layout.Column = [1 2];

    p4 = uipanel(L, 'Title', 'Otomatik tarama (TX Eb/N0 bilgisayardan)', 'BackgroundColor', C.panel);
    g4 = uigridlayout(p4, [4 2]); g4.RowHeight = {24, 24, 24, 26}; g4.ColumnWidth = {110, '1x'};
    uilabel(g4, 'Text', 'Eb/N0 listesi [dB]');
    efList = uieditfield(g4, 'Value', '0:2:12');
    uilabel(g4, 'Text', 'Nokta başına bit');
    efBits = uieditfield(g4, 'numeric', 'Value', 20000, 'Limits', [1000 1e7]);
    btnSweep = uibutton(g4, 'Text', 'Taramayı başlat', 'ButtonPushedFcn', @(~, ~) toggle_sweep());
    btnSweep.Layout.Column = [1 2];
    lblSweep = uilabel(g4, 'Text', ' ');
    lblSweep.Layout.Column = [1 2];

    p5 = uipanel(L, 'Title', 'Kayıt', 'BackgroundColor', C.panel);
    g5 = uigridlayout(p5, [1 2]);
    uibutton(g5, 'Text', 'Sıfırla', 'ButtonPushedFcn', @(~, ~) reset_points());
    uibutton(g5, 'Text', 'CSV + PNG kaydet', 'ButtonPushedFcn', @(~, ~) save_results());

    p6 = uipanel(L, 'Title', 'Canlı', 'BackgroundColor', C.panel);
    g6 = uigridlayout(p6, [5 2]); g6.ColumnWidth = {140, '1x'};
    uilabel(g6, 'Text', 'Eb/N0 ayarlı');    lblSet = uilabel(g6, 'Text', '-', 'FontWeight', 'bold');
    uilabel(g6, 'Text', 'Eb/N0 ölçülen');   lblMeas = uilabel(g6, 'Text', '-', 'FontWeight', 'bold');
    uilabel(g6, 'Text', 'Son çerçeve BER'); lblFrame = uilabel(g6, 'Text', '-', 'FontWeight', 'bold');
    uilabel(g6, 'Text', 'Bu nokta');        lblPoint = uilabel(g6, 'Text', '-', 'FontWeight', 'bold');
    uilabel(g6, 'Text', 'Çerçeve');         lblNo = uilabel(g6, 'Text', '0');

    % ----------------------------- right ----------------------------
    R = uigridlayout(g, [2 2]);
    R.RowHeight = {'1.4x', '1x'}; R.BackgroundColor = C.bg;
    axB = uiaxes(R); axB.Layout.Column = [1 2];
    axC = uiaxes(R);
    axT = uiaxes(R);
    title(axC, 'Alınan noktalar (son çerçeve)');
    title(axT, 'Çerçeve başına BER');
    xlabel(axT, 'çerçeve'); ylabel(axT, 'BER'); axT.YScale = 'log'; grid(axT, 'on');

    refresh_ports();
    draw_ber();

    if opt.DemoFrames > 0
        cbDemo.Value = true;
        if opt.DemoSweep
            ddSrc.Value = 1;
            ebl = 0:2:12;
            per = max(3, ceil(opt.DemoFrames / (3 * numel(ebl))));
            for m = 0:2
                ddMode.Value = m;
                for eb = ebl
                    st.demoEb = eb;
                    for f = 1:per, demo_frame(); end
                end
            end
        else
            for f = 1:opt.DemoFrames, demo_frame(); end
        end
        draw_ber();
        publish();
        return
    end
    if opt.Demo, toggle_connect(); end

    % ============================ SERIAL ============================
    function refresh_ports()
        try
            p = cellstr(serialportlist("available"));
        catch
            p = {};
        end
        if isempty(p), p = {'-'}; end
        ddTx.Items = p; ddRx.Items = p;
        if numel(p) >= 2, ddRx.Value = p{2}; end
    end

    function toggle_connect()
        if ~isempty(tmr)                                   % disconnect
            stop_timer();
            st.tx = []; st.rx = [];
            btnConnect.Text = 'Bağlan';
            lblConn.Text = 'Bağlı değil'; lblConn.FontColor = [0.6 0.2 0.1];
            return
        end
        if ~cbDemo.Value
            try
                st.tx = serialport(ddTx.Value, 921600); configureTerminator(st.tx, "LF");
                st.rx = serialport(ddRx.Value, 921600); configureTerminator(st.rx, "LF");
                flush(st.tx); flush(st.rx);
            catch err
                st.tx = []; st.rx = [];
                uialert(fig, sprintf('Port açılamadı: %s\nArduino IDE Serial Monitor açıksa kapat.', err.message), 'Bağlantı');
                return
            end
            send_tx(sprintf('M%d', ddMode.Value));
            src_changed();
        end
        tmr = timer('ExecutionMode', 'fixedSpacing', 'Period', 0.1, ...
            'TimerFcn', @(~, ~) poll(), 'ErrorFcn', @(~, ~) []);
        start(tmr);
        btnConnect.Text = 'Bağlantıyı kes';
        if cbDemo.Value, lblConn.Text = 'Demo çalışıyor'; else, lblConn.Text = 'Bağlı'; end
        lblConn.FontColor = [0.1 0.5 0.2];
    end

    function stop_timer()
        if ~isempty(tmr) && isvalid(tmr), stop(tmr); delete(tmr); end
        tmr = [];
    end

    function on_close()
        stop_timer();
        st.tx = []; st.rx = [];
        delete(fig);
    end

    function send_tx(s)
        if cbDemo.Value
            if s(1) == 'M', st.mode = str2double(s(2:end)); st.skip = 2; end
            if s(1) == 'E', st.demoEb = str2double(s(2:end)); end
            if s(1) == 'N', st.demoEb = 99; end
            return
        end
        if ~isempty(st.tx)
            try, writeline(st.tx, s); catch, end
        end
    end

    function src_changed()
        if ddSrc.Value == 1
            sl.Enable = 'on';
            send_tx(sprintf('E%.1f', round(sl.Value * 2) / 2));
        else
            sl.Enable = 'off';
            send_tx('P');
        end
    end

    function poll()
        try
            if cbDemo.Value
                demo_frame();
            else
                while ~isempty(st.tx) && st.tx.NumBytesAvailable > 0
                    handle_line(readline(st.tx));
                end
                while ~isempty(st.rx) && st.rx.NumBytesAvailable > 0
                    handle_line(readline(st.rx));
                end
            end
            sweep_step();
        catch
        end
    end

    % ============================ PARSING ===========================
    function handle_line(s)
        s = strtrim(char(s));
        if numel(s) < 3, return, end
        f = strsplit(s, ',');
        switch f{1}
            case 'T'
                m = str2double(f{2}); eb = str2double(f{3});
                if m ~= st.mode || ~isequaln(eb, st.ebSet), st.skip = 2; end
                st.mode = m; st.ebSet = eb; st.src = str2double(f{4});
                lblSet.Text = eb_text(eb);
            case 'R'
                m = str2double(f{2}); ne = str2double(f{4}); nb = str2double(f{5});
                meas = str2double(f{6});
                add_frame(m, ne, nb, meas);
            case 'Z'
                v = str2double(f(3:end));
                draw_points(str2double(f{2}), v(1:2:end), v(2:2:end));
        end
    end

    function add_frame(m, ne, nb, meas)
        st.frame = st.frame + 1;
        lblNo.Text = sprintf('%d', st.frame);
        lblFrame.Text = sprintf('%.2e  (%d / %d)', ne / max(nb, 1), ne, nb);
        lblMeas.Text = sprintf('%.1f dB', meas);
        st.hist(end + 1, :) = [st.frame, ne / max(nb, 1), st.ebSet];
        if m ~= st.mode || isnan(st.ebSet) || st.skip > 0
            st.skip = max(st.skip - 1, 0);
            draw_hist();
            return
        end
        i = find(st.points(:, 1) == m & st.points(:, 2) == st.ebSet, 1);
        if isempty(i)
            st.points(end + 1, :) = [m, st.ebSet, 0, 0, 0, 0];
            i = size(st.points, 1);
        end
        st.points(i, 3:6) = st.points(i, 3:6) + [ne, nb, meas, 1];
        P = st.points(i, :);
        lblPoint.Text = sprintf('%s %s: %d / %d', MODES{m + 1}, eb_text(P(2)), P(3), P(4));
        if st.sweep.on, st.sweep.bits = st.sweep.bits + nb; end
        draw_hist();
        draw_ber();
        publish();
    end

    % ============================ SWEEP =============================
    function toggle_sweep()
        if st.sweep.on
            st.sweep.on = false; btnSweep.Text = 'Taramayı başlat'; lblSweep.Text = 'Durduruldu';
            return
        end
        try
            lst = eval(efList.Value);
        catch
            uialert(fig, 'Eb/N0 listesi okunamadı, örnek: 0:2:12', 'Tarama'); return
        end
        ddSrc.Value = 1; sl.Enable = 'on';
        st.sweep = struct('on', true, 'list', lst(:).', 'idx', 1, 'bits', 0);
        btnSweep.Text = 'Taramayı durdur';
        go_point();
    end

    function go_point()
        eb = st.sweep.list(st.sweep.idx);
        sl.Value = min(max(eb, 0), 12);
        send_tx(sprintf('E%.1f', eb));
        st.sweep.bits = 0; st.skip = 2;
        lblSweep.Text = sprintf('%s %s (%d/%d)', MODES{ddMode.Value + 1}, eb_text(eb), ...
            st.sweep.idx, numel(st.sweep.list));
    end

    function sweep_step()
        if ~st.sweep.on || st.sweep.bits < efBits.Value, return, end
        st.sweep.idx = st.sweep.idx + 1;
        if st.sweep.idx > numel(st.sweep.list)
            st.sweep.on = false; btnSweep.Text = 'Taramayı başlat'; lblSweep.Text = 'Bitti';
            return
        end
        go_point();
    end

    % ============================ DEMO ==============================
    function demo_frame()
        m = ddMode.Value;
        if ddSrc.Value == 0
            st.demoPot = min(12, max(0, st.demoPot + 0.05 * randn));
            eb = round(st.demoPot * 2) / 2;
        else
            eb = st.demoEb;
        end
        handle_line(sprintf('T,%d,%.1f,%d', m, eb, ddSrc.Value));
        nb = 224 * K(m + 1);
        p = min(0.5, 1.08 * theory(m, eb));
        ne = sum(rand(nb, 1) < p);
        handle_line(sprintf('R,%d,%d,%d,%d,%.2f', m, st.frame + 1, ne, nb, min(eb, 40) + 0.25 * randn));
        z = demo_points(m, min(eb, 40));
        handle_line(['Z,' num2str(m) sprintf(',%.2f', z)]);
    end

    function z = demo_points(m, eb)
        n = 32; g = 10^(eb / 10);
        switch m
            case 0
                b = rand(1, n) > 0.5;
                x = abs(double(~b) + sqrt(1 / (2 * g)) * (randn(1, n) + 1j * randn(1, n)) / sqrt(2));
                y = abs(double(b) + sqrt(1 / (2 * g)) * (randn(1, n) + 1j * randn(1, n)) / sqrt(2));
                z = reshape([x; y], 1, []); return
            case 1
                s = ((2 * (rand(1, n) > 0.5) - 1) + 1j * (2 * (rand(1, n) > 0.5) - 1)) / sqrt(2);
                sd = sqrt(1 / (2 * g)) / sqrt(2);
            otherwise
                lv = [-3 -1 1 3];
                s = (lv(randi(4, 1, n)) + 1j * lv(randi(4, 1, n))) / (3 * sqrt(2));
                sd = sqrt((10 / 18) / (4 * g)) / sqrt(2);
        end
        r = s + sd * (randn(1, n) + 1j * randn(1, n));
        z = reshape([real(r); imag(r)], 1, []);
    end

    % ============================ PLOTS =============================
    function draw_ber()
        cla(axB); hold(axB, 'on');
        f = 0:0.1:12;
        h = gobjects(0); names = {};
        for m = 0:2
            c = C.mode(m + 1, :);
            h(end + 1) = plot(axB, f, theory(m, f), '-', 'Color', c, 'LineWidth', 1.3); %#ok<AGROW>
            names{end + 1} = [MODES{m + 1} ' teori']; %#ok<AGROW>
            ok = ~isnan(SIM_BER(m + 1, :));
            h(end + 1) = plot(axB, SIM_EB(ok), SIM_BER(m + 1, ok), 's', 'Color', c, ...
                'MarkerSize', 7, 'LineWidth', 1.1); %#ok<AGROW>
            names{end + 1} = [MODES{m + 1} ' Simulink']; %#ok<AGROW>
            P = st.points(st.points(:, 1) == m & st.points(:, 4) > 0, :);
            if ~isempty(P)
                ber = P(:, 3) ./ P(:, 4);
                z = ber == 0;
                ber(z) = 0.5 ./ P(z, 4);             % no errors: draw at 0.5/bits as an upper hint
                h(end + 1) = plot(axB, min(P(:, 2), 12.5), ber, 'o', 'Color', c, ...
                    'MarkerFaceColor', c, 'MarkerSize', 8); %#ok<AGROW>
                names{end + 1} = [MODES{m + 1} ' ESP32 ölçüm']; %#ok<AGROW>
            end
        end
        hold(axB, 'off');
        axB.YScale = 'log'; axB.YLim = [1e-5 1]; axB.XLim = [0 12.5];
        grid(axB, 'on'); xlabel(axB, 'E_b/N_0 [dB] (ayarlı)'); ylabel(axB, 'BER');
        title(axB, 'BER: teori (çizgi), Simulink (kare), ESP32 donanım (dolu daire)');
        legend(axB, h, names, 'Location', 'southwest', 'NumColumns', 3, 'FontSize', 8);
    end

    function draw_points(m, x, y)
        cla(axC); hold(axC, 'on');
        c = C.mode(m + 1, :);
        if m == 0
            plot(axC, x, y, '.', 'Color', c, 'MarkerSize', 14);
            plot(axC, [0 1.6], [0 1.6], 'k:');
            plot(axC, [1 0], [0 1], 'kx', 'MarkerSize', 10, 'LineWidth', 1.5);
            xlabel(axC, '|z_0| (1 kHz)'); ylabel(axC, '|z_1| (2 kHz)');
            axis(axC, [0 1.6 0 1.6]);
        else
            if m == 1
                ref = [1 1 -1 -1; 1 -1 1 -1] / sqrt(2);
            else
                [a, b] = meshgrid([-3 -1 1 3]); ref = [a(:).'; b(:).'] / (3 * sqrt(2));
            end
            plot(axC, ref(1, :), ref(2, :), 'k+', 'MarkerSize', 10, 'LineWidth', 1.2);
            plot(axC, x, y, '.', 'Color', c, 'MarkerSize', 14);
            xline(axC, 0, ':'); yline(axC, 0, ':');
            xlabel(axC, 'I'); ylabel(axC, 'Q'); axis(axC, [-1.4 1.4 -1.4 1.4]);
        end
        axC.DataAspectRatio = [1 1 1];
        hold(axC, 'off'); grid(axC, 'on');
        title(axC, sprintf('Alınan noktalar, %s (son çerçeve)', MODES{m + 1}));
    end

    function draw_hist()
        H = st.hist(max(1, end - 199):end, :);
        b = H(:, 2); b(b == 0) = NaN;
        semilogy(axT, H(:, 1), b, '.-', 'Color', C.mode(st.mode + 1, :));
        axT.YLim = [1e-4 1]; grid(axT, 'on');
        xlabel(axT, 'çerçeve'); ylabel(axT, 'BER');
        title(axT, 'Çerçeve başına BER (sıfır hatalı çerçeveler çizilmez)');
    end

    function reset_points()
        st.points = zeros(0, 6); st.hist = zeros(0, 3); st.frame = 0;
        draw_ber(); cla(axT); publish();
    end

    function save_results()
        T = results_table();
        here = fileparts(mfilename('fullpath'));
        out = fullfile(here, '..', 'results', 'esp32');
        if ~exist(out, 'dir'), mkdir(out); end
        stamp = datestr(now, 'yyyymmdd_HHMMSS'); %#ok<TNOW1,DATST>
        writetable(T, fullfile(out, ['esp32_ber_' stamp '.csv']));
        try
            exportgraphics(axB, fullfile(out, ['esp32_ber_' stamp '.png']), 'Resolution', 150);
        catch
        end
        uialert(fig, sprintf('Kaydedildi: results/esp32/esp32_ber_%s.csv', stamp), 'Kayıt', 'Icon', 'success');
    end

    function T = results_table()
        P = st.points;
        scheme = MODES(P(:, 1) + 1).';
        T = table(scheme, P(:, 2), P(:, 3), P(:, 4), P(:, 3) ./ max(P(:, 4), 1), ...
            P(:, 5) ./ max(P(:, 6), 1), ...
            'VariableNames', {'scheme', 'EbN0_set_dB', 'errors', 'bits', 'BER', 'EbN0_measured_dB'});
    end

    function publish()
        setappdata(fig, 'ESP32Results', results_table());
    end
end

% ================================ helpers ================================
function opt = defaults(o)
    opt.Visible = 'on'; opt.Demo = false; opt.DemoFrames = 0; opt.DemoSweep = false;
    f = fieldnames(o);
    for i = 1:numel(f), opt.(f{i}) = o.(f{i}); end
end

function Pb = theory(m, eb)
    g = 10 .^ (min(eb, 40) / 10);
    Q = @(x) 0.5 * erfc(x / sqrt(2));
    switch m
        case 0, Pb = 0.5 * exp(-g / 2);
        case 1, Pb = Q(sqrt(2 * g));
        otherwise
            x = sqrt(4 * g / 5);
            Pb = (3 * Q(x) + 2 * Q(3 * x) - Q(5 * x)) / 4;
    end
end

function s = eb_text(eb)
    if isnan(eb), s = '-'; elseif eb >= 40, s = 'gürültü yok'; else, s = sprintf('%.1f dB', eb); end
end
