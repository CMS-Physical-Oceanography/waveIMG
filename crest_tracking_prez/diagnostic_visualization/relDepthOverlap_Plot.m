%% relErr_depth_multi.m
% Relative depth error vs survey depth for many runs on one figure.
%   light solid  = raw celerity, one line per run
%   light dashed = PIV-corrected celerity, one line per run (only runs with PIV)
%   bold lines   = linear regression through every run's depth-binned means
% Second figure: one subplot per run for diagnosing good/bad runs.

warning('off', 'MATLAB:table:ModifiedAndSavedVarnames')   % tide csv headers

%% USER INPUT
% 'camera_yyyymmdd_hhmm' -> that camera only
% 'yyyymmdd_hhmm'        -> every camera with a mat file at that date/hour
runList = {
    % 'rod13_20130924_1500'
    % 'rod13_20130925_1600'
    % 'rod13_20131001_1100'
    % 'rod13_20131002_1200'
    % 'rod13_20131002_1400'
    % 'rod13_20131021_1500'
    % 'rod13_20131022_1600'
    % 'NorthTower21_20210829_1300'
    % 'NorthTower21_20210904_1600'
    % 'NorthTower22_20221008_1030'
    'SouthTower21_20210829_1300' % south tower runs not synced or sumn
    'SouthTower21_20210904_1600'
    };

maxDayOffset = 1;        % bathy search: same day first, then up to +/- this many days
lineMode     = 'fit';    % per-run line: 'fit' (best-fit line) or 'mean' (mean-by-depth curve)

cfg.bin_size   = 5;            % m
cfg.min_pts    = 3;            % min survey pts per bin
cfg.min_c_pts  = 10;           % min celerity pts per bin
cfg.g          = 9.81;
cfg.piv_bin    = minutes(2);
cfg.piv_pad    = minutes(10);
cfg.piv_u_sign = -1;           % flips raw PIV u to FRF x (onshore +)
cfg.depthBins  = 0.5:0.25:3;  % depth bin centers for the mean-by-depth curve
cfg.depthHalf  = 0.125;

%% paths
dataRoot    = '/Users/prezleystrait/Library/CloudStorage/OneDrive-UNC-Wilmington/rips_onedrive/NSF_Eddies';
matDir      = fullfile(dataRoot, 'mat_data');
surveyDir   = fullfile(dataRoot, 'data', 'bathy_surveys');
tideDir     = fullfile(dataRoot, 'data', 'tide_duck');
pivDriveDir = fullfile('/Volumes/RODSEX Video', 'PIV Means');
pivFile2013 = '/Users/prezleystrait/Library/CloudStorage/OneDrive-UNC-Wilmington/RIPS_local/waveIMG_cpy/waveIMG-main/waveIMG-main/data/PIV_2min/PVLAB_PIV_SurfaceFlows.mat';

%% expand run list into mat files (one per camera per date/hour; newest if several)
runs = struct('file',{},'name',{},'date',{},'hhmm',{});
for k = 1:numel(runList)
    parts = strsplit(runList{k}, '_');
    runDate = parts{end-1};  hhmm = parts{end};
    if numel(parts) > 2
        pat = sprintf('%s_%s_%s*.mat', strjoin(parts(1:end-2),'_'), runDate, hhmm);
    else
        pat = sprintf('*_%s_%s*.mat', runDate, hhmm);
    end
    L = dir(fullfile(matDir, pat));
    if isempty(L); warning('No mat file matching %s', pat); continue; end
    cams = regexprep({L.name}, ['_' runDate '_.*$'], '');
    for cam = unique(cams)
        Lc = L(strcmp(cams, cam{1}));
        [~, iNew] = max([Lc.datenum]);
        runs(end+1) = struct('file', fullfile(Lc(iNew).folder, Lc(iNew).name), ...
            'name', sprintf('%s %s %s', cam{1}, runDate, hhmm), 'date', runDate, 'hhmm', hhmm); %#ok<SAGROW>
    end
end
if isempty(runs); error('No mat files found for any entry in runList.'); end

