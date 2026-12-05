%% relErr_depth_bathyVar.m
% Relative depth error vs survey depth for many runs on one figure.
%   faded dots = each run's points, colored by that run's bathymetric variance
%                o = raw celerity,  ^ = PIV-corrected celerity (edge color = method)
%   bold lines = linear regression through EVERY 5x5 m bin point of all runs
%                (independent of pointMode, which only controls what is drawn)

warning('off', 'MATLAB:table:ModifiedAndSavedVarnames')   % tide csv headers

%% USER INPUT
% 'camera_yyyymmdd_hhmm' -> that camera only
% 'yyyymmdd_hhmm'        -> every camera with a mat file at that date/hour
runList = {
    % 'rod13_20130924_1500'
    % 'rod13_20130925_1600'
    'rod13_20131001_1100'
    'rod13_20131002_1200'
    % 'rod13_20131021_1500'
    'NorthTower22_20221008_1030'
    };

% bathymetric variance per run, keyed 'yyyymmdd_hhmm'
bathyVar = containers.Map( ...
    {'20130924_1500','20130925_1600','20131001_1100','20131002_1200','20131021_1500','20221008_1030'}, ...
    {0.010,           0.013,           0.061,           0.124,           0.055,           0.026});

pointMode = 'all';       % dots drawn: 'all' = every 5x5 m bin, 'binned' = depth-binned means
                         % (does NOT affect the regression)
dotSize   = 12;           % scatter dot size
dotAlpha  = 0.4;        % fade for the scatter dots
dotEdgeLW = 0.5;         % dot outline width (method color)
legSize   = 40;          % marker size in the legend only
cmap      = parula(256);

maxDayOffset = 1;        % bathy search: same day first, then up to +/- this many days

cfg.bin_size   = 5;            % m
cfg.min_pts    = 3;            % min survey pts per bin
cfg.min_c_pts  = 10;           % min celerity pts per bin
cfg.g          = 9.81;
cfg.piv_bin    = minutes(2);
cfg.piv_pad    = minutes(10);
cfg.piv_u_sign = -1;           % flips raw PIV u to FRF x (onshore +)
cfg.depthBins  = 0.5:0.25:3;   % depth bin centers for the mean-by-depth curve
cfg.depthHalf  = 0.125;

% depth window for the regression (same range the depth bins cover)
fitLo = cfg.depthBins(1)   - cfg.depthHalf;
fitHi = cfg.depthBins(end) + cfg.depthHalf;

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
res = struct('name',{},'survey',{},'dayOff',{},'hasPIV',{},'bvar',{}, ...
    'xr',{},'yr',{},'xa',{},'ya',{},'depth',{},'err_raw',{},'err_adj',{});
for k = 1:numel(runs)
    R = runs(k);
    key = [R.date '_' R.hhmm];
    if ~isKey(bathyVar, key)
        warning('No bathy variance for %s; skipping', R.name);  continue
    end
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
        if ~isfolder(pivDriveDir)
            warning('PIV drive not mounted (%s) -- %s will have no drive PIV', pivDriveDir, R.name);
        end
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
            'hasPIV',~isempty(P), 'bvar',bathyVar(key), 'xr',xr, 'yr',yr, 'xa',xa, 'ya',ya, ...
            'depth',depth, 'err_raw',err_raw, 'err_adj',err_adj); %#ok<SAGROW>
    catch ME
        warning('Skipping %s: %s', R.name, ME.message);
    end
end
if isempty(res); error('No runs processed.'); end

%% regression points: every 5x5 m bin of every run (independent of pointMode)
Xr = [];  Yr = [];  Xa = [];  Ya = [];
for k = 1:numel(res)
    [x, y] = getPts(res(k), 'raw', 'all');
    in = x >= fitLo & x <= fitHi;
    Xr = [Xr; x(in)];  Yr = [Yr; y(in)]; %#ok<AGROW>
    if res(k).hasPIV
        [x, y] = getPts(res(k), 'adj', 'all');
        in = x >= fitLo & x <= fitHi;
        Xa = [Xa; x(in)];  Ya = [Ya; y(in)]; %#ok<AGROW>
    end
