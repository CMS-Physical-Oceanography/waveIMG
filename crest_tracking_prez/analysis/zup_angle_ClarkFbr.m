% zero up-crossing roller angles + Clark et al. (2012) bore breaking force
%
%  - zup waves from pressure (as zup_roller_angle_v3.m)
%  - roller angle: theta = atand( (dEta/dt)_20-80 / c_bin )
%  - breaker index: gamma = H / h,  h = c_bin^2/g - tide
%  - breaking waves (gamma > gammaMin): d1 = p(trough)+zSensor, d2 = p(crest)+zSensor
%      Clark (A7):  Dj  = g*cj*h/4 * (d2-d1)^3/(d1*d2)        [m^4/s^3] (per crest length, per rho)
%      per area  :  D   = rho_w * Dj / (c*T)                  [W/m^2]   (spread over L = c*T)
%      Eq. (6)   :  Fbr = 3/2 * D/(rho_w*h*c)
%                       = 3*g*(d2-d1)^3 / (8*d1*d2*c*T)       [m/s^2]   (cj = c = c_bin)

%% USER INPUT
dateTag  = '1001';    % MMDD
hourStr  = '1100';    % HHMM
year_str = '2013';

bin_size  = 5;        % m
min_c_pts = 5;
fs        = 2;        % [Hz]
tMax      = 3600;     % [s]
g         = 9.81;     % [m/s^2]
rho_w     = 1025;     % [kg/m^3] only used for force per unit area (rho_w*h*Fbr)
zSensor   = 0.45;     % [m] sensor height above bed
gammaMin  = 0.35;     % breaking threshold, gamma = H/h

wp.minPeriod          = 3;
wp.minWaveHeight      = 0.035;
wp.minTroughCrestTime = 1;
wp.maxTroughCrestTime = 15;
wp.detrendSec         = 30;

xlimMap = [90 210];  ylimMap = [600 1000];

dateLabel     = sprintf('%s/%s', dateTag(1:2), dateTag(3:4));
dateTimeLabel = sprintf('%s, %s', dateLabel, hourStr);

baseDir = '/Users/prezleystrait/Library/CloudStorage/OneDrive-UNC-Wilmington/RIPS_local/waveIMG_cpy/waveIMG-main/waveIMG-main';
videoOutputFile = fullfile(baseDir, 'mat_data', sprintf('%s_%s.mat', dateTag, hourStr));
sensorFile      = fullfile(baseDir, 'data', 'sensor_data', 'RODSEX_sensors_locs.xyz');
pressDir        = fullfile(baseDir, 'data', 'SURF-AI field data', year_str, 'In situ time series', dateTag);
tideFile        = fullfile(baseDir, 'data', 'tide_duck', 'duck_waterLvls2013.csv');

%% 0) tide
Ttide = readtable(tideFile, 'TextType', 'string');
tideTime   = datetime(Ttide.Date, 'InputFormat', 'yyyy/MM/dd') + duration(Ttide.Time_LST_LDT_, 'InputFormat', 'hh:mm');
waterLevel = Ttide.Verified_m_;
yr = str2double(year_str); mo = str2double(dateTag(1:2)); dy = str2double(dateTag(3:4)); hr = str2double(hourStr(1:2));
windowStart = datetime(yr, mo, dy, hr, 0, 0);
inWindow = tideTime >= windowStart & tideTime < windowStart + hours(1);
if ~any(inWindow), error('No tide data found for %s %s.', dateTag, hourStr); end
tide = mean(waterLevel(inWindow), 'omitnan');
fprintf('Mean tide level for %s: %.3f m\n', dateTimeLabel, tide);

%% 1) celerity grid + tide-corrected celerity depth
S = load(videoOutputFile);
all_celerity = S.all_celerity_total;    % x, y, cx, cy, |c|

x_edges = min(all_celerity(:,1)) : bin_size : max(all_celerity(:,1)) + bin_size;
y_edges = min(all_celerity(:,2)) : bin_size : max(all_celerity(:,2)) + bin_size;
x_centers = x_edges(1:end-1) + bin_size/2;
y_centers = y_edges(1:end-1) + bin_size/2;
n_xbins = numel(x_centers);  n_ybins = numel(y_centers);
xi = discretize(all_celerity(:,1), x_edges);
yi = discretize(all_celerity(:,2), y_edges);

