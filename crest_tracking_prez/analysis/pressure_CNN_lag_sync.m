% FRAME / CNN PROBABILITY / PRESSURE ANIMATION ON THE XML CLOCK + DIAGNOSTIC WITH ADJUSTABLE LAG
%   Each 2013 mp4 has a matching .xml in the same folder whose <StartTime> (UTC) is when that file starts.
%   Frame time = xml StartTime (converted to local EDT) + xmlOffset + the frame's time inside the file.
%   tStart / tDur are in seconds after the top of the hour on that clock.

%% USER INPUT
runDate    = '20131001';     % yyyymmdd
hourStr    = '1100';         % hhmm
camID      = 'rod13';
camera     = 'rod13';        % prefix of the saved MAIN_FLOW .mat ('rod13', 'NorthTower21', ...)
tStart     = 0;             % s after the top of the hour (xml clock)
tDur       = 500;            % s to animate / plot (CNN cost scales with this)
localTZ    = 'America/New_York';   % xml times are UTC; the video clock is local (EDT in Oct 2013)
xmlOffset  = 0;              % s added to every xml start (0.075 = matches the burned-in camera clock)
saveVideo  = false;          % true = write the animation to an mp4 in tempdir
playSpeed  = 1;              % on-screen speed when not saving (1 = real time)

animSensor = 63;             % sensor for the animation and the diagnostic
zoomHalf   = 50;             % m, cross-shore half-width around the sensor ([] = whole grid)
zoomHalfY  = 150;            % m, alongshore half-height ([] = same as zoomHalf)
Tcut       = 30;             % s, pressure high-pass cutoff ([] = only the mean removed)
dy         = 2;              % m, alongshore half-width for "crest point at the sensor"
dxNear     = 2;              % m, cross-shore half-width for "crest point at the sensor"

%% paths (same as MAIN_FLOW_RECENT)
addpath(genpath('/Users/prezleystrait/git/waveIMG/mfiles'));
addpath(genpath('/Users/prezleystrait/git/waveIMG/crest_tracking_prez'), '-begin');
dataRoot   = '/Users/prezleystrait/Library/CloudStorage/OneDrive-UNC-Wilmington/rips_onedrive/NSF_Eddies';
matDir     = fullfile(dataRoot, 'mat_data');
insituRoot = '/Users/prezleystrait/Library/CloudStorage/OneDrive-UNC-Wilmington/RIPS_local/waveIMG_cpy/waveIMG-main/waveIMG-main/data/SURF-AI field data';
unetFile   = '/Users/prezleystrait/git/waveIMG/mat_data/imgUnet_v0.mat';
year_str   = runDate(1:4);
t0   = datetime(runDate, 'InputFormat', 'yyyyMMdd') + hours(str2double(hourStr(1:2)));   % top of hour, local
tEnd = tStart + tDur;

%% find the videos (same folder logic as MAIN_FLOW_RECENT)
[info, icp, beta0] = define_camera_parameters_new(camID);
if ~exist(info.base_dir, 'dir'); error('Video drive not found at %s. Is it plugged in?', info.base_dir); end
if strcmp(info.folder_layout, 'datehour_folder'); dateTag = runDate; else; dateTag = [runDate '_' hourStr]; end
switch info.folder_layout
    case 'datehour_folder'; videoDir = fullfile(info.base_dir, info.vid_dir, [dateTag '_' hourStr(1:2)]);
    case 'date_hour';       videoDir = fullfile(info.base_dir, info.vid_dir, dateTag, hourStr);
    otherwise;              videoDir = fullfile(info.base_dir, info.vid_dir);
end
if isempty(info.vid_name_root)
    fileList = dir(fullfile(videoDir, '*.mp4'));
else
    fileList = dir(fullfile(videoDir, [info.vid_name_root, '_', dateTag, '*.mp4']));
end
fileList = fileList(~startsWith({fileList.name}, '.'));
[~, sortIdx] = sort({fileList.name});  fileList = fileList(sortIdx);
if isempty(fileList); error('No mp4 files found in %s', videoDir); end

%% start/stop of every file from its .xml (this is the video clock)
nV = numel(fileList);
xStart = NaT(nV, 1);  xStop = NaT(nV, 1);  nameT = NaT(nV, 1);
for i = 1:nV
    [~, baseName] = fileparts(fileList(i).name);
    xmlFile = fullfile(videoDir, [baseName '.xml']);
    if ~isfile(xmlFile); error('No .xml for %s', fileList(i).name); end
    txt = fileread(xmlFile);
    s1  = regexp(txt, '<StartTime>([^<]+)</StartTime>', 'tokens', 'once');   % e.g. 2013-10-01T15:00:08.709507Z
    s2  = regexp(txt, '<StopTime>([^<]+)</StopTime>',   'tokens', 'once');
    xStart(i) = xml2local(s1{1}, localTZ) + seconds(xmlOffset);      % UTC -> local, plus optional offset
    xStop(i)  = xml2local(s2{1}, localTZ) + seconds(xmlOffset);
    tok = regexp(baseName, '(\d{8})_(\d{6})', 'tokens', 'once');   % file-name time (what MAIN_FLOW used)
    nameT(i) = datetime([tok{1} tok{2}], 'InputFormat', 'yyyyMMddHHmmss');
