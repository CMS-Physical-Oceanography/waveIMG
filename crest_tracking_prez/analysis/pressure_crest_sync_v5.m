
% RAW VIDEO ANIMATION WITH THE TRUE START TIME FROM EACH FILE'S .XML
%   Each 2013 mp4 has a matching .xml in the same folder whose <StartTime> (UTC) is the true time of the
%   first frame. Frame time = StartTime (converted to local EDT) + the frame's time inside the file.
%   tStart / tDur are in seconds after the top of the hour on that TRUE clock.

%% USER INPUT
runDate   = '20131001';      % yyyymmdd
hourStr   = '1100';          % hhmm
camID     = 'rod13';
tStart    = 60;               % s after the top of the hour (true / xml clock)
tDur      = 120;              % s to animate
localTZ   = 'America/New_York';   % the clock burned into the video (EDT in Oct 2013)
saveVideo = false;           % true = write an mp4 to tempdir
playSpeed = 1;               % on-screen speed when not saving (1 = real time)

%% paths (same as MAIN_FLOW_RECENT)
addpath(genpath('/Users/prezleystrait/git/waveIMG/mfiles'));
addpath(genpath('/Users/prezleystrait/git/waveIMG/crest_tracking_prez'), '-begin');
t0 = datetime(runDate, 'InputFormat', 'yyyyMMdd') + hours(str2double(hourStr(1:2)));   % top of hour, local

%% find the videos
info = define_camera_parameters_new(camID);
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

%% true start (and stop) of every file from its .xml
nV = numel(fileList);
xStart = NaT(nV, 1);  xStop = NaT(nV, 1);  nameT = NaT(nV, 1);
for i = 1:nV
    [~, baseName] = fileparts(fileList(i).name);
    xmlFile = fullfile(videoDir, [baseName '.xml']);
    if ~isfile(xmlFile); error('No .xml for %s', fileList(i).name); end
    txt = fileread(xmlFile);
    s1  = regexp(txt, '<StartTime>([^<]+)</StartTime>', 'tokens', 'once');
    s2  = regexp(txt, '<StopTime>([^<]+)</StopTime>',   'tokens', 'once');
    xStart(i) = xml2local(s1{1}, localTZ);
    xStop(i)  = xml2local(s2{1}, localTZ);
    tok = regexp(baseName, '(\d{8})_(\d{6})', 'tokens', 'once');      % file-name time, for comparison only
    nameT(i) = datetime([tok{1} tok{2}], 'InputFormat', 'yyyyMMddHHmmss');
end
vStart = seconds(xStart - t0);   vStop = seconds(xStop - t0);       % s after the top of the hour
fprintf('%-40s %-26s %-26s %s\n', 'file', 'xml start (local)', 'xml stop (local)', 'xml - filename [s]');
for i = 1:nV
    fprintf('%-40s %-26s %-26s %+.3f\n', fileList(i).name, string(xStart(i), 'yyyy-MM-dd HH:mm:ss.SSS'), ...
        string(xStop(i), 'yyyy-MM-dd HH:mm:ss.SSS'), seconds(xStart(i) - nameT(i)));
end

tEnd = tStart + tDur;
use  = find(vStart < tEnd & vStop > tStart);
if isempty(use); error('No video covers %g-%g s after the top of the hour', tStart, tEnd); end

