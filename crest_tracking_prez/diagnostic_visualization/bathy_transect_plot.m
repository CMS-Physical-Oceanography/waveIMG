% BATHY TRANSECTS  cBathy (PIV-corrected or raw) vs survey: 2 bathy maps + 2 cross-shore transects

%% USER INPUT
year_str   = '2013';
runDate    = '20131001';        % yyyymmdd of the video run
hourStr    = '1100';            % hhmm
camera     = 'rod13';           % 2021: 'NorthTower21' | 'SouthTower21' ; 2013: 'rod13'
surveyDate = '20131002';        % yyyymmdd of survey; '' = same day as runDate

y_tr      = [660 760];          % alongshore locations of the 2 cross-shore transects [m]
tr_halfw  = 0;                  % +/- m averaged alongshore around each transect (0 = nearest bin row)
usePIV    = true;               % true = PIV-corrected celerity, false = raw (auto-falls back if no PIV file)
contour_src = 'survey';         % contours on cBathy map: 'survey' | 'self'

xlims     = [90 170];
ylims     = [602 840];
clims     = [0 3];
cont_lvls = 0.5:0.5:3;

bin_size  = 5;                  % m
piv_bin   = minutes(2);
min_pts   = 3;                  % min survey pts per bin
min_c_pts = 10;                 % min celerity pts per bin
g         = 9.81;

yr = str2double(runDate(1:4));  mo = str2double(runDate(5:6));
dy = str2double(runDate(7:8));  hr = str2double(hourStr(1:2));
dateTimeLabel = sprintf('%02d/%02d/%d, %s', mo, dy, yr, hourStr);
y_tr = sort(y_tr, 'descend');   % upper transect on top panel

%% paths
dataRoot  = '/Users/prezleystrait/Library/CloudStorage/OneDrive-UNC-Wilmington/rips_onedrive/NSF_Eddies';
matDir    = fullfile(dataRoot, 'mat_data');
surveyDir = fullfile(dataRoot, 'data', 'bathy_surveys');
tideFile  = fullfile(dataRoot, 'data', 'tide_duck', sprintf('duck_waterLvls%s.csv', year_str));

runKey = [runDate '_' hourStr];
L = dir(fullfile(matDir, [camera '_' runKey '*.mat']));
if isempty(L); error('No mat file matching %s_%s*.mat in %s', camera, runKey, matDir); end
if numel(L) > 1
    [~, iNew] = max([L.datenum]);
    warning('%d files match; using the newest: %s', numel(L), L(iNew).name);
    L = L(iNew);
end
videoOutputFile = fullfile(L.folder, L.name);
fprintf('Loading %s\n', L.name);

if isempty(surveyDate); surveyDate = runDate; end
switch year_str
    case '2013'; surveyPattern = sprintf('RODDebbieTimeLagFix_%s.xyz', surveyDate);
    case {'2018','2021'}; surveyPattern = sprintf('FRF_%s_*.csv', surveyDate);
    otherwise;   error('Add a survey filename pattern for year %s', year_str);
end
SL = dir(fullfile(surveyDir, surveyPattern));
if isempty(SL); error('No survey file matching %s in %s', surveyPattern, surveyDir); end
surveyFile  = fullfile(SL(1).folder, SL(1).name);
surveyLabel = sprintf('%s/%s', surveyDate(5:6), surveyDate(7:8));

% PIV file + orientation
switch year_str
    case '2013'
        pivFile = '/Users/prezleystrait/Library/CloudStorage/OneDrive-UNC-Wilmington/RIPS_local/waveIMG_cpy/waveIMG-main/waveIMG-main/data/PIV_2min/PVLAB_PIV_SurfaceFlows.mat';
        piv_u_sign = -1;
    case '2021'
        pivFile = fullfile('/Volumes/RODSEX Video', 'PIV Means', sprintf('DUNEX%s_PIV_%s_%s.mat', year_str, runDate, hourStr));
        piv_u_sign = -1;
    otherwise
        pivFile = '';  piv_u_sign = -1;
end
if usePIV && ~exist(pivFile, 'file')
    warning('PIV file not found (%s) -- using raw celerity.', pivFile);
    usePIV = false;
end

%% tide
Ttide = readtable(tideFile, 'TextType', 'string');
tideTime = datetime(Ttide.Date, 'InputFormat', 'yyyy/MM/dd') + duration(Ttide.Time_LST_LDT_, 'InputFormat', 'hh:mm');
windowStart = datetime(yr, mo, dy, hr, 0, 0);
inWindow = tideTime >= windowStart & tideTime < windowStart + hours(1);
if ~any(inWindow); error('No tide data found for %s %s.', runDate, hourStr); end
tide = mean(Ttide.Verified_m_(inWindow), 'omitnan');

%% load celerity
S = load(videoOutputFile, 'all_celerity_total', 'all_celerity_time_total');
all_celerity = S.all_celerity_total;
t_video      = S.all_celerity_time_total;
c_obs        = all_celerity(:,5);

