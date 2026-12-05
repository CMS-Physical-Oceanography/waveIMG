% Single-frame vector diagnostic, two panels for one frame:
%   top    = UNET breaking probability map, crest widths, celerity vectors
%   bottom = background video frame, padded crests, Fbr vectors
%   both   = depth contours from the celerity-derived (remote) bathymetry for the hour
% Stand-alone: loads one processed run; the probability map is recomputed with the UNET for the chosen frame.

% cel vectors, crest widths, depth contours, over prob map diagnostic plot ***

%% USER INPUT
diag_frame_idx = 100;           % which frame to plot: index into the frames of the last video file of the hour

runDate    = '20131002';        % yyyymmdd of the video run
hourStr    = '1200';            % hhmm
surveyDate = '20131002';        % yyyymmdd of the bathy survey (depth used for Fbr)
year_str   = '2013';
camera     = 'rod13';

diag_max_crests = 8;      % draw only the N lo2ngest crests of the frame
diag_vec_scale  = 15;      % [m of arrow per m s^-2 of Fbr]
cel_vec_scale   = 2;      % [m of arrow per m/s of celerity]
F_ref           = 0.5;    % [m s^-2] length of the Fbr reference arrow
c_ref           = 5;      % [m/s] length of the celerity reference arrow
ref_pos_top     = [0.05 0.85];   % reference arrow position, fraction of panel as seen [horizontal vertical]; [0 0] = bottom-left
ref_pos_bot     = [0.02 0.75];
diag_vec_stride = 2;      % draw every Nth vector so the crest stays readable
width_stride    = 1;      % draw every Nth crest-width bar
xs_pad          = 15;     % [m] cross-shore margin above/below the crests (smaller = wider, shorter panels)
as_pad          = 15;     % [m] alongshore margin left/right of the crests

% --- remote bathymetry contours (celerity inversion, same as bathy_inversion_plots.m) ---
bathy_bin          = 5;          % [m] bin size
bathy_min_pts      = 10;         % min celerity points per bin
bathy_levels       = 0:0.25:4;    % [m] contour levels of depth below NAVD88
bathy_smooth       = 3;          % moving-mean window in bins (1 = no smoothing)
bathy_speed_filter = true;       % true: drop c outside [c_speed_min c_speed_max] before binning
bathy_col          = [0.95 0.7 0.15];

g           = 9.81;
theta_r     = deg2rad(15);   % roller angle
h_min       = 0.25;          % m, exclude shallower points (Fbr ~ 1/h blows up)
c_speed_min = 1;             % m/s, exclude unrealistic celerity values
c_speed_max = 7;

max_match_dist      = 2;     % m, max distance between a celerity point and its crest-width point
max_crest_link_dist = 10;    % m, beyond this gap a traced crest ends
crest_pad_dist      = 2;     % m, distance of the Fbr = 0 pad point beyond each crest end
min_pts             = 5;     % min matched Fbr points for a crest to be drawn
min_L               = 3;     % m, min along-crest span of the measured points (before padding)
survey_max_gap      = 15;    % m, discard interpolated depth farther than this from any survey point



width_normal    = true;   % true: convert the stored cross-shore width to width along propagation, W*cos(theta), for the bars AND Fbr

%% paths
dataRoot  = '/Users/prezleystrait/Library/CloudStorage/OneDrive-UNC-Wilmington/rips_onedrive/NSF_Eddies';
matDir    = fullfile(dataRoot, 'mat_data');
tideFile  = fullfile(dataRoot, 'data', 'tide_duck', sprintf('duck_waterLvls%s.csv', year_str));
buoyFile  = fullfile(dataRoot, 'data', 'buoy_data', sprintf('%s_buoyHsDuck.txt', year_str));
svyFile   = fullfile(dataRoot, 'data', 'bathy_surveys', sprintf('RODDebbieTimeLagFix_%s.xyz', surveyDate));
unetFile  = '/Users/prezleystrait/git/waveIMG/mat_data/imgUnet_v0.mat';   % same UNET as wave_front_from_IMG_UNET

