% BATHYINV_VORT_CONTOUR_PLOTS  5x5 m binned maps with depth contours:
%   1) c-derived bathy             + remote (c-derived) depth contours
%   2) interpolated survey bathy   + survey contours  (only bins that have c-derived data)
%   3) normalized depth error      + survey contours  (bins on the survey lines)
%   4) along-crest curl(Fbr)       + remote depth contours
%   5) PIV surface vorticity       + survey contours
% All five use the same 5x5 m grid as bathy_inversion_plots.m (edges from all_celerity_total).

%% USER INPUT
year_str   = '2013';
runDate    = '20131002';        % yyyymmdd of the video run
hourStr    = '1200';            % hhmm
camera     = 'rod13';           % 2021: 'NorthTower21' | 'SouthTower21' ; 2013: 'rod13'
surveyDate = '20131002';        % yyyymmdd of bathy survey; '' = same day as runDate

data_source = 'piv';            % celerity used for Fbr: 'raw' or 'piv' (Doppler-corrected)

bin_size = 5;      % m
min_pts  = 3;      % min survey pts per bin (error map)
min_cel  = 10;     % min celerity pts per bin (c-derived bathy)
min_curl = 25;     % min curl values per bin (curl(Fbr))
g        = 9.81;

% contours
contour_levels    = 0.25:0.25:3; % m
contours_on_top   = true;       % false = contours sit beneath the bins (only visible in gaps)
remote_smooth_n   = 1;          % nan-mean smoothing half-width [bins] for remote contours; 0 = raw bins
survey_contour_dx = 10;         % m, griddata spacing for survey contours (same as bathy_inversion_plots.m)
survey_max_gap    = Inf;        % m, blank interpolated survey bins farther than this from any survey point

% Fbr / curl parameters (same as Fbr_vort_gen.m)
h_min       = 0.25;  c_speed_min = 1;  c_speed_max = 7;
theta_r     = deg2rad(15);
max_match_dist      = 2;
max_crest_link_dist = 2*bin_size;
crest_pad_dist      = 2;
min_curl_dist       = 0.5;
piv_bin             = minutes(2);

% display
xl = [100 180];  yl = [602 1000];
clim_depth = [0 3];  clim_err = [-1 1];  clim_curl = [-0.05 0.05];  clim_vort = [-0.05 0.05];

% PIV: orientation + file prefix on the drive (<prefix>_PIV_<yyyymmdd>_<hhmm>.mat in 'PIV Means')
switch year_str
    case '2013'; piv_u_sign = -1;  pivPrefix = 'ROD2013';
    case '2021'; piv_u_sign = -1;  pivPrefix = 'DUNEX2021';
    otherwise;   error('Set piv_u_sign / pivPrefix for year %s', year_str);
end

yr = str2double(runDate(1:4));  mo = str2double(runDate(5:6));
dy = str2double(runDate(7:8));  hr = str2double(hourStr(1:2));
dateTimeLabel = sprintf('%02d/%02d/%d, %s', mo, dy, yr, hourStr);
windowStart = datetime(yr, mo, dy, hr, 0, 0);
windowEnd   = windowStart + hours(1);

%% paths
dataRoot  = '/Users/prezleystrait/Library/CloudStorage/OneDrive-UNC-Wilmington/rips_onedrive/NSF_Eddies';
matDir    = fullfile(dataRoot, 'mat_data');
surveyDir = fullfile(dataRoot, 'data', 'bathy_surveys');
tideFile  = fullfile(dataRoot, 'data', 'tide_duck', sprintf('duck_waterLvls%s.csv', year_str));
buoyFile  = fullfile(dataRoot, 'data', 'buoy_data', sprintf('%s_buoyHsDuck.txt', year_str));

pivFile = fullfile('/Volumes/RODSEX Video', 'PIV Means', sprintf('%s_PIV_%s_%s.mat', pivPrefix, runDate, hourStr));
if ~exist(pivFile, 'file'); error('PIV file not found (drive plugged in?): %s', pivFile); end

runKey = [runDate '_' hourStr];
L = dir(fullfile(matDir, [camera '_' runKey '*.mat']));
if isempty(L); L = dir(fullfile(matDir, 'local_runs', [camera '_' runKey '*.mat'])); end
if isempty(L); error('No mat file matching %s_%s*.mat in %s', camera, runKey, matDir); end
if numel(L) > 1
    [~, iNew] = max([L.datenum]);
    warning('%d files match; using the newest: %s', numel(L), L(iNew).name);
    L = L(iNew);
