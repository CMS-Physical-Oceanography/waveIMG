
% CREST LAG ANIMATION  Estimates the pressure-to-video time lag for every sensor, then animates one sensor:
%   left   = rectified video frame + tracked crest points + sensors
%   middle = CNN breaking probability for the same frame + the same crest points + sensors
%   right  = that sensor's pressure, with or without its lag correction, plus a "now" line
%
% Lag (pressure clock - video clock), per sensor:
%   - bore crossing times: each crest seen within dxWin of the sensor gets a straight-line fit x(t);
%     the crossing time is where that fit reaches the sensor
%   - pressure is high-passed (Tcut) and differentiated spectrally; dEta/dt peaks on the bore face.
%     Both are FFT-interpolated to 20 Hz, so lags resolve to 0.05 s
%   - C(tau) = mean normalized dEta/dt at (crossing time + tau); lag = argmax of C inside +/- maxLag
%   - 95% CI from bootstrapping the bores; p-value from bore times randomly shifted by >= 10 s
%   - wide check over +/- wideLag flags sensors whose best match lies outside +/- maxLag
% Frames and probability maps are recomputed from the mp4 for the animation window only (the saved
% .mat doesn't keep them); crest points come from the saved run.

%% USER INPUT
year_str = '2013';
runDate  = '20131001';        % yyyymmdd
hourStr  = '1100';            % hhmm
camera   = 'rod13';           % prefix of the saved .mat ('rod13', 'NorthTower21', ...)
camID    = 'rod13';           % camera ID for define_camera_parameters_new ('rod13', 'top21', 'bot18', ...)
videoDir = '/Users/prezleystrait/Library/CloudStorage/OneDrive-UNC-Wilmington/RIPS_local/waveIMG_cpy/waveIMG-main/waveIMG-main/data/1001/1100';
% videoDir is local, b/c local runs stored frames and CNN prob...

sensorID  = 23;               % sensor to animate
applyLag  = false;             % true = shift the pressure by this sensor's lag; false = raw pressure clock
lagManual = [];               % s, force a lag for the animation ([] = use the estimated one)

tStart    = 60;               % s after the top of the hour (video clock)
tDur      = 100;               % s to animate (stays inside one mp4 file)
zoomHalf  = 50;               % m, cross-shore half-width of the map view around the sensor ([] = whole grid)
zoomHalfY = 150;              % m, alongshore half-height of the map view ([] = same as zoomHalf)
saveVideo = false;            % true = write an mp4 to tempdir
playSpeed = 1;                % on-screen speed when not saving (1 = real time)

Tcut     = 30;                % s, high-pass cutoff ([] = none, only the mean removed)
maxLag   = 3;                 % s, lag search range (+/-)
wideLag  = 15;                % s, diagnostic range (+/-)
dLag     = 0.05;              % s, lag step
dy       = 2;                 % m, alongshore half-width around each sensor
dxWin    = 8;                 % m, cross-shore half-window for each crest's trajectory fit
minPts   = 4;                 % min crest points in one crest's fit
minBores = 10;                % min bores for a sensor to get a lag
nBoot    = 1000;              % bootstrap resamples
nNull    = 300;               % random-shift resamples for the p-value

%% paths
addpath(genpath('/Users/prezleystrait/git/waveIMG/mfiles'));
addpath(genpath('/Users/prezleystrait/git/waveIMG/crest_tracking_prez'));
dataRoot   = '/Users/prezleystrait/Library/CloudStorage/OneDrive-UNC-Wilmington/rips_onedrive/NSF_Eddies';
matDir     = fullfile(dataRoot, 'mat_data');
insituRoot = '/Users/prezleystrait/Library/CloudStorage/OneDrive-UNC-Wilmington/RIPS_local/waveIMG_cpy/waveIMG-main/waveIMG-main/data/SURF-AI field data';
unetFile   = '/Users/prezleystrait/git/waveIMG/mat_data/imgUnet_v0.mat';
rng(1);

t0 = datetime(runDate, 'InputFormat', 'yyyyMMdd') + hours(str2double(hourStr(1:2)));   % top of hour

%% saved crest points (processed run on the shared drive)
L = dir(fullfile(matDir, sprintf('%s_%s_%s*.mat', camera, runDate, hourStr)));
if isempty(L); error('No saved run %s_%s_%s*.mat in %s', camera, runDate, hourStr, matDir); end
[~, iNew] = max([L.datenum]);  L = L(iNew);
S  = load(fullfile(L.folder, L.name), 'all_celerity_total', 'all_celerity_time_total');
xC = S.all_celerity_total(:,1);  yC = S.all_celerity_total(:,2);  cx = S.all_celerity_total(:,3);
tC = seconds(S.all_celerity_time_total - t0);                       % video clock, s after top of hour
enhance = contains(L.name, '_enh');
fprintf('Crest points from %s (enhanced = %d)\n', fullfile(L.folder, L.name), enhance);

%% sensor locations
SL  = dir(fullfile(insituRoot, year_str, 'Sensor locations', '*.xyz'));
if isempty(SL); error('No .xyz sensor file in %s', fullfile(insituRoot, year_str, 'Sensor locations')); end
tok = regexp(fileread(fullfile(SL(1).folder, SL(1).name)), '^\s*(\d+)\s+([\d.]+)\s+([\d.]+)', 'tokens', 'lineanchors');
loc = str2double(vertcat(tok{:}));                                  % [ID x y]
if ~any(loc(:,1) == sensorID); error('Sensor %d is not in %s', sensorID, SL(1).name); end

%% every sensor: high-passed pressure, face steepness, bore crossing times, lag
presName = [runDate(5:8) hourStr(1:2) '00'];
tau = (-wideLag:dLag:wideLag)';   inW = abs(tau) <= maxLag + 1e-9;   tw = tau(inW);
up  = 10;                                                           % 2 Hz -> 20 Hz
R   = struct([]);

for s = 1:size(loc,1) % loop thru all pres sensors
    P = dir(fullfile(insituRoot, year_str, 'In situ time series', '**', sprintf('%s.p%02d', presName, loc(s,1))));
    if isempty(P); continue; end
    fid = fopen(fullfile(P(1).folder, P(1).name), 'r');  p = fread(fid, 'float32');  fclose(fid);
    if isempty(p); warning('p%02d: file read as empty (OneDrive online-only?), skipped', loc(s,1)); continue; end
    p = p(1:min(end, 7200));  p = p(1:2*floor(numel(p)/2));         % drop zero padding, even length
    n = numel(p);  tEnd = (n-1)/2;

    % high pass filter
    F  = fft((p - mean(p)) / 100);                                  % m
    fq = (0:n-1)' * 2 / n;   fq(fq > 1) = fq(fq > 1) - 2;           % signed frequency [Hz]
    if ~isempty(Tcut); F(abs(fq) < 1/Tcut) = 0; end                 % high-pass only
    eta   = real(ifft(F));
    tU    = (0:up*n-1)' / (2*up);                                   % 20 Hz time axis

    % calc rate of change of water lvl
    z     = interpft(real(ifft(1i*2*pi*fq .* F)), up*n);   z = z / std(z);   % normalized dEta/dt

    % bore crossing times (video clock)
    in = abs(yC - loc(s,3)) < dy & abs(xC - loc(s,2)) < dxWin;
    tB = [];
    if nnz(in) >= minPts
        xi = xC(in);  ti = tC(in);
        [ta, o] = sort(ti + (xi - loc(s,2)) / median(cx(in)));      % rough arrival, only to separate crests
        xi = xi(o);  ti = ti(o);
        g  = cumsum([1; diff(ta) > 1.5]);
        for j = 1:g(end)
            k = g == j;
            if nnz(k) < minPts || range(ti(k)) < 0.3; continue; end
            b  = polyfit(ti(k), xi(k), 1);                          % x = b(1)*t + b(2)
            if b(1) > -0.3; continue; end                           % must move onshore
            tx = (loc(s,2) - b(2)) / b(1);                          % time the crest reaches the sensor
            if tx < min(ti(k)) - 1 || tx > max(ti(k)) + 1; continue; end
            tB(end+1,1) = tx;                                       %#ok<SAGROW>
        end
    end

    r = struct('id', loc(s,1));  r.x = loc(s,2);  r.y = loc(s,3);  r.tP = (0:n-1)'/2;  r.eta = eta;
    r.tB = tB;  r.lag = NaN;  r.ci = [NaN NaN];  r.p = NaN;  r.lagWide = NaN;  r.peakRatio = NaN;  r.C = [];
    tBs = tB(tB > wideLag & tB < tEnd - wideLag);                   % bores whose lag window fits in the record
    if numel(tBs) >= minBores
        Z = interp1(tU, z, tBs + tau');   nb = size(Z, 1);
        r.C = mean(Z, 1);
        [pk, i] = max(r.C(inW));   r.lag = tw(i);
        [pkW, i] = max(r.C);       r.lagWide = tau(i);   r.peakRatio = pkW / pk;
        bs = zeros(nBoot, 1);
        for b = 1:nBoot
            [~, j] = max(mean(Z(randi(nb, nb, 1), inW), 1));  bs(b) = tw(j);
        end
        r.ci = prctile(bs, [2.5 97.5]);
        pkN = zeros(nNull, 1);
        for b = 1:nNull
            tS = wideLag + mod(tBs - wideLag + 10 + rand*(tEnd - 2*wideLag - 20), tEnd - 2*wideLag);
            pkN(b) = max(mean(interp1(tU, z, tS + tw'), 1));
        end
        r.p = (1 + sum(pkN >= pk)) / (1 + nNull);
    end
    if isempty(R); R = r; else; R(end+1) = r; end                  
    clear r
end
if isempty(R); error('No pressure files could be read for %s', presName); end

fprintf('\nLag = pressure clock - video clock.  Searched +/-%g s (wide check +/-%g s)\n', maxLag, wideLag);
fprintf('%-6s %7s %7s %6s %8s %17s %7s   %s\n', 'sensor', 'x', 'y', 'bores', 'lag [s]', '95% CI', 'p', 'best over the wide range');
for s = 1:numel(R)
    if isnan(R(s).lag)
        fprintf('p%02d    %7.1f %7.1f %6d   (too few bores)\n', R(s).id, R(s).x, R(s).y, numel(R(s).tB));  continue
    end
    flag = '';
    if abs(R(s).lag) >= maxLag - dLag; flag = '  <-- at the edge of the search range'; end
    if abs(R(s).lagWide) > maxLag && R(s).peakRatio > 1.25; flag = '  <-- best match is OUTSIDE the search range'; end
    fprintf('p%02d    %7.1f %7.1f %6d %+8.2f  [%+5.2f, %+5.2f] %7.3f   %+6.2f s%s\n', R(s).id, R(s).x, R(s).y, ...
        numel(R(s).tB), R(s).lag, R(s).ci, R(s).p, R(s).lagWide, flag);
end
fprintf('Trust a lag when p < 0.05 and its CI is narrow (< ~1 s).\n');

%% lag used in the animation
o = R([R.id] == sensorID);
if isempty(o); error('No pressure file for p%02d', sensorID); end
if ~applyLag
    lagUse = 0;
elseif ~isempty(lagManual)
    lagUse = lagManual;
elseif isnan(o.lag)
    lagUse = 0;  warning('p%02d has no lag estimate; animating without one.', sensorID);
else
    lagUse = o.lag;
end
fprintf('\nAnimating p%02d with lag %+.2f s applied to the pressure\n', sensorID, lagUse);
tPv = o.tP - lagUse;                                                % pressure times on the video clock

%% camera geometry (same rectification as MAIN_FLOW_RECENT)
[info, icp, beta0] = define_camera_parameters_new(camID);
X = info.X_min:info.X_res:info.X_max;   Y = info.Y_min:info.Y_res:info.Y_max;
[xx, yy] = meshgrid(X, Y);
[U, V]   = meshgrid(0:icp.NU-1, 0:icp.NV-1);
[Uint, Vint] = getUVfromXYZ(xx, yy, zeros(size(xx)), icp, beta0);
rectify = @(fr) interp2(U, V, double(rgb2gray(fr)), Uint, Vint, 'linear', nan);

%% the mp4 that contains tStart (filename yyyymmdd_hhmmss = its start)
VL = dir(fullfile(videoDir, '*.mp4'));  VL = VL(~startsWith({VL.name}, '.'));
if isempty(VL); error('No mp4 files in %s', videoDir); end
vtok = regexp({VL.name}, '(\d{8})_(\d{4,6})', 'tokens', 'once');
vStart = nan(numel(VL), 1);
for i = 1:numel(VL)
    ts = vtok{i}{2};  if numel(ts) == 4; ts = [ts '00']; end
    vStart(i) = seconds(datetime(vtok{i}{1}, 'InputFormat', 'yyyyMMdd') + hours(str2double(ts(1:2))) ...
        + minutes(str2double(ts(3:4))) + seconds(str2double(ts(5:6))) - t0);
end
iv = find(vStart <= tStart, 1, 'last');
if isempty(iv); error('No video in %s starts before t = %g s', videoDir, tStart); end
vid = VideoReader(fullfile(VL(iv).folder, VL(iv).name));
fprintf('Video %s (starts %.0f s after top of hour)\n', VL(iv).name, vStart(iv));
dt = 1 / vid.FrameRate;

if enhance                                                          % MAIN_FLOW sets the threshold on frame 1 of each file
    vid.CurrentTime = 0;  r1 = rectify(readFrame(vid));
    foam_th = water_foam_threshold(r1(~isnan(r1)), 0);
end

%% read the window: rectify + CNN probability per 3-frame stack (time = middle frame, as in MAIN_FLOW)
UN  = load(unetFile);  net = UN.imgUnet;
t1  = tStart - vStart(iv);
t2  = min(t1 + tDur, vid.Duration - dt);
vid.CurrentTime = max(t1 - 2*dt, 0);
nMax = ceil((t2 - vid.CurrentTime) / dt) + 3;
FR = zeros([size(xx) nMax], 'uint8');  PR = zeros([size(xx) nMax], 'single');  tF = nan(nMax, 1);
win = cell(1,3);  wt = nan(1,3);  nF = 0;  f = 0;
fprintf('Running the CNN on %.0f s of video ... ', t2 - t1);
while hasFrame(vid) && vid.CurrentTime <= t2 + dt
    tc = vid.CurrentTime;  rf = rectify(readFrame(vid));  f = f + 1;
    if enhance; rf = 255 ./ (1 + exp(-3*pi/2 * (rf - foam_th) / (255 - foam_th))); end
    win = [win(2:3) {rf}];  wt = [wt(2:3) tc];
    if f < 3 || wt(2) < t1; continue; end
    lbl = activations(net, cat(3, win{:}), 'f1trans');
    nF = nF + 1;
    FR(:,:,nF) = uint8(win{2});  PR(:,:,nF) = lbl(:,:,3);  tF(nF) = vStart(iv) + wt(2);
end
FR = FR(:,:,1:nF);  PR = PR(:,:,1:nF);  tF = tF(1:nF);
fprintf('%d frames\n', nF);

%% figure
fig = figure;
tl  = tiledlayout(fig, 1, 4, 'TileSpacing', 'compact', 'Padding', 'compact');
if isempty(zoomHalf)
    xl = [X(1) X(end)];  yl = [Y(1) Y(end)];
else
    if isempty(zoomHalfY); zoomHalfY = zoomHalf; end
    xl = o.x + [-1 1]*zoomHalf;  yl = o.y + [-1 1]*zoomHalfY;
end

axF = nexttile(tl, 1);  hF = imagesc(axF, X, Y, FR(:,:,1));  colormap(axF, gray);  clim(axF, [0 255]);
axQ = nexttile(tl, 2);  hQ = imagesc(axQ, X, Y, PR(:,:,1));  colormap(axQ, parula); clim(axQ, [0 1]);
cb = colorbar(axQ);  cb.Label.String = 'P(breaking)';
for a = [axF axQ]
    hold(a, 'on');  set(a, 'YDir', 'normal');  axis(a, 'image');  xlim(a, xl);  ylim(a, yl)
    plot(a, loc(:,2), loc(:,3), 'wo', 'MarkerFaceColor', [.5 .5 .5], 'MarkerSize', 5);
    text(a, loc(:,2) + 1.5, loc(:,3), compose('p%02d', loc(:,1)), 'Color', 'w', 'FontSize', 8, 'Clipping', 'on');
    plot(a, o.x, o.y, 'p', 'MarkerSize', 15, 'MarkerEdgeColor', 'k', 'MarkerFaceColor', 'y');
    xlabel(a, 'Cross-shore [m]');
end
ylabel(axF, 'Alongshore [m]')
hC(1) = plot(axF, nan, nan, 'r.', 'MarkerSize', 10);
hC(2) = plot(axQ, nan, nan, 'r.', 'MarkerSize', 10);
title(axQ, 'CNN probability + crest pts', 'FontWeight', 'normal')

axP = nexttile(tl, 3, [1 2]);  hold(axP, 'on')
plot(axP, tPv, o.eta, 'Color', [.85 .85 .85])                       % whole record (light) ...
hE  = plot(axP, nan, nan, 'k', 'LineWidth', 1);                     % ... drawn in black up to "now"
hB  = plot(axP, nan, nan, '-', 'Color', [1 .5 .5]);                 % bore crossings so far
ylP = [min(o.eta) max(o.eta)] * 1.1;
hN  = xline(axP, tF(1), 'b', 'LineWidth', 1.5);
ylim(axP, ylP);  grid(axP, 'on');  box(axP, 'on')
ylabel(axP, '\eta [m]')
if lagUse == 0
    xlabel(axP, 's after top of hour (raw pressure clock, no lag)');
else
    xlabel(axP, sprintf('s after top of hour (video clock; pressure shifted by lag %+.2f s)', lagUse));
end
title(axP, sprintf('p%02d   blue = now, red = tracked bore crosses sensor', sensorID), 'FontWeight', 'normal')

if saveVideo
    vw = VideoWriter(fullfile(tempdir, sprintf('crestLag_%s_%s_%s_p%02d_lag%+.2f.mp4', camera, runDate, hourStr, sensorID, lagUse)), 'MPEG-4');
    vw.FrameRate = round(1/dt);  open(vw);
end

%% animate
for k = 1:nF
    if ~ishandle(fig); break; end
    hF.CData = FR(:,:,k);  hQ.CData = PR(:,:,k);
    m = abs(tC - tF(k)) < dt/2;                                     % crest pts stamped with this frame's time
    set(hC, 'XData', xC(m), 'YData', yC(m));
    hN.Value = tF(k);
    kk = tPv <= tF(k);   set(hE, 'XData', tPv(kk), 'YData', o.eta(kk));
    pb = o.tB(o.tB <= tF(k) & o.tB >= tF(k) - 20);
    set(hB, 'XData', reshape([pb pb nan(size(pb))]', [], 1), 'YData', reshape(repmat([ylP nan], numel(pb), 1)', [], 1));
    xlim(axP, tF(k) + [-20 20]);
    title(axF, sprintf('Frame  %s  (t = %.2f s)', string(t0 + seconds(tF(k)), 'HH:mm:ss.SS'), tF(k)), 'FontWeight', 'normal')
    if saveVideo
        writeVideo(vw, getframe(fig));
    else
        pause(dt / playSpeed);
    end
end
if saveVideo; close(vw); fprintf('Saved %s\n', fullfile(vw.Path, vw.Filename)); end