%% tide and mean wave period for the hour
t0 = datetime([runDate hourStr], 'InputFormat', 'yyyyMMddHHmm');

Ttide    = readtable(tideFile, 'TextType', 'string');
tideTime = datetime(Ttide.Date, 'InputFormat', 'yyyy/MM/dd') + duration(Ttide.Time_LST_LDT_, 'InputFormat', 'hh:mm');
tide     = mean(Ttide.Verified_m_(tideTime >= t0 & tideTime < t0 + hours(1)), 'omitnan');

Tb = readtable(buoyFile, detectImportOptions(buoyFile, 'NumHeaderLines', 2));
buoyTime = datetime(Tb{:,1}, Tb{:,2}, Tb{:,3}, Tb{:,4}, Tb{:,5}, 0);
APD = Tb{:,11};  APD(APD >= 99) = NaN;                       % average wave period; 99 = NDBC missing flag
T_mean = mean(APD(buoyTime >= t0 & buoyTime < t0 + hours(1)), 'omitnan');
if isnan(tide) || isnan(T_mean); error('No tide or buoy period for %s %s.', runDate, hourStr); end

%% load processed video output (newest match; also looks in local_runs)
Lf = [dir(fullfile(matDir, sprintf('%s_%s_%s*.mat', camera, runDate, hourStr)))
      dir(fullfile(matDir, 'local_runs', sprintf('%s_%s_%s*.mat', camera, runDate, hourStr)))];
if isempty(Lf); error('No mat file for %s_%s_%s in %s', camera, runDate, hourStr, matDir); end
[~, iNew] = max([Lf.datenum]);
S = load(fullfile(Lf(iNew).folder, Lf(iNew).name), 'all_celerity_total', 'all_celerity_time_total', ...
    'all_crest_width_pts_total', 'all_crest_width_time_total', ...
    'fileStartStamp', 'frameTimes', 'numberVideoFrames', 'rectified_frames', 'X', 'Y');

%% remote bathymetry for the hour: depth = mean(c)^2/g - tide in bins (as in the inversion script)
Ch = S.all_celerity_total;                                  % every celerity point of the hour
if bathy_speed_filter
    Ch = Ch(Ch(:,5) > c_speed_min & Ch(:,5) < c_speed_max, :);
end
bx_edges = min(Ch(:,1)) : bathy_bin : max(Ch(:,1)) + bathy_bin;
by_edges = min(Ch(:,2)) : bathy_bin : max(Ch(:,2)) + bathy_bin;
bx = bx_edges(1:end-1) + bathy_bin/2;
by = by_edges(1:end-1) + bathy_bin/2;
xi = discretize(Ch(:,1), bx_edges);  yi = discretize(Ch(:,2), by_edges);
ok = ~isnan(xi) & ~isnan(yi);
c_mean = accumarray([yi(ok) xi(ok)], Ch(ok,5), [numel(by) numel(bx)], @mean, NaN);
c_cnt  = accumarray([yi(ok) xi(ok)], 1,        [numel(by) numel(bx)]);
c_mean(c_cnt < bathy_min_pts) = NaN;
depth_remote = c_mean.^2 / g - tide;                        % depth below NAVD88 [m]
if bathy_smooth > 1
    depth_remote = smoothdata2(depth_remote, 'movmean', bathy_smooth, 'omitnan') .* ~isnan(depth_remote) ./ ~isnan(depth_remote);   % smooth, keep NaN gaps
end

%% pick the frame
% rectified_frames holds the LAST video file of the hour, so only its frames can be drawn
frame_times_abs = S.fileStartStamp + seconds(S.frameTimes(2:S.numberVideoFrames+1));

C  = S.all_celerity_total;                 % [x, y, cx, cy, c]
tC = S.all_celerity_time_total(:);
keep = C(:,5) > c_speed_min & C(:,5) < c_speed_max & tC >= min(frame_times_abs) & tC <= max(frame_times_abs);
C  = C(keep,:);  tC = tC(keep);
W  = S.all_crest_width_pts_total;          % [x, y, width]
tW = S.all_crest_width_time_total(:);