end
hasAdj = numel(Xa) >= 2;

p_raw = linFit(Xr, Yr);
if hasAdj; p_adj = linFit(Xa, Ya); end

% %% figure
col_raw = [0.80 0.30 0.05];   col_adj = [0.10 0.30 0.80];   % raw = orange, PIV = blue
% figure('Color','w'); ax = gca; hold(ax,'on')
% colormap(ax, cmap)
% vAll = [res.bvar];
% caxis(ax, [min(vAll) max(vAll)])
% 
% % faded scatter dots, colored by run bathy variance
% for k = 1:numel(res)
%     [x, y] = getPts(res(k), 'raw', pointMode);
%     if ~isempty(x)
%         scatter(ax, x, y, dotSize, res(k).bvar*ones(size(x)), 'o', 'filled', ...
%             'MarkerFaceAlpha', dotAlpha, 'MarkerEdgeColor', col_raw, 'MarkerEdgeAlpha', dotAlpha, ...
%             'LineWidth', dotEdgeLW, 'HandleVisibility','off');
%     end
%     if res(k).hasPIV
%         [x, y] = getPts(res(k), 'adj', pointMode);
%         if ~isempty(x)
%             scatter(ax, x, y, dotSize, res(k).bvar*ones(size(x)), '+', 'filled', ...
%                 'MarkerFaceAlpha', dotAlpha, 'MarkerEdgeColor', col_adj, 'MarkerEdgeAlpha', dotAlpha, ...
%                 'LineWidth', dotEdgeLW, 'HandleVisibility','off');
%         end
%     end
% end
% 
% % regression lines (white halo so they sit on top of the dots)
% xx = [min(Xr) max(Xr)];
% plot(ax, xx, polyval(p_raw, xx), '-', 'Color', 'w',     'LineWidth', 5.5, 'HandleVisibility','off');
% plot(ax, xx, polyval(p_raw, xx), '-', 'Color', col_raw, 'LineWidth', 3,   'HandleVisibility','off');
% if hasAdj
%     xx = [min(Xa) max(Xa)];
%     plot(ax, xx, polyval(p_adj, xx), '-', 'Color', 'w',     'LineWidth', 5.5, 'HandleVisibility','off');
%     plot(ax, xx, polyval(p_adj, xx), '-', 'Color', col_adj, 'LineWidth', 3,   'HandleVisibility','off');
% end
% 
% % legend: marker shapes only
% h_mk_raw = scatter(ax, NaN, NaN, legSize, [0.6 0.6 0.6], 'o', 'filled', 'MarkerEdgeColor', col_raw, 'LineWidth', 1);
% leg_h = h_mk_raw;
% leg_s = {sprintf('Raw: runs (n = %d)', numel(res))};
% if hasAdj
%     h_mk_adj = scatter(ax, NaN, NaN, legSize, [0.6 0.6 0.6], '+', 'filled', 'MarkerEdgeColor', col_adj, 'LineWidth', 1);
%     leg_h = [leg_h, h_mk_adj];
%     leg_s = [leg_s, {sprintf('PIV: runs (n = %d)', sum([res.hasPIV]))}];
% end
% 
% yline(ax, 0, 'k-', 'HandleVisibility','off')
% xlabel(ax, 'Survey Depth [m]')
% yL = ylabel(ax, '$\epsilon$ / h'); yL.Interpreter = 'latex';
% title(ax, 'Relative Depth Error vs. Survey Depth (all runs)', 'FontSize', 15)
% grid(ax,'minor'); box(ax,'on')
% xlim(ax, [cfg.depthBins(1) cfg.depthBins(end)]); ylim(ax, [-0.8 0.8])
% legend(leg_h, leg_s, 'Location','northeast')
% 
% cb = colorbar(ax);
% cb.Label.String = 'Bathymetric Variance [m^2]';
% cb.Label.FontSize = 12;
% 
% text(ax, 0.98, 0.09, sprintf('Raw slope = %.3f m^{-1}', p_raw(1)), ...
%     'Units','normalized', 'HorizontalAlignment','right', 'Color',col_raw, 'FontSize',12, 'FontWeight','bold')
% if hasAdj
%     text(ax, 0.98, 0.04, sprintf('PIV slope = %.3f m^{-1}', p_adj(1)), ...
%         'Units','normalized', 'HorizontalAlignment','right', 'Color',col_adj, 'FontSize',12, 'FontWeight','bold')
% end
% 
% %% summary
% fprintf('\n%-32s %-6s %-5s %-8s %s\n', 'run', 'dayOff', 'PIV', 'bathVar', 'survey');
% for k = 1:numel(res)
%     [~, sn, se] = fileparts(res(k).survey);
%     fprintf('%-32s %+-6d %-5s %-8.3f %s\n', res(k).name, res(k).dayOff, string(res(k).hasPIV), res(k).bvar, [sn se]);
% end
% fprintf('\nRaw regression slope: %.4f  (%d bin points)\n', p_raw(1), numel(Xr));
% if hasAdj; fprintf('PIV regression slope: %.4f  (%d bin points)\n', p_adj(1), numel(Xa)); end