%% process each run
pivCache = containers.Map('KeyType','char','ValueType','any');
res = struct('name',{},'survey',{},'dayOff',{},'hasPIV',{},'xr',{},'yr',{},'xa',{},'ya',{},'depth',{},'err_raw',{},'err_adj',{});
for k = 1:numel(runs)
    R = runs(k);
    try
        fprintf('\n--- %s ---\n', R.name);
        yrStr = R.date(1:4);
        t0 = datetime(R.date, 'InputFormat','yyyyMMdd') + hours(str2double(R.hhmm(1:2))) + minutes(str2double(R.hhmm(3:4)));

        % bathy survey: same day, else nearest within +/- maxDayOffset
        [surveyFile, dayOff] = findSurvey(surveyDir, R.date, maxDayOffset);
        fprintf('survey: %s (%+d day)\n', surveyFile, dayOff);

        % tide: mean water level over the hour
        tideFile = fullfile(tideDir, sprintf('duck_waterLvls%s.csv', yrStr));
        if ~exist(tideFile,'file'); error('No tide file: %s', tideFile); end
        tide = hourlyTide(tideFile, dateshift(t0,'start','hour'));

        % video celerity
        S = load(R.file, 'all_celerity_total', 'all_celerity_time_total');
        C = S.all_celerity_total;
        tv = S.all_celerity_time_total;
        if ~isdatetime(tv); tv = datetime(tv, 'ConvertFrom','datenum'); end
        if ~isempty(tv.TimeZone); tv.TimeZone = ''; end

        % PIV: first candidate file that overlaps the video window
        cands = {};
        if strcmp(yrStr,'2013'); cands{end+1} = pivFile2013; end
        D = dir(fullfile(pivDriveDir, sprintf('*_PIV_%s_%s*.mat', R.date, R.hhmm(1:2))));
        cands = [cands, fullfile({D.folder}, {D.name})]; %#ok<AGROW>
        P = [];
        for c = 1:numel(cands)
            if ~exist(cands{c},'file'); continue; end
            if ~isKey(pivCache, cands{c}); pivCache(cands{c}) = loadPIV(cands{c}); end
            Pc = pivCache(cands{c});
            if isempty(Pc); continue; end
            if isempty(Pc.t)   % no time vector: one hourly-mean field for this run
                Pc.t = dateshift(t0,'start','hour') + minutes(30);
                P = Pc; break
            end
            if any(Pc.t >= min(tv)-cfg.piv_pad & Pc.t <= max(tv)+cfg.piv_pad); P = Pc; break; end
        end
        if isempty(P); fprintf('PIV: none\n'); else; fprintf('PIV: %s\n', P.file); end

        [depth, err_raw, err_adj] = relErrGrid(C, tv, P, surveyFile, tide, cfg);
        [xr, yr] = depthBinMeans(depth, err_raw, cfg);
        [xa, ya] = depthBinMeans(depth, err_adj, cfg);

        res(end+1) = struct('name',R.name, 'survey',surveyFile, 'dayOff',dayOff, ...
            'hasPIV',~isempty(P), 'xr',xr, 'yr',yr, 'xa',xa, 'ya',ya, ...
            'depth',depth, 'err_raw',err_raw, 'err_adj',err_adj); %#ok<SAGROW>
    catch ME
        warning('Skipping %s: %s', R.name, ME.message);
    end
end
if isempty(res); error('No runs processed.'); end

%% figure
col_raw = [0.10 0.30 0.80];   col_adj = [0.80 0.30 0.05];
lighten = @(c) c + 0.6*(1 - c);
figure('Color','w'); hold on

h_run_raw = gobjects(0);  h_run_adj = gobjects(0);
for k = 1:numel(res)
    h = plotRunLine(res(k).xr, res(k).yr, lineMode, '-', lighten(col_raw));
    if ~isempty(h); h_run_raw(end+1) = h; end 
    if res(k).hasPIV
        h = plotRunLine(res(k).xa, res(k).ya, lineMode, '-', lighten(col_adj));
        if ~isempty(h); h_run_adj(end+1) = h; end 
    end
end

% pooled regression through every run's depth-binned means
Xr = [res.xr];  Yr = [res.yr];
[p_raw, R2_raw] = linFit(Xr, Yr);
xx = [min(Xr) max(Xr)];
h_fit_raw = plot(xx, polyval(p_raw, xx), '-', 'Color', col_raw, 'LineWidth', 3);
leg_h = [h_run_raw(1), h_fit_raw];
leg_s = {sprintf('Raw: individual runs (n = %d)', numel(h_run_raw)), 'Raw: linear regression'};

