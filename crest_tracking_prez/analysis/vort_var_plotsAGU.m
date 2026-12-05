
% VORT_VAR_CORR_RUNS  PIV vorticity vs along-crest curl(Fbr) across runs (1-hr mean fields).
%   Fig 1: var(omega_PIV) vs var(curl Fbr) -- one dot per run
%   Fig 2: scatter of grid bins + linear fit line per run
%   Colored by alongshore bathymetric variance (hard-coded).
%   Curl(Fbr) and PIV vorticity computed exactly as in bathVortCont_v2.m.
%   Survey depth contours drawn on all spatial maps.



% same plots pretty much as bathVortCont_v2.m....

%% RUNS  {runDate, hourStr, camera, survey file}
runs = { 
         '20131001','1100','rod13',        'RODDebbieTimeLagFix_20131002.xyz'
         '20131002','1200','rod13',        'RODDebbieTimeLagFix_20131002.xyz'
         '20210829','1300','NorthTower21', 'FRF_20210830_1210_DUNEX_NAVD88_LARC_GPS_UTC_v20210831.csv'
         '20210904','1600','NorthTower21', 'FRF_20210905_1212_DUNEX_NAVD88_LARC_GPS_UTC_v20210914.csv'
         '20221008','1030','NorthTower22', 'FRF_20221007_1251_FRF_NAVD88_LARC_GPS_UTC_v20221012.csv' };

bathyVar = [.061 .124 .008 .024 .026];   % alongshore bathy variance calculated from bathy_variance_calc_piv.m [m^2]

%% PARAMETERS (same as bathVortCont_v2.m)
P.bin_size = 5;  P.min_curl = 25;  P.g = 9.81;
P.h_min = 0.25;  P.c_speed_min = 1;  P.c_speed_max = 7;
P.theta_r = deg2rad(15);
P.max_match_dist = 2;  P.max_crest_link_dist = 2*P.bin_size;
P.crest_pad_dist = 2;  P.min_curl_dist = 0.5;  P.piv_bin = minutes(2);
P.piv_u_sign = -1;  P.piv_curl_u_sign = 1;
P.dataRoot = '/Users/prezleystrait/Library/CloudStorage/OneDrive-UNC-Wilmington/rips_onedrive/NSF_Eddies';
P.pivDir   = fullfile('/Volumes/RODSEX Video', 'PIV Means');
P.surveyDir = fullfile(P.dataRoot, 'data', 'bathy_surveys');

% survey depth contours
contour_levels    = 0.5:0.5:4;    % depth contours [m] (depth = -survey z)
survey_contour_dx = 10;           % m, griddata spacing for survey contours (same as bathVortCont_v2.m)
contours_on_top   = true;         % false = contours sit beneath the bins (only visible in gaps)

%% COMPUTE PER RUN
nR = size(runs,1);
cF = cell(nR,1);  cU = cell(nR,1);  M = cell(nR,1);  SC = cell(nR,1);  lbl = strings(nR,1);   % M{k} = 2-D maps, SC{k} = survey contours
for k = 1:nR
    rd = runs{k,1};  hs = runs{k,2};
    lbl(k) = sprintf('%s/%s/%s %s', rd(5:6), rd(7:8), rd(1:4), hs);
    [cF{k}, cU{k}, M{k}] = curl_vort_run(rd, hs, runs{k,3}, P);
    if ~isempty(M{k})
        SC{k} = load_survey_contours(fullfile(P.surveyDir, runs{k,4}), M{k}.xc, M{k}.yc, survey_contour_dx);
    end
end
have = ~cellfun(@isempty, cF);

%% COLORS BY BATHY VARIANCE
cmap = parula(256);
bvLim = [min(bathyVar) max(bathyVar)];
col = cmap(round(1 + (bathyVar - bvLim(1)) / diff(bvLim) * 255), :);

%% FIG 1: VARIANCE (one dot per run, 1-hr mean fields)
figure; ax1 = gca; hold(ax1,'on')
h1 = gobjects(0);  leg1 = strings(0);
for k = find(have)'
    var_curlFbr = var(cF{k}, [], 'omitnan');   % spatial variance of 1-hr curl(Fbr) map
    var_curlU   = var(cU{k}, [], 'omitnan');   % spatial variance of 1-hr PIV vorticity map
    h1(end+1) = plot(ax1, var_curlFbr, var_curlU, 'o', 'MarkerSize', 10, ...
        'MarkerFaceColor', col(k,:), 'MarkerEdgeColor', 'k');
    leg1(end+1) = sprintf('%s  (\\sigma^2_h = %.3f m^2)', lbl(k), bathyVar(k));
    fprintf('%s: var(curl Fbr) = %.3g s^-4, var(omega_PIV) = %.3g s^-2, %d bins\n', ...
        lbl(k), var_curlFbr, var_curlU, numel(cF{k}));
end
box(ax1,'on');  grid(ax1,'on')
xlabel(ax1, 'var(\nabla\times F_{br})  [s^{-4}]')
ylabel(ax1, 'var(\omega_{PIV})  [s^{-2}]')
title(ax1, 'Variance of 1-hr mean fields: PIV vorticity vs \nabla\times F_{br}')
legend(ax1, h1, leg1, 'Location', 'best', 'Interpreter', 'tex')
colormap(ax1, cmap);  clim(ax1, bvLim);
cb = colorbar(ax1);  cb.Label.String = 'Alongshore bathy variance [m^2]';