end
videoOutputFile = fullfile(L.folder, L.name);

if isempty(surveyDate); surveyDate = runDate; end
switch year_str
    case '2013';          surveyPattern = sprintf('RODDebbieTimeLagFix_%s.xyz', surveyDate);
    case {'2018','2021'}; surveyPattern = sprintf('FRF_%s_*.csv', surveyDate);
    otherwise;            error('Add a survey filename pattern for year %s', year_str);
end
SL = dir(fullfile(surveyDir, surveyPattern));
if isempty(SL); error('No survey file matching %s in %s', surveyPattern, surveyDir); end
if numel(SL) > 1; warning('%d survey files match; using %s', numel(SL), SL(1).name); end
surveyFile  = fullfile(SL(1).folder, SL(1).name);
surveyLabel = sprintf('%s/%s', surveyDate(5:6), surveyDate(7:8));

%% tide
Ttide = readtable(tideFile, 'TextType', 'string');
tideTime = datetime(Ttide.Date, 'InputFormat', 'yyyy/MM/dd') + duration(Ttide.Time_LST_LDT_, 'InputFormat', 'hh:mm');
inWindow = tideTime >= windowStart & tideTime < windowEnd;
if ~any(inWindow); error('No tide data found for %s %s.', runDate, hourStr); end
tide = mean(Ttide.Verified_m_(inWindow), 'omitnan');

%% load video output (only the variables needed)
fprintf('Loading %s\n', L.name);
S = load(videoOutputFile, 'all_celerity_total', 'all_celerity_time_total', ...
    'all_crest_width_pts_total', 'all_crest_width_time_total');
all_celerity = S.all_celerity_total;
t_video      = S.all_celerity_time_total;

%% PIV (one load, used for vorticity and, if data_source = 'piv', the celerity correction)
[FX, FY, U3, V3, t_piv] = load_piv(load(pivFile), piv_u_sign, windowStart);
fprintf('PIV %s: %d x %d grid, %d time slices, dx = %.2f m, dy = %.2f m\n', ...
    pivFile, size(FX,1), size(FX,2), size(U3,3), FX(1,2)-FX(1,1), FY(2,1)-FY(1,1));

%% common 5x5 m grid (same as bathy_inversion_plots.m)
x_edges = min(all_celerity(:,1)) : bin_size : max(all_celerity(:,1)) + bin_size;
y_edges = min(all_celerity(:,2)) : bin_size : max(all_celerity(:,2)) + bin_size;
x_centers = x_edges(1:end-1) + bin_size/2;
y_centers = y_edges(1:end-1) + bin_size/2;
[XC, YC] = meshgrid(x_centers, y_centers);

%% c-derived depth + remote contours
vel_grid = bin_grid(all_celerity(:,1), all_celerity(:,2), all_celerity(:,5), @mean, x_edges, y_edges, min_cel);
depth_grid_speed = vel_grid.^2 ./ g - tide;
remote_contour_Z = nan_smooth(depth_grid_speed, remote_smooth_n);
remoteC = struct('x', x_centers, 'y', y_centers, 'Z', remote_contour_Z);

%% survey: load, binned depth, interpolated depth, contours
[~, surveyName] = fileparts(surveyFile);
data = readmatrix(surveyFile, 'FileType', 'text', 'NumHeaderLines', 0);
if startsWith(surveyName, 'RODDebbie')
    x = data(:,1);  y = data(:,2);  z = data(:,3);
elseif startsWith(surveyName, 'FRF_')
    x = data(:,8);  y = data(:,9);  z = data(:,10);
else
    error('Unknown survey format: %s. Add a case here.', surveyName);
end
ok = ~isnan(x) & ~isnan(y) & ~isnan(z);
x = x(ok);  y = y(ok);  z = z(ok);

% binned survey (bins on the survey lines, >= min_pts)
depth_grid_survey = -bin_grid(x, y, z, @mean, x_edges, y_edges, min_pts);

% interpolated survey at bin centers, kept only where c-derived bathy exists
Fsv = scatteredInterpolant(x, y, z, 'linear', 'none');
depth_grid_survey_interp = -Fsv(XC, YC);
if isfinite(survey_max_gap)
    [~, dgap] = knnsearch([x y], [XC(:) YC(:)]);
    depth_grid_survey_interp(reshape(dgap, size(XC)) > survey_max_gap) = NaN;
end
depth_grid_survey_interp(isnan(depth_grid_speed)) = NaN;