hasAdj = any([res.hasPIV]);
if hasAdj
    Xa = [res.xa];  Ya = [res.ya];
    [p_adj, R2_adj] = linFit(Xa, Ya);
    xx = [min(Xa) max(Xa)];
    h_fit_adj = plot(xx, polyval(p_adj, xx), '-', 'Color', col_adj, 'LineWidth', 3);
    leg_h = [leg_h, h_run_adj(1), h_fit_adj];
    leg_s = [leg_s, {sprintf('PIV: individual runs (n = %d)', numel(h_run_adj)), 'PIV: linear regression'}];
end

yline(0,'k-', 'HandleVisibility','off')
xlabel('Survey Depth [m]')
yL = ylabel('$\epsilon$ / h'); yL.Interpreter = 'latex';
title('Relative Depth Error vs. Survey Depth (all runs)', 'FontSize', 15)
grid minor; box on
xlim([cfg.depthBins(1) cfg.depthBins(end)]); ylim([-0.8 0.8])
legend(leg_h, leg_s, 'Location','northeast')

text(0.98, 0.09, sprintf('Raw: \\epsilon/h = %.3f h %+.3f   (R^2 = %.2f)', p_raw(1), p_raw(2), R2_raw), ...
    'Units','normalized', 'HorizontalAlignment','right', 'Color',col_raw, 'FontSize',12, 'FontWeight','bold')
if hasAdj
    text(0.98, 0.04, sprintf('PIV: \\epsilon/h = %.3f h %+.3f   (R^2 = %.2f)', p_adj(1), p_adj(2), R2_adj), ...
        'Units','normalized', 'HorizontalAlignment','right', 'Color',col_adj, 'FontSize',12, 'FontWeight','bold')
end

%% summary
fprintf('\n%-32s %-6s %-5s %s\n', 'run', 'dayOff', 'PIV', 'survey');
for k = 1:numel(res)
    [~, sn, se] = fileparts(res(k).survey);
    fprintf('%-32s %+-6d %-5s %s\n', res(k).name, res(k).dayOff, string(res(k).hasPIV), [sn se]);
end
fprintf('\nRaw regression: eps/h = %.4f h %+.4f (R^2 = %.3f)\n', p_raw(1), p_raw(2), R2_raw);
if hasAdj; fprintf('PIV regression: eps/h = %.4f h %+.4f (R^2 = %.3f)\n', p_adj(1), p_adj(2), R2_adj); end

%% diagnostic figure: one subplot per run
nRun = numel(res);
nCol = ceil(sqrt(nRun));  nRow = ceil(nRun / nCol);
figure;
tl = tiledlayout(nRow, nCol, 'TileSpacing','compact', 'Padding','compact');
for k = 1:nRun
    ax = nexttile; hold(ax,'on')
    r = res(k);

    % individual 5x5 m bins
    plot(ax, r.depth, r.err_raw, '.', 'Color', lighten(col_raw), 'MarkerSize', 6, 'HandleVisibility','off');
    if r.hasPIV
        plot(ax, r.depth, r.err_adj, '.', 'Color', lighten(col_adj), 'MarkerSize', 6, 'HandleVisibility','off');
    end

    % depth-binned means + per-run fit
    lbl = {};
    if numel(r.xr) >= 2
        [pr, R2r] = linFit(r.xr, r.yr);
        plot(ax, r.xr, r.yr, 'o', 'Color', col_raw, 'MarkerFaceColor', col_raw, 'MarkerSize', 4, 'HandleVisibility','off');
        plot(ax, r.xr([1 end]), polyval(pr, r.xr([1 end])), '-', 'Color', col_raw, 'LineWidth', 1.5, 'HandleVisibility','off');
        lbl{end+1} = sprintf('\\color[rgb]{%.2f %.2f %.2f}raw: m = %.2f, R^2 = %.2f, |\\epsilon/h| = %.2f', ...
            col_raw, pr(1), R2r, mean(abs(r.yr)));
    end
    if r.hasPIV && numel(r.xa) >= 2
        [pa, R2a] = linFit(r.xa, r.ya);
        plot(ax, r.xa, r.ya, 's', 'Color', col_adj, 'MarkerFaceColor', col_adj, 'MarkerSize', 4, 'HandleVisibility','off');
        plot(ax, r.xa([1 end]), polyval(pa, r.xa([1 end])), '-', 'Color', col_adj, 'LineWidth', 1.5, 'HandleVisibility','off');
        lbl{end+1} = sprintf('\\color[rgb]{%.2f %.2f %.2f}PIV: m = %.2f, R^2 = %.2f, |\\epsilon/h| = %.2f', ...
            col_adj, pa(1), R2a, mean(abs(r.ya)));
    end
    if isempty(lbl); lbl = {'< 2 depth bins -- no fit'}; end

    yline(ax, 0, 'k:')
    text(ax, 0.02, 0.04, strjoin(lbl, '\n'), 'Units','normalized', 'VerticalAlignment','bottom', ...
        'FontSize', 8, 'FontWeight','bold', 'BackgroundColor', [1 1 1 0.7])
    [~, sn] = fileparts(r.survey);
    title(ax, {r.name, sprintf('survey %s (%+d d)%s', regexp(sn,'\d{8}','match','once'), r.dayOff, ...
        repmat(' -- no PIV', 1, ~r.hasPIV))}, 'FontSize', 9, 'Interpreter','none')
    grid(ax,'minor'); box(ax,'on')
    xlim(ax, [cfg.depthBins(1) cfg.depthBins(end)]); ylim(ax, [-1 1])