% %% animate
% fig = figure('Name', 'Raw video, xml time', 'Color', 'w', 'Position', [60 80 1200 760]);
% ax  = axes(fig);  hI = [];
% vw  = [];
% for j = 1:numel(use)
%     i = use(j);
%     videoPath = fullfile(videoDir, fileList(i).name);
%     try
%         vid = VideoReader(videoPath);
%     catch
%         localPath = fullfile(tempdir, fileList(i).name);           % fallback: read a local copy
%         if ~isfile(localPath); fprintf('Copying %s to %s ... ', fileList(i).name, tempdir); copyfile(videoPath, localPath); fprintf('done\n'); end
%         vid = VideoReader(localPath);
%     end
%     dt = 1 / vid.FrameRate;
%     fprintf('%s: video %.3f s long, xml says %.3f s\n', fileList(i).name, vid.Duration, vStop(i) - vStart(i));
%     if saveVideo && isempty(vw)
%         vw = VideoWriter(fullfile(tempdir, sprintf('raw_%s_%s_%gs.mp4', runDate, hourStr, tStart)), 'MPEG-4');
%         vw.FrameRate = round(vid.FrameRate);  open(vw);
%     end
% 
%     vid.CurrentTime = max(tStart - vStart(i), 0);                  % seek on the true clock
%     t2 = min(tEnd - vStart(i), vid.Duration);
%     while hasFrame(vid) && vid.CurrentTime < t2
%         if ~ishandle(fig); break; end
%         tc  = vid.CurrentTime;                                      % this frame's time inside the file
%         frm = readFrame(vid);
%         tTrue = xStart(i) + seconds(tc);                            % true local time of this frame
%         if isempty(hI)
%             hI = image(ax, frm);  axis(ax, 'image', 'off');
%         else
%             hI.CData = frm;
%         end
%         title(ax, sprintf('%s   (t = %.2f s after %s;  %.2f s into %s)', string(tTrue, 'yyyy-MM-dd HH:mm:ss.SS'), ...
%             seconds(tTrue - t0), string(t0, 'HH:mm'), tc, fileList(i).name), 'FontWeight', 'normal', 'Interpreter', 'none')
%         if saveVideo
%             writeVideo(vw, getframe(fig));
%         else
%             drawnow;  pause(dt / playSpeed);
%         end
%     end
%     if ~ishandle(fig); break; end
% end
% if ~isempty(vw); close(vw); fprintf('Saved %s\n', fullfile(vw.Path, vw.Filename)); end
% 


%% FRAME / CNN PROBABILITY / PRESSURE ANIMATION ON THE XML CLOCK (no lag)
%   Uses from above: runDate, hourStr, camID, tStart, tDur, tEnd, t0, videoDir, fileList, xStart, nameT,
%   vStart, use, saveVideo, playSpeed. Every video time here = xStart(file) + time inside the file.

%% extra input for the animation
year_str   = runDate(1:4);
camera     = 'rod13';        % prefix of the saved MAIN_FLOW .mat ('rod13', 'NorthTower21', ...)
animSensor = 23;             % sensor whose pressure is animated
zoomHalf   = 50;             % m, cross-shore half-width around the sensor ([] = whole grid)
zoomHalfY  = 150;            % m, alongshore half-height ([] = same as zoomHalf)
Tcut       = 30;             % s, pressure high-pass cutoff ([] = only the mean removed)
dy         = 2;              % m, alongshore half-width for "crest point at the sensor"
dxNear     = 2;              % m, cross-shore half-width for "crest point at the sensor"

dataRoot   = '/Users/prezleystrait/Library/CloudStorage/OneDrive-UNC-Wilmington/rips_onedrive/NSF_Eddies';
matDir     = fullfile(dataRoot, 'mat_data');
insituRoot = '/Users/prezleystrait/Library/CloudStorage/OneDrive-UNC-Wilmington/RIPS_local/waveIMG_cpy/waveIMG-main/waveIMG-main/data/SURF-AI field data';
unetFile   = '/Users/prezleystrait/git/waveIMG/mat_data/imgUnet_v0.mat';

%% saved crest points, moved from MAIN_FLOW's file-name clock onto the xml clock
% MAIN_FLOW stamps every crest point as  (file-name start, whole seconds) + frameTimes,  so each point is
% early by that file's (xml start - file-name start), 0.2-0.9 s. Find which file each point came from
% (last file-name start <= its time) and add that file's correction.
L = dir(fullfile(matDir, sprintf('%s_%s_%s*.mat', camera, runDate, hourStr)));
if isempty(L); error('No saved run %s_%s_%s*.mat in %s', camera, runDate, hourStr, matDir); end
[~, iNew] = max([L.datenum]);  L = L(iNew);
S  = load(fullfile(L.folder, L.name), 'all_celerity_total', 'all_celerity_time_total');
xC = S.all_celerity_total(:,1);  yC = S.all_celerity_total(:,2);
tCname = S.all_celerity_time_total;                                 % file-name clock (as saved)
fIdx   = discretize(tCname, [nameT; nameT(end) + hours(1)]);       % which file each point came from
xmlCorr = seconds(xStart - nameT);                                  % xml - file-name, per file [s]
ok     = ~isnan(fIdx);
tC     = nan(size(tCname));
tC(ok) = seconds(tCname(ok) - t0) + xmlCorr(fIdx(ok));             % xml clock, s after top of hour
enhance = contains(L.name, '_enh');
fprintf('Crest points from %s (enhanced = %d), shifted by +%.3f to +%.3f s onto the xml clock\n', ...
    L.name, enhance, min(xmlCorr), max(xmlCorr));

