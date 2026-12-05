% BATHY_VARIANCE_PIV 

% Alongshore variance = for each cross-shore column of bins, the variance of depth along the AS (NaN bins skipped), 
% then averaged over all CS columns in the region

% *** plots region for bathy var calculation + lists bathy var


%% USER INPUT: one row per run
%                 date        hhmm    camera          x_south x_north y_shore y_offshore (bounds for region)
runList = {
                 % '20131001', '1100', 'rod13',        750,    950,    115,    165
                 % '20131002', '1200', 'rod13',        750,    950,    115,    165
                 % '20130925', '1600', 'rod13',        750,    950,    110,    160
                 % '20131021', '1500', 'rod13',        790,    990,    125,    175
                 % '20210829', '1300', 'NorthTower21', 750,    950,    100,    150
                 % '20210904', '1600', 'NorthTower21', 750,    950,    105,    155
                 '20221008', '1030', 'NorthTower22', 790,    990,    170,    220
                 % '20131022', '1600', 'rod13',        790,    990,    115,    165
           };

bin_size   = 5;            % m
min_vidpts = 10;           % min celerity pts per bin
piv_bin    = minutes(2);   % PIV time bin (only used if a PIV file has timestamps)
g          = 9.81;

dataRoot   = '/Users/prezleystrait/Library/CloudStorage/OneDrive-UNC-Wilmington/rips_onedrive/NSF_Eddies';
matDir     = fullfile(dataRoot, 'mat_data');
pivMeanDir = '/Volumes/RODSEX Video/PIV Means';      % <prefix>_PIV_<yyyymmdd>_<hhmm>.mat
if ~isfolder(pivMeanDir); warning('PIV folder not found (drive plugged in?): all runs will use raw depth.'); end

nRuns = size(runList,1);
res = table('Size',[nRuns 6], ...
    'VariableTypes',{'string','string','string','double','double','double'}, ...
    'VariableNames',{'Run','Depth','Region','VarAlong_m2','nCols','nBins'});

hGrid = cell(nRuns,1);   % remote water depth grid per run (used by the vorticity section)