end
xlabel(tl, 'Survey Depth [m]')
ylabel(tl, '$\epsilon$ / h', 'Interpreter','latex')
title(tl, 'Relative Depth Error by Run')


% %% relative depth error figures split by year group
% yrGroups   = { {'2013'}, {'2021','2022'} };
% grpLabels  = { '2013', '2021/2022' };
% runYears   = cellfun(@(s) s(1:4), regexp({res.name}, '\d{8}', 'match', 'once'), 'UniformOutput', false);
% 
% for g = 1:numel(yrGroups)
%     rg = res(ismember(runYears, yrGroups{g}));
%     if isempty(rg); fprintf('No processed runs for %s; skipping its figure\n', grpLabels{g}); continue; end
% 
%     figure('Color','w'); hold on
%     hr = gobjects(0);  ha = gobjects(0);
%     for k = 1:numel(rg)
%         h = plotRunLine(rg(k).xr, rg(k).yr, lineMode, '-', lighten(col_raw));
%         if ~isempty(h); hr(end+1) = h; end %#ok<SAGROW>
%         if rg(k).hasPIV
%             h = plotRunLine(rg(k).xa, rg(k).ya, lineMode, '-', lighten(col_adj));
%             if ~isempty(h); ha(end+1) = h; end %#ok<SAGROW>
%         end
%     end
% 
%     lh = gobjects(0);  ls = {};
%     Xr = [rg.xr];  Yr = [rg.yr];
%     if numel(Xr) >= 2
%         [pr, R2r] = linFit(Xr, Yr);
%         xx = [min(Xr) max(Xr)];
%         hf = plot(xx, polyval(pr, xx), '-', 'Color', col_raw, 'LineWidth', 3);
%         if ~isempty(hr); lh(end+1) = hr(1); ls{end+1} = sprintf('Raw: individual runs (n = %d)', numel(hr)); end
%         lh(end+1) = hf;  ls{end+1} = 'Raw: linear regression';
%         text(0.98, 0.09, sprintf('Raw: \\epsilon/h = %.3f h %+.3f   (R^2 = %.2f)', pr(1), pr(2), R2r), ...
%             'Units','normalized', 'HorizontalAlignment','right', 'Color',col_raw, 'FontSize',12, 'FontWeight','bold')
%         fprintf('%s raw regression: eps/h = %.4f h %+.4f (R^2 = %.3f)\n', grpLabels{g}, pr(1), pr(2), R2r);
%     end
% 
%     if any([rg.hasPIV])
%         Xa = [rg.xa];  Ya = [rg.ya];
%         if numel(Xa) >= 2
%             [pa, R2a] = linFit(Xa, Ya);
%             xx = [min(Xa) max(Xa)];
%             hf = plot(xx, polyval(pa, xx), '-', 'Color', col_adj, 'LineWidth', 3);
%             if ~isempty(ha); lh(end+1) = ha(1); ls{end+1} = sprintf('PIV: individual runs (n = %d)', numel(ha)); end
%             lh(end+1) = hf;  ls{end+1} = 'PIV: linear regression';
%             text(0.98, 0.04, sprintf('PIV: \\epsilon/h = %.3f h %+.3f   (R^2 = %.2f)', pa(1), pa(2), R2a), ...
%                 'Units','normalized', 'HorizontalAlignment','right', 'Color',col_adj, 'FontSize',12, 'FontWeight','bold')
%             fprintf('%s PIV regression: eps/h = %.4f h %+.4f (R^2 = %.3f)\n', grpLabels{g}, pa(1), pa(2), R2a);
%         end
%     end
% 
%     yline(0,'k--', 'HandleVisibility','off')
%     xlabel('Survey Depth [m]')
%     yL = ylabel('$\epsilon$ / h'); yL.Interpreter = 'latex';
%     title(sprintf('Relative Depth Error vs. Survey Depth (%s)', grpLabels{g}), 'FontSize', 15)
%     grid minor; box on
%     xlim([cfg.depthBins(1) cfg.depthBins(end)]); ylim([-0.8 0.8])
%     if ~isempty(lh); legend(lh, ls, 'Location','northeast'); end
% end


