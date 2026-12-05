% VORT_VAR_CORR_DEPTHMASK  Correlation contribution maps (smoothed, edge-trimmed),
%   with bins shallower than h_cut (h = c^2/g from PIV-corrected celerity) removed.

% only one 3 panel plot with corr contrib

%% RUNS  {runDate, hourStr, camera}
runs = { 
         '20131001','1100','rod13'
         '20131002','1200','rod13'
         '20210829','1300','NorthTower21'
         '20210904','1600','NorthTower21'
         '20221008','1030','NorthTower22' };

%% PARAMETERS (same as vort_var_corr.m)
P.bin_size = 5;  P.min_curl = 25;  P.g = 9.81;
P.h_min = 0.25;  P.c_speed_min = 1;  P.c_speed_max = 7;
P.theta_r = deg2rad(15);
P.max_match_dist = 2;  P.max_crest_link_dist = 2*P.bin_size;
P.crest_pad_dist = 2;  P.min_curl_dist = 0.5;  P.piv_bin = minutes(2);
P.piv_u_sign = -1;  P.piv_curl_u_sign = 1;
P.dataRoot = '/Users/prezleystrait/Library/CloudStorage/OneDrive-UNC-Wilmington/rips_onedrive/NSF_Eddies';
P.pivDir   = fullfile('/Volumes/RODSEX Video', 'PIV Means');

h_cut       = 0.75;      % remove bins with mean celerity-inverted depth < h_cut [m]
smooth_bins = 1;         % 1 -> 3x3 smoothing
edge_bins   = 1;         % 1 -> 3x3 interior test (offshore edge trim)
clim_c      = [-2 2];

%% COMPUTE PER RUN
nR = size(runs,1);
M = cell(nR,1);  lbl = strings(nR,1);
for k = 1:nR
    rd = runs{k,1};  hs = runs{k,2};
    lbl(k) = sprintf('%s/%s/%s %s', rd(5:6), rd(7:8), rd(1:4), hs);
    [~, ~, M{k}] = curl_vort_run(rd, hs, runs{k,3}, P);
end
have = ~cellfun(@isempty, M);

%% CORRELATION CONTRIBUTION MAP - smoothed, edge-trimmed, shallow bins removed
nS = 2*smooth_bins + 1;  kS = ones(nS);
nE = 2*edge_bins + 1;

for k = find(have)'
    F = M{k}.F;  U = M{k}.U;  H = M{k}.H;
    ok   = ~isnan(F) & ~isnan(U);                 % all shared bins
    deep = H >= h_cut;                            % NaN depth -> false
    use  = ok & deep;                             % shared bins deep enough

    % smoothing over deep bins only (shallow bins don't bleed in)
    F0 = F;  F0(~use) = 0;   U0 = U;  U0(~use) = 0;
    nC = conv2(double(use), kS, 'same');
    X  = conv2(F0, kS, 'same') ./ nC;   X(~use) = NaN;   % smoothed curl(Fbr)
    Y  = conv2(U0, kS, 'same') ./ nC;   Y(~use) = NaN;   % smoothed omega_PIV

    % edge trim on the full data footprint (offshore edge), then drop shallow bins
    inner = (conv2(double(ok), ones(nE), 'same') == nE^2) & deep;

    Rall  = corrcoef(X(use), Y(use));             % r using all deep bins
    N     = nnz(inner);
    pkeep = 100 * N / nnz(ok);

    zF = (X - mean(X(inner))) ./ std(X(inner));
    zU = (Y - mean(Y(inner))) ./ std(Y(inner));
    zF(~inner) = NaN;  zU(~inner) = NaN;
    C  = zF .* zU;

    rin  = sum(C(inner)) / (N - 1);
    fpos = sum(C(inner) > 0) / N;
    cs   = sort(C(inner), 'descend', 'ComparisonMethod', 'abs');
    frac_top = sum(cs(1:ceil(0.1*N))) / sum(cs);

    fprintf('%s: %d of %d shared bins shallower than %.2f m removed\n', ...
        lbl(k), nnz(ok & ~deep), nnz(ok), h_cut);
    fprintf('   r (h>=%.2f) = %.2f | r interior = %.2f (%d of %d bins kept, %.0f%%)\n', ...
        h_cut, Rall(1,2), rin, N, nnz(ok), pkeep);
    fprintf('   interior: %.0f%% of bins raise r | top 10%% of bins give %.0f%% of r\n', ...
        100*fpos, 100*frac_top);

    figure;
    tl = tiledlayout(1, 3, 'TileSpacing', 'compact');
    title(tl, sprintf('%s  (h \\geq %.2f m:  r = %.2f all, %.2f interior)', ...
        lbl(k), h_cut, Rall(1,2), rin), 'Interpreter', 'tex', 'FontWeight', 'bold')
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
        axis(ax, 'tight');  box(ax, 'on');  grid(ax, 'minor')
        xlabel(ax, 'Cross-shore [m]');  ylabel(ax, 'Alongshore [m]')
        title(ax, ttl{j}, 'Interpreter', 'tex')
    end
end

%% ===================== LOCAL FUNCTIONS =====================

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

% 1-hr mean depth per bin from celerity inversion, h = c^2/g [m]
H_grid = bin_grid(x_pts, y_pts, c_pts.^2 ./ P.g, @mean, x_edges, y_edges, 1);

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

if isempty(t_piv); fi = 1:size(U3,3); else; fi = find(t_piv >= windowStart & t_piv < windowEnd); end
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
Fmap = Fbr_curl_grid;  Fmap(~isvalid) = NaN;
Umap = vort_grid;      Umap(~isvalid) = NaN;
M = struct('xc', x_edges(1:end-1) + P.bin_size/2, 'yc', y_edges(1:end-1) + P.bin_size/2, ...
           'F', Fmap, 'U', Umap, 'H', H_grid);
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