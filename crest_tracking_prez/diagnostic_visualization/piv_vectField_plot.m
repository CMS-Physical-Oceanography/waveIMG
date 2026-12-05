%% PIV vector field snapshot -- ROD2013_PIV_20131002_1200.mat

%% USER INPUT
pivFile = '/Volumes/RODSEX Video/PIV Means/ROD2013_PIV_20131002_1200.mat';
target_time = datetime(2013,10,2,12,0,0);   % frame nearest this time is plotted
u_sign    = 1;    % set to -1 to flip u (the original snapshot plotted raw u)
skip      = 2;    % thin the grid for readability
vec_scale = 20;   % data-units of arrow length per 1 m/s

% optional grayscale background from the video output (set useBG = false to skip)
useBG  = true;
matDir = '/Users/prezleystrait/Library/CloudStorage/OneDrive-UNC-Wilmington/rips_onedrive/NSF_Eddies/mat_data';
camera = 'rod13';  runKey = '20131002_1200';

%% load PIV (cX/cY grid, X0/Y0 = u/v; stored transposed -> flip to meshgrid orientation)
if ~exist(pivFile,'file'); error('PIV file not found (drive plugged in?): %s', pivFile); end
P  = load(pivFile);
FX = P.cX';  FY = P.cY';
U  = u_sign * permute(P.X0, [2 1 3]);
V  = permute(P.Y0, [2 1 3]);

t_piv = P.t(:);
if ~isdatetime(t_piv); t_piv = datetime(t_piv,'ConvertFrom','datenum'); end
if ~isempty(t_piv.TimeZone); t_piv.TimeZone = ''; end

[~, k] = min(abs(t_piv - target_time));
fprintf('Using PIV frame %d: %s\n', k, string(t_piv(k)));
u_frame = U(:,:,k);
v_frame = V(:,:,k);

%% background frame (first rectified frame of the run)
haveBG = false;
if useBG
    L = dir(fullfile(matDir, [camera '_' runKey '*.mat']));
    if ~isempty(L)
        [~, iNew] = max([L.datenum]);
        m  = matfile(fullfile(L(iNew).folder, L(iNew).name));
        c0 = m.rectified_frames(1,1);  bg = c0{1};
        haveBG = ~isempty(bg);
        if haveBG; BX = m.X; BY = m.Y; end
    else
        warning('No video mat file found for background; plotting vectors only.');
    end
end

%% plot
figure; hold on
if haveBG
    h = imagesc(BX, BY, bg);
    colormap(gca, bone)
    set(h, 'AlphaData', 0.6)
end

quiver(FX(1:skip:end,1:skip:end), FY(1:skip:end,1:skip:end), ...
       u_frame(1:skip:end,1:skip:end)*vec_scale, v_frame(1:skip:end,1:skip:end)*vec_scale, ...
       0, 'Color','b','LineWidth',1)

box on
set(gca,'YDir','normal')
xlabel('x (m)'); ylabel('y (m)')
title('PIV Surface Currents 10/2/2013 12:00')
xlim([78 165]); ylim([600 830])

% reference vector: 1 m/s, scale-matched to the field arrows
qx0 = min(FX(:)) + 0.08*range(FX(:));
qy0 = 630;
quiver(qx0, qy0, 1*vec_scale, 0, 0, 'Color','k','LineWidth',2)
text(qx0, qy0 + 0.03*range(FY(:)), '1 m/s', 'FontWeight','bold')