vel_grid = nan(n_ybins, n_xbins);
for r = 1:n_ybins
    for c = 1:n_xbins
        mask = xi == c & yi == r;
        if sum(mask) >= min_c_pts
            vel_grid(r,c) = mean(all_celerity(mask,5));
        end
    end
end
depth_grid = vel_grid.^2 ./ g - tide;

%% 2) sensors + pressure files
fid = fopen(sensorFile,'r');  sensorData = [];
while ~feof(fid)
    vals = sscanf(fgetl(fid),'%f');
    if numel(vals) == 4, sensorData(end+1,:) = vals(:)'; end %#ok<AGROW>
end
fclose(fid);
sensorID = sensorData(:,1);  sensorX = sensorData(:,2);  sensorY = sensorData(:,3);
nS = numel(sensorID);

pfileList = cell(nS,1);  sHasFile = false(nS,1);
for s = 1:nS
    pf = fullfile(pressDir, sprintf('%s%s.p%d', dateTag, hourStr, sensorID(s)));
    if ~isfile(pf), pf = fullfile(pressDir, sprintf('%s%s.p%02d', dateTag, hourStr, sensorID(s))); end
    if isfile(pf), pfileList{s} = pf; sHasFile(s) = true; end
end
fprintf('%d of %d sensors have pressure data for %s\n', sum(sHasFile), nS, dateTimeLabel);

%% 3) per sensor: roller angle + gamma (all waves), Fbr (breaking waves)
sCbin = nan(nS,1);  sDepth = nan(nS,1);  sPdepth = nan(nS,1);
sUsed = false(nS,1);  sNall = zeros(nS,1);  sNbrk = zeros(nS,1);
sAngAll = cell(nS,1);  sGamAll = cell(nS,1);
sD1 = cell(nS,1);  sD2 = cell(nS,1);  sDj = cell(nS,1);  sFbr = cell(nS,1);
sFbrMean = nan(nS,1);
Fbr_pool = cell(n_ybins, n_xbins);