%% PIV Doppler-shift correction (same as PIV_correction.m)
if usePIV
    P = load(pivFile);
    if ~isfield(P,'u') && all(isfield(P, {'cX','cY','X0','Y0'}))   % DUNEX2021 layout
        P.FRFx = P.cX';  P.FRFy = P.cY';
        P.u = permute(P.X0, [2 1 3]);  P.v = permute(P.Y0, [2 1 3]);
    end
    u_full = piv_u_sign * P.u;  v_full = P.v;
    FX = P.FRFx;  FY = P.FRFy;

    if isfield(P,'t') && ~isempty(P.t)
        t_piv = P.t(:);
        if ~isdatetime(t_piv); t_piv = datetime(t_piv, 'ConvertFrom', 'datenum'); end
        if ~isempty(t_piv.TimeZone); t_piv.TimeZone = ''; end
    else
        t_piv = windowStart + minutes(30);
    end

    pad = minutes(10);
    pm = t_piv >= (min(t_video) - pad) & t_piv <= (max(t_video) + pad);
    if ~any(pm); error('No PIV samples near the video time window.'); end
    t_piv = t_piv(pm);  u_full = u_full(:,:,pm);  v_full = v_full(:,:,pm);

    if isscalar(t_piv)
        edges_t = [min(t_video) max(t_video)+seconds(1)];
    else
        edges_t = t_piv(1):piv_bin:t_piv(end)+piv_bin;
    end
    [~,~, pivBinIdx]   = histcounts(t_piv,   edges_t);
    [~,~, videoBinIdx] = histcounts(t_video, edges_t);

    cx_hat = all_celerity(:,3) ./ c_obs;
    cy_hat = all_celerity(:,4) ./ c_obs;
    c_use  = nan(size(c_obs));
    for b = 1:numel(edges_t)-1
        idx = pivBinIdx == b;   pts = videoBinIdx == b;
        if ~any(idx) || ~any(pts); continue; end
        ub = mean(u_full(:,:,idx), 3);   vb = mean(v_full(:,:,idx), 3);
        u_at = interp2(FX, FY, ub, all_celerity(pts,1), all_celerity(pts,2), 'linear', NaN);
        v_at = interp2(FX, FY, vb, all_celerity(pts,1), all_celerity(pts,2), 'linear', NaN);
        c_use(pts) = c_obs(pts) - (u_at.*cx_hat(pts) + v_at.*cy_hat(pts));
    end
    srcLabel = 'cBathy (PIV-corrected)';
else
    c_use = c_obs;
    srcLabel = 'cBathy (raw)';
end

%% grid cBathy
x_edges = min(all_celerity(:,1)) : bin_size : max(all_celerity(:,1)) + bin_size;
y_edges = min(all_celerity(:,2)) : bin_size : max(all_celerity(:,2)) + bin_size;
x_centers = x_edges(1:end-1) + bin_size/2;
y_centers = y_edges(1:end-1) + bin_size/2;
sz = [numel(y_centers) numel(x_centers)];

xi = discretize(all_celerity(:,1), x_edges);
yi = discretize(all_celerity(:,2), y_edges);
ok = ~isnan(xi) & ~isnan(yi) & ~isnan(c_use);
nC = accumarray([yi(ok) xi(ok)], 1, sz);
c_grid = accumarray([yi(ok) xi(ok)], c_use(ok), sz) ./ nC;
c_grid(nC < min_c_pts) = NaN;
depth_c = c_grid.^2 ./ g - tide;

%% survey: binned grid + interpolant for contours/transects
[~, surveyName] = fileparts(surveyFile);
data = readmatrix(surveyFile, 'FileType', 'text', 'NumHeaderLines', 0);
if startsWith(surveyName, 'RODDebbie')
    x = data(:,1);  y = data(:,2);  z = data(:,3);
elseif startsWith(surveyName, 'FRF_')
    x = data(:,8);  y = data(:,9);  z = data(:,10);
else
    error('Unknown survey format: %s', surveyName);
end
ok = ~isnan(x) & ~isnan(y) & ~isnan(z);
x = x(ok);  y = y(ok);  z = z(ok);

xs_i = discretize(x, x_edges);  ys_i = discretize(y, y_edges);
ok = ~isnan(xs_i) & ~isnan(ys_i);
nS = accumarray([ys_i(ok) xs_i(ok)], 1, sz);
depth_s = -accumarray([ys_i(ok) xs_i(ok)], z(ok), sz) ./ nS;
depth_s(nS < min_pts) = NaN;

F = scatteredInterpolant(x, y, -z, 'linear', 'none');   % survey depth
dxq = 5;
[Xq, Yq] = meshgrid(min(x):dxq:max(x), min(y):dxq:max(y));
depth_contour = F(Xq, Yq);

