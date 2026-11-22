
% CREST / PROBABILITY / PRESSURE  v6  (diagnostic only; video from the hard drive, NO lag applied)
%   Videos are found and opened exactly the way MAIN_FLOW_RECENT does it (same dateTag / fileRoot / videoPath
%   logic), and they are opened FIRST, before anything else is loaded. If the drive copy still won't open,
%   that one file is copied to tempdir and read from there.
%   1) CNN over [min(tStart,diagStart), max(tStart+tDur, diagStart+diagDur)]: for every frame it keeps the
%      breaking probability at each sensor's own pixel and averaged within rP; full frames only for the animation.
%   2) Animation: frame + crest pts + sensors | CNN probability + crest pts + sensors | pressure (raw clock).
%   3) Diagnostic: pressure at diagSensor with the breaking probability at its location on the same time axis.

%% USER INPUT
year_str = '2013';
runDate  = '20131001';        % yyyymmdd
hourStr  = '1100';            % hhmm
camera   = 'rod13';           % prefix of the saved .mat ('rod13', 'NorthTower21', ...)
camID    = 'rod13';           % camera ID for define_camera_parameters_new ('rod13', 'top21', 'bot18', ...)

% animation
animSensor = 23;              % sensor whose pressure is animated
tStart     = 20;              % s after the top of the hour (video clock)
tDur       = 60;              % s to animate
zoomHalf   = 50;              % m, cross-shore half-width of the map view around the sensor ([] = whole grid)
zoomHalfY  = 150;             % m, alongshore half-height ([] = same as zoomHalf)
saveVideo  = false;           % true = write an mp4 to tempdir
playSpeed  = 1;               % on-screen speed when not saving (1 = real time)

% diagnostic
diagSensor = 23;              % sensor for the probability-vs-pressure plots
diagStart  = 0;               % s after the top of the hour
diagDur    = 400;             % s (CNN cost scales with this; 300 s = one 2013 file, ~1500 frames)
rP         = 1.5;             % m, radius for the area-averaged probability (dashed line)

Tcut   = 30;                  % s, pressure high-pass cutoff ([] = none, only the mean removed)
dy     = 2;                   % m, alongshore half-width for "crest point at the sensor"
dxNear = 2;                   % m, cross-shore half-width for "crest point at the sensor"

%% paths (same as MAIN_FLOW_RECENT)
addpath(genpath('/Users/prezleystrait/git/waveIMG/mfiles'));
addpath(genpath('/Users/prezleystrait/git/waveIMG/crest_tracking_prez'), '-begin');
dataRoot   = '/Users/prezleystrait/Library/CloudStorage/OneDrive-UNC-Wilmington/rips_onedrive/NSF_Eddies';
matDir     = fullfile(dataRoot, 'mat_data');
insituRoot = '/Users/prezleystrait/Library/CloudStorage/OneDrive-UNC-Wilmington/RIPS_local/waveIMG_cpy/waveIMG-main/waveIMG-main/data/SURF-AI field data';
unetFile   = '/Users/prezleystrait/git/waveIMG/mat_data/imgUnet_v0.mat';

t0   = datetime(runDate, 'InputFormat', 'yyyyMMdd') + hours(str2double(hourStr(1:2)));   % top of hour
tBeg = min(tStart, diagStart);   tEnd = max(tStart + tDur, diagStart + diagDur);          % video window needed

%% videos: find and open them first, the MAIN_FLOW_RECENT way
[info, icp, beta0] = define_camera_parameters_new(camID);
if ~exist(info.base_dir, 'dir'); error('Video drive not found at %s. Is it plugged in?', info.base_dir); end
if strcmp(info.folder_layout, 'datehour_folder'); dateTag = runDate; else; dateTag = [runDate '_' hourStr]; end
switch info.folder_layout
    case 'datehour_folder'; videoDir = fullfile(info.base_dir, info.vid_dir, [dateTag '_' hourStr(1:2)]);
    case 'date_hour';       videoDir = fullfile(info.base_dir, info.vid_dir, dateTag, hourStr);
    otherwise;              videoDir = fullfile(info.base_dir, info.vid_dir);
end
if isempty(info.vid_name_root)
    fileRoot = fullfile(videoDir, '*.mp4');
else
    fileRoot = fullfile(videoDir, [info.vid_name_root, '_', dateTag, '*.mp4']);
end
fileList = dir(fileRoot);
fileList = fileList(~startsWith({fileList.name}, '.'));             % drop macOS ._ files
[~, sortIdx] = sort({fileList.name});  fileList = fileList(sortIdx);
if isempty(fileList); error('No mp4 files found for %s', fileRoot); end