% survey contours (same method as bathy_inversion_plots.m)
xq = min(x):survey_contour_dx:max(x);
yq = min(y):survey_contour_dx:max(y);
[Xq, Yq] = meshgrid(xq, yq);
surveyC = struct('x', xq, 'y', yq, 'Z', -griddata(x, y, z, Xq, Yq, 'linear'));

%% normalized depth error
valid    = ~isnan(depth_grid_survey) & ~isnan(depth_grid_speed);
norm_err = (depth_grid_speed - depth_grid_survey) ./ depth_grid_survey;
norm_err(~valid) = NaN;

%% Fbr: celerity points
x_pts = all_celerity(:,1);  y_pts = all_celerity(:,2);
switch data_source
    case 'raw'
        cx_pts = all_celerity(:,3);  cy_pts = all_celerity(:,4);  c_pts = all_celerity(:,5);
    case 'piv'
        [cx_pts, cy_pts, c_pts] = apply_piv_correction(FX, FY, U3, V3, t_piv, all_celerity, t_video, piv_bin);
    otherwise
        error('data_source must be ''raw'' or ''piv''.');
end
sm = c_pts > c_speed_min & c_pts < c_speed_max;
x_pts = x_pts(sm); y_pts = y_pts(sm); cx_pts = cx_pts(sm); cy_pts = cy_pts(sm); c_pts = c_pts(sm);
frame_ID = t_video(sm);

%% Fbr: match crest widths to celerity points
crest_width_pts_all  = S.all_crest_width_pts_total;
crest_width_time_all = S.all_crest_width_time_total;