%% FIG 2: CORRELATION
figure; ax2 = gca; hold(ax2,'on')
h2 = gobjects(0);  leg2 = strings(0);
for k = find(have)'
    x = cF{k};  y = cU{k};                     % x = 1-hr curl(Fbr) per bin, y = 1-hr PIV vorticity per bin
    scatter(ax2, x, y, 10, col(k,:), 'filled', 'MarkerFaceAlpha', 0.35)
    R  = corrcoef(x, y);                       % correlation coefficient (same as stats section)
    p  = polyfit(x, y, 1);                     % least-squares line
    xf = linspace(min(x), max(x), 50);
    h2(end+1) = plot(ax2, xf, polyval(p, xf), '-', 'Color', col(k,:), 'LineWidth', 2.5);
    leg2(end+1) = sprintf('%s  (\\sigma^2_h = %.3f, r = %.2f)', lbl(k), bathyVar(k), R(1,2));
end
xline(ax2, 0, 'k:');  yline(ax2, 0, 'k:');
box(ax2,'on');  grid(ax2,'on')
xlabel(ax2, '\nabla\times F_{br}  [s^{-2}]')
ylabel(ax2, '\omega_{PIV}  [s^{-1}]')
title(ax2, 'Correlation of 1-hr mean fields: PIV vorticity vs \nabla\times F_{br}')
legend(ax2, h2, leg2, 'Location', 'best', 'Interpreter', 'tex')
colormap(ax2, cmap);  clim(ax2, bvLim);
cb = colorbar(ax2);  cb.Label.String = 'Alongshore bathy variance [m^2]';

%% spatial maps side by side, curl(Fbr) and PIV vorticity

clim_curl = [-0.05 0.05];   % s^-2
clim_vort = [-0.05 0.05];   % s^-1
for k = find(have)'
    figure;
    tl = tiledlayout(1, 2, 'TileSpacing', 'compact');
    title(tl, sprintf('%s  (\\sigma^2_h = %.3f m^2)', lbl(k), bathyVar(k)), 'Interpreter', 'tex', 'FontWeight', 'bold')
    G   = {M{k}.F, M{k}.U};
    cl  = {clim_curl, clim_vort};
    cbl = {'\nabla\times F_{br}  [s^{-2}]', '\omega_{PIV}  [s^{-1}]'};
    ttl = {'\nabla\times F_{br}', 'PIV Surface Vorticity'};
    for j = 1:2
        ax = nexttile;  hold(ax, 'on')
        h = imagesc(ax, M{k}.xc, M{k}.yc, G{j});
        set(h, 'AlphaData', ~isnan(G{j}));
        set(ax, 'YDir', 'normal', 'Color', 'w');
        colormap(ax, cmocean('balance'));  clim(ax, cl{j});
        cb = colorbar(ax);  cb.Label.String = cbl{j};  cb.Label.Interpreter = 'tex';
        add_contours(ax, SC{k}, contour_levels, contours_on_top, M{k}.xc, M{k}.yc, ~isnan(G{j}));   % contours on binned cells only        axis(ax, 'tight');  box(ax, 'on');  grid(ax, 'minor')
        xlabel(ax, 'Cross-shore [m]');  ylabel(ax, 'Alongshore [m]')
        title(ax, ttl{j}, 'Interpreter', 'tex')
    end
end

%% smoothed fields with corr coef

smooth_bins = 1;                                  % bins to reach in each direction (1 -> 3x3, 2 -> 5x5, 3 -> 7x7)
nS = 2*smooth_bins + 1;                           % centered window width in bins
kS = ones(nS);                                    % nS x nS box
smooth_win = nS * P.bin_size;                     % window width [m], used in titles/printout (1 -> 15 m)

Ms  = cell(nR,1);                                 % smoothed maps per run
rS  = nan(nR,1);                                  % Pearson r of smoothed fields
vFs = nan(nR,1);  vUs = nan(nR,1);                % variance of smoothed curl(Fbr) / omega_PIV

fprintf('\nSmoothed with %d m window (%d x %d bins):\n', smooth_win, nS, nS);
for k = find(have)'
    Fr = M{k}.F;  Ur = M{k}.U;                    % unsmoothed 1-hr maps (shared bins only)
    ok = ~isnan(Fr) & ~isnan(Ur);

    % moving average over the window, ignoring empty bins; empty bins stay empty
    F0 = Fr;  F0(~ok) = 0;   U0 = Ur;  U0(~ok) = 0;
    nC = conv2(double(ok), kS, 'same');           % number of filled bins in each window
    Fs = conv2(F0, kS, 'same') ./ nC;             % smoothed curl(Fbr) [s^-2]
    Us = conv2(U0, kS, 'same') ./ nC;             % smoothed PIV vorticity [s^-1]
    Fs(~ok) = NaN;  Us(~ok) = NaN;

    Ms{k} = struct('F', Fs, 'U', Us);
    Rk = corrcoef(Fs(ok), Us(ok));  rS(k) = Rk(1,2);    % Pearson correlation coefficient
    vFs(k) = var(Fs(ok));  vUs(k) = var(Us(ok));        % spatial variance of smoothed maps
    fprintf('%s: r = %.2f | var(curl Fbr) = %.3g s^-4 | var(omega_PIV) = %.3g s^-2\n', ...
        lbl(k), rS(k), vFs(k), vUs(k));
end