for s = 1:nS
    ci = discretize(sensorX(s), x_edges);  ri = discretize(sensorY(s), y_edges);
    if isnan(ci) || isnan(ri), fprintf('Sensor %d: outside grid -- skipped\n', sensorID(s)); continue; end
    sCbin(s)  = vel_grid(ri,ci);
    sDepth(s) = depth_grid(ri,ci);
    if isnan(sCbin(s)) || sDepth(s) <= 0
        fprintf('Sensor %d: no valid celerity depth in bin -- skipped\n', sensorID(s)); continue
    end
    if ~sHasFile(s), fprintf('Sensor %d: no pressure file -- skipped\n', sensorID(s)); continue; end

    fidp = fopen(pfileList{s},'r');  p = fread(fidp,'float32');  fclose(fidp);
    p = p(:) / 100;                                   % pressure head above sensor [m]
    p = p(((0:numel(p)-1)'/fs) <= tMax);
    sPdepth(s) = mean(p) + zSensor;                   % mean pressure-derived total depth
    eta = p - mean(p);

    [ws, wH, wT, iTr, iCr] = extractWaves(eta, fs, wp);
    if isempty(ws), continue; end
    sNall(s) = numel(ws);
    sUsed(s) = true;

    gam = wH ./ sDepth(s);
    sAngAll{s} = atand(ws ./ sCbin(s));
    sGamAll{s} = gam;

    % --- breaking waves ---
    isBrk = gam > gammaMin;
    sNbrk(s) = sum(isBrk);
    if ~any(isBrk), continue; end

    d1 = p(iTr(isBrk)) + zSensor;                     % depth under trough [m]
    d2 = p(iCr(isBrk)) + zSensor;                     % depth under crest  [m]
    T  = wT(isBrk);                                   % zup period of each wave [s]
    c  = sCbin(s);   h = sDepth(s);                   % cj = c = bin celerity

    Dj  = g*c*h/4 .* (d2-d1).^3 ./ (d1.*d2);          % Clark (A7)          [m^4/s^3]
    Fbr = 1.5 .* (Dj ./ (c.*T)) ./ (h*c);             % Eq. (6), D = rho*Dj/(cT) [m/s^2]
                                                      % = 3g(d2-d1)^3/(8 d1 d2 c T)
    sD1{s} = d1;  sD2{s} = d2;  sDj{s} = Dj;  sFbr{s} = Fbr;
    sFbrMean(s) = mean(Fbr);
    Fbr_pool{ri,ci} = [Fbr_pool{ri,ci}; Fbr];
end

%% 4) summary table
fprintf('\nBreaking waves: gamma = H/h > %.2f\n', gammaMin);
fprintf('%-7s %-7s %-7s %-7s %-8s %-8s %-6s %-7s %-8s %-8s %-11s %-11s\n', ...
    'Sensor','X','Y','c_bin','h_c[m]','h_p[m]','nAll','nBrk','d1[m]','d2[m]','Fbr[m/s2]','rhohF[N/m2]');
for s = find(sUsed)'
    fprintf('%-7d %-7.1f %-7.1f %-7.2f %-8.2f %-8.2f %-6d %-7d %-8.2f %-8.2f %-11.4f %-11.2f\n', ...
        sensorID(s), sensorX(s), sensorY(s), sCbin(s), sDepth(s), sPdepth(s), sNall(s), sNbrk(s), ...
        mean(sD1{s}), mean(sD2{s}), sFbrMean(s), rho_w*sDepth(s)*sFbrMean(s));
end

%% 5) roller angle vs H/h
allAng = [];  allGam = [];  allX = [];
for s = find(sUsed)'
    allAng = [allAng; sAngAll{s}];                                 %#ok<AGROW>
    allGam = [allGam; sGamAll{s}];                                 %#ok<AGROW>
    allX   = [allX;   repmat(sensorX(s), numel(sAngAll{s}), 1)];   %#ok<AGROW>
end
brk = allGam > gammaMin;

figure; hold on
scatter(allGam(~brk), allAng(~brk), 12, [0.7 0.7 0.7], 'filled', 'MarkerFaceAlpha', 0.5);
scatter(allGam(brk),  allAng(brk),  18, allX(brk), 'filled', 'MarkerFaceAlpha', 0.7);
xline(gammaMin, 'k--', sprintf('\\gamma = %.2f', gammaMin), 'LabelVerticalAlignment','top');
colormap(gca, flipud(winter));  cb = colorbar;  cb.Label.String = 'Sensor cross-shore position [m]';
xlabel('H/h [-]');  ylabel('Roller angle \theta [deg]');
title(sprintf('Roller angle vs H/h - %s  (%d waves, %d breaking)', dateTimeLabel, numel(allGam), sum(brk)))
legend({'non-breaking','breaking'}, 'Location','northwest');
grid on; box on;  ylim([0 20])

%% 5b) roller angle vs H/h -- linear regression
gamBinW = 0.05;      % [-] H/h bin width for the bin means
minPts  = 5;         % min waves per bin to plot a mean

allAng = [];  allGam = [];
for s = find(sUsed)'
    allAng = [allAng; sAngAll{s}];   %#ok<AGROW>
    allGam = [allGam; sGamAll{s}];   %#ok<AGROW>
end
ok = isfinite(allAng) & isfinite(allGam);
allAng = allAng(ok);  allGam = allGam(ok);

% bin means
gEdges = 0 : gamBinW : ceil(max(allGam)/gamBinW)*gamBinW;
gCent  = gEdges(1:end-1) + gamBinW/2;
gi     = discretize(allGam, gEdges);
angMean = nan(size(gCent));  nBin = zeros(size(gCent));
for b = 1:numel(gCent)
    m = gi == b;  nBin(b) = sum(m);
    if nBin(b) >= minPts, angMean(b) = mean(allAng(m)); end
end

% linear regression (all individual waves)
pf   = polyfit(allGam, allAng, 1);
gFit = linspace(min(allGam), max(allGam), 100);
R2   = 1 - sum((allAng - polyval(pf, allGam)).^2) / sum((allAng - mean(allAng)).^2);