%% figure 2: dots colored by method (raw = orange, PIV = blue)
figure('Color','w'); ax2 = gca; hold(ax2,'on')

% gather dots for every run (pointMode controls what's drawn, not the fit)
xr_d = [];  yr_d = [];  xa_d = [];  ya_d = [];
for k = 1:numel(res)
    [x, y] = getPts(res(k), 'raw', pointMode);   xr_d = [xr_d; x];  yr_d = [yr_d; y]; 
    if res(k).hasPIV
        [x, y] = getPts(res(k), 'adj', pointMode);   xa_d = [xa_d; x];  ya_d = [ya_d; y]; 
    end
end

% faded dots
h_dot_raw = scatter(ax2, xr_d, yr_d, dotSize, col_raw, 'o', 'filled', ...
    'MarkerFaceAlpha', dotAlpha, 'MarkerEdgeColor', 'none');
if hasAdj
    h_dot_adj = scatter(ax2, xa_d, ya_d, dotSize, col_adj, 'o', 'filled', ...
        'MarkerFaceAlpha', dotAlpha, 'MarkerEdgeColor', 'none');
end

% regression lines on top (same fits as figure 1)
xx = [min(Xr) max(Xr)];
plot(ax2, xx, polyval(p_raw, xx), '-', 'Color', 'w',     'LineWidth', 5.5, 'HandleVisibility','off');
plot(ax2, xx, polyval(p_raw, xx), '-', 'Color', col_raw, 'LineWidth', 3,   'HandleVisibility','off');
if hasAdj
    xx = [min(Xa) max(Xa)];
    plot(ax2, xx, polyval(p_adj, xx), '-', 'Color', 'w',     'LineWidth', 5.5, 'HandleVisibility','off');
    plot(ax2, xx, polyval(p_adj, xx), '-', 'Color', col_adj, 'LineWidth', 3,   'HandleVisibility','off');
end

% legend: solid proxy markers so the faded dots still read clearly
lh = scatter(ax2, NaN, NaN, legSize, col_raw, 'o', 'filled');
ls = {sprintf('Raw (n = %d runs)', numel(res))};
if hasAdj
    lh(end+1) = scatter(ax2, NaN, NaN, legSize, col_adj, 'o', 'filled');
    ls{end+1} = sprintf('PIV-corrected (n = %d runs)', sum([res.hasPIV]));
end

% 0.25 m bin means of all pooled scatter points (not in legend)
mSize = 70;
bx = [];  byR = [];  byA = [];
for xb = cfg.depthBins
    inR = Xr3 > xb - cfg.depthHalf & Xr3 <= xb + cfg.depthHalf;
    inA = Xa3 > xb - cfg.depthHalf & Xa3 <= xb + cfg.depthHalf;
    bx(end+1)  = xb; %#ok<SAGROW>
    byR(end+1) = mean(Yr3(inR)); %#ok<SAGROW>
    byA(end+1) = mean(Ya3(inA)); %#ok<SAGROW>
end
scatter(ax3, bx, byR, mSize, col_raw, 'o', 'filled', 'MarkerEdgeColor','k', 'LineWidth',1, 'HandleVisibility','off');
if hasAdj3
    scatter(ax3, bx, byA, mSize, col_adj, 'o', 'filled', 'MarkerEdgeColor','k', 'LineWidth',1, 'HandleVisibility','off');
end
yline(ax2, 0, 'k-', 'HandleVisibility','off')
xlabel(ax2, 'Survey Depth [m]')
yL = ylabel(ax2, '$\epsilon$ / h'); yL.Interpreter = 'latex';
title(ax2, 'Relative Depth Error vs. Survey Depth (all runs)', 'FontSize', 15)
grid(ax2,'minor'); box(ax2,'on')
xlim(ax2, [cfg.depthBins(1) cfg.depthBins(end)]); ylim(ax2, [-0.8 0.8])
legend(lh, ls, 'Location','northeast')

% text(ax2, 0.98, 0.09, sprintf('Raw slope = %.3f m^{-1}', p_raw(1)), ...
%     'Units','normalized', 'HorizontalAlignment','right', 'Color',col_raw, 'FontSize',12, 'FontWeight','bold')
% if hasAdj
%     text(ax2, 0.98, 0.04, sprintf('PIV slope = %.3f m^{-1}', p_adj(1)), ...
%         'Units','normalized', 'HorizontalAlignment','right', 'Color',col_adj, 'FontSize',12, 'FontWeight','bold')
% end


%% figure 3b: absolute depth error vs survey depth, polynomial fit (raw = orange, PIV = blue)
fitOrder = 2;                                              % 1 = linear, 2 = quadratic
col_raw  = [0.80 0.30 0.05];   col_adj = [0.10 0.30 0.80];
figure('Color','w'); ax3 = gca; hold(ax3,'on')

% eps = (h_cam - h_srv) = (eps/h) * h_srv ; gather dots + regression points
xr_d = [];  yr_d = [];  xa_d = [];  ya_d = [];             % plotted dots (pointMode)
Xr3  = [];  Yr3  = [];  Xa3  = [];  Ya3  = [];             % fit points (every bin in window)
for k = 1:numel(res)
    d  = res(k).depth(:);
    er = res(k).err_raw(:) .* d;
    ea = res(k).err_adj(:) .* d;
    okR = ~isnan(d) & ~isnan(er);
    okA = ~isnan(d) & ~isnan(ea);

    % fit points: every 5x5 m bin inside the depth window
    inR = okR & d >= fitLo & d <= fitHi;
    Xr3 = [Xr3; d(inR)];  Yr3 = [Yr3; er(inR)]; %#ok<AGROW>
    if res(k).hasPIV
        inA = okA & d >= fitLo & d <= fitHi;
        Xa3 = [Xa3; d(inA)];  Ya3 = [Ya3; ea(inA)]; %#ok<AGROW>
    end

    % dots: every bin, or depth-binned means, per pointMode
    if strcmp(pointMode, 'all')
        xr_d = [xr_d; d(okR)];  yr_d = [yr_d; er(okR)]; %#ok<AGROW>
        if res(k).hasPIV
            xa_d = [xa_d; d(okA)];  ya_d = [ya_d; ea(okA)]; %#ok<AGROW>
        end
    else
        for xb = cfg.depthBins
            inB = okR & d > xb - cfg.depthHalf & d <= xb + cfg.depthHalf;
            if any(inB); xr_d(end+1,1) = xb; yr_d(end+1,1) = mean(er(inB)); end %#ok<AGROW>
            if res(k).hasPIV
                inB = okA & d > xb - cfg.depthHalf & d <= xb + cfg.depthHalf;
                if any(inB); xa_d(end+1,1) = xb; ya_d(end+1,1) = mean(ea(inB)); end %#ok<AGROW>
            end
        end
    end
end
hasAdj3 = numel(Xa3) > fitOrder;

% polynomial fits + R^2 (inline)
p_raw3  = polyfit(Xr3, Yr3, fitOrder);
R2_raw3 = 1 - sum((Yr3 - polyval(p_raw3, Xr3)).^2) / sum((Yr3 - mean(Yr3)).^2);
if hasAdj3
    p_adj3  = polyfit(Xa3, Ya3, fitOrder);
    R2_adj3 = 1 - sum((Ya3 - polyval(p_adj3, Xa3)).^2) / sum((Ya3 - mean(Ya3)).^2);
end

% faded dots
scatter(ax3, xr_d, yr_d, dotSize, col_raw, 'o', 'filled', ...
    'MarkerFaceAlpha', dotAlpha, 'MarkerEdgeColor', 'none', 'HandleVisibility','off');
if hasAdj3
    scatter(ax3, xa_d, ya_d, dotSize, col_adj, 'o', 'filled', ...
        'MarkerFaceAlpha', dotAlpha, 'MarkerEdgeColor', 'none', 'HandleVisibility','off');
end

% fitted curves on top (white halo)
xx = linspace(min(Xr3), max(Xr3), 200);
plot(ax3, xx, polyval(p_raw3, xx), '-', 'Color', 'w',     'LineWidth', 5.5, 'HandleVisibility','off');
plot(ax3, xx, polyval(p_raw3, xx), '-', 'Color', col_raw, 'LineWidth', 3,   'HandleVisibility','off');
if hasAdj3
    xx = linspace(min(Xa3), max(Xa3), 200);
    plot(ax3, xx, polyval(p_adj3, xx), '-', 'Color', 'w',     'LineWidth', 5.5, 'HandleVisibility','off');
    plot(ax3, xx, polyval(p_adj3, xx), '-', 'Color', col_adj, 'LineWidth', 3,   'HandleVisibility','off');
end

% legend: solid proxy markers (raw / PIV only)
lh3 = scatter(ax3, NaN, NaN, legSize, col_raw, 'o', 'filled');
ls3 = {sprintf('Raw (n = %d runs)', numel(res))};
if hasAdj3
    lh3(end+1) = scatter(ax3, NaN, NaN, legSize, col_adj, 'o', 'filled');
    ls3{end+1} = sprintf('PIV-corrected (n = %d runs)', sum([res.hasPIV]));
end

% 0.25 m bin means of all pooled scatter points (not in legend)
mSize = 70;
bx = [];  byR = [];  byA = [];
for xb = cfg.depthBins
    inR = Xr3 > xb - cfg.depthHalf & Xr3 <= xb + cfg.depthHalf;
    inA = Xa3 > xb - cfg.depthHalf & Xa3 <= xb + cfg.depthHalf;
    bx(end+1)  = xb; %#ok<SAGROW>
    byR(end+1) = mean(Yr3(inR)); %#ok<SAGROW>
    byA(end+1) = mean(Ya3(inA)); %#ok<SAGROW>
end
scatter(ax3, bx, byR, mSize, col_raw, 'o', 'filled', 'MarkerEdgeColor','k', 'LineWidth',1, 'HandleVisibility','off');
if hasAdj3
    scatter(ax3, bx, byA, mSize, col_adj, 'o', 'filled', 'MarkerEdgeColor','k', 'LineWidth',1, 'HandleVisibility','off');
end

yline(ax3, 0, 'k-', 'HandleVisibility','off')
xlabel(ax3, 'Survey Depth [m]')
ylabel(ax3, '\epsilon = h_{remote} - h_{survey} [m]')
title(ax3, 'Depth Error vs. Survey Depth', 'FontSize', 15)
grid(ax3,'minor'); box(ax3,'on')
xlim(ax3, [.4 2.8]); ylim(ax3, [-1.3 .7])
legend(lh3, ls3, 'Location','northeast')



%% ===================== local functions =====================
function [x, y] = getPts(r, which, mode)
    if strcmp(mode, 'all')
        x = r.depth;
        if strcmp(which,'raw'); y = r.err_raw; else; y = r.err_adj; end
        ok = ~isnan(x) & ~isnan(y);
        x = x(ok);  y = y(ok);
    else
        if strcmp(which,'raw'); x = r.xr; y = r.yr; else; x = r.xa; y = r.ya; end
    end
    x = x(:);  y = y(:);
end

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

function p = linFit(x, y)
    p = polyfit(x, y, 1);
end