% smoothed maps
for k = find(have)'
    figure;
    tl = tiledlayout(1, 2, 'TileSpacing', 'compact');
    title(tl, sprintf('%s  (\\sigma^2_h = %.3f m^2)  |  %d m smoothing  |  r = %.2f', ...
        lbl(k), bathyVar(k), smooth_win, rS(k)), 'Interpreter', 'tex', 'FontWeight', 'bold')
    G   = {Ms{k}.F, Ms{k}.U};
    cl  = {clim_curl, clim_vort};
    cbl = {'\nabla\times F_{br}  [s^{-2}]', '\omega_{PIV}  [s^{-1}]'};
    ttl = {'\nabla\times F_{br} (smoothed)', 'PIV Surface Vorticity (smoothed)'};
    for j = 1:2
        ax = nexttile;  hold(ax, 'on')
        h = imagesc(ax, M{k}.xc, M{k}.yc, G{j});
        set(h, 'AlphaData', ~isnan(G{j}));
        set(ax, 'YDir', 'normal', 'Color', 'w');
        colormap(ax, cmocean('balance'));  clim(ax, cl{j});
        cb = colorbar(ax);  cb.Label.String = cbl{j};  cb.Label.Interpreter = 'tex';
add_contours(ax, SC{k}, contour_levels, contours_on_top, M{k}.xc, M{k}.yc, ~isnan(G{j}));   % contours on binned cells only        axis(ax, 'tight');  box(ax, 'on');  grid(ax, 'minor')
        xlabel(ax, 'Cross-shore [m]');

        xlim([105 180]); ylim([610 1000])

        if j == 1
            ylabel(ax, 'Alongshore [m]')
        else
            ax.YTickLabel = [];
        end
        title(ax, ttl{j}, 'Interpreter', 'tex')
    end
end

%% smoothed var vs. var plot
figure; ax3 = gca; hold(ax3,'on')
h3 = gobjects(0);  leg3 = strings(0);
for k = find(have)'
    h3(end+1) = plot(ax3, vFs(k), vUs(k), 'o', 'MarkerSize', 10, ...
        'MarkerFaceColor', col(k,:), 'MarkerEdgeColor', 'k');
    leg3(end+1) = sprintf('%s  (\\sigma^2_h = %.3f m^2, r = %.2f)', lbl(k), bathyVar(k), rS(k));
end
box(ax3,'on');  grid(ax3,'on')
xlabel(ax3, 'var(\nabla\times F_{br})  [s^{-4}]')
ylabel(ax3, 'var(\omega_{PIV})  [s^{-2}]')
title(ax3, sprintf('Variance of 1-hr fields, %d m smoothing', smooth_win))
legend(ax3, h3, leg3, 'Location', 'best', 'Interpreter', 'tex')
colormap(ax3, cmap);  clim(ax3, bvLim);
cb = colorbar(ax3);  cb.Label.String = 'Alongshore bathy variance [m^2]';

%% local correlation map

% lc_bins      = 2;        % bins in each direction for the local window (3 -> 7x7 bins = 35 m)
% lc_min_pts   = 10;       % min shared bins in the window to compute r
% use_smoothed = false;    % true = use smoothed fields (Ms), false = unsmoothed (M)
% 
% nL = 2*lc_bins + 1;  kL = ones(nL);
% for k = find(have)'
%     if use_smoothed; X = Ms{k}.F; Y = Ms{k}.U; else; X = M{k}.F; Y = M{k}.U; end
%     ok = ~isnan(X) & ~isnan(Y);
%     X0 = X;  X0(~ok) = 0;   Y0 = Y;  Y0(~ok) = 0;
% 
%     % local sums over the window (only shared bins count)
%     n   = conv2(double(ok), kL, 'same');
%     Sx  = conv2(X0,    kL, 'same');   Sy  = conv2(Y0,    kL, 'same');
%     Sxx = conv2(X0.^2, kL, 'same');   Syy = conv2(Y0.^2, kL, 'same');
%     Sxy = conv2(X0.*Y0, kL, 'same');
% 
%     % local Pearson r = cov(x,y) / sqrt(var(x) var(y))
%     cxy = Sxy - Sx.*Sy./n;
%     vx  = Sxx - Sx.^2./n;
%     vy  = Syy - Sy.^2./n;
%     rL  = cxy ./ sqrt(vx .* vy);
%     rL(~ok | n < lc_min_pts | vx <= 0 | vy <= 0) = NaN;
% 
%     % plot
%     figure;
%     ax = gca;  hold(ax, 'on')
%     h = imagesc(ax, M{k}.xc, M{k}.yc, rL);
%     set(h, 'AlphaData', ~isnan(rL));
%     set(ax, 'YDir', 'normal', 'Color', 'w');
%     colormap(ax, cmocean('balance'));  clim(ax, [-1 1]);
%     cb = colorbar(ax);  cb.Label.String = 'local r';
%     add_contours(ax, SC{k}, contour_levels, contours_on_top);
%     axis(ax, 'tight');  box(ax, 'on');  grid(ax, 'minor')
%     xlabel(ax, 'Cross-shore [m]');  ylabel(ax, 'Alongshore [m]')
%     title(ax, sprintf('%s  local r(\\nabla\\times F_{br}, \\omega_{PIV}),  %d x %d bins (%d m)', ...
%         lbl(k), nL, nL, nL*P.bin_size), 'Interpreter', 'tex')
% end

%% CORRELATION CONTRIBUTION MAP - removing edge bins

% z-scores and contributions use only the remaining interior bins, so sum(c)/(N-1) = interior r.

use_smoothed_cc = true;
clim_c    = [-2 2];                               % color limits for contribution
edge_bins = 0;                                    % bins trimmed from the edge (1 -> 3x3 test, 2 -> 5x5 test)