[uw, ~, g_w] = unique(posixtime(crest_width_time_all));
w_by_frame = accumarray(g_w, (1:numel(g_w))', [numel(uw) 1], @(v){v}, {[]});
key2col    = containers.Map(uw, 1:numel(uw));

[up, ~, g_p] = unique(posixtime(frame_ID));
p_by_frame = accumarray(g_p, (1:numel(g_p))', [numel(up) 1], @(v){v}, {[]});

crest_width_pts = nan(size(x_pts));
for fnum = 1:numel(up)
    pt_idx = p_by_frame{fnum};
    if isempty(pt_idx) || ~isKey(key2col, up(fnum)); continue; end
    w_idx = w_by_frame{key2col(up(fnum))};
    if isempty(w_idx); continue; end
    cand_w = crest_width_pts_all(w_idx, 3);
    [nn_idx, dmin] = knnsearch(crest_width_pts_all(w_idx, 1:2), [x_pts(pt_idx) y_pts(pt_idx)]);
    matched = dmin <= max_match_dist & cand_w(nn_idx) > 0;
    crest_width_pts(pt_idx(matched)) = cand_w(nn_idx(matched));
end
hw = ~isnan(crest_width_pts);
x_pts = x_pts(hw); y_pts = y_pts(hw); cx_pts = cx_pts(hw); cy_pts = cy_pts(hw); c_pts = c_pts(hw);
frame_ID = frame_ID(hw);  crest_width_pts = crest_width_pts(hw);
fprintf('Celerity points with matched crest width: %d / %d\n', sum(hw), numel(hw))

%% Fbr: mean wave period (buoy)
opts = detectImportOptions(buoyFile, 'NumHeaderLines', 2);
T = readtable(buoyFile, opts);
if width(T) ~= 18; error('Buoy file %s has %d columns, expected 18.', buoyFile, width(T)); end
T.Properties.VariableNames = {'YY','MM','DD','hh','mm','WDIR','WSPD','GST','WVHT','DPD','APD','MWD','PRES','ATMP','WTMP','DEWP','VIS','TIDE'};
btime = datetime(T.YY, T.MM, T.DD, T.hh, T.mm, 0);
APD = T.APD;  APD(APD >= 99) = NaN;
T_mean = mean(APD(dateshift(btime,'start','day') == datetime(yr,mo,dy) & hour(btime) == hr), 'omitnan');
if isnan(T_mean); error('No valid buoy APD for %s %s.', runDate, hourStr); end
fprintf('Mean wave period (APD): %.2f s\n', T_mean)

%% Fbr (Duncan 1981)
h_pts = c_pts.^2 ./ g;
area_times_sin = 0.11*crest_width_pts.^2*tan(theta_r)*sec(theta_r);
Fbr_mag_pts = nan(size(c_pts));
vF = ~isnan(c_pts) & ~isnan(h_pts) & c_pts > 0 & h_pts > h_min;
Fbr_mag_pts(vF) = 0.9*(g./(c_pts(vF).*h_pts(vF).*T_mean)) .* area_times_sin(vF);

%% along-crest curl(Fbr)
% regroup by frame AFTER the crest-width filter so indices match the filtered arrays
[up, ~, g_p] = unique(posixtime(frame_ID));
p_by_frame = accumarray(g_p, (1:numel(g_p))', [numel(up) 1], @(v){v}, {[]});

curl_x = []; curl_y = []; curl_val = [];
for fnum = 1:numel(up)
    pt_idx = p_by_frame{fnum};
    if isempty(pt_idx) || ~isKey(key2col, up(fnum)); continue; end
    w_idx = w_by_frame{key2col(up(fnum))};
    if numel(w_idx) < 2; continue; end
    wx = crest_width_pts_all(w_idx,1);  wy = crest_width_pts_all(w_idx,2);

    pt_idx = pt_idx(~isnan(Fbr_mag_pts(pt_idx)));
    if isempty(pt_idx); continue; end
    fx = x_pts(pt_idx); fy = y_pts(pt_idx); fF = Fbr_mag_pts(pt_idx);

    [crestID_w, s_w] = trace_crest_paths(wx, wy, max_crest_link_dist);
    [nn_idx, dmin]   = knnsearch([wx wy], [fx fy]);
    keep = dmin <= max_match_dist;
    if ~any(keep); continue; end
    fx = fx(keep); fy = fy(keep); fF = fF(keep);
    crestID_f = crestID_w(nn_idx(keep));
    s_f       = s_w(nn_idx(keep));

    for id = unique(crestID_f)'
        cm = find(crestID_f == id);
        [~, ord] = sort(s_f(cm));  cm = cm(ord);
        cxs = fx(cm); cys = fy(cm); cF = fF(cm);
        if numel(cxs) >= 2
            d0 = [cxs(1)-cxs(2), cys(1)-cys(2)];
            d1 = [cxs(end)-cxs(end-1), cys(end)-cys(end-1)];
        else
            d0 = [0 -1]; d1 = [0 1];
        end
        d0 = d0 / max(norm(d0), eps);  d1 = d1 / max(norm(d1), eps);
        xp = [cxs(1)+crest_pad_dist*d0(1); cxs; cxs(end)+crest_pad_dist*d1(1)];
        yp = [cys(1)+crest_pad_dist*d0(2); cys; cys(end)+crest_pad_dist*d1(2)];
        Fp = [0; cF; 0];
        ds = hypot(diff(xp), diff(yp));
        cs = diff(Fp) ./ ds;
        cs(ds < min_curl_dist) = NaN;
        curl_x   = [curl_x;   (xp(1:end-1)+xp(2:end))/2];
        curl_y   = [curl_y;   (yp(1:end-1)+yp(2:end))/2];
        curl_val = [curl_val; cs];
    end
end
Fbr_curl_grid = bin_grid(curl_x, curl_y, curl_val, @mean, x_edges, y_edges, min_curl);
fprintf('Along-crest Fbr curl values: %d\n', numel(curl_val))

%% PIV surface vorticity binned to the 5x5 m curl(Fbr) grid
% curl of EACH PIV frame on the native PIV grid (dv/dx - du/dy, raw PIV u), averaged over the hour,
piv_curl_u_sign = 1;     % 1 = raw PIV u, same as PIV_correction.m ; -1 = flipped by piv_u_sign

U_o  = piv_curl_u_sign * (piv_u_sign * U3);   % piv_u_sign * U3 undoes the flip applied in load_piv -> raw u
xvec = FX(1,:);  yvec = FY(:,1);

if isempty(t_piv)                             % PIV Means file: all slices are this hour
    frame_idx = 1:size(U3,3);
else
    frame_idx = find(t_piv >= windowStart & t_piv < windowEnd);
end
fprintf('PIV frames in this hour: %d\n', numel(frame_idx))

curl_stack = nan(size(FX,1), size(FX,2), numel(frame_idx));
for ii = 1:numel(frame_idx)
    [dvdx, ~] = gradient(V3(:,:,frame_idx(ii)),  xvec, yvec);
    [~, dudy] = gradient(U_o(:,:,frame_idx(ii)), xvec, yvec);
    curl_stack(:,:,ii) = dvdx - dudy;
end
curl_piv_mean = mean(curl_stack, 3, 'omitnan');

vort_grid = bin_grid(FX(:), FY(:), curl_piv_mean(:), @mean, x_edges, y_edges, 1);

%% match bin coverage between compared plots (display only)
% c-derived bathy <-> interpolated survey bathy: same bins
bathy_common = ~isnan(depth_grid_speed) & ~isnan(depth_grid_survey_interp);
depth_grid_speed_plot = depth_grid_speed;
depth_grid_speed_plot(~bathy_common)    = NaN;
depth_grid_survey_interp(~bathy_common) = NaN;

% curl(Fbr) <-> PIV vorticity: same bins
vort_common = ~isnan(Fbr_curl_grid) & ~isnan(vort_grid);
Fbr_curl_grid(~vort_common) = NaN;
vort_grid(~vort_common)     = NaN;

fprintf('Bathy bins compared: %d | curl/vorticity bins compared: %d\n', nnz(bathy_common), nnz(vort_common))
fprintf('PIV vorticity vs curl(Fbr): r = %.2f on %d bins | PIV vorticity p5 = %.3g, p95 = %.3g s^-1\n', ...
    corr(vort_grid(vort_common), Fbr_curl_grid(vort_common)), nnz(vort_common), prctile(vort_grid(:),5), prctile(vort_grid(:),95))

surveyC_bins = struct('x', x_centers, 'y', y_centers,'Z', nan_smooth(depth_grid_survey_interp, remote_smooth_n));

%% FIGURES
cm_depth = flipud(parula(256));
cm_bal   = 'balance';           % cmocean name; resolved inside plot_binned_map once the figure exists


% plot_bathy_pair(x_centers, y_centers, depth_grid_survey_interp, depth_grid_speed_plot, ...
%     cm_depth, clim_depth, 'Depth [m, NAVD88]', ...
%     sprintf('Interpolated Survey Bathy %s', surveyLabel), ...
%     sprintf('c-derived Bathy - %s', dateTimeLabel), ...
%     surveyC_bins, remoteC, contour_levels, contours_on_top);

% plot_vort_pair(x_centers, y_centers, vort_grid, Fbr_curl_grid, cm_bal, ...
%     clim_vort, clim_curl, ...
%     '$\nabla \times c_{\mathrm{PIV}}\ [\mathrm{s^{-1}}]$', ...
%     '$\overline{\nabla \times F_{\mathrm{br}}}\ [\mathrm{s^{-2}}]$', ...
%     sprintf('PIV Surface Vorticity - %s', dateTimeLabel), ...
%     '$\overline{\nabla \times F_{\mathrm{br}}}$', ...
%     surveyC_bins, remoteC, contour_levels, contours_on_top);

% plot_binned_map(x_centers, y_centers, depth_grid_speed_plot, cm_depth, clim_depth, 'Depth [m, NAVD88]', ...
%     sprintf('c-derived Bathy - %s', dateTimeLabel), xl, yl, remoteC, contour_levels, contours_on_top);
% 
% plot_binned_map(x_centers, y_centers, depth_grid_survey_interp, cm_depth, clim_depth, 'Depth [m, NAVD88]', ...
%     sprintf('Interpolated Survey Bathy %s (c-derived bins)', surveyLabel), xl, yl, surveyC, contour_levels, contours_on_top);

% plot_binned_map(x_centers, y_centers, norm_err, cm_bal, clim_err, '\epsilon / h', ...
%     sprintf('Normalized Depth Error - %s', dateTimeLabel), xl, yl, surveyC, contour_levels, contours_on_top);

% plot_binned_map(x_centers, y_centers, Fbr_curl_grid, cm_bal, clim_curl, '\nabla \times F_{br} [s^{-2}]', ...
%     sprintf('\\nabla \\times F_{br} - %s', dateTimeLabel), xl, yl, remoteC, contour_levels, contours_on_top);
% 
% plot_binned_map(x_centers, y_centers, vort_grid, cm_bal, clim_vort, '\nabla \times c_{PIV} [s^{-1}]', ...
%     sprintf('PIV Surface Vorticity - %s', dateTimeLabel), xl, yl, surveyC, contour_levels, contours_on_top);


%% Estimate Stats for variance and correlation of vort forcing: (derek)
var_curlFbr = var(Fbr_curl_grid,[],'all','omitnan');
var_curlU   = var(vort_grid,[],'all','omitnan');

isvalid = ~isnan(Fbr_curl_grid) & ~isnan(vort_grid);
corr_curlFbr_curlU = corrcoef( Fbr_curl_grid(isvalid), vort_grid(isvalid));


%% smoothed PIV vorticity | curl(Fbr)  (same smoothing as vort_var_corr.m)
smooth_bins = 1;                                  % 1 -> 3x3 bins = 15 m window
nS = 2*smooth_bins + 1;  kS = ones(nS);
smooth_win = nS * bin_size;                       % [m]

ok = ~isnan(Fbr_curl_grid) & ~isnan(vort_grid);   % shared bins (vort_common)
F0 = Fbr_curl_grid;  F0(~ok) = 0;
U0 = vort_grid;      U0(~ok) = 0;
nC = conv2(double(ok), kS, 'same');               % filled bins in each window
Fbr_curl_smooth = conv2(F0, kS, 'same') ./ nC;   Fbr_curl_smooth(~ok) = NaN;
vort_smooth     = conv2(U0, kS, 'same') ./ nC;   vort_smooth(~ok)     = NaN;

Rs = corrcoef(Fbr_curl_smooth(ok), vort_smooth(ok));
fprintf('Smoothed (%d m): r = %.2f on %d bins\n', smooth_win, Rs(1,2), nnz(ok));

plot_vort_pair(x_centers, y_centers, Fbr_curl_smooth, vort_smooth, cm_bal, ...
    clim_curl, clim_vort, ...
    '\boldmath$\nabla \times F_{\mathrm{br}}\ [\mathrm{s^{-2}}]$', ...
    '\boldmath$\nabla \times c_{\mathrm{PIV}}\ [\mathrm{s^{-1}}]$', ...
    '\boldmath$\overline{\nabla \times F_{\mathrm{br}}}$', 'PIV Surface Vorticity', ...
    remoteC, surveyC_bins, contour_levels, contours_on_top);


%% LOCAL FUNCTIONS

function ax = plot_binned_map(xc, yc, G, cmap, cl, cbLabel, ttl, xl, yl, C, levels, onTop)
figure;  ax = gca;  hold(ax, 'on');
h = imagesc(ax, xc, yc, G);
set(h, 'AlphaData', ~isnan(G));
set(ax, 'YDir', 'normal', 'Color', 'w');
if ischar(cmap); cmap = cmocean(cmap); end
colormap(ax, cmap);  clim(ax, cl);
cb = colorbar(ax);  cb.Label.String = cbLabel;  cb.Label.Interpreter = 'tex';
[Cm, hc] = contour(ax, C.x, C.y, C.Z, levels, 'k', 'LineWidth', 0.6);
clabel(Cm, hc, 'FontSize', 6, 'Color', 'k', 'LabelSpacing', 300);
if ~onTop; uistack(hc, 'bottom'); end
box(ax, 'on');  grid(ax, 'minor');
xlim(ax, xl);  ylim(ax, yl);
xlabel(ax, 'Cross-shore [m]');  ylabel(ax, 'Alongshore [m]');
title(ax, ttl, 'Interpreter', 'tex', 'FontSize', 15);

xlim([105 180]); ylim([610 1000])
end

function [G, N] = bin_grid(x, y, v, fcn, x_edges, y_edges, minN)
nx = numel(x_edges) - 1;  ny = numel(y_edges) - 1;
x = x(:);  y = y(:);  v = v(:);
xi = discretize(x, x_edges);  yi = discretize(y, y_edges);
ok = ~isnan(xi) & ~isnan(yi) & ~isnan(v);
subs = [yi(ok) xi(ok)];
G = accumarray(subs, v(ok), [ny nx], fcn, NaN);
N = accumarray(subs, 1, [ny nx]);
G(N < minN) = NaN;
end

function Zs = nan_smooth(Z, n)
% NaN-aware box mean over (2n+1)x(2n+1) bins; empty bins stay NaN (no extrapolation).
if n <= 0; Zs = Z; return; end
k  = ones(2*n+1);
ok = ~isnan(Z);
Z0 = Z;  Z0(~ok) = 0;
Zs = conv2(Z0, k, 'same') ./ conv2(double(ok), k, 'same');
Zs(~ok) = NaN;
end

function [FX, FY, U3, V3, t_piv] = load_piv(P, piv_u_sign, windowStart)
% PIV u,v time stack on a meshgrid-oriented FRF grid: x increasing along columns, y increasing down rows.
% 'PIV Means' files: cX/cY grid, X0/Y0 = u/v stacks, stored with x varying down rows.
if ~isfield(P,'u') && all(isfield(P, {'cX','cY','X0','Y0'}))
    P.FRFx = P.cX';  P.FRFy = P.cY';
    P.u = permute(P.X0, [2 1 3]);  P.v = permute(P.Y0, [2 1 3]);
end
miss = {'u','v','FRFx','FRFy'};  miss = miss(~isfield(P, miss));
if ~isempty(miss); error('PIV file is missing: %s', strjoin(miss, ', ')); end
FX = P.FRFx;  FY = P.FRFy;  U3 = piv_u_sign * P.u;  V3 = P.v;
if FX(1,1) == FX(1,2)          % x still varies down rows -> transpose
    FX = FX';  FY = FY';  U3 = permute(U3, [2 1 3]);  V3 = permute(V3, [2 1 3]);
end
if FX(1,2) < FX(1,1)           % make x increase along columns
    FX = fliplr(FX);  FY = fliplr(FY);  U3 = flip(U3, 2);  V3 = flip(V3, 2);
end
if FY(2,1) < FY(1,1)           % make y increase down rows
    FX = flipud(FX);  FY = flipud(FY);  U3 = flip(U3, 1);  V3 = flip(V3, 1);
end
if isfield(P, 't') && numel(P.t) == size(U3,3)
    t_piv = P.t(:);
    if ~isdatetime(t_piv); t_piv = datetime(t_piv, 'ConvertFrom', 'datenum'); end
    if ~isempty(t_piv.TimeZone); t_piv.TimeZone = ''; end
else
    t_piv = NaT(0,1);          % no usable timestamps: the stack is treated as one hour-mean field
end
if isempty(t_piv) && size(U3,3) > 1
    fprintf('PIV file has no timestamps: averaging all %d slices as the %s hour.\n', size(U3,3), string(windowStart, 'HH:mm'));
end
end

function [cx_adj_pts, cy_adj_pts, c_adj_pts] = apply_piv_correction(FX, FY, U3, V3, t_piv, all_celerity, t_video, piv_bin)
% Doppler-shift correction: c_adj = c_obs - dot(u_piv, c_hat), direction unchanged.
if isempty(t_piv)              % no timestamps: one hour-mean field for all points
    U3 = mean(U3, 3, 'omitnan');  V3 = mean(V3, 3, 'omitnan');
    edges_t = [min(t_video) max(t_video)+seconds(1)];
    pivBinIdx = 1;
else
    pad = minutes(10);
    pm = t_piv >= (min(t_video) - pad) & t_piv <= (max(t_video) + pad);
    if ~any(pm); error('No PIV samples near the video time window.'); end
    t_piv = t_piv(pm);  U3 = U3(:,:,pm);  V3 = V3(:,:,pm);
    edges_t = t_piv(1):piv_bin:t_piv(end)+piv_bin;
    [~,~,pivBinIdx] = histcounts(t_piv, edges_t);
end
[~,~,videoBinIdx] = histcounts(t_video, edges_t);
c_obs  = all_celerity(:,5);
cx_hat = all_celerity(:,3) ./ c_obs;  cy_hat = all_celerity(:,4) ./ c_obs;
cx_adj_pts = nan(size(c_obs));  cy_adj_pts = nan(size(c_obs));  c_adj_pts = nan(size(c_obs));
for b = 1:numel(edges_t)-1
    ib = pivBinIdx == b;  pts = videoBinIdx == b;
    if ~any(ib) || ~any(pts); continue; end
    ub = mean(U3(:,:,ib), 3, 'omitnan');  vb = mean(V3(:,:,ib), 3, 'omitnan');
    u_at = interp2(FX, FY, ub, all_celerity(pts,1), all_celerity(pts,2), 'linear', NaN);
    v_at = interp2(FX, FY, vb, all_celerity(pts,1), all_celerity(pts,2), 'linear', NaN);
    c_adj_pts(pts)  = c_obs(pts) - (u_at.*cx_hat(pts) + v_at.*cy_hat(pts));
    cx_adj_pts(pts) = c_adj_pts(pts) .* cx_hat(pts);
    cy_adj_pts(pts) = c_adj_pts(pts) .* cy_hat(pts);
end
end

function [crestID, s] = trace_crest_paths(x, y, max_link_dist)
n = numel(x);  crestID = nan(n,1);  s = nan(n,1);  visited = false(n,1);  curID = 0;
while ~all(visited)
    curID = curID + 1;
    seed = find(~visited, 1, 'first');  chain = seed;  visited(seed) = true;
    for dir_sign = [1 -1]
        cur = seed;  run_dir = [];
        while true
            cand = find(~visited);
            if isempty(cand); break; end
            [dmin, k] = min(hypot(x(cand)-x(cur), y(cand)-y(cur)));
            if dmin > max_link_dist; break; end
            nxt  = cand(k);
            step = [x(nxt)-x(cur), y(nxt)-y(cur)] / max(dmin, eps);
            if ~isempty(run_dir) && dot(step, run_dir) < 0; break; end
            run_dir = step;
            if dir_sign == 1; chain = [chain; nxt]; else; chain = [nxt; chain]; end
            visited(nxt) = true;  cur = nxt;
        end
    end
    if y(chain(1)) > y(chain(end)); chain = flipud(chain); end
    cx = x(chain);  cy = y(chain);
    crestID(chain) = curID;
    s(chain) = [0; cumsum(hypot(diff(cx), diff(cy)))];
end
end

function plot_bathy_pair(xc, yc, G_left, G_right, cmap, cl, cbLabel, ttl_left, ttl_right, C_left, C_right, levels, onTop)
% Side-by-side: interpolated survey bathy (left) | c-derived bathy (right), shared colorbar.
figure('Position', [100 100 1100 650]);
tl = tiledlayout(1, 2, 'TileSpacing', 'compact', 'Padding', 'compact');

Gs  = {G_left, G_right};
Cs  = {C_left, C_right};
tts = {ttl_left, ttl_right};

for k = 1:2
    ax = nexttile(tl);  hold(ax, 'on');
    h = imagesc(ax, xc, yc, Gs{k});
    set(h, 'AlphaData', ~isnan(Gs{k}));
    set(ax, 'YDir', 'normal', 'Color', 'w');
    colormap(ax, cmap);  clim(ax, cl);
    [Cm, hc] = contour(ax, Cs{k}.x, Cs{k}.y, Cs{k}.Z, levels, 'k', 'LineWidth', 0.6);
    clabel(Cm, hc, 'FontSize', 6, 'Color', 'k', 'LabelSpacing', 300);
    if ~onTop; uistack(hc, 'bottom'); end
    box(ax, 'on');  grid(ax, 'minor');
    xlim(ax, [105 180]);  ylim(ax, [610 1000]);
    xlabel(ax, 'Cross-shore [m]');
    if k == 1; ylabel(ax, 'Alongshore [m]'); else; ax.YTickLabel = []; end
    title(ax, tts{k}, 'Interpreter', 'tex', 'FontSize', 13);
end

cb = colorbar(ax);  cb.Layout.Tile = 'east';
cb.Label.String = cbLabel;  cb.Label.Interpreter = 'tex';
end


function plot_vort_pair(xc, yc, G_left, G_right, cmap, cl_left, cl_right, cb_left, cb_right, ...
    ttl_left, ttl_right, C_left, C_right, levels, onTop)
% Side-by-side: PIV vorticity (left) | curl(Fbr) (right), each with its own colorbar.
figure('Position', [100 100 1200 650]);
tl = tiledlayout(1, 2, 'TileSpacing', 'compact', 'Padding', 'compact');
if ischar(cmap); cmap = cmocean(cmap); end      % figure exists now

Gs  = {G_left, G_right};
Cs  = {C_left, C_right};
cls = {cl_left, cl_right};
cbs = {cb_left, cb_right};
tts = {ttl_left, ttl_right};

for k = 1:2
    ax = nexttile(tl);  hold(ax, 'on');
    h = imagesc(ax, xc, yc, Gs{k});
    set(h, 'AlphaData', ~isnan(Gs{k}));
    set(ax, 'YDir', 'normal', 'Color', 'w');
    colormap(ax, cmap);  clim(ax, cls{k});
    [Cm, hc] = contour(ax, Cs{k}.x, Cs{k}.y, Cs{k}.Z, levels, 'k', 'LineWidth', 0.6);
    clabel(Cm, hc, 'FontSize', 6, 'Color', 'k', 'LabelSpacing', 300);
    if ~onTop; uistack(hc, 'bottom'); end
    box(ax, 'on');  grid(ax, 'minor');
    xlim(ax, [105 180]);  ylim(ax, [610 1000]);
    xlabel(ax, 'Cross-shore [m]');
    if k == 1; ylabel(ax, 'Alongshore [m]'); else; ax.YTickLabel = []; end
    title(ax, tts{k}, 'Interpreter', pick_interp(tts{k}), 'FontSize', 13);
    cb = colorbar(ax, 'eastoutside');
    cb.Label.String = cbs{k};  cb.Label.Interpreter = pick_interp(cbs{k});
end
end


function interp = pick_interp(s)
% 'latex' if the string contains $...$ math, otherwise 'tex'
if contains(s, '$'); interp = 'latex'; else; interp = 'tex'; end
end