end
vStart = seconds(xStart - t0);   vStop = seconds(xStop - t0);       % s after the top of the hour
fprintf('%-40s %-14s %-14s %s\n', 'file', 'start', 'stop', 'start - filename [s]');
for i = 1:nV
    fprintf('%-40s %-14s %-14s %+.3f\n', fileList(i).name, string(xStart(i), 'HH:mm:ss.SSS'), ...
        string(xStop(i), 'HH:mm:ss.SSS'), seconds(xStart(i) - nameT(i)));
end

use = find(vStart < tEnd & vStop > tStart);                         % files that cover the window
if isempty(use); error('No video covers %g-%g s after the top of the hour', tStart, tEnd); end

%% saved crest points, moved from MAIN_FLOW's file-name clock onto the xml clock
% MAIN_FLOW stamps every crest point as  (file-name start, whole seconds) + frameTimes,  so each point is
% early by that file's (xml start - file-name start). Find which file each point came from
% (last file-name start <= its time) and add that file's correction.
L = dir(fullfile(matDir, sprintf('%s_%s_%s*.mat', camera, runDate, hourStr)));
if isempty(L); error('No saved run %s_%s_%s*.mat in %s', camera, runDate, hourStr, matDir); end
[~, iNew] = max([L.datenum]);  L = L(iNew);
S  = load(fullfile(L.folder, L.name), 'all_celerity_total', 'all_celerity_time_total');
xC = S.all_celerity_total(:,1);  yC = S.all_celerity_total(:,2);
tCname   = S.all_celerity_time_total;                               % file-name clock (as saved)
fIdx     = discretize(tCname, [nameT; nameT(end) + hours(1)]);     % which file each point came from
nameCorr = seconds(xStart - nameT);                                 % xml - file-name, per file [s]
ok       = ~isnan(fIdx);
tC       = nan(size(tCname));
tC(ok)   = seconds(tCname(ok) - t0) + nameCorr(fIdx(ok));          % xml clock, s after top of hour
enhance  = contains(L.name, '_enh');
fprintf('Crest points from %s (enhanced = %d), shifted by +%.3f to +%.3f s onto the xml clock\n', ...
    L.name, enhance, min(nameCorr), max(nameCorr));

%% sensor locations and pressure (raw pressure clock)
SL  = dir(fullfile(insituRoot, year_str, 'Sensor locations', '*.xyz'));
if isempty(SL); error('No .xyz sensor file in %s', fullfile(insituRoot, year_str, 'Sensor locations')); end
tok = regexp(fileread(fullfile(SL(1).folder, SL(1).name)), '^\s*(\d+)\s+([\d.]+)\s+([\d.]+)', 'tokens', 'lineanchors');
loc = str2double(vertcat(tok{:}));                                  % [ID x y]
iS  = find(loc(:,1) == animSensor);
if isempty(iS); error('Sensor %d is not in %s', animSensor, SL(1).name); end