%% ===================== local functions =====================
function [f, dayOff] = findSurvey(surveyDir, runDate, maxOff)
    L = [dir(fullfile(surveyDir,'*.xyz')); dir(fullfile(surveyDir,'*.csv'))];
    L = L(~contains({L.name}, '['));                      % skip duplicate downloads like name[28].csv
    tok = regexp({L.name}, '(?<!\d)(\d{8})(?!\d)', 'tokens', 'once');
    has = ~cellfun(@isempty, tok);
    L = L(has);  tok = tok(has);
    sd  = datetime(cellfun(@(c) c{1}, tok, 'UniformOutput', false), 'InputFormat','yyyyMMdd');
    off = days(sd - datetime(runDate,'InputFormat','yyyyMMdd'));
    ok  = abs(off) <= maxOff;
    if ~any(ok); error('No survey within +/-%d day of %s in %s', maxOff, runDate, surveyDir); end
    L = L(ok);  off = off(ok);
    % priority: same day > closest > day before; within a day .xyz (local survey) before FRF csv
    isCsv = endsWith({L.name}, '.csv');
    [~, i] = sortrows([abs(off(:)), off(:) > 0, isCsv(:)]);
    f = fullfile(L(i(1)).folder, L(i(1)).name);
    dayOff = off(i(1));
end

function tide = hourlyTide(tideFile, tStart)
    T = readtable(tideFile, 'TextType','string');
    tt = datetime(T.Date,'InputFormat','yyyy/MM/dd') + duration(T.Time_LST_LDT_,'InputFormat','hh:mm');
    in = tt >= tStart & tt < tStart + hours(1);
    if ~any(in); error('No tide data for %s', string(tStart)); end
    tide = mean(T.Verified_m_(in), 'omitnan');
end

function P = loadPIV(f)
    P = load(f);
    if ~isfield(P,'u') && all(isfield(P, {'cX','cY','X0','Y0'}))   % DUNEX layout, stored transposed
        P.FRFx = P.cX';  P.FRFy = P.cY';
        P.u = permute(P.X0, [2 1 3]);
        P.v = permute(P.Y0, [2 1 3]);
    end
    if ~all(isfield(P, {'u','v','FRFx','FRFy'}))
        warning('PIV file %s missing u/v/FRFx/FRFy; ignoring', f);  P = [];  return
    end
    if isfield(P,'t') && ~isempty(P.t)
        t = P.t(:);
        if ~isdatetime(t); t = datetime(t, 'ConvertFrom','datenum'); end
        if ~isempty(t.TimeZone); t.TimeZone = ''; end
    else
        t = [];
    end
    P = struct('file',f, 'FX',P.FRFx, 'FY',P.FRFy, 'u',P.u, 'v',P.v, 't',t);
end