nE = 2*edge_bins + 1;
for k = find(have)'
    if use_smoothed_cc; X = Ms{k}.F; Y = Ms{k}.U; else; X = M{k}.F; Y = M{k}.U; end
    ok    = ~isnan(X) & ~isnan(Y);                                  % all shared bins
    inner = conv2(double(ok), ones(nE), 'same') == nE^2;            % interior bins (full nE x nE neighborhood)

    Rall  = corrcoef(X(ok), Y(ok));               % r using all bins (for comparison)
    N     = nnz(inner);                           % number of interior bins
    pkeep = 100 * N / nnz(ok);                    % % of bins kept

    % z-scores using interior mean and std
    zF = (X - mean(X(inner))) ./ std(X(inner));   % standardized curl(Fbr)
    zU = (Y - mean(Y(inner))) ./ std(Y(inner));   % standardized omega_PIV
    zF(~inner) = NaN;  zU(~inner) = NaN;          % edge bins removed
    C  = zF .* zU;                                % contribution of each interior bin to r

    rin  = sum(C(inner)) / (N - 1);               % interior Pearson r (= corrcoef(X(inner),Y(inner)))
    fpos = sum(C(inner) > 0) / N;                 % fraction of interior bins that raise r

    % how much of r comes from the strongest 10% of interior bins (by |c|)
    cs = sort(C(inner), 'descend', 'ComparisonMethod', 'abs');
    top = ceil(0.1 * N);
    frac_top = sum(cs(1:top)) / sum(cs);

    fprintf('%s: r all = %.2f | r interior = %.2f (%d of %d bins kept, %.0f%%, %d-bin trim)\n', ...
        lbl(k), Rall(1,2), rin, N, nnz(ok), pkeep, edge_bins);
    fprintf('   interior: %.0f%% of bins raise r | top 10%% of bins give %.0f%% of r\n', ...
        100*fpos, 100*frac_top);

    figure;
    tl = tiledlayout(1, 3, 'TileSpacing', 'compact');
        title(tl, sprintf('%s  (r = %.2f all, %.2f interior)', lbl(k), Rall(1,2), rin), ...
        'Interpreter', 'tex', 'FontWeight', 'bold')
    G   = {zF, zU, C};
    ttl = {'z(\nabla\times F_{br})', 'z(\omega_{PIV})', 'contribution  z_F \cdot z_\omega'};
    cbl = {'std devs', 'std devs', 'z_F \cdot z_\omega'};
    cl  = {[-3 3], [-3 3], clim_c};
    for j = 1:3
        ax = nexttile;  hold(ax, 'on')
        h = imagesc(ax, M{k}.xc, M{k}.yc, G{j});  set(h, 'AlphaData', ~isnan(G{j}));
        set(ax, 'YDir', 'normal', 'Color', 'w');
        colormap(ax, cmocean('balance'));  clim(ax, cl{j});
        cb = colorbar(ax);  cb.Label.String = cbl{j};  cb.Label.Interpreter = 'tex';
add_contours(ax, SC{k}, contour_levels, contours_on_top, M{k}.xc, M{k}.yc, ~isnan(G{j}));   % contours on binned cells only        axis(ax, 'tight');  box(ax, 'on');  grid(ax, 'minor')
        xlabel(ax, 'Cross-shore [m]');  ylabel(ax, 'Alongshore [m]')
        % title(ax, ttl{j}, 'Interpreter', 'tex')
                xlim([105 180]); ylim([610 1000])
                title('Contribution to r')

    end
end


%% smoothed fields with corr coef with EDGE BIN REMOVAL***


smooth_bins = 1;                                  % bins to reach in each direction (1 -> 3x3, 2 -> 5x5, 3 -> 7x7)
nS = 2*smooth_bins + 1;                           % centered window width in bins
kS = ones(nS);                                    % nS x nS box
smooth_win = nS * P.bin_size;                     % window width [m], used in titles/printout (1 -> 15 m)

edge_bins    = 2;                                 % filled bins to remove at the onshore border of each row (0 = none)
onshore_side = 'min';                             % 'min' = onshore at small x, 'max' = onshore at large x

Ms  = cell(nR,1);                                 % smoothed maps per run
rS  = nan(nR,1);                                  % Pearson r of smoothed fields
vFs = nan(nR,1);  vUs = nan(nR,1);                % variance of smoothed curl(Fbr) / omega_PIV

fprintf('\nSmoothed with %d m window (%d x %d bins), %d onshore bins removed:\n', ...
    smooth_win, nS, nS, edge_bins);
for k = find(have)'
    Fr = M{k}.F;  Ur = M{k}.U;                    % unsmoothed 1-hr maps (shared bins only)
    ok = ~isnan(Fr) & ~isnan(Ur);

    % moving average over the window, ignoring empty bins; empty bins stay empty
    F0 = Fr;  F0(~ok) = 0;   U0 = Ur;  U0(~ok) = 0;
    nC = conv2(double(ok), kS, 'same');           % number of filled bins in each window
    Fs = conv2(F0, kS, 'same') ./ nC;             % smoothed curl(Fbr) [s^-2]
    Us = conv2(U0, kS, 'same') ./ nC;             % smoothed PIV vorticity [s^-1]

    % remove onshore border bins: in each alongshore row (rows = y), drop the
    % edge_bins filled bins closest to shore
    keep = ok;
    if edge_bins > 0
        for i = 1:size(ok,1)
            c = find(ok(i,:));                    % filled columns (x) in this row
            if isempty(c); continue; end
            nd = min(edge_bins, numel(c));
            if strcmp(onshore_side, 'min')
                keep(i, c(1:nd)) = false;         % smallest x
            else
                keep(i, c(end-nd+1:end)) = false; % largest x
            end
        end
    end

    Fs(~keep) = NaN;  Us(~keep) = NaN;

    Ms{k} = struct('F', Fs, 'U', Us);
    Rk = corrcoef(Fs(keep), Us(keep));  rS(k) = Rk(1,2);    % Pearson correlation coefficient
    vFs(k) = var(Fs(keep));  vUs(k) = var(Us(keep));        % spatial variance of smoothed maps
    fprintf('%s: r = %.2f | var(curl Fbr) = %.3g s^-4 | var(omega_PIV) = %.3g s^-2 | %d of %d bins kept\n', ...
        lbl(k), rS(k), vFs(k), vUs(k), nnz(keep), nnz(ok));