vStart = nan(numel(fileList), 1);                                   % file start, s after the top of the hour
for i = 1:numel(fileList)
    [~, baseName] = fileparts(fileList(i).name);
    tokens = regexp(baseName, '(\d{8})_(\d{4,6})', 'tokens');
    timeToken = tokens{1}{2};  if numel(timeToken) == 4; timeToken = [timeToken '00']; end
    vStart(i) = seconds(datetime(tokens{1}{1}, 'InputFormat', 'yyyyMMdd') + hours(str2double(timeToken(1:2))) ...
        + minutes(str2double(timeToken(3:4))) + seconds(str2double(timeToken(5:6))) - t0);
end
vNext = [vStart(2:end); Inf];                                       % next file's start ~ this file's end
use   = find(vStart < tEnd & vNext > tBeg);
if isempty(use); error('No video in %s covers %g-%g s after the top of the hour', videoDir, tBeg, tEnd); end

vids = cell(numel(use), 1);
for j = 1:numel(use)
    videoPath = fullfile(videoDir, fileList(use(j)).name);
    if ~exist(videoPath, 'file'); error('Missing video file: %s', videoPath); end
    try
        vids{j} = VideoReader(videoPath);
    catch
        localPath = fullfile(tempdir, fileList(use(j)).name);       % fallback: read a local copy
        if ~isfile(localPath)
            fprintf('VideoReader could not open the drive copy; copying %s to %s ... ', fileList(use(j)).name, tempdir);
            copyfile(videoPath, localPath);  fprintf('done\n');
        end
        vids{j} = VideoReader(localPath);
    end
    fprintf('Opened %s (starts %.0f s after the top of the hour, %.0f s long)\n', fileList(use(j)).name, vStart(use(j)), vids{j}.Duration);
end

%% saved crest points (processed run on the shared drive)
L = dir(fullfile(matDir, sprintf('%s_%s_%s*.mat', camera, runDate, hourStr)));
if isempty(L); error('No saved run %s_%s_%s*.mat in %s', camera, runDate, hourStr, matDir); end
[~, iNew] = max([L.datenum]);  L = L(iNew);
S  = load(fullfile(L.folder, L.name), 'all_celerity_total', 'all_celerity_time_total');
xC = S.all_celerity_total(:,1);  yC = S.all_celerity_total(:,2);
tC = seconds(S.all_celerity_time_total - t0);                       % video clock, s after top of hour
enhance = contains(L.name, '_enh');                                 % rerun the CNN the way this run was made
fprintf('Crest points from %s (enhanced = %d)\n', fullfile(L.folder, L.name), enhance);

%% sensor locations
SL  = dir(fullfile(insituRoot, year_str, 'Sensor locations', '*.xyz'));
if isempty(SL); error('No .xyz sensor file in %s', fullfile(insituRoot, year_str, 'Sensor locations')); end
tok = regexp(fileread(fullfile(SL(1).folder, SL(1).name)), '^\s*(\d+)\s+([\d.]+)\s+([\d.]+)', 'tokens', 'lineanchors');
loc = str2double(vertcat(tok{:}));                                  % [ID x y]
nS  = size(loc, 1);
if ~any(loc(:,1) == animSensor); error('Sensor %d is not in %s', animSensor, SL(1).name); end
if ~any(loc(:,1) == diagSensor); error('Sensor %d is not in %s', diagSensor, SL(1).name); end