figure; hold on
scatter(allGam, allAng, 12, [0.6 0.6 0.6], 'filled', 'MarkerFaceAlpha', 0.35, 'MarkerEdgeColor', 'none');
plot(gFit, polyval(pf, gFit), 'b-', 'LineWidth', 2);
plot(gCent, angMean, 'ko', 'MarkerFaceColor', 'k', 'MarkerSize', 7);
% xline(gammaMin, 'k:', sprintf('\\gamma = %.2f', gammaMin), 'LabelVerticalAlignment','bottom', FontWeight='bold');
text(0.03, 0.95, sprintf('\\theta = %.2f(H/h) + %.2f,  R^2 = %.2f', pf(1), pf(2), R2), ...
    'Units','normalized', 'FontSize', 10, 'Color', 'b', 'VerticalAlignment','top', FontWeight='bold');
xlabel('H/h');  ylabel('Roller angle \theta [deg]');
title(sprintf('Roller angle vs H/h - %s  (%d waves)', dateTimeLabel, numel(allGam)))
grid on; box on;  ylim([0 20])

%% 5c) roller angle vs H and vs h -- faded scatter, bin means, linear regression
HBinW  = 0.05;      % [m] H bin width
hBinW  = 0.10;      % [m] h bin width
minPts = 5;         % min waves per bin to plot a mean

allAng = [];  allH = [];  allh = [];
for s = find(sUsed)'
    allAng = [allAng; sAngAll{s}];                                %#ok<AGROW>
    allH   = [allH;   sGamAll{s} * sDepth(s)];                    %#ok<AGROW>  % H = gamma*h
    allh   = [allh;   repmat(sDepth(s), numel(sAngAll{s}), 1)];   %#ok<AGROW>
end

xVars  = {allH, allh};
binWs  = [HBinW, hBinW];
xLabs  = {'Wave height H [m]', 'Water depth h [m]'};
pTitle = {'\theta vs H', '\theta vs h'};

figure('Position', [100 100 1100 420]);
tiledlayout(1,2,'TileSpacing','compact');
for k = 1:2
    xv = xVars{k};
    ok = isfinite(xv) & isfinite(allAng);
    xv = xv(ok);  yv = allAng(ok);

    % bin means
    edges = floor(min(xv)/binWs(k))*binWs(k) : binWs(k) : ceil(max(xv)/binWs(k))*binWs(k);
    if numel(edges) < 2, edges = [min(xv) max(xv)+binWs(k)]; end
    cent  = edges(1:end-1) + binWs(k)/2;
    bi    = discretize(xv, edges);
    yMean = nan(size(cent));
    for b = 1:numel(cent)
        m = bi == b;
        if sum(m) >= minPts, yMean(b) = mean(yv(m)); end
    end

    % linear regression on all waves
    pf  = polyfit(xv, yv, 1);
    xf  = linspace(min(xv), max(xv), 100);
    R2  = 1 - sum((yv - polyval(pf, xv)).^2) / sum((yv - mean(yv)).^2);

    nexttile; hold on
    scatter(xv, yv, 12, [0.6 0.6 0.6], 'filled', 'MarkerFaceAlpha', 0.15, 'MarkerEdgeColor', 'none');
    plot(xf, polyval(pf, xf), 'r-', 'LineWidth', 2);
    plot(cent, yMean, 'ko', 'MarkerFaceColor', 'k', 'MarkerSize', 7);
    text(0.03, 0.95, sprintf('\\theta = %.2f x + %.2f,  R^2 = %.2f', pf(1), pf(2), R2), ...
        'Units','normalized', 'FontSize', 10, 'Color', 'r', 'VerticalAlignment','top');
    xlabel(xLabs{k});  ylabel('Roller angle \theta [deg]');
    title(sprintf('%s  (%d waves)', pTitle{k}, numel(xv)));
    grid on; box on;  ylim([0 20])
end
sgtitle(sprintf('Roller angle vs wave height and depth - %s', dateTimeLabel))