%% transects
xs_line = xlims(1):1:xlims(2);
prof_s = cell(1,2);  prof_c = cell(1,2);  rmse_tr = nan(1,2);
for k = 1:2
    if tr_halfw == 0
        [~, rows] = min(abs(y_centers - y_tr(k)));
        ys_line = y_tr(k);
    else
        rows = abs(y_centers - y_tr(k)) <= tr_halfw;
        ys_line = y_tr(k)-tr_halfw : 1 : y_tr(k)+tr_halfw;
    end
    prof_c{k} = mean(depth_c(rows,:), 1, 'omitnan');
    [XX, YY]  = meshgrid(xs_line, ys_line);
    prof_s{k} = mean(F(XX, YY), 1, 'omitnan');

    [XX, YY]  = meshgrid(x_centers, ys_line);
    s_at_c = mean(F(XX, YY), 1, 'omitnan');
    v = ~isnan(s_at_c) & ~isnan(prof_c{k}) & x_centers >= xlims(1) & x_centers <= xlims(2);
    rmse_tr(k) = sqrt(mean((prof_c{k}(v) - s_at_c(v)).^2));
end

%% figure
figure('Color','w','Position',[100 100 1400 520]);
tl = tiledlayout(2, 4, 'TileSpacing','compact', 'Padding','compact');
panelTag = @(ax,s) text(ax, 0.97, 0.97, s, 'Units','normalized', 'HorizontalAlignment','right', ...
    'VerticalAlignment','top', 'FontWeight','bold', 'FontSize',12);

% (a) survey map
ax1 = nexttile(tl, 1, [2 1]);  hold(ax1,'on')
h = imagesc(ax1, x_centers, y_centers, depth_s);  set(h, 'AlphaData', ~isnan(depth_s))
[C,hc] = contour(ax1, Xq, Yq, depth_contour, cont_lvls, 'k', 'LineWidth', 0.8);
clabel(C, hc, 'FontSize', 7, 'Color', 'k')
yline(ax1, y_tr, 'r', 'LineWidth', 1.2)
title(ax1, sprintf('Survey bathy %s', surveyLabel))
xlabel(ax1, 'Cross-shore [m]');  ylabel(ax1, 'Alongshore [m]')
panelTag(ax1, '(a)')

% (b) cBathy map
ax2 = nexttile(tl, 2, [2 1]);  hold(ax2,'on')
h = imagesc(ax2, x_centers, y_centers, depth_c);  set(h, 'AlphaData', ~isnan(depth_c))
if strcmp(contour_src, 'self')
    [C,hc] = contour(ax2, x_centers, y_centers, depth_c, cont_lvls, 'k', 'LineWidth', 0.8);
else
    [C,hc] = contour(ax2, Xq, Yq, depth_contour, cont_lvls, 'k', 'LineWidth', 0.8);
end
clabel(C, hc, 'FontSize', 7, 'Color', 'k')
yline(ax2, y_tr, 'r', 'LineWidth', 1.2)
title(ax2, sprintf('%s %s', srcLabel, hourStr))
xlabel(ax2, 'Cross-shore [m]');  set(ax2, 'YTickLabel', [])
cb = colorbar(ax2);  cb.Label.String = 'Depth [m, NAVD88]';
panelTag(ax2, '(b)')

for ax = [ax1 ax2]
    set(ax, 'YDir','normal', 'Color','w', 'Layer','top');  box(ax,'on');  grid(ax,'on')
    colormap(ax, flipud(parula));  clim(ax, clims)
    xlim(ax, xlims);  ylim(ax, ylims)
end

% (c),(d) transects
axT = gobjects(1,2);  tags = {'(c)','(d)'};  tiles = [3 7];
for k = 1:2
    axT(k) = nexttile(tl, tiles(k), [1 2]);  hold(axT(k),'on')
    hs = plot(axT(k), xs_line,   prof_s{k}, 'k', 'LineWidth', 1.5);
    hcb = plot(axT(k), x_centers, prof_c{k}, 'b', 'LineWidth', 1.5);
    set(axT(k), 'YDir','reverse');  box(axT(k),'on');  grid(axT(k),'on')
    xlim(axT(k), xlims);  ylim(axT(k), clims)
    ylabel(axT(k), 'Depth [m, NAVD88]')
    title(axT(k), sprintf('Cross-shore transect at y = %g m', y_tr(k)))
    text(axT(k), 0.02, 0.06, sprintf('RMSE = %.2f m', rmse_tr(k)), 'Units','normalized', 'FontSize',10)
    panelTag(axT(k), tags{k})
end
legend(axT(1), [hcb hs], {srcLabel, 'Survey'}, 'Location','southwest')
set(axT(1), 'XTickLabel', [])
xlabel(axT(2), 'Cross-shore [m]')

sgtitle(tl, sprintf('Bathymetry Inversion %s', dateTimeLabel), 'FontSize', 14)