% frames that have at least one celerity point with a matched crest width
frames = unique(tC);
has_match = false(size(frames));
for k = 1:numel(frames)
    w = W(tW == frames(k), :);
    if isempty(w); continue; end
    [nn, d] = knnsearch(w(:,1:2), C(tC == frames(k), 1:2));
    has_match(k) = any(d <= max_match_dist & w(nn,3) > 0);
end
frames = frames(has_match);
if isempty(frames); error('No matched crest points in the last video file.'); end
diag_time = frames(min(diag_frame_idx, numel(frames)));
rf = find(frame_times_abs == diag_time, 1);

%% points of that frame: crest ID, along-crest order, crest width, depth, Fbr
w = W(tW == diag_time, :);
P = C(tC == diag_time, :);
[crestID_w, s_w] = trace_crest_paths(w(:,1), w(:,2), max_crest_link_dist);   % trace the width cloud into crests
[nn, d] = knnsearch(w(:,1:2), P(:,1:2));                                     % snap celerity points onto it
m = d <= max_match_dist & w(nn,3) > 0;
P = P(m,:);  nn = nn(m);

x = P(:,1);  y = P(:,2);  c = P(:,5);
Wd      = w(nn,3);                         % crest width at each point
Fdir    = atan2(P(:,4), -abs(P(:,3)));     % Fbr direction = celerity direction, forced onshore (-x)
cmag = hypot(P(:,3), P(:,4));
ux   = -abs(P(:,3)) ./ cmag;               % unit propagation direction, onshore (-x)
uy   =  P(:,4)      ./ cmag;
if width_normal
    Wd = Wd .* abs(ux);                    % cross-shore extent -> width along propagation (cos(theta) = |ux|)
end
crestID = crestID_w(nn);
s_along = s_w(nn);

% survey water depth, h = tide - NAVD88 bed elevation
sv = readmatrix(svyFile, 'FileType', 'text');
sv = sv(all(isfinite(sv(:,1:3)), 2), 1:3);
zb = scatteredInterpolant(sv(:,1), sv(:,2), sv(:,3), 'linear', 'none');
h  = tide - zb(x, y);
[~, d_sv] = knnsearch(sv(:,1:2), [x y]);
h(d_sv > survey_max_gap) = NaN;

F = 0.9*g/T_mean * 0.11*tan(theta_r)*sec(theta_r) * Wd.^2 ./ (c .* h);       % Fbr (Duncan 1981)

%% build each padded crest
D = struct('x',{},'y',{},'xm',{},'ym',{},'F',{},'dir',{},'cx',{},'cy',{},'ux',{},'uy',{},'W',{},'L',{});for id = unique(crestID)'
    cm = find(crestID == id);
    [~, ord] = sort(s_along(cm));
    cm = cm(ord);
    cm = cm(isfinite(F(cm)) & h(cm) > h_min);
    if numel(cm) < max(min_pts, 2); continue; end
    cx = x(cm);  cy = y(cm);
    if sum(hypot(diff(cx), diff(cy))) < min_L; continue; end

    % pad: Fbr = 0 point one crest_pad_dist beyond each end
    e1 = [cx(1)-cx(2),       cy(1)-cy(2)];        e1 = e1 / max(norm(e1), eps);
    e2 = [cx(end)-cx(end-1), cy(end)-cy(end-1)];  e2 = e2 / max(norm(e2), eps);
    xp = [cx(1)+crest_pad_dist*e1(1); cx; cx(end)+crest_pad_dist*e2(1)];
    yp = [cy(1)+crest_pad_dist*e1(2); cy; cy(end)+crest_pad_dist*e2(2)];

        D(end+1) = struct('x',xp, 'y',yp, 'xm',cx, 'ym',cy, 'F',F(cm), 'dir',Fdir(cm), ...
        'cx',-abs(P(cm,3)), 'cy',P(cm,4), 'ux',ux(cm), 'uy',uy(cm), 'W',Wd(cm), ...
        'L',sum(hypot(diff(xp), diff(yp))));   % celerity forced onshore (-x)
