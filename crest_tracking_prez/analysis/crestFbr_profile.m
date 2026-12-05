% CREST_NORM_FBR_PROFILES  Crest-normalized breaking-force profile Fbr(zeta) and along-crest curl(Fbr)(zeta).
%   zeta = s/L, s = arclength along the PADDED crest (Fbr = 0 pad point one crest_pad_dist beyond each end),
%   L = padded crest length, so zeta = 0 and 1 are the pad points. s increases with alongshore y (trace_crest_paths).
%
%   Figs 1..n : one per frame in diag_frames.  Left = background frame, padded crests, Fbr vectors.
%               Right = Fbr(zeta) (top) and curl(zeta) (bottom) of each crest in that frame, same colors as the map.
%   Last fig  : hour-averaged <Fbr>(zeta); curl taken from the AVERAGED profile:  curl = (1/L_ref) d<Fbr>/dzeta
%
% Stand-alone: loads one processed run (MAIN_FLOW_RECENT output), tide, buoy period and (optionally) the survey.

%% USER INPUT
diag_frames = {600, 700, 800};   % frame indices for the diagnostic figures (index into the frames of the LAST video
                                % file of the hour that have at least one crest passing the filters)

runDate    = '20131002';        % yyyymmdd of the video run
hourStr    = '1200';            % hhmm
surveyDate = '20131002';        % yyyymmdd of the bathy survey (only used when h_source = 'survey')
year_str   = '2013';
camera     = 'rod13';

h_source     = 'remote';        % 'survey' (h = tide - z_bed) or 'remote' (h = c^2/g)
width_normal = true;            % true: crest width along propagation, W*cos(theta)

nZ          = 51;               % points on the zeta grid (dzeta = 1/(nZ-1))
ens_stride  = 1;                % use every Nth frame for the hour average
L_ref_type  = 'mean';           % 'mean' or 'median' crest length used to convert d<Fbr>/dzeta to a curl [s^-2]

out_nstd    = 2;                % drop crests whose peak Fbr or peak |curl| is more than this many std from the hour mean
n_faint     = 80;               % number of individual crest profiles drawn (random sample); all crests are still averaged
faded_alpha = 0.2;             % opacity of the drawn profiles (lower = fainter)


diag_max_crests = 7;            % draw only the N longest crests per diagnostic frame
diag_vec_scale  = 10;           % [m of arrow per m s^-2 of Fbr]
diag_vec_stride = 1;            % draw every Nth vector
F_ref           = 0.5;          % [m s^-2] reference arrow length
ref_pos         = [0.02 0.75];  % reference arrow position, fraction of the panel as seen [horizontal vertical]
xs_pad          = 15;           % [m] cross-shore margin around the crests
as_pad          = 15;           % [m] alongshore margin around the crests

g              = 9.81;
theta_r        = deg2rad(15);   % roller angle
h_min          = 0.25;          % m, exclude shallower points (Fbr ~ 1/h blows up)
c_speed_min    = 1;             % m/s
c_speed_max    = 7;
max_match_dist      = 2;        % m, celerity point -> crest-width point snap distance
max_crest_link_dist = 10;       % m, beyond this gap a traced crest ends
crest_pad_dist      = 1;        % m, Fbr = 0 pad point distance beyond each crest end
min_pts             = 5;        % min matched Fbr points for a crest to count
min_L               = 3;        % m, min along-crest span of the measured points (before padding)
survey_max_gap      = 15;       % m, discard interpolated depth farther than this from any survey point
survey_pad_xy       = 25;       % m, only survey points within this distance of the celerity points are used

%% paths
dataRoot = '/Users/prezleystrait/Library/CloudStorage/OneDrive-UNC-Wilmington/rips_onedrive/NSF_Eddies';
matDir   = fullfile(dataRoot, 'mat_data');
tideFile = fullfile(dataRoot, 'data', 'tide_duck', sprintf('duck_waterLvls%s.csv', year_str));
buoyFile = fullfile(dataRoot, 'data', 'buoy_data', sprintf('%s_buoyHsDuck.txt', year_str));