function [depth, err_raw, err_adj] = relErrGrid(C, tv, P, surveyFile, tide, cfg)
    % spatial grid
    bs = cfg.bin_size;
    x_edges = min(C(:,1)) : bs : max(C(:,1)) + bs;
    y_edges = min(C(:,2)) : bs : max(C(:,2)) + bs;
    nx = numel(x_edges)-1;  ny = numel(y_edges)-1;
    xi = discretize(C(:,1), x_edges);
    yi = discretize(C(:,2), y_edges);

    % PIV Doppler-shift correction: c_adj = c_obs - dot(u_piv, c_hat)
    c_adj = nan(size(C,1),1);
    if ~isempty(P)
        m = P.t >= (min(tv) - cfg.piv_pad) & P.t <= (max(tv) + cfg.piv_pad);
        tp = P.t(m);  u = cfg.piv_u_sign * P.u(:,:,m);  v = P.v(:,:,m);
        if isscalar(tp); edges_t = [min(tv) max(tv)+seconds(1)];
        else;            edges_t = tp(1):cfg.piv_bin:tp(end)+cfg.piv_bin; end
        [~,~,pb] = histcounts(tp, edges_t);
        [~,~,vb] = histcounts(tv, edges_t);
        c_obs = C(:,5);  cxh = C(:,3)./c_obs;  cyh = C(:,4)./c_obs;
        for b = 1:numel(edges_t)-1
            ib = pb == b;  pts = vb == b;
            if ~any(ib) || ~any(pts); continue; end
            ub = mean(u(:,:,ib),3);  vbar = mean(v(:,:,ib),3);
            up = interp2(P.FX, P.FY, ub,   C(pts,1), C(pts,2), 'linear', NaN);
            vp = interp2(P.FX, P.FY, vbar, C(pts,1), C(pts,2), 'linear', NaN);
            c_adj(pts) = c_obs(pts) - (up.*cxh(pts) + vp.*cyh(pts));
        end
    end

    % bin celerity -> depth (h = c^2/g - tide)
    c_raw_g = nan(ny,nx);  c_adj_g = nan(ny,nx);
    for r = 1:ny
        for c = 1:nx
            mk = xi == c & yi == r;
            if sum(mk) >= cfg.min_c_pts; c_raw_g(r,c) = mean(C(mk,5)); end
            mk = mk & ~isnan(c_adj);
            if sum(mk) >= cfg.min_c_pts; c_adj_g(r,c) = mean(c_adj(mk)); end
        end
    end
    h_raw = c_raw_g.^2 ./ cfg.g - tide;
    h_adj = c_adj_g.^2 ./ cfg.g - tide;
    if ~isempty(P); h_raw(isnan(c_adj_g)) = NaN; end   % same bins as PIV, like PIV_correction.m

    % survey, bin averaged
    [~, sn, se] = fileparts(surveyFile);
    d = readmatrix(surveyFile, 'FileType','text', 'NumHeaderLines',0);
    if strcmpi(se,'.xyz');          x = d(:,1); y = d(:,2); z = d(:,3);
    elseif startsWith(sn,'FRF_');   x = d(:,8); y = d(:,9); z = d(:,10);
    else; error('Unknown survey format: %s%s', sn, se); end
    ok = ~isnan(x) & ~isnan(y) & ~isnan(z);
    xs = discretize(x(ok), x_edges);  ys = discretize(y(ok), y_edges);  z = z(ok);
    in = ~isnan(xs) & ~isnan(ys);
    zsum = accumarray([ys(in) xs(in)], z(in), [ny nx]);
    zcnt = accumarray([ys(in) xs(in)], 1,     [ny nx]);
    h_srv = -zsum ./ zcnt;
    h_srv(zcnt < cfg.min_pts) = NaN;

    err_raw = (h_raw - h_srv) ./ h_srv;
    err_adj = (h_adj - h_srv) ./ h_srv;
    depth = h_srv(:);  err_raw = err_raw(:);  err_adj = err_adj(:);
end

function [xm, ym] = depthBinMeans(depth, err, cfg)
    v = ~isnan(depth) & ~isnan(err);
    xm = [];  ym = [];
    for xb = cfg.depthBins
        in = v & depth > xb - cfg.depthHalf & depth <= xb + cfg.depthHalf;
        if any(in); xm(end+1) = xb; ym(end+1) = mean(err(in)); end %#ok<AGROW>
    end
end

function h = plotRunLine(x, y, mode, ls, col)
    h = [];
    if numel(x) < 2; return; end
    if strcmp(mode,'fit')
        p = polyfit(x, y, 1);
        h = plot(x([1 end]), polyval(p, x([1 end])), ls, 'Color', col, 'LineWidth', 1.2);
    else
        h = plot(x, y, ls, 'Color', col, 'LineWidth', 1.2);
    end
end

function [p, R2] = linFit(x, y)
    p  = polyfit(x, y, 1);
    R2 = 1 - sum((y - polyval(p,x)).^2) / sum((y - mean(y)).^2);
end