%% sensor locations and pressure (raw pressure clock, NO lag)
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
[info, icp, beta0] = define_camera_parameters_new(camID);
X = info.X_min:info.X_res:info.X_max;   Y = info.Y_min:info.Y_res:info.Y_max;
[xx, yy] = meshgrid(X, Y);
[U, V]   = meshgrid(0:icp.NU-1, 0:icp.NV-1);
[Uint, Vint] = getUVfromXYZ(xx, yy, zeros(size(xx)), icp, beta0);

%% CNN over the animation window; each output time = middle frame, on the xml clock
UN  = load(unetFile);  net = UN.imgUnet;
FR  = zeros([size(xx) 0], 'uint8');  PR = zeros([size(xx) 0], 'single');  tF = zeros(0, 1);
for j = 1:numel(use)
    i = use(j);
    videoPath = fullfile(videoDir, fileList(i).name);
    try
        vid = VideoReader(videoPath);
    catch
        localPath = fullfile(tempdir, fileList(i).name);
        if ~isfile(localPath); copyfile(videoPath, localPath); end
        vid = VideoReader(localPath);
    end
    dt = 1 / vid.FrameRate;
    if enhance                                                      % MAIN_FLOW sets the threshold on frame 1 of each file
        vid.CurrentTime = 0;
        r1 = interp2(U, V, double(rgb2gray(readFrame(vid))), Uint, Vint, 'linear', nan);
        foam_th = water_foam_threshold(r1(~isnan(r1)), 0);
    end
    t1 = max(tStart - vStart(i), 0);   t2 = min(tEnd - vStart(i), vid.Duration);   % window inside this file
    vid.CurrentTime = max(t1 - 2*dt, 0);                            % 2 frames early to fill the 3-frame stack
    win = cell(1,3);  wt = nan(1,3);  f = 0;
    fprintf('%s: CNN on %.2f-%.2f s after the top of the hour (xml clock) ... ', fileList(i).name, vStart(i) + t1, vStart(i) + t2);  tic
    while hasFrame(vid) && vid.CurrentTime <= t2
        tc   = vid.CurrentTime;                                     % time inside the file, read BEFORE readFrame
        rect = interp2(U, V, double(rgb2gray(readFrame(vid))), Uint, Vint, 'linear', nan);  f = f + 1;
        if enhance; rect = 255 ./ (1 + exp(-3*pi/2 * (rect - foam_th) / (255 - foam_th))); end
        win = [win(2:3) {rect}];  wt = [wt(2:3) tc];
        if f < 3 || wt(2) < t1; continue; end
        lbl = activations(net, cat(3, win{:}), 'f1trans');
        FR(:,:,end+1) = uint8(win{2});  PR(:,:,end+1) = lbl(:,:,3);  %#ok<SAGROW>
        tF(end+1,1)   = vStart(i) + wt(2);                          % XML TIME of the middle frame %#ok<SAGROW>
    end
    fprintf('%d frames, %.0f s\n', nnz(tF > vStart(i) + t1 - dt), toc);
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

%% local function: '2013-10-01T15:00:08.709507Z' (UTC) -> unzoned local datetime
function t = xml2local(s, tz)
s = regexprep(s, 'Z$', '');
t = datetime(s, 'InputFormat', 'yyyy-MM-dd''T''HH:mm:ss.SSSSSS', 'TimeZone', 'UTC');
t.TimeZone = tz;   t.TimeZone = '';                                 % convert to local, then drop the zone
end