%% tide and mean wave period for the hour
t0 = datetime([runDate hourStr], 'InputFormat', 'yyyyMMddHHmm');
dateTimeLabel = sprintf('%s, %s', datestr(t0, 'mm/dd/yyyy'), hourStr);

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
fprintf('Loading %s\n', Lf(iNew).name);
S = load(fullfile(Lf(iNew).folder, Lf(iNew).name), 'all_celerity_total', 'all_celerity_time_total', ...
    'all_crest_width_pts_total', 'all_crest_width_time_total', ...
    'fileStartStamp', 'frameTimes', 'numberVideoFrames', 'rectified_frames', 'X', 'Y');

%% celerity + crest-width points for the whole hour
C  = S.all_celerity_total;                    % [x, y, cx, cy, c]
tC = S.all_celerity_time_total(:);
ok = C(:,5) > c_speed_min & C(:,5) < c_speed_max;
C  = C(ok,:);  tC = tC(ok);
Wp = S.all_crest_width_pts_total;             % [x, y, width]
tW = S.all_crest_width_time_total(:);

%% water depth at every celerity point
switch h_source
    case 'survey'
        surveyDir = fullfile(dataRoot, 'data', 'bathy_surveys');
        switch year_str
            case '2013';          svyPattern = sprintf('RODDebbieTimeLagFix_%s.xyz', surveyDate);
            case {'2018','2021'}; svyPattern = sprintf('FRF_%s_*.csv', surveyDate);
            otherwise;            error('Add a survey filename pattern for year %s', year_str);
        end
        SVY = dir(fullfile(surveyDir, svyPattern));
        if isempty(SVY); error('No survey file matching %s in %s', svyPattern, surveyDir); end
        [~, svyName] = fileparts(SVY(1).name);
        svyData = readmatrix(fullfile(SVY(1).folder, SVY(1).name), 'FileType', 'text', 'NumHeaderLines', 0);
        if startsWith(svyName, 'RODDebbie')
            sv_x = svyData(:,1);  sv_y = svyData(:,2);  sv_z = svyData(:,3);
        elseif startsWith(svyName, 'FRF_')
            sv_x = svyData(:,8);  sv_y = svyData(:,9);  sv_z = svyData(:,10);
        else
            error('Unknown survey format: %s', svyName);
        end
        sv_ok = isfinite(sv_x) & isfinite(sv_y) & isfinite(sv_z) & ...
            sv_x >= min(C(:,1))-survey_pad_xy & sv_x <= max(C(:,1))+survey_pad_xy & ...
            sv_y >= min(C(:,2))-survey_pad_xy & sv_y <= max(C(:,2))+survey_pad_xy;
        sv_x = sv_x(sv_ok);  sv_y = sv_y(sv_ok);  sv_z = sv_z(sv_ok);
        zb    = scatteredInterpolant(sv_x, sv_y, sv_z, 'linear', 'none');
        h_all = tide - zb(C(:,1), C(:,2));                         % water depth (tide is NAVD88)
        [~, d_sv] = knnsearch([sv_x sv_y], C(:,1:2));
        h_all(d_sv > survey_max_gap) = NaN;
    case 'remote'
        h_all = C(:,5).^2 / g;
    otherwise
        error('h_source must be ''survey'' or ''remote''.');
end
P_all = [C h_all];                                                  % [x, y, cx, cy, c, h]