end
if isempty(D); error('No crests passed the filters in frame index %d; change diag_frame_idx.', diag_frame_idx); end

[~, ordL] = sort([D.L], 'descend');
D = D(ordL(1:min(diag_max_crests, numel(D))));

%% UNET breaking probability for this frame (not saved by MAIN_FLOW_RECENT, so recomputed here)
% MAIN_FLOW stack k = rectified frames k, k+1, k+2, and rectified_frames{k} holds the middle one,
% so the stack for rectified_frames{rf} is rectified_frames{rf-1}, {rf}, {rf+1}.
nR   = numel(S.rectified_frames);
idx3 = min(max(rf + [-1 0 1], 1), nR);                  % first/last frame of the file: reuse the middle frame
IMG  = cat(3, double(S.rectified_frames{idx3(1)}), double(S.rectified_frames{idx3(2)}), double(S.rectified_frames{idx3(3)}));
IMG(repmat(all(IMG == 0, 3), 1, 1, 3)) = NaN;           % off-grid pixels were NaN before the uint8 storage

U      = load(unetFile);
inSize = U.imgUnet.Layers(1).InputSize;
[Ny, Nx, ~] = size(IMG);
if isequal([Ny Nx], inSize(1:2))
    lbl  = activations(U.imgUnet, IMG, 'f1trans');
    prob = lbl(:,:,3);
else                                                    % same resize as wave_front_from_IMG_UNET, then back onto X, Y
    lbl  = activations(U.imgUnet, imresize(IMG, inSize(1:2)), 'f1trans');
    prob = imresize(lbl(:,:,3), [Ny Nx]);
end
prob(isnan(IMG(:,:,2))) = NaN;

%% plot 2 panel: fbr variables and Fbr...
% ccols = lines(numel(D));
% allx  = vertcat(D.x);  ally = vertcat(D.y);
% xl    = [min(allx) max(allx)] + [-xs_pad xs_pad];
% yl    = [min(ally) max(ally)] + [-as_pad as_pad];
% 
% figure;    % nearly full screen width
% tl = tiledlayout(2,1,'TileSpacing','tight','Padding','compact');
% 
% % ---- top: probability map, depth contours, crest widths, celerity vectors ----
% axP = nexttile; hold(axP,'on')
% hp = imagesc(axP, S.X, S.Y, prob);
% set(hp, 'AlphaData', ~isnan(prob))
% colormap(axP, gray); clim(axP, [0 1])
% cb = colorbar(axP); cb.Label.String = 'Breaking probability'; cb.Layout.Tile = 'east';
% hB = draw_depth_contours(axP, bx, by, depth_remote, bathy_levels, bathy_col);
% for k = 1:numel(D)
%     iw = 1:width_stride:numel(D(k).xm);
%     hw = D(k).W(iw)/2;                                          % half width
%     xb = [D(k).xm(iw) - hw.*D(k).ux(iw), D(k).xm(iw) + hw.*D(k).ux(iw), nan(numel(iw),1)]';   % bar along propagation
%     yb = [D(k).ym(iw) - hw.*D(k).uy(iw), D(k).ym(iw) + hw.*D(k).uy(iw), nan(numel(iw),1)]';
%     hW = plot(axP, xb(:), yb(:), '-', 'Color', [0 0.75 0.95], 'LineWidth', 1);
%     qi = 1:diag_vec_stride:numel(D(k).xm);
%     hC = quiver(axP, D(k).xm(qi), D(k).ym(qi), cel_vec_scale*D(k).cx(qi), cel_vec_scale*D(k).cy(qi), 0, ...
%         'Color', [0.85 0.1 0.1], 'LineWidth', 0.8, 'MaxHeadSize', 0.3);
% end
% legend(axP, [hW hC], {'crest width', 'celerity'}, 'Location', 'northeast')
% axis(axP, 'equal'); grid(axP,'on'); box(axP,'on')
% xlim(axP, xl);  ylim(axP, yl)
% xlabel(axP,'Cross-shore [m]'); ylabel(axP,'Alongshore [m]')
% title(axP, 'Breaking probability, crest widths and celerity vectors')
% view(axP, [-90 90])
% add_ref_arrow(axP, xl, yl, cel_vec_scale, c_ref, sprintf('%g m/s', c_ref), [0.85 0.1 0.1], ref_pos_top)
% 
% % ---- bottom: background frame, depth contours, padded crests, Fbr vectors ----
% axF = nexttile; hold(axF,'on')
% if ~isempty(S.rectified_frames{rf})
%     bg_rgb = ind2rgb(gray2ind(mat2gray(double(S.rectified_frames{rf})), 256), bone(256));
%     bgh = imagesc(axF, S.X, S.Y, bg_rgb);
%     set(bgh, 'AlphaData', 0.5)
% end
% for k = 1:numel(D)
%     plot(axF, D(k).x, D(k).y, '-', 'Color', ccols(k,:), 'LineWidth', 1.5)                                   % padded crest path
%     plot(axF, D(k).x([1 end]), D(k).y([1 end]), 'x', 'Color', ccols(k,:), 'MarkerSize', 8, 'LineWidth', 1.5)   % Fbr = 0 pad points
%     qi = 1:diag_vec_stride:numel(D(k).xm);
%     hF = quiver(axF, D(k).xm(qi), D(k).ym(qi), diag_vec_scale*D(k).F(qi).*cos(D(k).dir(qi)), ...
%         diag_vec_scale*D(k).F(qi).*sin(D(k).dir(qi)), 0, ...
%         'Color', [0 .3 0], 'LineWidth', 0.8, 'MaxHeadSize', 0.3);
% end
% legend(axF, [hF], {'F_{br}'}, 'Location', 'northeast')
% axis(axF, 'equal'); grid(axF,'on'); box(axF,'on')
% xlim(axF, xl);  ylim(axF, yl)
% xlabel(axF,'Cross-shore [m]'); ylabel(axF,'Alongshore [m]')
% title(axF, 'F_{br} vectors')
% view(axF, [-90 90])
% add_ref_arrow(axF, xl, yl, diag_vec_scale, F_ref, sprintf('%g m s^{-2}', F_ref), [0 .3 0], ref_pos_bot)
% 
% linkaxes([axP axF], 'xy')
% title(tl, sprintf('Single-frame diagnostic - %s', string(diag_time)), 'FontSize', 14)