%% LOOP OVER RUNS
for k = 1:nRuns
    runDate = runList{k,1};   hourStr    = runList{k,2};   camera = runList{k,3};
    x_south = runList{k,4};   x_north    = runList{k,5};
    y_shore = runList{k,6};   y_offshore = runList{k,7};
    year_str = runDate(1:4);

    yr = str2double(runDate(1:4)); mo = str2double(runDate(5:6)); dy = str2double(runDate(7:8));
    hr = str2double(hourStr(1:2)); mn = str2double(hourStr(3:4));
    t0 = datetime(yr, mo, dy, hr, mn, 0);
    dateTimeLabel = sprintf('%02d/%02d/%d, %s', mo, dy, yr, hourStr);
    res.Run(k)    = dateTimeLabel;
    res.Region(k) = sprintf('AS %g-%g, CS %g-%g', x_south, x_north, y_shore, y_offshore);
    res.VarAlong_m2(k) = NaN;
    fprintf('\n=== Run %d: %s ===\n', k, dateTimeLabel);

    %% video celerity
    L = dir(fullfile(matDir, [camera '_' runDate '_' hourStr '*.mat']));
    if isempty(L)
        warning('No mat file for %s_%s_%s*, skipping run.', camera, runDate, hourStr);
        res.Depth(k) = "no data";
        continue
    end
    if numel(L) > 1; [~,iNew] = max([L.datenum]); L = L(iNew); end
    fprintf('Loading %s\n', L.name);
    S = load(fullfile(L.folder, L.name), 'all_celerity_total', 'all_celerity_time_total');
    all_celerity = S.all_celerity_total;
    t_video = S.all_celerity_time_total(:);
    if ~isdatetime(t_video); t_video = datetime(t_video, 'ConvertFrom', 'datenum'); end
    if ~isempty(t_video.TimeZone); t_video.TimeZone = ''; end

    %% tide (mean over the hour starting at hhmm)
    tideFile = fullfile(dataRoot, 'data', 'tide_duck', sprintf('duck_waterLvls%s.csv', year_str));
    Ttide = readtable(tideFile, 'TextType', 'string');
    tideTime = datetime(Ttide.Date, 'InputFormat', 'yyyy/MM/dd') + ...
               duration(Ttide.Time_LST_LDT_, 'InputFormat', 'hh:mm');
    inWin = tideTime >= t0 & tideTime < t0 + hours(1);
    if ~any(inWin); error('No tide data for %s %s.', runDate, hourStr); end
    tide = mean(Ttide.Verified_m_(inWin), 'omitnan');

    %% PIV for this run (if any): FX, FY, u_full, v_full, t_piv
    havePIV = false;
    switch year_str
        case '2013'; pfx = 'ROD2013';
        case '2018'; pfx = 'RSEX2018';
        case '2021'; pfx = 'DUNEX2021';
        case '2022'; pfx = 'BIASEX2022';
        otherwise;   pfx = '';
    end
    pf = fullfile(pivMeanDir, sprintf('%s_PIV_%s_%s.mat', pfx, runDate, hourStr));
    if exist(pf, 'file')
        fprintf('Loading %s\n', pf);
        P = load(pf);
        % stored transposed (x down rows): flip to meshgrid orientation
        FX = P.cX';  FY = P.cY';
        u_full = -permute(P.X0, [2 1 3]);       % flip u so onshore = +FRF x
        v_full =  permute(P.Y0, [2 1 3]);
        nT = size(u_full, 3);
        if isfield(P, 't') && numel(P.t) == nT
            t_piv = P.t(:);
            if ~isdatetime(t_piv); t_piv = datetime(t_piv, 'ConvertFrom', 'datenum'); end
            if ~isempty(t_piv.TimeZone); t_piv.TimeZone = ''; end
        else
            % no timestamps in file: one hourly-mean field (as in PIV_correction.m)
            u_full = mean(u_full, 3, 'omitnan');
            v_full = mean(v_full, 3, 'omitnan');
            t_piv  = t0 + minutes(30);
        end
        havePIV = true;
    end

    %% grid
    x_edges = min(all_celerity(:,1)) : bin_size : max(all_celerity(:,1)) + bin_size;
    y_edges = min(all_celerity(:,2)) : bin_size : max(all_celerity(:,2)) + bin_size;
    x_centers = x_edges(1:end-1) + bin_size/2;
    y_centers = y_edges(1:end-1) + bin_size/2;
    nx = numel(x_centers); ny = numel(y_centers);
    xi = discretize(all_celerity(:,1), x_edges);
    yi = discretize(all_celerity(:,2), y_edges);

    %% celerity per point: PIV-corrected (Doppler-shift projection) or raw
    c_obs = all_celerity(:,5);
    if havePIV
        if isscalar(t_piv)   % single hourly-mean field: one bin spanning all video pts
            edges_t = [min(t_video) max(t_video) + seconds(1)];
            t_piv   = min(t_video);
        else
            edges_t = t_piv(1) : piv_bin : t_piv(end) + piv_bin;
        end
        [~,~,pivBinIdx]   = histcounts(t_piv,   edges_t);
        [~,~,videoBinIdx] = histcounts(t_video, edges_t);

        cx_hat = all_celerity(:,3) ./ c_obs;
        cy_hat = all_celerity(:,4) ./ c_obs;
        c_use  = nan(size(c_obs));
        for b = 1:numel(edges_t)-1
            ib = pivBinIdx == b;  pts = videoBinIdx == b;
            if ~any(ib) || ~any(pts); continue; end
            ub = mean(u_full(:,:,ib), 3);
            vb = mean(v_full(:,:,ib), 3);
            u_at = interp2(FX, FY, ub, all_celerity(pts,1), all_celerity(pts,2), 'linear', NaN);
            v_at = interp2(FX, FY, vb, all_celerity(pts,1), all_celerity(pts,2), 'linear', NaN);
            c_use(pts) = c_obs(pts) - (u_at .* cx_hat(pts) + v_at .* cy_hat(pts));
        end
        res.Depth(k) = "PIV";
        fprintf('PIV correction applied (%d of %d pts corrected)\n', sum(~isnan(c_use)), numel(c_use));
    else
        c_use = c_obs;
        res.Depth(k) = "raw (no PIV)";
        warning('No PIV for %s %s: using raw celerity.', runDate, hourStr);
    end

    depth_c = nan(ny,nx);
    for r = 1:ny
        for c = 1:nx
            m = xi == c & yi == r & ~isnan(c_use);
            if sum(m) >= min_vidpts
                depth_c(r,c) = mean(c_use(m))^2 / g - tide;
            end
        end
    end
    hGrid{k} = struct('x', x_centers, 'y', y_centers, 'h', depth_c + tide);   % water depth h = c^2/g

    %% depth map (region outlined in red)
    figure; hold on
    h = imagesc(x_centers, y_centers, depth_c);
    set(h, 'AlphaData', ~isnan(depth_c)); set(gca, 'YDir', 'normal', 'Color', 'w')
    colormap(gca, flipud(parula)); clim([0 3])
    cb = colorbar; cb.Label.String = 'Mean Depth [m, NAVD88]';
    rectangle('Position', [y_shore, x_south, y_offshore - y_shore, x_north - x_south], ...
              'EdgeColor', 'r', 'LineWidth', 2)
    xlabel('Cross-shore [m]'); ylabel('Alongshore [m]')
    title(sprintf('c-derived Bathy (%s) - %s', res.Depth(k), dateTimeLabel), 'FontSize', 15)
    grid minor; box on
    xlim([100 190]); ylim([602 1000])

    %% alongshore variance in the region
    inX = x_centers >= y_shore & x_centers <= y_offshore;   % cross-shore columns
    inY = y_centers >= x_south & y_centers <= x_north;      % alongshore rows
    G = depth_c(inY, inX);                                  % rows = alongshore, cols = cross-shore

    n = sum(~isnan(G), 1);                  % non-NaN bins per column
    colVar = var(G, 0, 1, 'omitnan');       % alongshore variance per column
    colVar(n < 2) = NaN;                    % need at least 2 bins

    res.VarAlong_m2(k) = mean(colVar, 'omitnan');
    res.nCols(k)       = sum(~isnan(colVar));
    res.nBins(k)       = sum(n(n >= 2));