P = dir(fullfile(insituRoot, year_str, 'In situ time series', '**', sprintf('%s.p%02d', [runDate(5:8) hourStr(1:2) '00'], animSensor)));
if isempty(P); error('No pressure file for p%02d', animSensor); end
fid = fopen(fullfile(P(1).folder, P(1).name), 'r');  p = fread(fid, 'float32');  fclose(fid);
if isempty(p); error('p%02d read as empty (OneDrive online-only?)', animSensor); end
p = p(1:min(end, 7200));  p = p(1:2*floor(numel(p)/2));  n = numel(p);
F  = fft((p - mean(p)) / 100);                                      % cm -> m
fq = (0:n-1)' * 2 / n;   fq(fq > 1) = fq(fq > 1) - 2;               % signed frequency [Hz], 2 Hz sampling
if ~isempty(Tcut); F(abs(fq) < 1/Tcut) = 0; end
o = struct('x', loc(iS,2), 'y', loc(iS,3), 'tP', (0:n-1)'/2, 'eta', real(ifft(F)));

%% rectification grid (same as MAIN_FLOW_RECENT)
X = info.X_min:info.X_res:info.X_max;   Y = info.Y_min:info.Y_res:info.Y_max;
[xx, yy] = meshgrid(X, Y);
[U, V]   = meshgrid(0:icp.NU-1, 0:icp.NV-1);
[Uint, Vint] = getUVfromXYZ(xx, yy, zeros(size(xx)), icp, beta0);

%% CNN over the window; each output time = middle frame, on the xml clock
UN  = load(unetFile);  net = UN.imgUnet;
FR  = zeros([size(xx) 0], 'uint8');  PR = zeros([size(xx) 0], 'single');  tF = zeros(0, 1);
dt  = NaN;
for i = use(:)'
    vid = openVideo(videoDir, fileList(i).name);
    dt  = 1 / vid.FrameRate;
    if enhance                                                      % MAIN_FLOW sets the threshold on frame 1 of each file
        vid.CurrentTime = 0;
        r1 = interp2(U, V, double(rgb2gray(readFrame(vid))), Uint, Vint, 'linear', nan);
        foam_th = water_foam_threshold(r1(~isnan(r1)), 0);
    end
    t1 = max(tStart - vStart(i), 0);   t2 = min(tEnd - vStart(i), vid.Duration);   % window inside this file
    if t2 <= t1; continue; end
    vid.CurrentTime = max(t1 - 2*dt, 0);                            % 2 frames early to fill the 3-frame stack
    win = cell(1,3);  wt = nan(1,3);  f = 0;  nk = 0;
    fprintf('%s: CNN on %.2f-%.2f s after the top of the hour (xml clock) ... ', fileList(i).name, vStart(i) + t1, vStart(i) + t2);  tic
    while hasFrame(vid) && vid.CurrentTime <= t2
        tc   = vid.CurrentTime;                                     % time inside the file, read BEFORE readFrame
        rect = interp2(U, V, double(rgb2gray(readFrame(vid))), Uint, Vint, 'linear', nan);  f = f + 1;
        if enhance; rect = 255 ./ (1 + exp(-3*pi/2 * (rect - foam_th) / (255 - foam_th))); end
        win = [win(2:3) {rect}];  wt = [wt(2:3) tc];
        if f < 3 || wt(2) < t1; continue; end
        lbl = activations(net, cat(3, win{:}), 'f1trans');
        FR(:,:,end+1) = uint8(win{2});  PR(:,:,end+1) = lbl(:,:,3);  %#ok<SAGROW>
        tF(end+1,1)   = vStart(i) + wt(2);                          % XML-CLOCK time of the middle frame %#ok<SAGROW>
        nk = nk + 1;
    end
    fprintf('%d frames, %.0f s\n', nk, toc);
end
nF = numel(tF);
if nF == 0; error('No video frames in t = %g-%g s', tStart, tEnd); end

%% ANIMATION (no lag)
tNearA = tC(abs(yC - o.y) < dy & abs(xC - o.x) < dxNear);          % crest points seen at the sensor (xml clock)

fig2 = figure('Name', 'Frame / probability / pressure (xml clock, no lag)', 'Color', 'w', 'Position', [40 80 1700 680]);
tl   = tiledlayout(fig2, 1, 4, 'TileSpacing', 'compact', 'Padding', 'compact');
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
plot(axP, o.tP, o.eta, 'Color', [.85 .85 .85])                     % whole record (light) ...
hE  = plot(axP, nan, nan, 'k', 'LineWidth', 1);                     % ... drawn in black up to "now"
hB  = plot(axP, nan, nan, '-', 'Color', [1 .5 .5]);                 % crest points seen at the sensor so far
ylP = [min(o.eta) max(o.eta)] * 1.1;
hN  = xline(axP, tF(1), 'b', 'LineWidth', 1.5);
ylim(axP, ylP);  grid(axP, 'on');  box(axP, 'on')
ylabel(axP, '\eta [m]');  xlabel(axP, 's after top of hour (video on xml clock, pressure on raw clock, no lag)');
title(axP, sprintf('p%02d   blue = now, red = crest point within %g m of the sensor', animSensor, dxNear), 'FontWeight', 'normal')

vw2 = [];
if saveVideo
    vw2 = VideoWriter(fullfile(tempdir, sprintf('crestProb_xml_%s_%s_%s_p%02d.mp4', camera, runDate, hourStr, animSensor)), 'MPEG-4');
    vw2.FrameRate = round(1/dt);  open(vw2);
end

for k = 1:nF
    if ~ishandle(fig2); break; end
    hF.CData = FR(:,:,k);  hQ.CData = PR(:,:,k);
    m = abs(tC - tF(k)) < dt/2;                                     % crest pts at this frame's (xml) time
    set(hC, 'XData', xC(m), 'YData', yC(m));
    hN.Value = tF(k);
    kk = o.tP <= tF(k);   set(hE, 'XData', o.tP(kk), 'YData', o.eta(kk));
    pb = tNearA(tNearA <= tF(k) & tNearA >= tF(k) - 20);
    set(hB, 'XData', reshape([pb pb nan(size(pb))]', [], 1), 'YData', reshape(repmat([ylP nan], numel(pb), 1)', [], 1));
    xlim(axP, tF(k) + [-20 20]);
    title(axF, sprintf('Frame  %s  (t = %.2f s, xml clock)', string(t0 + seconds(tF(k)), 'HH:mm:ss.SS'), tF(k)), 'FontWeight', 'normal')
    if saveVideo
        writeVideo(vw2, getframe(fig2));
    else
        pause(dt / playSpeed);
    end
end
if ~isempty(vw2); close(vw2); fprintf('Saved %s\n', fullfile(vw2.Path, vw2.Filename)); end

%% DIAGNOSTIC: P(breaking) at the sensor vs pressure (xml clock, optional lag on pressure)
%   Uses the CNN maps already computed (PR, tF), so the window is tStart to tStart+tDur.
%   After one full run, change lagP and rerun just this section (Cmd+Enter inside it).
rP   = 3;                                                         % m, radius for the area-averaged probability
lagP = 4.5;                                                           % s, shift added to the pressure time axis
                                                                    %    + = pressure drawn LATER, - = EARLIER

if o.x < X(1) || o.x > X(end) || o.y < Y(1) || o.y > Y(end)
    error('p%02d (x = %.1f, y = %.1f) is outside the camera grid', animSensor, o.x, o.y);
end
[~, ix] = min(abs(X - o.x));   [~, iy] = min(abs(Y - o.y));         % grid cell nearest the sensor
inR  = (xx - o.x).^2 + (yy - o.y).^2 <= rP^2;                       % grid cells within rP of the sensor
pPix = squeeze(PR(iy, ix, :));                                      % P at the sensor pixel, one value per frame
PRr  = reshape(PR, [], nF);
pAvg = mean(PRr(inR(:), :), 1, 'omitnan')';                         % P averaged within rP, one value per frame

tPlag = o.tP + lagP;                                                % lagged pressure time
kP    = tPlag >= tStart & tPlag <= tEnd;                            % pressure samples in the window after the shift
nearD = tNearA(tNearA >= tStart & tNearA <= tEnd);                  % crest points at the sensor in the window

figure;
ax = axes;  hold(ax, 'on')
yyaxis(ax, 'left')
h1 = plot(ax, tPlag(kP), o.eta(kP), 'k', 'LineWidth', 1);
ylabel(ax, '\eta [m]  (high-passed)')
yyaxis(ax, 'right')
h2 = plot(ax, tF, pPix, '-',  'Color', [0 .45 .74], 'LineWidth', 1.2);
h3 = plot(ax, tF, pAvg, '--', 'Color', [.3 .75 .93], 'LineWidth', 0.8);
ylim(ax, [0 1]);  ylabel(ax, 'P(breaking)')
ax.YAxis(1).Color = 'k';  ax.YAxis(2).Color = [0 .45 .74];
xlim(ax, [tStart tEnd]);  grid(ax, 'on');  box(ax, 'on')
xlabel(ax, sprintf('s after top of hour (video on xml clock; pressure shifted by %+.2f s)', lagP))
legend(ax, [h1 h2 h3], {sprintf('\\eta (lag %+.2f s)', lagP), 'P at sensor pixel', ...
    sprintf('P mean within %g m', rP)}, 'Location', 'northeast')
title(ax, sprintf('p%02d (x = %.1f, y = %.1f)   pressure lag = %+.2f s', animSensor, o.x, o.y, lagP), 'FontWeight', 'normal')

xlim([0 200]);

%% ===================================== local functions =====================================

% '2013-10-01T15:00:08.709507Z' (UTC) -> unzoned local datetime
function t = xml2local(s, tz)
s = regexprep(s, 'Z$', '');
t = datetime(s, 'InputFormat', 'yyyy-MM-dd''T''HH:mm:ss.SSSSSS', 'TimeZone', 'UTC');
t.TimeZone = tz;   t.TimeZone = '';                                 % convert to local, then drop the zone
end

% open an mp4 from the drive; if VideoReader can't, copy it to tempdir and open that
function vid = openVideo(videoDir, name)
videoPath = fullfile(videoDir, name);
try
    vid = VideoReader(videoPath);
catch
    localPath = fullfile(tempdir, name);
    if ~isfile(localPath); fprintf('Copying %s to %s ... ', name, tempdir); copyfile(videoPath, localPath); fprintf('done\n'); end
    vid = VideoReader(localPath);
end
end