%% plot
allx  = vertcat(D.x);  ally = vertcat(D.y);
xl    = [min(allx) max(allx)] + [-xs_pad xs_pad];
yl    = [min(ally) max(ally)] + [-as_pad as_pad];

figure;
axP = axes; hold(axP,'on')
hp = imagesc(axP, S.X, S.Y, prob);
set(hp, 'AlphaData', ~isnan(prob))
colormap(axP, gray); clim(axP, [0 1])
cb = colorbar(axP); cb.Label.String = 'Breaking probability';
hB = draw_depth_contours(axP, bx, by, depth_remote, bathy_levels, bathy_col);
for k = 1:numel(D)
    iw = 1:width_stride:numel(D(k).xm);
    hw = D(k).W(iw)/2;                                          % half width
    xb = [D(k).xm(iw) - hw.*D(k).ux(iw), D(k).xm(iw) + hw.*D(k).ux(iw), nan(numel(iw),1)]';   % bar along propagation
    yb = [D(k).ym(iw) - hw.*D(k).uy(iw), D(k).ym(iw) + hw.*D(k).uy(iw), nan(numel(iw),1)]';
    hW = plot(axP, xb(:), yb(:), '-', 'Color', [0 0.75 0.95], 'LineWidth', 1);
    qi = 1:diag_vec_stride:numel(D(k).xm);
    hC = quiver(axP, D(k).xm(qi), D(k).ym(qi), cel_vec_scale*D(k).cx(qi), cel_vec_scale*D(k).cy(qi), 0, ...
        'Color', [0.85 0.1 0.1], 'LineWidth', 0.8, 'MaxHeadSize', 0.3);