end

%% RESULTS
fprintf('\n===== Alongshore bathymetric variance (m^2) =====\n');
disp(res)


%% VORTICITY GENERATION PER CREST: line histograms colored by alongshore bathy variance
% Per-crest Omega_c = sum|curl Fbr| ds, same method/parameters as vort_ensemble_plots.m,
% but h = remote water depth from the inversion above (PIV-corrected when available).
% Uses runList, res, hGrid from above.

theta_r      = deg2rad(15);   % roller angle
h_min        = 0.25;          % m, exclude shallower points
c_speed_min  = 1;  c_speed_max = 7;   % m/s
max_match_dist      = 2;            % m
max_crest_link_dist = 2*bin_size;   % m
ens_min_pts  = 5;             % min matched Fbr points per crest
ens_min_L    = 3;             % m, min along-crest span before padding
O_edges   = 0:0.2:7;          % Omega_c bins [m s^-2]
hist_norm = 'probability';    % 'probability' or 'count'

Omega = cell(nRuns,1);

for k = 1:nRuns
    runDate = runList{k,1};  hourStr = runList{k,2};  camera = runList{k,3};
    t0 = datetime([runDate hourStr], 'InputFormat', 'yyyyMMddHHmm');
    if isempty(hGrid{k}); warning('No remote depth for %s, skipping.', res.Run(k)); continue; end
    t_run = tic;

    % buoy mean wave period for the hour
    bf = fullfile(dataRoot, 'data', 'buoy_data', sprintf('%s_buoyHsDuck.txt', runDate(1:4)));
    Tb = readtable(bf, detectImportOptions(bf, 'NumHeaderLines', 2));
    tB = datetime(Tb{:,1}, Tb{:,2}, Tb{:,3}, Tb{:,4}, Tb{:,5}, 0);
    apd = Tb{:,11};  apd(apd >= 99) = NaN;
    T_mean = mean(apd(tB >= t0 & tB < t0 + hours(1)), 'omitnan');
    if isnan(T_mean); warning('No buoy period for %s, skipping.', res.Run(k)); continue; end

    % processed video output
    Lf = [dir(fullfile(matDir, sprintf('%s_%s_%s*.mat', camera, runDate, hourStr)))
          dir(fullfile(matDir, 'local_runs', sprintf('%s_%s_%s*.mat', camera, runDate, hourStr)))];
    if isempty(Lf); warning('No mat file for %s, skipping.', res.Run(k)); continue; end
    [~, iNew] = max([Lf.datenum]);
    S = load(fullfile(Lf(iNew).folder, Lf(iNew).name), 'all_celerity_total', 'all_celerity_time_total', ...
        'all_crest_width_pts_total', 'all_crest_width_time_total');

    keep  = S.all_celerity_total(:,5) > c_speed_min & S.all_celerity_total(:,5) < c_speed_max;
    x_pts = S.all_celerity_total(keep,1);
    y_pts = S.all_celerity_total(keep,2);
    c_pts = S.all_celerity_total(keep,5);
    t_pts = posixtime(S.all_celerity_time_total(keep));  t_pts = t_pts(:);
    W_all = S.all_crest_width_pts_total;                 % [x, y, width]
    t_W   = posixtime(S.all_crest_width_time_total);     t_W = t_W(:);
    clear S

    % remote water depth at each celerity point (the 5x5 m bin it falls in)
    H = hGrid{k};
    h_pts = interp2(H.x, H.y, H.h, x_pts, y_pts, 'nearest', NaN);

    % group by frame
    [uf, ~, gp] = unique(t_pts);
    [inF, gw]   = ismember(t_W, uf);
    p_by_frame  = accumarray(gp,      (1:numel(gp))', [numel(uf) 1], @(v){v}, {[]});
    w_by_frame  = accumarray(gw(inF), find(inF),      [numel(uf) 1], @(v){v}, {[]});

    % per crest Omega_c
    Fcoef = 0.9*g/T_mean * 0.11*tan(theta_r)*sec(theta_r);   % Fbr = Fcoef * W^2 / (c*h)
    Om = [];
    for fnum = 1:numel(uf)
        w_idx = w_by_frame{fnum};
        if numel(w_idx) < 2; continue; end
        p_idx = p_by_frame{fnum};
        wx = W_all(w_idx,1);  wy = W_all(w_idx,2);  wW = W_all(w_idx,3);

        [crestID_w, s_w] = trace_crest_paths(wx, wy, max_crest_link_dist);
        [nn, dmin] = knnsearch([wx wy], [x_pts(p_idx) y_pts(p_idx)]);
        mm = dmin <= max_match_dist & wW(nn) > 0;
        if ~any(mm); continue; end
        p_idx = p_idx(mm);  nn = nn(mm);
        fx = x_pts(p_idx);  fy = y_pts(p_idx);  fc = c_pts(p_idx);  fh = h_pts(p_idx);
        fW = wW(nn);  crestID_f = crestID_w(nn);  s_f = s_w(nn);

        for id = unique(crestID_f)'
            cm = find(crestID_f == id);
            if numel(cm) < ens_min_pts; continue; end
            [~, ord] = sort(s_f(cm));  cm = cm(ord);
            cxs = fx(cm);  cys = fy(cm);
            F    = Fcoef * fW(cm).^2 ./ (fc(cm) .* fh(cm));
            good = isfinite(F) & fh(cm) > h_min;
            if nnz(good) < ens_min_pts; continue; end
            cxs = cxs(good);  cys = cys(good);  F = F(good);
            if sum(hypot(diff(cxs), diff(cys))) < ens_min_L; continue; end
            Om(end+1,1) = sum(abs(diff([0; F; 0])));     % sum |curl_i| ds_i, padded ends (Fbr = 0)
        end
    end
    Omega{k} = Om;
    fprintf('%s: %d crests, mean Omega_c %.2f m/s^2 (%.0f s)\n', res.Run(k), numel(Om), mean(Om), toc(t_run));
end

%% ---- plot: one line per run, colored by alongshore bathy variance ----
vv   = res.VarAlong_m2;
plotOK = ~cellfun(@isempty, Omega) & ~isnan(vv);
cmap = flipud(parula(256));  % Flipped parula
vlim = [0 .08];              % Saturate at 0.08 m^2
if diff(vlim) == 0; vlim = vlim + [-1 1]*eps; end

ctrs = O_edges(1:end-1) + diff(O_edges)/2;
figure; hold on
hl = gobjects(0);  lbl = {};
[~, ord] = sort(vv, 'descend');                    % legend ordered high -> low variance
for k = ord(:)'
    if ~plotOK(k); continue; end
    ic = 1 + round((vv(k) - vlim(1)) / diff(vlim) * (size(cmap,1)-1));
    ic = max(1, min(size(cmap,1), ic));    nO = histcounts(Omega{k}, O_edges, 'Normalization', hist_norm);
    hl(end+1) = plot(ctrs, nO, '-', 'Color', cmap(ic,:), 'LineWidth', 2);
    lbl{end+1} = sprintf('%s  (\\sigma^2_y = %.3f m^2)', extractBefore(res.Run(k), ','), vv(k));
end
colormap(gca, cmap);  clim(vlim)
cb = colorbar;  cb.Label.String = 'Alongshore bathymetric variance [m^2]';
xlim(O_edges([1 end]))
xlabel('\Omega_c = \Sigma|\nabla\times F_{br}| \Delta s [m s^{-2}]')
if strcmp(hist_norm, 'count'); ylabel('Count'); else; ylabel('Fraction of crests'); end
title('Vorticity generation per crest', 'FontSize', 14)
legend(hl, lbl, 'Location', 'northeast');  grid on;  box on


% %% VORTICITY GENERATION PER CREST: line histograms colored by directional spread
% % Directional spread at peak frequency from the 17 m Waverider, mean over the run hour
% % (same as vort_ensemble_plots.m). Uses Omega, O_edges, hist_norm from the section above.
% wr_dir = fullfile(dataRoot, 'data', 'buoy_data');   % FRF-ocean_waves_waverider-17m_yyyymm.nc files
% 
% sig_th = nan(nRuns,1);
% for k = 1:nRuns
%     runDate = runList{k,1};  hourStr = runList{k,2};
%     t0 = datetime([runDate hourStr], 'InputFormat', 'yyyyMMddHHmm', 'TimeZone', 'America/New_York');  % run hour, local time
%     fn = fullfile(wr_dir, sprintf('FRF-ocean_waves_waverider-17m_%s.nc', runDate(1:6)));
%     if ~isfile(fn); warning('No Waverider file for %s, skipping.', res.Run(k)); continue; end
%     tw = datetime(ncread(fn, 'time'), 'ConvertFrom', 'posixtime', 'TimeZone', 'UTC');
%     sp = ncread(fn, 'directionalPeakSpread');  sp(sp < 0) = NaN;       % deg, -999 = fill
%     sig_th(k) = mean(sp(tw >= t0 & tw < t0 + hours(1)), 'omitnan');
%     fprintf('%s: sigma_theta %.1f deg\n', res.Run(k), sig_th(k));
% end
% 
% plotOK = ~cellfun(@isempty, Omega) & ~isnan(sig_th);
% cmap = cmocean('thermal');
% cmap = flipud(cmap(round(0.25*end):round(0.95*end), :));   % yellow = low spread, purple = high
% slim = [min(sig_th(plotOK)) max(sig_th(plotOK))];
% if diff(slim) == 0; slim = slim + [-1 1]*eps; end
% 
% ctrs = O_edges(1:end-1) + diff(O_edges)/2;
% figure; hold on
% hl = gobjects(0);  lbl = {};
% [~, ord] = sort(sig_th, 'descend');                % legend ordered high -> low spread
% for k = ord(:)'
%     if ~plotOK(k); continue; end
%     ic = 1 + round((sig_th(k) - slim(1)) / diff(slim) * (size(cmap,1)-1));
%     nO = histcounts(Omega{k}, O_edges, 'Normalization', hist_norm);
%     hl(end+1) = plot(ctrs, nO, '-', 'Color', cmap(ic,:), 'LineWidth', 2);
%     lbl{end+1} = sprintf('%s  (\\sigma_\\theta = %.1f^\\circ)', extractBefore(res.Run(k), ','), sig_th(k));
% end
% colormap(gca, cmap);  clim(slim)
% cb = colorbar;  cb.Label.String = 'Directional spread \sigma_\theta at peak frequency [deg]';
% xlim(O_edges([1 end]))
% xlabel('\Omega_c = \Sigma|\nabla\times F_{br}| \Delta s [m s^{-2}]')
% if strcmp(hist_norm, 'count'); ylabel('Count'); else; ylabel('Fraction of crests'); end
% title('Vorticity generation per crest (colored by directional spread, 17 m Waverider)', 'FontSize', 14)
% legend(hl, lbl, 'Location', 'northeast');  grid on;  box on


%% LOCAL FUNCTIONS (must stay at the very end of the file)

function [crestID, s] = trace_crest_paths(x, y, max_link_dist)
% TRACE_CREST_PATHS  Chains an (x,y) point cloud into crests (nearest-neighbor,
% stops at gaps > max_link_dist or direction reversals). s increases with y.
n       = numel(x);
crestID = nan(n,1);
s       = nan(n,1);
visited = false(n,1);
curID   = 0;
while ~all(visited)
    curID = curID + 1;
    seed  = find(~visited, 1, 'first');
    chain = seed;
    visited(seed) = true;
    for dir_sign = [1 -1]
        cur = seed;  run_dir = [];
        while true
            cand = find(~visited);
            if isempty(cand); break; end
            d = hypot(x(cand)-x(cur), y(cand)-y(cur));
            [dmin, kk] = min(d);
            if dmin > max_link_dist; break; end
            nxt  = cand(kk);
            step = [x(nxt)-x(cur), y(nxt)-y(cur)] / max(dmin, eps);
            if ~isempty(run_dir) && dot(step, run_dir) < 0; break; end
            run_dir = step;
            if dir_sign == 1; chain = [chain; nxt]; else; chain = [nxt; chain]; end
            visited(nxt) = true;
            cur = nxt;
        end
    end
    if y(chain(1)) > y(chain(end)); chain = flipud(chain); end
    cx = x(chain);  cy = y(chain);
    crestID(chain) = curID;
    s(chain)       = [0; cumsum(hypot(diff(cx), diff(cy)))];
end
end