%% group both point sets by frame
[uf, iFirst, gC] = unique(posixtime(tC));
tFrame = tC(iFirst);
idxC   = accumarray(gC, (1:numel(gC))', [numel(uf) 1], @(v){v}, {[]});
[uw, ~, gW] = unique(posixtime(tW));
idxW   = accumarray(gW, (1:numel(gW))', [numel(uw) 1], @(v){v}, {[]});
[hasW, locW] = ismember(uf, uw);

% rectified_frames holds the LAST video file of the hour, so only its frames can be drawn
frame_times_abs = S.fileStartStamp + seconds(S.frameTimes(2:S.numberVideoFrames+1));
in_last = ismember(tFrame, frame_times_abs);
use_ens = mod((0:numel(uf)-1)', ens_stride) == 0;

%% build padded, normalized crests for every frame
zgrid = linspace(0, 1, nZ);
par = struct('zgrid', zgrid, 'Fcoef', 0.9*g/T_mean * 0.11*tan(theta_r)*sec(theta_r), ...
    'h_min', h_min, 'max_match_dist', max_match_dist, 'max_crest_link_dist', max_crest_link_dist, ...
    'crest_pad_dist', crest_pad_dist, 'min_pts', min_pts, 'min_L', min_L, 'width_normal', width_normal);

t_build = tic;
Dall = cell(numel(uf), 1);
for f = 1:numel(uf)
    if ~hasW(f) || ~(use_ens(f) || in_last(f)); continue; end
    Dall{f} = frame_crests(P_all(idxC{f},:), Wp(idxW{locW(f)},:), par);
end
fprintf('Crest tracing / normalization over %d frames: %.1f s\n', numel(uf), toc(t_build));

%% DIAGNOSTIC FIGURES: one per requested frame
diag_pool = find(in_last & ~cellfun(@isempty, Dall));
if isempty(diag_pool); error('No crests passed the filters in the last video file.'); end

for k = 1:numel(diag_frames)
    fi = diag_frames{k};
    if fi > numel(diag_pool)
        warning('diag frame %d > %d available frames; using the last one.', fi, numel(diag_pool));
        fi = numel(diag_pool);
    end
    f = diag_pool(fi);
    D = Dall{f};
    [~, ordL] = sort([D.L], 'descend');
    D = D(ordL(1:min(diag_max_crests, numel(D))));
    ccols = lines(numel(D));
    rf = find(frame_times_abs == tFrame(f), 1);

    allx = vertcat(D.x);  ally = vertcat(D.y);
    xl = [min(allx) max(allx)] + [-xs_pad xs_pad];
    yl = [min(ally) max(ally)] + [-as_pad as_pad];

    figure;
    tl = tiledlayout(2, 2, 'TileSpacing', 'compact', 'Padding', 'compact');

    % ---- left: background frame, padded crests, Fbr vectors ----
    axM = nexttile(1, [2 1]); hold(axM, 'on')
    if ~isempty(rf) && ~isempty(S.rectified_frames{rf})
        bg_rgb = ind2rgb(gray2ind(mat2gray(double(S.rectified_frames{rf})), 256), bone(256));
        bgh = imagesc(axM, S.X, S.Y, bg_rgb);
        set(bgh, 'AlphaData', 0.5)
    end
    for j = 1:numel(D)
        plot(axM, D(j).x, D(j).y, '-', 'Color', ccols(j,:), 'LineWidth', 1.5)                                  % padded crest
        plot(axM, D(j).x([1 end]), D(j).y([1 end]), 'x', 'Color', ccols(j,:), 'MarkerSize', 8, 'LineWidth', 1.5) % Fbr = 0 pads
        qi = 1:diag_vec_stride:numel(D(j).xm);
        hF = quiver(axM, D(j).xm(qi), D(j).ym(qi), diag_vec_scale*D(j).F(qi).*cos(D(j).dir(qi)), ...
            diag_vec_scale*D(j).F(qi).*sin(D(j).dir(qi)), 0, ...
            'Color', [0 .3 0], 'LineWidth', 0.8, 'MaxHeadSize', 0.3);
        text(axM, D(j).x(end), D(j).y(end), sprintf(' #%d', j), 'Color', ccols(j,:), ...
            'FontWeight', 'bold', 'FontSize', 10)                                                              % label at zeta = 1
    end
    legend(axM, hF, {'F_{br}'}, 'Location', 'northeast')
    axis(axM, 'equal'); grid(axM, 'on'); box(axM, 'on')
    xlim(axM, xl);  ylim(axM, yl)
    xlabel(axM, 'Cross-shore [m]'); ylabel(axM, 'Alongshore [m]')
    title(axM, 'Crests and F_{br} vectors (label at \zeta = 1 end, x = pad points)')
    view(axM, [-90 90])
    add_ref_arrow(axM, xl, yl, diag_vec_scale, F_ref, sprintf('%g m s^{-2}', F_ref), [0 .3 0], ref_pos)

    % ---- right: crest-normalized profiles (x reversed so zeta runs the same way as the rotated map) ----
    axF = nexttile(2); hold(axF, 'on')
    for j = 1:numel(D)
        plot(axF, zgrid, D(j).Fz, '-', 'Color', ccols(j,:), 'LineWidth', 1.5, ...
            'DisplayName', sprintf('#%d  L = %.0f m', j, D(j).L))
    end
    legend(axF, 'Location', 'best')
    xlabel(axF, '\zeta = s/L'); ylabel(axF, 'F_{br} [m s^{-2}]')
    xlim(axF, [0 1]); set(axF, 'XDir', 'reverse'); grid(axF, 'on'); box(axF, 'on')
    title(axF, 'F_{br}(\zeta)')

    axC = nexttile(4); hold(axC, 'on')
    for j = 1:numel(D)
        plot(axC, zgrid, D(j).Cz, '-', 'Color', ccols(j,:), 'LineWidth', 1.5)
    end
    yline(axC, 0, 'k:')
    xlabel(axC, '\zeta = s/L'); ylabel(axC, '\nabla\times F_{br} [s^{-2}]')
    xlim(axC, [0 1]); set(axC, 'XDir', 'reverse'); grid(axC, 'on'); box(axC, 'on')
    title(axC, '\nabla\times F_{br}(\zeta) = (1/L) dF_{br}/d\zeta')
    linkaxes([axF axC], 'x')

    title(tl, sprintf('Frame %d - %s', fi, string(tFrame(f))), 'FontSize', 14)
end

%% HOUR AVERAGE: average the profiles first, then take the curl of the averaged profile
Fmat = [];  Cmat = [];  Lv = [];
for f = find(use_ens)'
    D = Dall{f};
    if isempty(D); continue; end
    Fmat = [Fmat; vertcat(D.Fz)];
    Cmat = [Cmat; vertcat(D.Cz)];
    Lv   = [Lv;   [D.L]'];
end
if isempty(Fmat); error('No crests in the hour passed the filters.'); end

% ---- outlier screen: one peak value per crest, compared with the mean over all crests ----
pkF   = max(Fmat, [], 2);                    % peak Fbr of each crest
pkC   = max(abs(Cmat), [], 2);               % peak |curl| of each crest (its own L)
isOut = abs(pkF - mean(pkF,'omitnan')) > out_nstd*std(pkF,'omitnan') | ...
        abs(pkC - mean(pkC,'omitnan')) > out_nstd*std(pkC,'omitnan');
fprintf('Outlier screen (%g std): removed %d of %d crests (%.1f %%)\n', out_nstd, nnz(isOut), numel(isOut), 100*mean(isOut));
Fmat = Fmat(~isOut,:);  Cmat = Cmat(~isOut,:);  Lv = Lv(~isOut);
nE   = size(Fmat, 1);

switch L_ref_type
    case 'mean';   L_ref = mean(Lv);
    case 'median'; L_ref = median(Lv);
    otherwise;     error('L_ref_type must be ''mean'' or ''median''.');
end

Fbar = mean(Fmat, 1, 'omitnan');
Cbar = gradient(Fbar, zgrid) / L_ref;        % curl of the hour-averaged profile

fprintf('\n===== HOUR-AVERAGED CREST PROFILES (%s, h = %s) =====\n', dateTimeLabel, h_source)
fprintf('  crests: %d (frame stride %d) | L: mean %.1f m, median %.1f m | L_ref (%s) = %.1f m\n', ...
    nE, ens_stride, mean(Lv), median(Lv), L_ref_type, L_ref)
fprintf('  <Fbr> peak %.3f m s^-2 at zeta = %.2f | curl range [%.4f %.4f] s^-2\n', ...
    max(Fbar), zgrid(find(Fbar == max(Fbar), 1)), min(Cbar), max(Cbar))

% ---- plot ----
bcol = [0.10 0.30 0.80];
gcol = [0.4 0.4 0.4 faded_alpha];            % 4th element = transparency

% LaTeX strings (upright F, br, L, d; zeta stays italic)
Fb_tex = '\overline{\mathrm{F}}_{\mathrm{br}}';
Lb_tex = '\overline{\mathrm{L}}';

rng(1);                                      % same sample every run
ip = randperm(nE, min(n_faint, nE));         % random subset of crests to draw
nP = numel(ip);
zz = repmat([zgrid NaN], nP, 1)';
FF = [Fmat(ip,:) nan(nP,1)]';
CC = [Cmat(ip,:) nan(nP,1)]';

figure;
tl = tiledlayout(2, 1, 'TileSpacing', 'compact', 'Padding', 'compact');

% ---- top: Fbr profile ----
axF = nexttile; hold(axF, 'on')
plot(axF, zz(:), FF(:), '-', 'Color', gcol, 'LineWidth', 0.5)
plot(axF, zgrid, Fbar, '-', 'Color', bcol, 'LineWidth', 2)
xlabel(axF, '\boldmath$\zeta = s/L$', 'Interpreter', 'latex')
ylabel(axF, '\boldmath$\mathrm{F}_{\mathrm{br}}$ \textbf{[m s}$^{-2}$\textbf{]}', 'Interpreter', 'latex');
title(axF, 'Hour-Averaged F_{br}(\zeta) Profile', FontSize=12);
xlim(axF, [0 1]); ylim(axF, [0 0.4])
set(axF, 'XDir', 'reverse'); grid(axF, 'on'); box(axF, 'on')

% ---- bottom: curl of the averaged profile ----
axC = nexttile; hold(axC, 'on')
plot(axC, zz(:), CC(:), '-', 'Color', gcol, 'LineWidth', 0.5)
hC = plot(axC, zgrid, Cbar, '-', 'Color', bcol, 'LineWidth', 2);
yline(axC, 0, 'k:')
legend(axC, hC, ['\boldmath$(1/' Lb_tex ')\,\mathrm{d}' Fb_tex '/\mathrm{d}\zeta$'], ...
    'Interpreter', 'latex', 'Location', 'best')
xlabel(axC, '\boldmath$\zeta = s/L$', 'Interpreter', 'latex')
ylabel(axC, '\boldmath$\nabla\times\mathrm{F}_{\mathrm{br}}$ \textbf{[s}$^{-2}$\textbf{]}', 'Interpreter', 'latex')
title(axC, 'Along-Crest Curl of Hour-Averaged F_{br}', FontSize=12);
xlim(axC, [0 1]); ylim(axC, [-0.2 0.2])
set(axC, 'XDir', 'reverse'); grid(axC, 'on'); box(axC, 'on')
linkaxes([axF axC], 'x')


%% LOCAL FUNCTIONS

function D = frame_crests(P, w, par)
% FRAME_CRESTS  Split one frame's celerity points into crests, compute Fbr, pad, normalize.
%   P = [x y cx cy c h] celerity points of the frame; w = [x y W] crest-width points of the frame.
%   Each crest: padded path (x,y), measured points (xm,ym), Fbr F and direction dir at the measured points,
%   padded length L, Fbr on the zeta grid (Fz) and curl on the zeta grid (Cz = (1/L) dFz/dzeta).
D = struct('x',{},'y',{},'xm',{},'ym',{},'F',{},'dir',{},'L',{},'Fz',{},'Cz',{});
if size(w,1) < 2 || isempty(P); return; end

[crestID_w, s_w] = trace_crest_paths(w(:,1), w(:,2), par.max_crest_link_dist);
[nn, d] = knnsearch(w(:,1:2), P(:,1:2));
m  = d <= par.max_match_dist & w(nn,3) > 0;
P  = P(m,:);  nn = nn(m);
if isempty(P); return; end

x = P(:,1);  y = P(:,2);  c = P(:,5);  h = P(:,6);
cmag = hypot(P(:,3), P(:,4));
ux   = -abs(P(:,3)) ./ cmag;                    % propagation direction forced onshore (-x)
uy   =  P(:,4)      ./ cmag;
Fdir = atan2(uy, ux);
Wd   = w(nn,3);
if par.width_normal; Wd = Wd .* abs(ux); end    % width along propagation
F    = par.Fcoef * Wd.^2 ./ (c .* h);           % Duncan (1981)

crestID = crestID_w(nn);
s_along = s_w(nn);

for id = unique(crestID)'
    cm = find(crestID == id);
    [~, ord] = sort(s_along(cm));
    cm = cm(ord);
    cm = cm(isfinite(F(cm)) & h(cm) > par.h_min);
    if numel(cm) < max(par.min_pts, 2); continue; end
    cx = x(cm);  cy = y(cm);
    if sum(hypot(diff(cx), diff(cy))) < par.min_L; continue; end

    % pad: Fbr = 0 point one crest_pad_dist beyond each end
    e1 = [cx(1)-cx(2),       cy(1)-cy(2)];        e1 = e1 / max(norm(e1), eps);
    e2 = [cx(end)-cx(end-1), cy(end)-cy(end-1)];  e2 = e2 / max(norm(e2), eps);
    xp = [cx(1)+par.crest_pad_dist*e1(1); cx; cx(end)+par.crest_pad_dist*e2(1)];
    yp = [cy(1)+par.crest_pad_dist*e1(2); cy; cy(end)+par.crest_pad_dist*e2(2)];
    Fp = [0; F(cm); 0];

    % normalized along-crest coordinate
    s    = [0; cumsum(hypot(diff(xp), diff(yp)))];
    L    = s(end);
    zeta = s / L;
    [zu, iu] = unique(zeta);
    Fz = interp1(zu, Fp(iu), par.zgrid, 'linear');
    Cz = gradient(Fz, par.zgrid) / L;            % along-crest curl [s^-2]

    D(end+1) = struct('x',xp, 'y',yp, 'xm',cx, 'ym',cy, 'F',F(cm), 'dir',Fdir(cm), ...
        'L',L, 'Fz',Fz, 'Cz',Cz); %#ok<AGROW>
end
end

function add_ref_arrow(ax, xl, yl, scale, val, lbl, col, pos)
% ADD_REF_ARROW  Reference vector of length scale*val [m] on a rotated (view [-90 90]) map.
if nargin < 8; pos = [0.02 0.75]; end
Lr = scale * val;
x0 = xl(1) + pos(2)*diff(xl);
y0 = yl(2) - pos(1)*diff(yl);
quiver(ax, x0, y0, 0, -Lr, 0, 'Color', col, 'LineWidth', 1.5, 'MaxHeadSize', 0.6, 'HandleVisibility', 'off')
text(ax, x0 + 0.12*diff(xl), y0 - Lr/2, lbl, 'Color', col, 'FontWeight', 'bold', ...
    'HorizontalAlignment', 'center', 'BackgroundColor', 'w', 'Margin', 1)
end

function [crestID, s] = trace_crest_paths(x, y, max_link_dist)
% TRACE_CREST_PATHS  Along-crest order for an unorganized (x,y) point cloud that may contain several crests.
% Arclength s is oriented to increase with y.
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
            if ~isempty(run_dir) && dot(step, run_dir) < 0; break; end
            run_dir = step;
            if dir_sign == 1; chain = [chain; nxt]; else; chain = [nxt; chain]; end
            visited(nxt) = true;
            cur = nxt;
        end
    end
    if y(chain(1)) > y(chain(end)); chain = flipud(chain); end
    cx  = x(chain);  cy = y(chain);
    crestID(chain) = curID;
    s(chain)       = [0; cumsum(hypot(diff(cx), diff(cy)))];
end
end