%% pressure, every sensor: high-passed eta on the raw pressure clock (NO lag)
presName = [runDate(5:8) hourStr(1:2) '00'];
PS = struct('id', {}, 'x', {}, 'y', {}, 'tP', {}, 'eta', {});
for s = 1:nS
    P = dir(fullfile(insituRoot, year_str, 'In situ time series', '**', sprintf('%s.p%02d', presName, loc(s,1))));
    if isempty(P); continue; end
    fid = fopen(fullfile(P(1).folder, P(1).name), 'r');  p = fread(fid, 'float32');  fclose(fid);
    if isempty(p); warning('p%02d: file read as empty (OneDrive online-only?), skipped', loc(s,1)); continue; end
    p = p(1:min(end, 7200));  p = p(1:2*floor(numel(p)/2));         % drop zero padding, even length
    n = numel(p);
    F  = fft((p - mean(p)) / 100);                                  % m
    fq = (0:n-1)' * 2 / n;   fq(fq > 1) = fq(fq > 1) - 2;           % signed frequency [Hz]
    if ~isempty(Tcut); F(abs(fq) < 1/Tcut) = 0; end
    eta = real(ifft(F));
    PS(end+1) = struct('id', loc(s,1), 'x', loc(s,2), 'y', loc(s,3), 'tP', (0:n-1)'/2, 'eta', eta); %#ok<SAGROW>
end
if ~any([PS.id] == animSensor); error('No pressure for p%02d', animSensor); end
if ~any([PS.id] == diagSensor); error('No pressure for p%02d', diagSensor); end

%% rectification grid (same as MAIN_FLOW_RECENT) and the grid cells at each sensor
X = info.X_min:info.X_res:info.X_max;   Y = info.Y_min:info.Y_res:info.Y_max;
[xx, yy] = meshgrid(X, Y);
[U, V]   = meshgrid(0:icp.NU-1, 0:icp.NV-1);
[Uint, Vint] = getUVfromXYZ(xx, yy, zeros(size(xx)), icp, beta0);

pIdx = nan(nS, 1);  sIdx = cell(nS, 1);
for s = 1:nS
    if loc(s,2) >= X(1) && loc(s,2) <= X(end) && loc(s,3) >= Y(1) && loc(s,3) <= Y(end)
        [~, ix] = min(abs(X - loc(s,2)));  [~, iy] = min(abs(Y - loc(s,3)));
        pIdx(s) = sub2ind(size(xx), iy, ix);                        % the sensor's own pixel
        sIdx{s} = find((xx - loc(s,2)).^2 + (yy - loc(s,3)).^2 <= rP^2);   % pixels within rP
    end
end
hasPix = ~isnan(pIdx);

%% CNN over the window (time of each output = middle frame of the 3-frame stack, as in MAIN_FLOW)
UN   = load(unetFile);  net = UN.imgUnet;
tAll = zeros(0, 1);  pPix = zeros(0, nS);  pAvg = zeros(0, nS);     % sensor probability, every frame
FR = zeros([size(xx) 0], 'uint8');  PR = zeros([size(xx) 0], 'single');  tF = zeros(0, 1);   % animation frames
dt = NaN;

for j = 1:numel(use)
    vid = vids{j};  v0 = vStart(use(j));
    dt  = 1 / vid.FrameRate;
    if enhance                                                      % MAIN_FLOW sets the threshold on frame 1 of each file
        vid.CurrentTime = 0;
        r1 = interp2(U, V, double(rgb2gray(readFrame(vid))), Uint, Vint, 'linear', nan);
        foam_th = water_foam_threshold(r1(~isnan(r1)), 0);
    end
    t1 = max(tBeg - v0, 0);   t2 = min(tEnd - v0, vid.Duration);
    vid.CurrentTime = max(t1 - 2*dt, 0);
    nEst = ceil((t2 - vid.CurrentTime) / dt) + 5;
    tk = nan(nEst, 1);  pp = nan(nEst, nS);  pa = nan(nEst, nS);  nk = 0;
    win = cell(1,3);  wt = nan(1,3);  f = 0;
    fprintf('%s: CNN on %.0f-%.0f s after the top of the hour ... ', fileList(use(j)).name, v0 + t1, v0 + t2);  tic
    while hasFrame(vid) && vid.CurrentTime <= t2
        tc   = vid.CurrentTime;
        rect = interp2(U, V, double(rgb2gray(readFrame(vid))), Uint, Vint, 'linear', nan);  f = f + 1;
        if enhance; rect = 255 ./ (1 + exp(-3*pi/2 * (rect - foam_th) / (255 - foam_th))); end
        win = [win(2:3) {rect}];  wt = [wt(2:3) tc];
        if f < 3 || wt(2) < t1; continue; end
        lbl = activations(net, cat(3, win{:}), 'f1trans');  P3 = lbl(:,:,3);
        nk = nk + 1;  tk(nk) = v0 + wt(2);
        pp(nk, hasPix) = P3(pIdx(hasPix));
        for s = find(hasPix)'; pa(nk, s) = mean(P3(sIdx{s}), 'omitnan'); end
        if tk(nk) >= tStart && tk(nk) <= tStart + tDur
            FR(:,:,end+1) = uint8(win{2});  PR(:,:,end+1) = P3;  tF(end+1,1) = tk(nk); %#ok<SAGROW>
        end
    end
    tAll = [tAll; tk(1:nk)];  pPix = [pPix; pp(1:nk,:)];  pAvg = [pAvg; pa(1:nk,:)];   %#ok<AGROW>
    fprintf('%d frames, %.0f s\n', nk, toc);
end
nF = numel(tF);
if nF == 0; error('No video frames in t = %g-%g s', tStart, tStart + tDur); end

%% ANIMATION (no lag)
o  = PS([PS.id] == animSensor);
tNearA = tC(abs(yC - o.y) < dy & abs(xC - o.x) < dxNear);          % crest points seen at the sensor

fig = figure('Name', 'Frame / probability / pressure (no lag)', 'Color', 'w', 'Position', [40 80 1700 680]);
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
hC(1) = plot(axF, nan, nan, 'r.', 'MarkerSize', 2);
hC(2) = plot(axQ, nan, nan, 'r.', 'MarkerSize', 2);
title(axQ, 'CNN probability + crest pts', 'FontWeight', 'normal')

axP = nexttile(tl, 3, [1 2]);  hold(axP, 'on')
plot(axP, o.tP, o.eta, 'Color', [.85 .85 .85])                     % whole record (light) ...
hE  = plot(axP, nan, nan, 'k', 'LineWidth', 1);                     % ... drawn in black up to "now"
hB  = plot(axP, nan, nan, '-', 'Color', [1 .5 .5]);                 % crest points seen at the sensor so far
ylP = [min(o.eta) max(o.eta)] * 1.1;
hN  = xline(axP, tF(1), 'b', 'LineWidth', 1.5);
ylim(axP, ylP);  grid(axP, 'on');  box(axP, 'on')
ylabel(axP, '\eta [m]');  xlabel(axP, 's after top of hour (raw pressure clock, no lag)');
title(axP, sprintf('p%02d   blue = now, red = crest point within %g m of the sensor', animSensor, dxNear), 'FontWeight', 'normal')

if saveVideo
    vw = VideoWriter(fullfile(tempdir, sprintf('crestProb_%s_%s_%s_p%02d.mp4', camera, runDate, hourStr, animSensor)), 'MPEG-4');
    vw.FrameRate = round(1/dt);  open(vw);
end

for k = 1:nF
    if ~ishandle(fig); break; end
    hF.CData = FR(:,:,k);  hQ.CData = PR(:,:,k);
    m = abs(tC - tF(k)) < dt/2;                                     % crest pts stamped with this frame's time
    set(hC, 'XData', xC(m), 'YData', yC(m));
    hN.Value = tF(k);
    kk = o.tP <= tF(k);   set(hE, 'XData', o.tP(kk), 'YData', o.eta(kk));
    pb = tNearA(tNearA <= tF(k) & tNearA >= tF(k) - 20);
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

%% DIAGNOSTIC: pressure vs P(breaking) at the sensor (no lag)
iS = find(loc(:,1) == diagSensor);
if ~hasPix(iS); error('p%02d is outside the camera grid', diagSensor); end
d  = PS([PS.id] == diagSensor);
inD = tAll >= diagStart & tAll <= diagStart + diagDur;
kP  = d.tP >= diagStart & d.tP <= diagStart + diagDur;
nearD = abs(yC - d.y) < dy & abs(xC - d.x) < dxNear & tC >= diagStart & tC <= diagStart + diagDur;

figure('Name', sprintf('P(breaking) vs pressure, p%02d', diagSensor), 'Color', 'w', 'Position', [60 120 1500 450]);
ax = axes;  hold(ax, 'on')
yyaxis(ax, 'left')
h1 = plot(ax, d.tP(kP), d.eta(kP), 'k', 'LineWidth', 1);
ylabel(ax, '\eta [m]  (high-passed, no lag)')
yyaxis(ax, 'right')
h2 = plot(ax, tAll(inD), pPix(inD, iS), '-',  'Color', [0 .45 .74], 'LineWidth', 1.2);
h3 = plot(ax, tAll(inD), pAvg(inD, iS), '--', 'Color', [.3 .75 .93], 'LineWidth', 0.8);
h4 = plot(ax, [tC(nearD); NaN], [0.98*ones(nnz(nearD), 1); NaN], 'r|', 'MarkerSize', 8);   % NaN keeps it one line even if empty
ylim(ax, [0 1]);  ylabel(ax, 'P(breaking)')
ax.YAxis(1).Color = 'k';  ax.YAxis(2).Color = [0 .45 .74];
xlim(ax, [diagStart diagStart + diagDur]);  grid(ax, 'on');  box(ax, 'on')
xlabel(ax, 's after top of hour (video clock; pressure on its raw clock, no lag)')
legend(ax, [h1 h2 h3 h4], {'\eta', 'P at sensor pixel', sprintf('P mean within %g m', rP), 'crest pt at sensor'}, 'Location', 'northeast')
title(ax, sprintf('p%02d (x = %.1f, y = %.1f)', diagSensor, d.x, d.y), 'FontWeight', 'normal')