end

% smoothed maps
for k = find(have)'
    figure;
    tl = tiledlayout(1, 2, 'TileSpacing', 'compact');
    title(tl, sprintf('%s  (\\sigma^2_h = %.3f m^2)  |  %d m smoothing  |  r = %.2f', ...
        lbl(k), bathyVar(k), smooth_win, rS(k)), 'Interpreter', 'tex', 'FontWeight', 'bold')
    G   = {Ms{k}.F, Ms{k}.U};
    cl  = {clim_curl, clim_vort};
    cbl = {'\nabla\times F_{br}  [s^{-2}]', '\omega_{PIV}  [s^{-1}]'};
    ttl = {'\nabla\times F_{br} (smoothed)', 'PIV Surface Vorticity (smoothed)'};
    for j = 1:2
        ax = nexttile;  hold(ax, 'on')
        h = imagesc(ax, M{k}.xc, M{k}.yc, G{j});
        set(h, 'AlphaData', ~isnan(G{j}));
        set(ax, 'YDir', 'normal', 'Color', 'w');
        colormap(ax, cmocean('balance'));  clim(ax, cl{j});
        cb = colorbar(ax);  cb.Label.String = cbl{j};  cb.Label.Interpreter = 'tex';
add_contours(ax, SC{k}, contour_levels, contours_on_top, M{k}.xc, M{k}.yc, ~isnan(G{j}));   % contours on binned cells only        axis(ax, 'tight');  box(ax, 'on');  grid(ax, 'minor')
        xlabel(ax, 'Cross-shore [m]');

        xlim([105 180]); ylim([610 1000])

        if j == 1
            ylabel(ax, 'Alongshore [m]')
        else
            ax.YTickLabel = [];
        end
        title(ax, ttl{j}, 'Interpreter', 'tex')
    end
end


%% 3-PANEL: PIV vorticity | curl(Fbr) | contribution to r  (smoothed, onshore-trimmed fields)

clim_c = [-2 2];                                  % color limits for contribution
for k = find(have)'
    X = Ms{k}.F;  Y = Ms{k}.U;                    % smoothed curl(Fbr) [s^-2], omega_PIV [s^-1]
    ok = ~isnan(X) & ~isnan(Y);                   % bins used (onshore edge already removed)
    N  = nnz(ok);

    % contribution of each bin to r
    zF = (X - mean(X(ok))) ./ std(X(ok));         % standardized curl(Fbr)
    zU = (Y - mean(Y(ok))) ./ std(Y(ok));         % standardized omega_PIV
    C  = zF .* zU;  C(~ok) = NaN;
    r  = sum(C(ok)) / (N - 1);                    % Pearson r (same as corrcoef)

    figure;
    tl = tiledlayout(1, 3, 'TileSpacing', 'compact');
    title(tl, sprintf('%s  (\\sigma^2_h = %.3f m^2)  |  %d m smoothing  |  r = %.2f', ...
        lbl(k), bathyVar(k), smooth_win, r), 'Interpreter', 'tex', 'FontWeight', 'bold')

    G   = {Y, X, C};
    cl  = {clim_vort, clim_curl, clim_c};
    ttl = {'PIV Surface Vorticity', '\nabla\times F_{br}', 'Contribution to r'};
    cbl = {'\omega_{PIV}  [s^{-1}]', '\nabla\times F_{br}  [s^{-2}]', 'Contribution to r'};
    for j = 1:3
        ax = nexttile;  hold(ax, 'on')
        h = imagesc(ax, M{k}.xc, M{k}.yc, G{j});
        set(h, 'AlphaData', ~isnan(G{j}));
        set(ax, 'YDir', 'normal', 'Color', 'w');
        colormap(ax, cmocean('balance'));  clim(ax, cl{j});
        cb = colorbar(ax);  cb.Label.String = cbl{j};  cb.Label.Interpreter = 'tex';
add_contours(ax, SC{k}, contour_levels, contours_on_top, M{k}.xc, M{k}.yc, ~isnan(G{j}));   % contours on binned cells only        box(ax, 'on');  grid(ax, 'minor')
        xlim(ax, [105 180]);  ylim(ax, [610 1000])
        xlabel(ax, 'Cross-shore [m]');
        if j == 1
            ylabel(ax, 'Alongshore [m]')
        else
            ax.YTickLabel = [];
        end
        title(ax, ttl{j}, 'Interpreter', 'tex')
    end
end

%% ===================== LOCAL FUNCTIONS =====================