%% 6) binned mean breaking force map
Fbr_grid = nan(n_ybins, n_xbins);
for r = 1:n_ybins
    for c = 1:n_xbins
        if ~isempty(Fbr_pool{r,c}), Fbr_grid(r,c) = mean(Fbr_pool{r,c}); end
    end
end

nC = 256;  cmap = turbo(nC);
cl = [0 max(Fbr_grid(:), [], 'omitnan')];
if isempty(cl) || ~isfinite(cl(2)) || cl(2) == 0, cl = [0 1]; end

vf = ~isnan(Fbr_grid);  vc = ~isnan(vel_grid);
idx = round(1 + (min(max(Fbr_grid,cl(1)),cl(2)) - cl(1)) / diff(cl) * (nC-1));
rgb = ones(n_ybins, n_xbins, 3);
for k = 1:3
    L = rgb(:,:,k);  L(vc) = 0.85;  L(vf) = cmap(idx(vf), k);  rgb(:,:,k) = L;
end

figure; hold on
image(x_centers, y_centers, rgb);  set(gca,'YDir','normal')
colormap(gca, cmap);  caxis(cl);
cb = colorbar;  cb.Label.String = 'Mean F_{br} [m/s^2]';
plot(sensorX(sHasFile), sensorY(sHasFile), 'k^', 'MarkerSize', 6);
for s = find(~isnan(sFbrMean))'
    text(sensorX(s)+2, sensorY(s), sprintf('%d: %.3f (n=%d)', sensorID(s), sFbrMean(s), sNbrk(s)), ...
        'FontSize', 8, 'Color', 'k');
end
xlabel('Cross-shore [m]');  ylabel('Alongshore [m]')
title(sprintf('Mean breaking force (Clark et al. 2012), \\gamma > %.2f - %s', gammaMin, dateTimeLabel))
grid minor; box on;  xlim(xlimMap);  ylim(ylimMap);

%% local function -- zup detection, 20-80% front slope, period, trough/crest indices
function [waveSlope, waveH, waveT, iTr, iCr] = extractWaves(eta, fs, wp)
    eta = eta(:);
    t = (0:numel(eta)-1)'/fs;
    enew = eta - mean(eta);
    if wp.detrendSec > 0, enew = enew - movmean(enew, round(wp.detrendSec*fs)); end

    upc = find(enew(1:end-1) < 0 & enew(2:end) > 0) + 1;
    [waveSlope, waveH, waveT, iTr, iCr] = deal([]);

    for k = 2:numel(upc)-1
        Tper = t(upc(k+1)) - t(upc(k));
        if Tper < wp.minPeriod, continue; end
        seg = upc(k):upc(k+1);
        H   = max(enew(seg)) - min(enew(seg));

        [~, im] = min(enew(upc(k-1):upc(k)));    itr = upc(k-1) + im - 1;
        [~, ix] = max(enew(upc(k):upc(k+1)-1));  icr = upc(k) + ix - 1;

        dt = t(icr) - t(itr);  dEta = enew(icr) - enew(itr);
        if dt < wp.minTroughCrestTime || dt > wp.maxTroughCrestTime || dEta < wp.minWaveHeight, continue; end

        e = enew(itr:icr);  tv = t(itr:icr);
        lo = enew(itr) + 0.2*dEta;  hi = enew(itr) + 0.8*dEta;
        k80 = find(e >= hi, 1, 'first');
        k20 = find(e(1:k80) <= lo, 1, 'last');
        if isempty(k20) || isempty(k80) || k80 < 2, continue; end
        t20 = interp1(e(k20:k20+1), tv(k20:k20+1), lo);
        t80 = interp1(e(k80-1:k80), tv(k80-1:k80), hi);

        waveSlope(end+1,1) = (hi - lo) / (t80 - t20); %#ok<AGROW>
        waveH(end+1,1)     = H;                       %#ok<AGROW>
        waveT(end+1,1)     = Tper;                    %#ok<AGROW>
        iTr(end+1,1)       = itr;                     %#ok<AGROW>
        iCr(end+1,1)       = icr;                     %#ok<AGROW>
    end
end