end
legend(axP, [hW hC], {'crest width', 'celerity'}, 'Location', 'northeast')
grid(axP,'on'); box(axP,'on')
xlim(axP, xl);  ylim(axP, yl)
xlabel(axP,'Cross-shore [m]'); ylabel(axP,'Alongshore [m]')
% title(axP, {sprintf('Single-frame diagnostic - %s', string(diag_time)), ...
%     'Breaking probability, crest widths and celerity vectors'})
title('Single Frame: Celerity Vectors, Crest Widths, and Breaking Probability', FontSize=14)
view(axP, [-90 90])
add_ref_arrow(axP, xl, yl, cel_vec_scale, c_ref, sprintf('%g m/s', c_ref), [0.85 0.1 0.1], ref_pos_top)

axis(axP, 'equal')
ylim([705 897]); xlim([110 175])


%% LOCAL FUNCTIONS

function hc = draw_depth_contours(ax, bx, by, depth, levels, col)
% DRAW_DEPTH_CONTOURS  Labelled depth contours of the binned remote bathymetry.
[Cm, hc] = contour(ax, bx, by, depth, levels, 'LineColor', col, 'LineWidth', 0.9);
clabel(Cm, hc, 'FontSize', 7, 'Color', col, 'LabelSpacing', 300)
end

function add_ref_arrow(ax, xl, yl, scale, val, lbl, col, pos)
% ADD_REF_ARROW  Reference vector of length scale*val [m] on a rotated (view [-90 90]) map.
% pos = [horizontal vertical] position of the arrow's start, as fractions of the panel
%       as seen on screen: [0 0] = bottom-left, [1 1] = top-right.
% Same scale as the plotted vectors (quiver with no autoscaling), so lengths compare directly.
if nargin < 8; pos = [0.02 0.75]; end      % default: top-left
Lr = scale * val;                          % arrow length in metres
x0 = xl(1) + pos(2)*diff(xl);              % screen vertical   -> cross-shore (x)
y0 = yl(2) - pos(1)*diff(yl);              % screen horizontal -> alongshore (y increases to the left)
quiver(ax, x0, y0, 0, -Lr, 0, 'Color', col, 'LineWidth', 1.5, 'MaxHeadSize', 0.6, ...
    'HandleVisibility', 'off')             % arrow points to the right on screen
text(ax, x0 + 0.12*diff(xl), y0 - Lr/2, lbl, 'Color', col, 'FontWeight', 'bold', ...
    'HorizontalAlignment', 'center', 'BackgroundColor', 'w', 'Margin', 1)
end

function [crestID, s] = trace_crest_paths(x, y, max_link_dist)
% TRACE_CREST_PATHS  Along-crest order for an unorganized (x,y) point cloud
% that may contain several separate crests. Each point is chained to its
% nearest not-yet-used neighbor; a crest ends where no neighbor lies within
% max_link_dist, or where the nearest neighbor would reverse the direction of
% travel already established along that crest. Each crest's arclength s is
% oriented to increase with y.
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

    for dir_sign = [1 -1]      % grow forward from the seed, then backward
        cur     = seed;
        run_dir = [];
        while true
            cand = find(~visited);
            if isempty(cand); break; end
            d = hypot(x(cand)-x(cur), y(cand)-y(cur));
            [dmin, k] = min(d);
            if dmin > max_link_dist; break; end
            nxt  = cand(k);
            step = [x(nxt)-x(cur), y(nxt)-y(cur)] / max(dmin, eps);
            if ~isempty(run_dir) && dot(step, run_dir) < 0
                break   % next nearest point is back the way we came -- crest end
            end
            run_dir = step;
            if dir_sign == 1
                chain = [chain; nxt];
            else
                chain = [nxt; chain];
            end
            visited(nxt) = true;
            cur = nxt;
        end
    end

    if y(chain(1)) > y(chain(end))
        chain = flipud(chain);   % keep s increasing with y
    end

    cx  = x(chain); cy = y(chain);
    arc = [0; cumsum(hypot(diff(cx), diff(cy)))];
    crestID(chain) = curID;
    s(chain)       = arc;
end
end