function C = load_survey_contours(surveyFile, xc, yc, dx)
% survey depth (m, positive down) gridded for contouring, clipped to the map area
C = [];
if ~exist(surveyFile, 'file'); warning('No survey file: %s', surveyFile); return; end
[~, nm] = fileparts(surveyFile);
data = readmatrix(surveyFile, 'FileType', 'text', 'NumHeaderLines', 0);
if startsWith(nm, 'RODDebbie')
    x = data(:,1);  y = data(:,2);  z = data(:,3);
elseif startsWith(nm, 'FRF_')
    x = data(:,8);  y = data(:,9);  z = data(:,10);
else
    warning('Unknown survey format: %s', nm); return
end
ok = ~isnan(x) & ~isnan(y) & ~isnan(z);
x = x(ok);  y = y(ok);  z = z(ok);
xq = (min(xc) - dx) : dx : (max(xc) + dx);
yq = (min(yc) - dx) : dx : (max(yc) + dx);
[Xq, Yq] = meshgrid(xq, yq);
C = struct('x', xq, 'y', yq, 'Z', -griddata(x, y, z, Xq, Yq, 'linear'), 'name', nm);
fprintf('  survey: %s\n', nm);
end

function add_contours(ax, C, levels, on_top, xc, yc, mask)
% black survey depth contours with labels
% optional: xc, yc, mask -> only draw contours over bins where mask is true
if isempty(C); return; end
x = C.x;  y = C.y;  Z = C.Z;
if nargin >= 7 && ~isempty(mask)
    [XC, YC] = meshgrid(xc, yc);
    Z = interp2(C.x, C.y, C.Z, XC, YC, 'linear', NaN);   % survey depth at bin centers
    Z(~mask) = NaN;                                       % blank bins with no data
    x = xc;  y = yc;
end
[Cm, hc] = contour(ax, x, y, Z, levels, 'k', 'LineWidth', 0.6);
clabel(Cm, hc, 'FontSize', 7, 'LabelSpacing', 300);
if ~on_top; uistack(hc, 'bottom'); end
end

function [curlF, vort, M] = curl_vort_run(runDate, hourStr, camera, P)
curlF = [];  vort = [];  M = [];
year_str = runDate(1:4);
switch year_str
    case '2013'; pivPrefix = 'ROD2013';
    case '2021'; pivPrefix = 'DUNEX2021';
    case '2022'; pivPrefix = 'BIASEX2022';
end
yr = str2double(runDate(1:4)); mo = str2double(runDate(5:6));
dy = str2double(runDate(7:8)); hr = str2double(hourStr(1:2));
windowStart = datetime(yr,mo,dy,hr,0,0);  windowEnd = windowStart + hours(1);

pivFile = fullfile(P.pivDir, sprintf('%s_PIV_%s_%s.mat', pivPrefix, runDate, hourStr));
if ~exist(pivFile,'file'); warning('No PIV file, skipping: %s', pivFile); return; end

matDir = fullfile(P.dataRoot, 'mat_data');
L = dir(fullfile(matDir, [camera '_' runDate '_' hourStr '*.mat']));
if isempty(L); L = dir(fullfile(matDir, 'local_runs', [camera '_' runDate '_' hourStr '*.mat'])); end
if isempty(L); warning('No mat file for %s %s, skipping.', runDate, hourStr); return; end
if numel(L) > 1; [~,i] = max([L.datenum]); L = L(i); end
fprintf('Loading %s\n', L.name);
S = load(fullfile(L.folder, L.name), 'all_celerity_total', 'all_celerity_time_total', ...
    'all_crest_width_pts_total', 'all_crest_width_time_total');
all_celerity = S.all_celerity_total;  t_video = S.all_celerity_time_total;

[FX, FY, U3, V3, t_piv] = load_piv(load(pivFile), P.piv_u_sign, windowStart);

% 5x5 m grid
x_edges = min(all_celerity(:,1)) : P.bin_size : max(all_celerity(:,1)) + P.bin_size;
y_edges = min(all_celerity(:,2)) : P.bin_size : max(all_celerity(:,2)) + P.bin_size;

% PIV-corrected celerity points
x_pts = all_celerity(:,1);  y_pts = all_celerity(:,2);
[~, ~, c_pts] = apply_piv_correction(FX, FY, U3, V3, t_piv, all_celerity, t_video, P.piv_bin);
sm = c_pts > P.c_speed_min & c_pts < P.c_speed_max;
x_pts = x_pts(sm); y_pts = y_pts(sm); c_pts = c_pts(sm);  frame_ID = t_video(sm);

