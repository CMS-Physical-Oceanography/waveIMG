
% CREST FRAME / PROBABILITY / PRESSURE  Three synced animated panels for one sensor, with NO lag correction:
%   left   = rectified video frame + saved tracked crest points + sensors
%   middle = CNN breaking probability for the same frame + the same crest points + sensors
%   right  = the sensor's pressure record on its own clock (top of hour = 0), with a "now" line
% Frames and probability maps are recomputed from the mp4 only for the chosen window (the saved .mat
% doesn't keep them); crest points come from the saved run, so their timestamps are checked against the video.

%% USER INPUT
year_str = '2013';
runDate  = '20131001';        % yyyymmdd
hourStr  = '1100';            % hhmm
camera   = 'rod13';           % prefix of the saved .mat ('rod13', 'NorthTower21', ...)
camID    = 'rod13';           % camera ID for define_camera_parameters_new ('rod13', 'top21', 'bot18', ...)
videoDir = '/Users/prezleystrait/Library/CloudStorage/OneDrive-UNC-Wilmington/RIPS_local/waveIMG_cpy/waveIMG-main/waveIMG-main/data/1001/1100';

sensorID = 23;                % sensor to follow
tStart   = 10;                % s after the top of the hour (video filename clock)
tDur     = 100;                % s to animate (stays inside one mp4 file)
zoomHalf = 50;                % m, half-size of the map view around the sensor ([] = whole grid)
Tcut     = 30;                % s, high-pass cutoff for the pressure ([] = raw, only the mean removed)
stampBox = []; % [row1 row2 col1 col2] of the camera's burned-in clock in the raw frame ([] = none)
saveVideo = false;            % true = write an mp4 (into tempdir)
playSpeed = 1;                % on-screen speed when not saving (1 = real time)

%% paths
addpath(genpath('/Users/prezleystrait/git/waveIMG/mfiles'));
addpath(genpath('/Users/prezleystrait/git/waveIMG/crest_tracking_prez'));
matDir     = '/Users/prezleystrait/Library/CloudStorage/OneDrive-UNC-Wilmington/rips_onedrive/NSF_Eddies/mat_data';
insituRoot = '/Users/prezleystrait/Library/CloudStorage/OneDrive-UNC-Wilmington/RIPS_local/waveIMG_cpy/waveIMG-main/waveIMG-main/data/SURF-AI field data';
unetFile   = '/Users/prezleystrait/git/waveIMG/mat_data/imgUnet_v0.mat';

t0 = datetime(runDate, 'InputFormat', 'yyyyMMdd') + hours(str2double(hourStr(1:2)));   % top of hour

%% saved crest points (only the two variables needed)
L = dir(fullfile(matDir, sprintf('%s_%s_%s*.mat', camera, runDate, hourStr)));
if isempty(L); error('No saved run %s_%s_%s*.mat in %s', camera, runDate, hourStr, matDir); end
[~, iNew] = max([L.datenum]);  L = L(iNew);
S  = load(fullfile(L.folder, L.name), 'all_celerity_total', 'all_celerity_time_total');
xC = S.all_celerity_total(:,1);  yC = S.all_celerity_total(:,2);
tC = seconds(S.all_celerity_time_total - t0);                       % s after top of hour (same clock as MAIN_FLOW)
enhance = contains(L.name, '_enh');                                 % enhanced run -> enhance frames the same way
fprintf('Crest points from %s (enhanced = %d)\n', L.name, enhance);

%% sensors + pressure (no lag)
SL  = dir(fullfile(insituRoot, year_str, 'Sensor locations', '*.xyz'));
tok = regexp(fileread(fullfile(SL(1).folder, SL(1).name)), '^\s*(\d+)\s+([\d.]+)\s+([\d.]+)', 'tokens', 'lineanchors');
loc = str2double(vertcat(tok{:}));                                  % [ID x y]
iS  = find(loc(:,1) == sensorID);
if isempty(iS); error('Sensor %d is not in %s', sensorID, SL(1).name); end

P = dir(fullfile(insituRoot, year_str, 'In situ time series', '**', sprintf('%s%s00.p%02d', runDate(5:8), hourStr(1:2), sensorID)));
if isempty(P); error('No pressure file for p%02d', sensorID); end
fid = fopen(fullfile(P(1).folder, P(1).name), 'r');  p = fread(fid, 'float32');  fclose(fid);
if isempty(p); error('p%02d file read as empty: is it downloaded locally (OneDrive online-only)?', sensorID); end
p  = p(1:min(end, 7200));
tP = (0:numel(p)-1)' / 2;                                           % s after top of hour, 2 Hz
eta = (p - mean(p)) / 100;                                          % m
if ~isempty(Tcut)
    F = fft(eta);  f = (0:numel(p)-1)' * 2 / numel(p);  f = min(f, 2 - f);
    F(f < 1/Tcut) = 0;  eta = real(ifft(F));
end

%% camera geometry (same rectification as MAIN_FLOW_RECENT)
[info, icp, beta0] = define_camera_parameters_new(camID);
X = info.X_min:info.X_res:info.X_max;   Y = info.Y_min:info.Y_res:info.Y_max;
[xx, yy] = meshgrid(X, Y);
[U, V]   = meshgrid(0:icp.NU-1, 0:icp.NV-1);
[Uint, Vint] = getUVfromXYZ(xx, yy, zeros(size(xx)), icp, beta0);
rectify = @(fr) interp2(U, V, double(rgb2gray(fr)), Uint, Vint, 'linear', nan);

%% the mp4 that contains tStart (filename yyyymmdd_hhmmss = its start)
VL = dir(fullfile(videoDir, '*.mp4'));  VL = VL(~startsWith({VL.name}, '.'));
tok = regexp({VL.name}, '(\d{8})_(\d{4,6})', 'tokens', 'once');
vStart = nan(numel(VL), 1);
for i = 1:numel(VL)
    ts = tok{i}{2};  if numel(ts) == 4; ts = [ts '00']; end
    vStart(i) = seconds(datetime(tok{i}{1}, 'InputFormat', 'yyyyMMdd') + hours(str2double(ts(1:2))) ...
        + minutes(str2double(ts(3:4))) + seconds(str2double(ts(5:6))) - t0);
end
iv = find(vStart <= tStart, 1, 'last');
if isempty(iv); error('No video in %s starts before t = %g s', videoDir, tStart); end
vid = VideoReader(fullfile(VL(iv).folder, VL(iv).name));
fprintf('Video %s (starts %.0f s after top of hour)\n', VL(iv).name, vStart(iv));
dt = 1 / vid.FrameRate;

if enhance                                                           % MAIN_FLOW sets the threshold on frame 1 of each file
    vid.CurrentTime = 0;  r1 = rectify(readFrame(vid));
    foam_th = water_foam_threshold(r1(~isnan(r1)), 0);
end

%% read the window: rectify, CNN probability for each 3-frame stack (time = middle frame, as in MAIN_FLOW)
UN  = load(unetFile);  net = UN.imgUnet;
t1  = tStart - vStart(iv);                                          % s into this file
t2  = min(t1 + tDur, vid.Duration - dt);
vid.CurrentTime = max(t1 - 2*dt, 0);
nMax = ceil((t2 - vid.CurrentTime) / dt) + 3;
FR = zeros([size(xx) nMax], 'uint8');  PR = zeros([size(xx) nMax], 'single');
tF = nan(nMax, 1);  ST = {};
win = cell(1,3);  wt = nan(1,3);  wst = cell(1,3);  n = 0;  f = 0;
fprintf('Running the CNN on %.0f s of video ... ', t2 - t1);
while hasFrame(vid) && vid.CurrentTime <= t2 + dt
    tc  = vid.CurrentTime;  raw = readFrame(vid);  f = f + 1;
    r   = rectify(raw);
    if enhance; r = 255 ./ (1 + exp(-3*pi/2 * (r - foam_th) / (255 - foam_th))); end
    win = [win(2:3) {r}];  wt = [wt(2:3) tc];
    if ~isempty(stampBox); wst = [wst(2:3) {raw(stampBox(1):stampBox(2), stampBox(3):stampBox(4), :)}]; end
    if f < 3 || wt(2) < t1; continue; end
    lbl = activations(net, cat(3, win{:}), 'f1trans');
    n = n + 1;
    FR(:,:,n) = uint8(win{2});   PR(:,:,n) = lbl(:,:,3);
    tF(n) = vStart(iv) + wt(2);                                     % s after top of hour (filename + CurrentTime)
    if ~isempty(stampBox); ST{n} = wst{2}; end                     
end
FR = FR(:,:,1:n);  PR = PR(:,:,1:n);  tF = tF(1:n);
fprintf('%d frames\n', n);

%% bore passages at the sensor from the saved crest points (zero lag), as in pressure_crest_sync
dyS = 2;  dxS = 5;  minGap = 2;  minPts = 5;
in = abs(yC - loc(iS,3)) < dyS & abs(xC - loc(iS,2)) < dxS;
tB = [];
if nnz(in) >= minPts
    cx = S.all_celerity_total(:,3);
    ta = sort(tC(in) + (xC(in) - loc(iS,2)) / median(cx(in)));
    g  = cumsum([1; diff(ta) > minGap]);
    tB = accumarray(g, ta, [], @median);  tB = tB(accumarray(g, 1) >= minPts);
end

%% figure
fig = figure('Name', 'Frame / probability / pressure', 'Color', 'w', 'Position', [40 60 1700 820]);
tl  = tiledlayout(fig, 6, 4, 'TileSpacing', 'compact', 'Padding', 'compact');
if isempty(zoomHalf)
    xl = [X(1) X(end)];  yl = [Y(1) Y(end)];
else
    xl = loc(iS,2) + [-1 1]*zoomHalf;  yl = loc(iS,3) + [-1 1]*zoomHalf;
end

axF = nexttile(tl, 1, [5 1]);  hF = imagesc(axF, X, Y, FR(:,:,1));  colormap(axF, gray);  clim(axF, [0 255]);
axQ = nexttile(tl, 2, [5 1]);  hQ = imagesc(axQ, X, Y, PR(:,:,1));  colormap(axQ, parula); clim(axQ, [0 1]);
cb = colorbar(axQ);  cb.Label.String = 'P(breaking)';
hC = gobjects(1,2);
for a = [axF axQ]
    hold(a, 'on');  set(a, 'YDir', 'normal');  axis(a, 'image');  xlim(a, xl);  ylim(a, yl)
    plot(a, loc(:,2), loc(:,3), 'wo', 'MarkerFaceColor', [.5 .5 .5], 'MarkerSize', 5);
    text(a, loc(:,2) + 1.5, loc(:,3), compose('p%02d', loc(:,1)), 'Color', 'w', 'FontSize', 8, 'Clipping', 'on');
    plot(a, loc(iS,2), loc(iS,3), 'p', 'MarkerSize', 15, 'MarkerEdgeColor', 'k', 'MarkerFaceColor', 'y');
    xlabel(a, 'Cross-shore [m]');
end
ylabel(axF, 'Alongshore [m]')
hC(1) = plot(axF, nan, nan, 'r.', 'MarkerSize', 10);
hC(2) = plot(axQ, nan, nan, 'r.', 'MarkerSize', 10);
title(axQ, 'CNN probability + crest pts', 'FontWeight', 'normal')

axS = nexttile(tl, 21);  axis(axS, 'off');                          % camera's own clock, straight from the frame
if ~isempty(stampBox); hS = image(axS, ST{1});  axis(axS, 'image', 'off'); end

axP = nexttile(tl, 3, [6 2]);  hold(axP, 'on')
plot(axP, tP, eta, 'Color', [.85 .85 .85])                          % whole record (light) ...
hE  = plot(axP, nan, nan, 'k', 'LineWidth', 1);                     % ... drawn in black up to "now"
hB  = plot(axP, nan, nan, '-', 'Color', [1 .5 .5]);                 % tracked bore passages so far (zero lag)
ylP = [min(eta) max(eta)] * 1.1;
hN  = xline(axP, tF(1), 'b', 'LineWidth', 1.5);
ylim(axP, ylP);  grid(axP, 'on');  box(axP, 'on')
xlabel(axP, 's after top of hour (pressure clock, no lag)');  ylabel(axP, '\eta [m]')
title(axP, sprintf('p%02d   blue = now (video time), red = tracked bore reaches sensor', sensorID), 'FontWeight', 'normal')

if saveVideo
    vw = VideoWriter(fullfile(tempdir, sprintf('framePress_%s_%s_%s_p%02d.mp4', camera, runDate, hourStr, sensorID)), 'MPEG-4');
    vw.FrameRate = round(1/dt);  open(vw);
end

% animate
for k = 1:n
    if ~ishandle(fig); break; end
    hF.CData = FR(:,:,k);  hQ.CData = PR(:,:,k);
    m = abs(tC - tF(k)) < dt/2;                                     % saved crest pts stamped with this frame's time
    set(hC, 'XData', xC(m), 'YData', yC(m));
    hN.Value = tF(k);
    kk = tP <= tF(k);   set(hE, 'XData', tP(kk), 'YData', eta(kk));
    pb = tB(tB <= tF(k) & tB >= tF(k) - 20);
    set(hB, 'XData', reshape([pb pb nan(size(pb))]', [], 1), 'YData', reshape(repmat([ylP nan], numel(pb), 1)', [], 1));
    xlim(axP, tF(k) + [-20 20]);
    if ~isempty(stampBox); hS.CData = ST{k}; end
    title(axF, sprintf('Frame  %s  (t = %.2f s)', string(t0 + seconds(tF(k)), 'HH:mm:ss.SS'), tF(k)), 'FontWeight', 'normal')
    if saveVideo
        writeVideo(vw, getframe(fig));
    else
        pause(dt / playSpeed);
    end
end
if saveVideo; close(vw); fprintf('Saved %s\n', fullfile(vw.Path, vw.Filename)); end