% match crest widths
cw_all = S.all_crest_width_pts_total;  cwt_all = S.all_crest_width_time_total;
[uw,~,g_w] = unique(posixtime(cwt_all));
w_by_frame = accumarray(g_w, (1:numel(g_w))', [numel(uw) 1], @(v){v}, {[]});
key2col = containers.Map(uw, 1:numel(uw));
[up,~,g_p] = unique(posixtime(frame_ID));
p_by_frame = accumarray(g_p, (1:numel(g_p))', [numel(up) 1], @(v){v}, {[]});
crest_w = nan(size(x_pts));
for f = 1:numel(up)
    pi_ = p_by_frame{f};
    if isempty(pi_) || ~isKey(key2col, up(f)); continue; end
    wi = w_by_frame{key2col(up(f))};
    if isempty(wi); continue; end
    cand = cw_all(wi,3);
    [nn, dmin] = knnsearch(cw_all(wi,1:2), [x_pts(pi_) y_pts(pi_)]);
    m = dmin <= P.max_match_dist & cand(nn) > 0;
    crest_w(pi_(m)) = cand(nn(m));
end
hw = ~isnan(crest_w);
x_pts = x_pts(hw); y_pts = y_pts(hw); c_pts = c_pts(hw);
frame_ID = frame_ID(hw);  crest_w = crest_w(hw);

% buoy mean period
buoyFile = fullfile(P.dataRoot, 'data', 'buoy_data', sprintf('%s_buoyHsDuck.txt', year_str));
T = readtable(buoyFile, detectImportOptions(buoyFile, 'NumHeaderLines', 2));
T.Properties.VariableNames = {'YY','MM','DD','hh','mm','WDIR','WSPD','GST','WVHT','DPD','APD','MWD','PRES','ATMP','WTMP','DEWP','VIS','TIDE'};
bt = datetime(T.YY, T.MM, T.DD, T.hh, T.mm, 0);
APD = T.APD;  APD(APD >= 99) = NaN;
T_mean = mean(APD(dateshift(bt,'start','day') == datetime(yr,mo,dy) & hour(bt) == hr), 'omitnan');

% Fbr magnitude at each celerity point (Duncan 1981)
g = P.g;
h_pts = c_pts.^2 ./ g;
ats = 0.11*crest_w.^2*tan(P.theta_r)*sec(P.theta_r);
Fbr = nan(size(c_pts));
vF = c_pts > 0 & h_pts > P.h_min;
Fbr(vF) = 0.9*(g./(c_pts(vF).*h_pts(vF).*T_mean)) .* ats(vF);

% along-crest curl(Fbr) = dFbr/ds along each traced crest
[up,~,g_p] = unique(posixtime(frame_ID));
p_by_frame = accumarray(g_p, (1:numel(g_p))', [numel(up) 1], @(v){v}, {[]});
curl_x = []; curl_y = []; curl_val = [];
for f = 1:numel(up)
    pi_ = p_by_frame{f};
    if isempty(pi_) || ~isKey(key2col, up(f)); continue; end
    wi = w_by_frame{key2col(up(f))};
    if numel(wi) < 2; continue; end
    wx = cw_all(wi,1);  wy = cw_all(wi,2);
    pi_ = pi_(~isnan(Fbr(pi_)));
    if isempty(pi_); continue; end
    fx = x_pts(pi_); fy = y_pts(pi_); fF = Fbr(pi_);
    [cid_w, s_w] = trace_crest_paths(wx, wy, P.max_crest_link_dist);
    [nn, dmin] = knnsearch([wx wy], [fx fy]);
    keep = dmin <= P.max_match_dist;
    if ~any(keep); continue; end
    fx = fx(keep); fy = fy(keep); fF = fF(keep);
    cid_f = cid_w(nn(keep));  s_f = s_w(nn(keep));
    for id = unique(cid_f)'
        cm = find(cid_f == id);
        [~,o] = sort(s_f(cm));  cm = cm(o);
        cxs = fx(cm); cys = fy(cm); cFv = fF(cm);
        if numel(cxs) >= 2
            d0 = [cxs(1)-cxs(2), cys(1)-cys(2)];  d1 = [cxs(end)-cxs(end-1), cys(end)-cys(end-1)];
        else
            d0 = [0 -1]; d1 = [0 1];
        end
        d0 = d0/max(norm(d0),eps);  d1 = d1/max(norm(d1),eps);
        xp = [cxs(1)+P.crest_pad_dist*d0(1); cxs; cxs(end)+P.crest_pad_dist*d1(1)];
        yp = [cys(1)+P.crest_pad_dist*d0(2); cys; cys(end)+P.crest_pad_dist*d1(2)];
        Fp = [0; cFv; 0];
        ds = hypot(diff(xp), diff(yp));
        cs = diff(Fp) ./ ds;  cs(ds < P.min_curl_dist) = NaN;
        curl_x = [curl_x; (xp(1:end-1)+xp(2:end))/2];
        curl_y = [curl_y; (yp(1:end-1)+yp(2:end))/2];
        curl_val = [curl_val; cs];
    end
end
Fbr_curl_grid = bin_grid(curl_x, curl_y, curl_val, @mean, x_edges, y_edges, P.min_curl);   % 1-hr CURL(Fbr) on 5x5 m grid [s^-2]

% PIV vorticity: curl of each frame (dv/dx - du/dy), hour mean, binned
U_o = P.piv_curl_u_sign * (P.piv_u_sign * U3);
xvec = FX(1,:);  yvec = FY(:,1);

if isempty(t_piv); fi = 1:size(U3,3); else; fi = find(t_piv >= windowStart & t_piv < windowEnd); end     % estimate vort -> avg
cs3 = nan(size(FX,1), size(FX,2), numel(fi));
for ii = 1:numel(fi)
    [dvdx,~] = gradient(V3(:,:,fi(ii)), xvec, yvec);
    [~,dudy] = gradient(U_o(:,:,fi(ii)), xvec, yvec);
    cs3(:,:,ii) = dvdx - dudy;
end
vort_grid = bin_grid(FX(:), FY(:), reshape(mean(cs3,3,'omitnan'),[],1), @mean, x_edges, y_edges, 1);  % 1-hr PIV VORTICITY on 5x5 m grid [s^-1]

% keep only bins that have both
isvalid = ~isnan(Fbr_curl_grid) & ~isnan(vort_grid);
curlF = Fbr_curl_grid(isvalid);  vort = vort_grid(isvalid);

% 2-D maps on the shared bins (for plotting)
Fmap = Fbr_curl_grid;  Fmap(~isvalid) = NaN;   % 1-hr curl(Fbr) map [s^-2]
Umap = vort_grid;      Umap(~isvalid) = NaN;   % 1-hr PIV vorticity map [s^-1]
M = struct('xc', x_edges(1:end-1) + P.bin_size/2, 'yc', y_edges(1:end-1) + P.bin_size/2, ...
           'F', Fmap, 'U', Umap);
fprintf('  %s %s: %d common bins\n', runDate, hourStr, nnz(isvalid));
end

function [G, N] = bin_grid(x, y, v, fcn, x_edges, y_edges, minN)
nx = numel(x_edges)-1;  ny = numel(y_edges)-1;
x = x(:); y = y(:); v = v(:);
xi = discretize(x, x_edges);  yi = discretize(y, y_edges);
ok = ~isnan(xi) & ~isnan(yi) & ~isnan(v);
subs = [yi(ok) xi(ok)];
G = accumarray(subs, v(ok), [ny nx], fcn, NaN);
N = accumarray(subs, 1, [ny nx]);
G(N < minN) = NaN;
end

function [FX, FY, U3, V3, t_piv] = load_piv(P, piv_u_sign, windowStart)
if ~isfield(P,'u') && all(isfield(P, {'cX','cY','X0','Y0'}))
    P.FRFx = P.cX';  P.FRFy = P.cY';
    P.u = permute(P.X0, [2 1 3]);  P.v = permute(P.Y0, [2 1 3]);
end
FX = P.FRFx;  FY = P.FRFy;  U3 = piv_u_sign * P.u;  V3 = P.v;
if FX(1,1) == FX(1,2); FX = FX'; FY = FY'; U3 = permute(U3,[2 1 3]); V3 = permute(V3,[2 1 3]); end
if FX(1,2) < FX(1,1);  FX = fliplr(FX); FY = fliplr(FY); U3 = flip(U3,2); V3 = flip(V3,2); end
if FY(2,1) < FY(1,1);  FX = flipud(FX); FY = flipud(FY); U3 = flip(U3,1); V3 = flip(V3,1); end
if isfield(P,'t') && numel(P.t) == size(U3,3)
    t_piv = P.t(:);
    if ~isdatetime(t_piv); t_piv = datetime(t_piv, 'ConvertFrom', 'datenum'); end
    if ~isempty(t_piv.TimeZone); t_piv.TimeZone = ''; end
else
    t_piv = NaT(0,1);
end
end

function [cx_adj, cy_adj, c_adj] = apply_piv_correction(FX, FY, U3, V3, t_piv, all_celerity, t_video, piv_bin)
if isempty(t_piv)
    U3 = mean(U3,3,'omitnan');  V3 = mean(V3,3,'omitnan');
    edges_t = [min(t_video) max(t_video)+seconds(1)];  pivBinIdx = 1;
else
    pad = minutes(10);
    pm = t_piv >= (min(t_video)-pad) & t_piv <= (max(t_video)+pad);
    t_piv = t_piv(pm);  U3 = U3(:,:,pm);  V3 = V3(:,:,pm);
    edges_t = t_piv(1):piv_bin:t_piv(end)+piv_bin;
    [~,~,pivBinIdx] = histcounts(t_piv, edges_t);
end
[~,~,videoBinIdx] = histcounts(t_video, edges_t);
c_obs = all_celerity(:,5);
cxh = all_celerity(:,3)./c_obs;  cyh = all_celerity(:,4)./c_obs;
cx_adj = nan(size(c_obs)); cy_adj = cx_adj; c_adj = cx_adj;
for b = 1:numel(edges_t)-1
    ib = pivBinIdx == b;  pts = videoBinIdx == b;
    if ~any(ib) || ~any(pts); continue; end
    ub = mean(U3(:,:,ib),3,'omitnan');  vb = mean(V3(:,:,ib),3,'omitnan');
    u_at = interp2(FX, FY, ub, all_celerity(pts,1), all_celerity(pts,2), 'linear', NaN);
    v_at = interp2(FX, FY, vb, all_celerity(pts,1), all_celerity(pts,2), 'linear', NaN);
    c_adj(pts)  = c_obs(pts) - (u_at.*cxh(pts) + v_at.*cyh(pts));
    cx_adj(pts) = c_adj(pts).*cxh(pts);  cy_adj(pts) = c_adj(pts).*cyh(pts);
end
end

function [crestID, s] = trace_crest_paths(x, y, max_link_dist)
n = numel(x);  crestID = nan(n,1);  s = nan(n,1);  visited = false(n,1);  curID = 0;
while ~all(visited)
    curID = curID + 1;
    seed = find(~visited,1,'first');  chain = seed;  visited(seed) = true;
    for dir_sign = [1 -1]
        cur = seed;  run_dir = [];
        while true
            cand = find(~visited);
            if isempty(cand); break; end
            [dmin,k] = min(hypot(x(cand)-x(cur), y(cand)-y(cur)));
            if dmin > max_link_dist; break; end
            nxt = cand(k);
            step = [x(nxt)-x(cur), y(nxt)-y(cur)] / max(dmin,eps);
            if ~isempty(run_dir) && dot(step,run_dir) < 0; break; end
            run_dir = step;
            if dir_sign == 1; chain = [chain; nxt]; else; chain = [nxt; chain]; end
            visited(nxt) = true;  cur = nxt;
        end
    end
    if y(chain(1)) > y(chain(end)); chain = flipud(chain); end
    crestID(chain) = curID;
    s(chain) = [0; cumsum(hypot(diff(x(chain)), diff(y(chain))))];
end
end