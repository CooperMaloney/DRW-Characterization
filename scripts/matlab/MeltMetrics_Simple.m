%% =====================================================================
%  MeltMetrics_SingleCatchment.m
%  ---------------------------------------------------------------------
%  Melt metrics for ONE catchment, following Logan Jamison's methods
%  (Jamison thesis 2022; MeltControls draft 7-11-22; Logan's
%  MeltStart_new_chgpt_v2.m). Works for any snowmelt-dominated
%  catchment: edit STEP 1 only.
%
%    STEP 1  Describe your catchment and where its data are  <-- EDIT
%    STEP 2  Load the catchment shapefile (outline + drainage area)
%    STEP 3  Time series: P, T, Q, RE
%    STEP 4  Baseflow (mean daily January Q)
%    STEP 5  Melt start: initial pulse (threshold) + catchment-wide
%    STEP 6  Melt end + duration
%    STEP 7  Melt rate
%    STEP 8  Save
%    STEP 9  Plots: map, time series, hydrographs, melt metrics
%
%  WHAT YOU NEED FOR A NEW CATCHMENT
%  ---------------------------------------------------------------------
%   1. Catchment boundary shapefile (.shp + .shx/.dbf/.prj beside it),
%      in WGS84 lat/lon or Web Mercator. A USGS StreamStats delineation
%      (globalwatershed.shp) works as-is.
%   2. Monthly precipitation (mm) and mean temperature (C) as CSVs with
%      columns  year, month, <your catchment column>  (e.g. catchment-
%      averaged PRISM). P and T can be in one file or two.
%   3. Daily streamflow CSV(s) with a date column and a flow column
%      (cfs, m3/s or mm/day). A USGS NWIS daily-values export works:
%      see the q_* settings in STEP 1. Several files can be listed in
%      priority order; later files only fill days missing from earlier.
%
%  The example in STEP 1 is W-WO (Weber River at Oakley). Settings for
%  the other catchments are listed at the BOTTOM of this file.
%
%  Conventions
%    - Water year (WY) = Oct 1 - Sep 30, first 365 days only (leap years
%      drop Sep 30, same as Logan's AllDailyQ.mat).
%    - "Day" outputs are day of WY (1 = Oct 1, 93 = Jan 1).
%    - Q in mm/day (flow / drainage area).
%  Requires the Signal Processing Toolbox (findpeaks, findchangepts).
%  No Mapping Toolbox needed (shapefiles are read by a local function).
%% =====================================================================
clear; clc; close all

%% =====================================================================
%  STEP 1 - DESCRIBE YOUR CATCHMENT AND WHERE ITS DATA ARE   (EDIT ME)
%  Any file path left as '' opens a file picker when you run the script.
%% =====================================================================
% ---- 1a. Catchment --------------------------------------------------
catchment_id   = 'W-WO';                    % short ID, used in file names
catchment_name = 'Weber River at Oakley';   % used in figure titles

% Boundary shapefile
shp_file = '/Users/bolds/Desktop/Melt_Data/Shapefiles/WeberShapeFiles/WO/globalwatershed.shp';

% Gauge location point shapefile (optional, '' = none)
gauge_shp_file = '/Users/bolds/Desktop/Melt_Data/Shapefiles/WeberShapeFiles/WO/globalwatershedpoint.shp';

% ---- 1b. Monthly climate (CSV columns: year, month, <column>) -------
P_file   = '/Users/bolds/Desktop/Melt_Data/PRISM_precip/PRISM_monthly_precip_Weber_1900_2025.csv';
T_file   = '/Users/bolds/Desktop/Melt_Data/PRISM_temp/PRISM_monthly_tmean_Weber_1900_2025.csv';
P_column = 'WO';            % column holding this catchment's P (mm)
T_column = 'WO';            % column holding this catchment's T (C)

% ---- 1c. Daily streamflow -------------------------------------------
% One or more CSVs, highest priority first.
q_files = { ...
    '/Users/bolds/Desktop/Melt_Data/Streamflow_Data/Weber/W_WO_Q_25.csv' ...
    };
q_date_col      = 'Date';           % column with the date
q_flow_col      = 'X_00060_00003';  % column with daily mean flow
q_units         = 'cfs';            % 'cfs', 'cms' (m3/s) or 'mm/day'
q_wateryear_col = 'waterYear';      % column with the water year, or ''.
                                    % If set, dates are read as month/day/year
                                    % text (2- or 4-digit years both work).
q_date_format   = 'yyyy-MM-dd';     % used only when q_wateryear_col = ''
                                    % (e.g. 'yyyy-MM-dd', 'MM/dd/yyyy')

% ---- 1d. Drainage area ----------------------------------------------
% NaN = use the area computed from the shapefile.
% (W-WO: 420.13 km2 = the area implied by Logan's AllDailyQ.mat, so the
%  CSV years line up with his record.)
area_km2_override = 420.13;

% ---- 1e. Years and screening ----------------------------------------
WY            = (1901:2025)';   % water years to analyse
last_valid_WY = Inf;            % drop all Q after this WY (e.g. dam built)
bad_years     = [];             % WYs with bad hydrograph data to drop

% ---- 1f. Optional: Logan's daily Q (only his 12 catchments) --------
% Uses AllDailyQ.mat for WY1901-2018 instead of the CSVs. Set the file
% to '' (or logan_col = 0) for any other catchment.
logan_dailyq_file = '/Users/bolds/Desktop/Melt_Data/LoganThesisDatasets/LoganUpdatedMeltMetrics/AllDailyQ.mat';
logan_col         = 12;         % this catchment's column in AllDailyQ.mat

% ---- 1g. Output -----------------------------------------------------
out_dir = '/Users/bolds/Desktop/Melt_Data/MATLAB_output_simple';

% ---- 1h. Method options (leave as-is to follow Logan) ---------------
% true = Logan's index convention (changepoint day = slice start + cp),
%        reproduces his saved meltendcp exactly; false = 1 day earlier
logan_index_convention = true;

% ---- 1i. Plot options -----------------------------------------------
hydrograph_years     = [];      % WYs to annotate ([] = last 3 with melt metrics)
other_shapefiles_dir = '/Users/bolds/Desktop/Melt_Data/Shapefiles';  % neighbours drawn in gray ('' = none)
map_basemap          = 'topographic';  % 'topographic','satellite','streets','grayland','none'
save_figures         = true;    % save PNGs in out_dir

%% ---- check inputs (ask for any path left empty) ---------------------
shp_file = ask_file(shp_file, '*.shp', 'Select the catchment boundary shapefile');
P_file   = ask_file(P_file,   '*.csv', 'Select the monthly precipitation CSV');
T_file   = ask_file(T_file,   '*.csv', 'Select the monthly temperature CSV');
if ischar(q_files) || isstring(q_files); q_files = cellstr(q_files); end
if isempty(q_files) || all(cellfun(@isempty, q_files))
    q_files = {ask_file('', '*.csv', 'Select the daily streamflow CSV')};
end
q_files = q_files(~cellfun(@isempty, q_files));
if isempty(out_dir); out_dir = uigetdir('', 'Folder for results'); end

for f = [{shp_file, P_file, T_file}, q_files]
    if ~isfile(f{1}); error('File not found: %s', f{1}); end
end
use_logan = ~isempty(logan_dailyq_file) && logan_col > 0;
if use_logan && ~isfile(logan_dailyq_file)
    error('Logan daily Q file not found: %s  (set logan_dailyq_file = '''' to skip)', logan_dailyq_file);
end
if ~exist(out_dir,'dir'); mkdir(out_dir); end
id = catchment_id;  name = catchment_name;
fprintf('Catchment: %s (%s)\n', id, name);

%% =====================================================================
%  STEP 2 - LOAD THE SHAPEFILE (outline + drainage area)
%% =====================================================================
[lon, lat] = read_shp_lonlat(shp_file);
area_shp = polygon_area_km2(lon, lat);

if isnan(area_km2_override)
    area_km2 = area_shp;
else
    area_km2 = area_km2_override;
    if abs(area_shp - area_km2)/area_km2 > 0.05
        warning('Shapefile area (%.1f km2) differs from area_km2_override (%.1f km2) by %.0f%%.', ...
                area_shp, area_km2, 100*abs(area_shp - area_km2)/area_km2);
    end
end
fprintf('Drainage area: shapefile %.2f km2 | USING %.2f km2\n', area_shp, area_km2);

% Gauge location (optional)
[gauge_lon, gauge_lat] = deal(NaN);
if ~isempty(gauge_shp_file) && isfile(gauge_shp_file)
    try
        [gauge_lon, gauge_lat] = read_shp_lonlat(gauge_shp_file);
        gauge_lon = gauge_lon(1);  gauge_lat = gauge_lat(1);
    catch
        warning('Could not read gauge shapefile %s', gauge_shp_file);
    end
end

%% =====================================================================
%  STEP 3 - TIME SERIES: P, T, Q, RE
%% =====================================================================
% ---- 3a. Monthly climate -> water year ------------------------------
%  P_ann = WY total P (mm); T_ann = WY mean T (C)
%  P_winter = Dec-Mar P (mm); T_spring = Apr-May mean T (C)
Pm = readtable(P_file, 'VariableNamingRule','preserve', 'TreatAsMissing','NA');
Tm = readtable(T_file, 'VariableNamingRule','preserve', 'TreatAsMissing','NA');
if ~ismember(P_column, Pm.Properties.VariableNames)
    error('Column "%s" not in %s. Columns are: %s', P_column, P_file, strjoin(Pm.Properties.VariableNames, ', '));
end
if ~ismember(T_column, Tm.Properties.VariableNames)
    error('Column "%s" not in %s. Columns are: %s', T_column, T_file, strjoin(Tm.Properties.VariableNames, ', '));
end
p = Pm.(P_column);  wyP = Pm.year + (Pm.month >= 10);    % Oct-Dec -> next WY
t = Tm.(T_column);  wyT = Tm.year + (Tm.month >= 10);

nY = numel(WY);
[P_ann, T_ann, P_winter, T_spring] = deal(NaN(nY,1));
for k = 1:nY
    sP = wyP == WY(k);  sT = wyT == WY(k);
    sW = sP & ismember(Pm.month, [12 1 2 3]);
    sS = sT & ismember(Tm.month, [4 5]);
    if sum(sP) == 12 && all(~isnan(p(sP))); P_ann(k)    = sum(p(sP));  end
    if sum(sT) == 12 && all(~isnan(t(sT))); T_ann(k)    = mean(t(sT)); end
    if sum(sW) == 4  && all(~isnan(p(sW))); P_winter(k) = sum(p(sW));  end
    if sum(sS) == 2  && all(~isnan(t(sS))); T_spring(k) = mean(t(sS)); end
end

% ---- 3b. Daily streamflow, mm/day: Qd [365 x nY] --------------------
qopt = struct('date_col',q_date_col, 'flow_col',q_flow_col, 'units',q_units, ...
              'date_format',q_date_format, 'wy_col',q_wateryear_col);
Qd = read_daily_q(q_files, area_km2, WY, qopt);

if use_logan
    S  = load(logan_dailyq_file);                        % 365 x nWY x 12, WY1901 on
    WY_L = 1900 + (1:size(S.alldailyq,2))';               % AllDailyQ starts at WY1901
    [inL, iL] = ismember(WY, WY_L);
    Qd(:, inL) = S.alldailyq(:, iL(inL), logan_col);
    fprintf('  WY%d-%d daily Q from %s (column %d)\n', min(WY(inL)), max(WY(inL)), logan_dailyq_file, logan_col);
end
Qd(:, WY > last_valid_WY) = NaN;
fprintf('Complete water years of daily Q: %d\n', sum(all(~isnan(Qd),1)));

% ---- 3c. Annual Q and runoff efficiency (complete WYs only) ---------
Q_ann = sum(Qd, 1)';                  % mm
RE    = Q_ann ./ P_ann;               % runoff efficiency (-)

%% =====================================================================
%  STEP 4 - BASEFLOW
%% =====================================================================
%  Winter baseflow = mean daily January Q (Jan 1-31 = days 93-123).
jan    = 93:123;
Qb_jan = mean(Qd(jan,:), 1)';         % mm/day

% Thesis screen for storage analyses: drop years whose daily January CV
% is > 3 SD above the mean January CV. (Logan pooled the CV across all
% 12 catchments; here it is computed within this catchment.)
cvJan  = (std(Qd(jan,:), 0, 1) ./ mean(Qd(jan,:), 1))';
cv_lim = mean(cvJan, 'omitnan') + 3*std(cvJan, 'omitnan');
Qb_jan_screened = Qb_jan;  Qb_jan_screened(cvJan > cv_lim) = NaN;

%% =====================================================================
%  STEPS 5-7 - MELT START, END, DURATION, RATE
%% =====================================================================
%   peak    : largest peak after day 100 (findpeaks on Q(100:end))
%   IP start: first day Q > Qb + 0.03*(Qp - Qb) for >= 25 consecutive
%             days, searching from Jan 1 (Qb = that year's January
%             baseflow, Qp = that year's max Q)
%   CW start: slope changepoint (findchangepts 'linear') on Q from IP
%             start to peak; = IP start if none found
%   end     : slope changepoint on the smoothed falling limb (peak -> Sep)
%   duration: end - start;  rate: sum(Q(start:end)) / duration (mm/day)
thr_frac = 0.03;  n_sustain = 25;  first_search_day = 93;  peak_after = 100;
off = 0;  if ~logan_index_convention; off = -1; end

[peak_day, ip_start, cw_start, melt_end] = deal(NaN(nY,1));
for k = 1:nY
    y = Qd(:,k);
    if any(isnan(y)); continue; end

    % ---- peak flow day ----
    [pks, locs] = findpeaks(y(peak_after:end));
    if isempty(pks); continue; end
    ipk = (peak_after-1) + locs(find(pks == max(pks), 1));

    % ---- STEP 5a: initial melt pulse (threshold) ----
    Qb  = mean(y(jan));
    thr = Qb + thr_frac*(max(y) - Qb);
    run = conv(double(y > thr), ones(n_sustain,1), 'valid');   % days above thr in d..d+24
    d0  = find(run(first_search_day:end) == n_sustain, 1);
    if isempty(d0); continue; end
    ms = d0 + first_search_day - 1;

    % ---- STEP 5b: catchment-wide melt start (rising-limb changepoint) ----
    cw = ms;
    if ipk - ms >= 3
        cp = findchangepts(y(ms:ipk), 'Statistic','linear');
        if ~isempty(cp); cw = ms + cp + off; end
    end

    % ---- STEP 6a: melt end (falling-limb changepoint, smoothed) ----
    me = 365;
    if 365 - ipk >= 3
        cp = findchangepts(smooth5(y(ipk:end)), 'Statistic','linear');
        if ~isempty(cp); me = ipk + cp + off; end
    end

    peak_day(k) = ipk;  ip_start(k) = ms;  cw_start(k) = cw;  melt_end(k) = me;
end

% ---- Drop bad site-years (STEP 1e) -----------------------------------
bad = ismember(WY, bad_years);          % set in STEP 1e
peak_day(bad) = NaN;  ip_start(bad) = NaN;  cw_start(bad) = NaN;  melt_end(bad) = NaN;

% ---- STEP 6b: duration ----
ip_dur = melt_end - ip_start;          % initial-pulse duration (days)
cw_dur = melt_end - cw_start;          % catchment-wide duration (days)

% ---- STEP 7: melt volume and rate ----
[ip_vol, cw_vol] = deal(NaN(nY,1));
for k = find(~isnan(melt_end))'
    ip_vol(k) = sum(Qd(ip_start(k):melt_end(k), k));
    cw_vol(k) = sum(Qd(cw_start(k):melt_end(k), k));
end
ip_rate = ip_vol ./ ip_dur;   ip_rate(ip_dur <= 0) = NaN;   % mm/day
cw_rate = cw_vol ./ cw_dur;   cw_rate(cw_dur <= 0) = NaN;   % mm/day (paper default)

%% =====================================================================
%  STEP 8 - SAVE + QUICK SUMMARY
%% =====================================================================
results = table(WY, P_ann, T_ann, P_winter, T_spring, Q_ann, RE, Qb_jan, Qb_jan_screened, ...
                peak_day, ip_start, cw_start, melt_end, ip_dur, cw_dur, ip_vol, cw_vol, ...
                ip_rate, cw_rate);
tag = regexprep(id, '[^A-Za-z0-9]', '_');
writetable(results, fullfile(out_dir, sprintf('MeltMetrics_%s.csv', tag)));
save(fullfile(out_dir, sprintf('MeltMetrics_%s.mat', tag)), ...
     'results', 'Qd', 'WY', 'id', 'name', 'area_km2', 'area_shp', 'lon', 'lat');

fprintf('\n%s summary (means over available years)\n', id);
fprintf('  P %.0f mm | T %.2f C | Q %.0f mm | RE %.2f | Jan baseflow %.2f mm/d\n', ...
    mean(P_ann,'omitnan'), mean(T_ann,'omitnan'), mean(Q_ann,'omitnan'), ...
    mean(RE,'omitnan'), mean(Qb_jan,'omitnan'));
fprintf('  Initial pulse : start day %.0f, duration %.0f d, rate %.2f mm/d\n', ...
    mean(ip_start,'omitnan'), mean(ip_dur,'omitnan'), mean(ip_rate,'omitnan'));
fprintf('  Catchment-wide: start day %.0f, duration %.0f d, rate %.2f mm/d (%d years)\n', ...
    mean(cw_start,'omitnan'), mean(cw_dur,'omitnan'), mean(cw_rate,'omitnan'), sum(~isnan(cw_rate)));
fprintf('Saved to %s\n', out_dir);

%% =====================================================================
%  STEP 9 - PLOTS
%% =====================================================================
c_cw = [0.00 0.45 0.74];  c_ip = [0.85 0.33 0.10];  c_q = [0.10 0.10 0.10];
c_p  = [0.30 0.60 0.85];  c_t  = [0.80 0.20 0.20];  c_end = [0.47 0.67 0.19];

% ---- 9a. Map of the catchment boundary ------------------------------
fig_map = figure('Name',[id ' map'], 'Color','w', 'Position',[100 100 760 640]);
gx = geoaxes(fig_map);  hold(gx,'on');
try
    geobasemap(gx, map_basemap);
catch
    geobasemap(gx, 'none');
    fprintf('  (basemap "%s" unavailable - drawing without one)\n', map_basemap);
end

% other catchments in the same Shapefiles folder, for context
others = {};
if ~isempty(other_shapefiles_dir) && isfolder(other_shapefiles_dir)
    lst = dir(fullfile(other_shapefiles_dir, '**', '*.shp'));
    for k = 1:numel(lst)
        f = fullfile(lst(k).folder, lst(k).name);
        if contains(lst(k).name, 'point', 'IgnoreCase', true) || strcmp(f, shp_file) || strcmp(f, gauge_shp_file); continue; end
        try
            [olon, olat] = read_shp_lonlat(f);
            geoplot(gx, olat, olon, '-', 'Color',[0.45 0.45 0.45], 'LineWidth',0.8);
            [bdir, nm] = fileparts(lst(k).folder);    % e.g. .../WeberShapeFiles/EC
            [~, bnm]   = fileparts(bdir);
            if ~isempty(bnm); nm = [bnm(1) '-' nm]; end   % -> W-EC
            others(end+1,:) = {nm, mean(olat,'omitnan'), mean(olon,'omitnan')}; %#ok<AGROW>
        catch
            % cloud-only / unreadable shapefiles are skipped
        end
    end
    for k = 1:size(others,1)
        text(gx, others{k,2}, others{k,3}, others{k,1}, 'FontSize',7, ...
             'Color',[0.35 0.35 0.35], 'HorizontalAlignment','center');
    end
end

% selected catchment (thick outline, shaded with a light halo)
geoplot(gx, lat, lon, '-', 'Color',[1 1 1], 'LineWidth',5);
h_sel = geoplot(gx, lat, lon, '-', 'Color',c_cw, 'LineWidth',2.5);
leg_h = h_sel;  leg_s = {sprintf('%s (%.1f km^2)', id, area_shp)};
if ~isnan(gauge_lat)
    h_g = geoplot(gx, gauge_lat, gauge_lon, 'v', 'MarkerSize',10, ...
                  'MarkerFaceColor',c_ip, 'MarkerEdgeColor','k');
    leg_h(end+1) = h_g;  leg_s{end+1} = 'Stream gauge (outlet)';
end
if ~isempty(others)
    leg_h(end+1) = geoplot(gx, NaN, NaN, '-', 'Color',[0.45 0.45 0.45]);
    leg_s{end+1} = 'Other catchments';
end
legend(gx, leg_h, leg_s, 'Location','southoutside', 'Orientation','horizontal', 'Box','off');

% zoom to the selected catchment with a margin (neighbours show at the edges)
pad = 0.25;
latlim = [min(lat) max(lat)];  lonlim = [min(lon) max(lon)];
dl = max(diff(latlim), diff(lonlim)*cosd(mean(latlim)));
geolimits(gx, mean(latlim) + [-1 1]*(0.5+pad)*dl, ...
              mean(lonlim) + [-1 1]*(0.5+pad)*dl/cosd(mean(latlim)));
title(gx, {sprintf('%s - %s', id, name), ...
           sprintf('drainage area %.1f km^2 (shapefile), %.1f km^2 used', ...
                   area_shp, area_km2)});
gx.Scalebar.Visible = 'on';
gx.Grid = 'off';

% ---- 9b. Annual time series: P, T, Q, RE, January baseflow ----------
%  Line graphs by water year; dashed line = long-term mean.
%  January baseflow is shown before the CV screen.
ts = { P_ann,  'P (mm)',             'Precipitation',              c_p;
       T_ann,  'T (\circC)',         'Temperature',                c_t;
       Q_ann,  'Q (mm)',             'Streamflow',                 c_q;
       RE,     'Q / P',              'Runoff efficiency',          [0.45 0.25 0.60];
       Qb_jan, 'Q_{Jan} (mm/day)',   'January baseflow',           [0.35 0.35 0.35] };
fig_ts = figure('Name',[id ' time series'], 'Color','w', 'Position',[120 80 900 900]);
tl = tiledlayout(fig_ts, size(ts,1), 1, 'TileSpacing','compact', 'Padding','compact');
title(tl, sprintf('%s - %s: annual water-year time series', id, name), 'FontWeight','bold');
for r = 1:size(ts,1)
    ax = nexttile(tl);  hold(ax,'on');
    v = ts{r,1};  mu = mean(v, 'omitnan');
    plot(ax, WY, v, '-', 'Color',ts{r,4}, 'LineWidth',1.3);
    yline(ax, mu, '--', sprintf('mean %.3g', mu), 'Color',[0.3 0.3 0.3], ...
          'LabelHorizontalAlignment','left', 'FontSize',8);
    ylabel(ax, ts{r,2});  title(ax, ts{r,3});
    if r < size(ts,1); set(ax, 'XTickLabel',[]); else; xlabel(ax, 'Water year'); end
end
axs = findobj(fig_ts, 'Type','axes');
set(axs, 'XLim',[WY(1)-1 WY(end)+1], 'Box','off', 'TickDir','out', ...
         'XGrid','off', 'YGrid','off');
linkaxes(axs, 'x');

% ---- 9c. Hydrographs ------------------------------------------------
yrs_ok = WY(~isnan(cw_rate));
if isempty(hydrograph_years); hydrograph_years = yrs_ok(max(1,end-2):end)'; end
hydrograph_years = intersect(hydrograph_years(:), yrs_ok)';

fig_h = figure('Name',[id ' hydrographs'], 'Color','w', 'Position',[140 60 950 min(1100, 280*(1+numel(hydrograph_years)))]);
th = tiledlayout(fig_h, 1+numel(hydrograph_years), 1, 'TileSpacing','compact', 'Padding','compact');
title(th, sprintf('%s - %s: daily hydrographs', id, name), 'FontWeight','bold');
doy = (1:365)';
mlab = {'Oct','Nov','Dec','Jan','Feb','Mar','Apr','May','Jun','Jul','Aug','Sep'};
mtick = [1 32 62 93 124 152 183 213 244 274 305 336];

% all years + median
ax = nexttile(th);  hold(ax,'on');
isfull = all(~isnan(Qd), 1);
plot(ax, doy, Qd(:,isfull), '-', 'Color',[0.75 0.75 0.75 0.35], 'LineWidth',0.5);
h_med = plot(ax, doy, median(Qd(:,isfull), 2), '-', 'Color',c_q, 'LineWidth',2);
md_cw = round(median(cw_start,'omitnan'));  md_end = round(median(melt_end,'omitnan'));
d2s = @(d) datestr(datetime(2001,10,1) + days(d-1), 'mmm dd');   % day of WY -> 'May 21'
h_cw  = xline(ax, md_cw,  '--', sprintf('median catchment-wide melt start (%s)', d2s(md_cw)), ...
              'Color',c_cw,  'LineWidth',1.2, 'LabelOrientation','aligned', ...
              'LabelVerticalAlignment','top', 'LabelHorizontalAlignment','left', 'FontSize',8);
h_end = xline(ax, md_end, '--', sprintf('median melt end (%s)', d2s(md_end)), ...
              'Color',c_end, 'LineWidth',1.2, 'LabelOrientation','aligned', ...
              'LabelVerticalAlignment','top', 'LabelHorizontalAlignment','right', 'FontSize',8);
legend(ax, [h_med h_cw h_end], {sprintf('median hydrograph (%d WYs)', sum(isfull)), ...
       'median catchment-wide melt start', 'median melt end'}, ...
       'Location','northwest', 'Box','off');
ylabel(ax, 'Q (mm/day)'); title(ax, 'All complete water years');

% annotated example years
for w = hydrograph_years
    k  = find(WY == w);  y = Qd(:,k);
    Qb = Qb_jan(k);  thr = Qb + thr_frac*(max(y) - Qb);
    ax = nexttile(th);  hold(ax,'on');
    patch(ax, [cw_start(k) melt_end(k) melt_end(k) cw_start(k)], ...
          [0 0 1 1]*max(y)*1.05, c_cw, 'FaceAlpha',0.08, 'EdgeColor','none');
    plot(ax, doy, y, '-', 'Color',c_q, 'LineWidth',1.4);
    yline(ax, Qb,  ':', 'Color',[0.4 0.4 0.4]);
    yline(ax, thr, '--', 'Color',c_ip);
    h1 = plot(ax, ip_start(k), y(ip_start(k)), 'o', 'MarkerFaceColor',c_ip,  'MarkerEdgeColor','k', 'MarkerSize',7);
    h2 = plot(ax, cw_start(k), y(cw_start(k)), 's', 'MarkerFaceColor',c_cw,  'MarkerEdgeColor','k', 'MarkerSize',8);
    h3 = plot(ax, peak_day(k), y(peak_day(k)), '^', 'MarkerFaceColor','y',   'MarkerEdgeColor','k', 'MarkerSize',8);
    h4 = plot(ax, melt_end(k), y(melt_end(k)), 'd', 'MarkerFaceColor',c_end, 'MarkerEdgeColor','k', 'MarkerSize',7);
    ylim(ax, [0 max(y)*1.05]);
    ylabel(ax, 'Q (mm/day)');
    title(ax, sprintf('WY%d  |  CW melt %d d at %.2f mm/d  |  IP melt %d d at %.2f mm/d  |  RE %.2f', ...
          w, cw_dur(k), cw_rate(k), ip_dur(k), ip_rate(k), RE(k)));
    if w == hydrograph_years(1)
        legend(ax, [h1 h2 h3 h4], {'initial pulse start','catchment-wide start','peak','melt end'}, ...
               'Location','northwest', 'Box','off');
    end
end
axs = findobj(fig_h, 'Type','axes');
set(axs, 'XLim',[1 365], 'XTick',mtick, 'XTickLabel',mlab, 'Box','off', 'TickDir','out');
set(axs, 'XGrid','off', 'YGrid','off');
fprintf('Hydrographs drawn for WY %s (set hydrograph_years in STEP 1 to change)\n', ...
        num2str(hydrograph_years));

% ---- 9d. Melt start, duration and rate over time ---------------------
%  Line graphs by water year for both melt definitions;
%  dashed lines = long-term means (same colours).
mm = { ip_start, cw_start, 'Day of WY',     'Melt start';
       ip_dur,   cw_dur,   'Days',          'Melt duration';
       ip_rate,  cw_rate,  'Rate (mm/day)', 'Melt rate' };
fig_m = figure('Name',[id ' melt metrics'], 'Color','w', 'Position',[160 80 900 750]);
tm = tiledlayout(fig_m, size(mm,1), 1, 'TileSpacing','compact', 'Padding','compact');
title(tm, sprintf('%s - %s: melt metrics by water year', id, name), 'FontWeight','bold');
for r = 1:size(mm,1)
    ax = nexttile(tm);  hold(ax,'on');
    h1 = plot(ax, WY, mm{r,1}, '-', 'Color',c_ip, 'LineWidth',1.3);
    h2 = plot(ax, WY, mm{r,2}, '-', 'Color',c_cw, 'LineWidth',1.3);
    yline(ax, mean(mm{r,1},'omitnan'), '--', sprintf('mean %.3g', mean(mm{r,1},'omitnan')), ...
          'Color',c_ip, 'LabelHorizontalAlignment','left', 'FontSize',8);
    yline(ax, mean(mm{r,2},'omitnan'), '--', sprintf('mean %.3g', mean(mm{r,2},'omitnan')), ...
          'Color',c_cw, 'LabelHorizontalAlignment','left', 'FontSize',8);
    ylabel(ax, mm{r,3});  title(ax, mm{r,4});
    if r == 1
        % label day-of-WY axis with month starts
        mt = [93 124 152 183 213 244 274 305];
        ml = {'Jan 1','Feb 1','Mar 1','Apr 1','May 1','Jun 1','Jul 1','Aug 1'};
        yl = ylim(ax);  keep = mt >= yl(1) & mt <= yl(2);
        set(ax, 'YTick',mt(keep), 'YTickLabel',ml(keep));
        legend(ax, [h1 h2], {'initial pulse','catchment-wide'}, ...
               'Location','northeast', 'Orientation','horizontal', 'Box','off');
    end
    if r < size(mm,1); set(ax, 'XTickLabel',[]); else; xlabel(ax, 'Water year'); end
end
axs = findobj(fig_m, 'Type','axes');
set(axs, 'XLim',[WY(1)-1 WY(end)+1], 'Box','off', 'TickDir','out', ...
         'XGrid','off', 'YGrid','off');
linkaxes(axs, 'x');

if save_figures
    exportgraphics(fig_map, fullfile(out_dir, sprintf('Map_%s.png', tag)),         'Resolution',200);
    exportgraphics(fig_ts,  fullfile(out_dir, sprintf('TimeSeries_%s.png', tag)),  'Resolution',200);
    exportgraphics(fig_h,   fullfile(out_dir, sprintf('Hydrographs_%s.png', tag)), 'Resolution',200);
    exportgraphics(fig_m,   fullfile(out_dir, sprintf('MeltMetrics_%s.png', tag)), 'Resolution',200);
    fprintf('Figures saved to %s\n', out_dir);
end

%% =====================================================================
%  LOCAL FUNCTIONS
%% =====================================================================
function Qd = read_daily_q(files, area_km2, WY, o)
% Daily flow CSVs -> [365 x nWY] mm/day. Files are in priority order;
% later files only fill days still missing. o = struct with date_col,
% flow_col, units ('cfs','cms','mm/day'), date_format, wy_col.
    Qd = NaN(365, numel(WY));
    for f = files
        opts = detectImportOptions(f{1});
        miss = setdiff({o.date_col, o.flow_col}, opts.VariableNames);
        if ~isempty(miss)
            error('Column(s) %s not in %s. Columns are: %s', strjoin(miss,', '), f{1}, ...
                  strjoin(opts.VariableNames, ', '));
        end
        opts = setvartype(opts, o.date_col, 'char');
        opts = setvartype(opts, o.flow_col, 'double');
        has_wy = ~isempty(o.wy_col) && ismember(o.wy_col, opts.VariableNames);
        if has_wy; opts = setvartype(opts, o.wy_col, 'double'); end
        T = readtable(f{1}, opts);
        fprintf('  reading %s (%d rows)\n', f{1}, height(T));

        if has_wy
            % month/day/year text (2- or 4-digit year): take month and day
            % from the text and rebuild the calendar year from the WY column
            tok = split(string(T.(o.date_col)), '/');
            mo  = str2double(tok(:,1));  dy = str2double(tok(:,2));
            wy  = T.(o.wy_col);
            dt  = datetime(wy - (mo >= 10), mo, dy);
        else
            dt = datetime(T.(o.date_col), 'InputFormat', o.date_format);
            wy = year(dt) + (month(dt) >= 10);
        end
        d = days(dt - datetime(wy-1,10,1)) + 1;          % day of WY

        q = T.(o.flow_col);
        switch lower(o.units)
            case 'cfs',    q = q * 0.028316846592 * 86400 / (area_km2*1e6) * 1000;
            case 'cms',    q = q * 86400 / (area_km2*1e6) * 1000;
            case 'mm/day'  % already normalized
            otherwise, error('q_units must be ''cfs'', ''cms'' or ''mm/day''.');
        end
        q(q < 0) = NaN;

        [inWY, iy] = ismember(wy, WY);
        ok  = inWY & d >= 1 & d <= 365 & ~isnan(q);
        idx = sub2ind(size(Qd), d(ok), iy(ok));
        qk  = q(ok);
        empty = isnan(Qd(idx));
        Qd(idx(empty)) = qk(empty);
    end
end

function f = ask_file(f, filt, prompt)
% Return f, or open a file picker if f is empty.
    if ~isempty(f); return; end
    [nm, pth] = uigetfile(filt, prompt);
    if isequal(nm, 0); error('No file selected: %s', prompt); end
    f = fullfile(pth, nm);
end

function [lon, lat] = read_shp_lonlat(shp_file)
% Read polygon rings from a .shp file (no Mapping Toolbox needed).
% Returns lon/lat with NaN between rings. Handles WGS84 lat/lon and
% Web Mercator (checked from the .prj); other projections -> error.
    fid = fopen(shp_file, 'r', 'ieee-le');
    if fid < 0; error('Cannot open %s', shp_file); end
    c = onCleanup(@() fclose(fid));
    fseek(fid, 0, 'eof');  nbytes = ftell(fid);  fseek(fid, 100, 'bof');
    x = [];  y = [];
    while ftell(fid) < nbytes
        hdr = fread(fid, 2, 'int32', 0, 'ieee-be');      % record no., length (16-bit words)
        if numel(hdr) < 2; break; end
        rec_end = ftell(fid) + 2*hdr(2);
        stype = fread(fid, 1, 'int32');
        if ismember(stype, [5 15 25])                    % polygon types
            fread(fid, 4, 'double');                     % bounding box
            nparts = fread(fid, 1, 'int32');  npts = fread(fid, 1, 'int32');
            parts  = [fread(fid, nparts, 'int32'); npts];
            xy     = fread(fid, [2 npts], 'double');
            for k = 1:nparts
                ii = parts(k)+1 : parts(k+1);
                x = [x; xy(1,ii)'; NaN];  y = [y; xy(2,ii)'; NaN]; %#ok<AGROW>
            end
        elseif ismember(stype, [1 11 21])                % point types
            xy = fread(fid, 2, 'double');
            x = [x; xy(1); NaN];  y = [y; xy(2); NaN];   %#ok<AGROW>
        end
        fseek(fid, rec_end, 'bof');
    end
    if isempty(x); error('No polygons or points found in %s', shp_file); end

    prj = '';  [pp, nn] = fileparts(shp_file);
    if isfile(fullfile(pp, [nn '.prj'])); prj = fileread(fullfile(pp, [nn '.prj'])); end
    R = 6378137;
    if contains(prj, 'Mercator', 'IgnoreCase', true)       % Web Mercator -> lat/lon
        lon = x / R * 180/pi;
        lat = (2*atan(exp(y / R)) - pi/2) * 180/pi;
    elseif contains(prj, 'PROJCS')
        error('Shapefile is projected (not WGS84 or Web Mercator). Re-export it in WGS84 lat/lon.');
    else
        lon = x;  lat = y;
    end
end

function A = polygon_area_km2(lon, lat)
% Area of NaN-separated rings on a local equal-area projection.
% Signed areas are summed, so holes (opposite winding) are subtracted.
    R = 6371008.8;  lat0 = mean(lat, 'omitnan');
    X = R * deg2rad(lon) * cosd(lat0);   Y = R * deg2rad(lat);
    brk = [0; find(isnan(X)); numel(X)+1];
    A = 0;
    for k = 1:numel(brk)-1
        ii = brk(k)+1 : brk(k+1)-1;
        if numel(ii) < 3; continue; end
        A = A + 0.5*sum(X(ii).*Y(ii([2:end 1])) - X(ii([2:end 1])).*Y(ii));
    end
    A = abs(A) / 1e6;
end

function ys = smooth5(y)
% 5-point moving average, identical to MATLAB smooth(y) default
% (span shrinks symmetrically at the ends). No toolbox needed.
    y = y(:);  n = numel(y);  ys = zeros(n,1);
    for i = 1:n
        h = min([2, i-1, n-i]);
        ys(i) = mean(y(i-h:i+h));
    end
end

%% =====================================================================
%  STEP 1 SETTINGS FOR THE CATCHMENTS IN BAYLEE'S Melt_Data FOLDER
%  ---------------------------------------------------------------------
%  Root: /Users/bolds/Desktop/Melt_Data   (paths below are relative to it)
%  Shapefile  = Shapefiles/<folder>/globalwatershed.shp (W-ECJ: W_EC.shp,
%               W-LC: W_LC.shp; those two have no gauge point file)
%  P_file     = PRISM_precip/PRISM_monthly_precip_<Basin>_1900_2025.csv
%  T_file     = PRISM_temp/PRISM_monthly_tmean_<Basin>_1900_2025.csv
%  q_files    = Streamflow_Data/<Basin>/<Qid>_Q_25_SLCDPU.csv,
%               <Qid>_Q_25.csv, <Qid>_Q_25_weeklyreport_gapfill.csv
%               (list whichever exist, in that order; SLCDPU files use
%               4-digit years but the waterYear column handles both)
%
%  ID     Name                         Basin  Shapefile folder      P/T col Qid   logan area_km2 last_valid bad_years
%  J-CC   City Creek                   Jordan JordanShapeFiles/CC   CC      J_CC   1    46.0     Inf        1934
%  J-RB   Red Butte Creek              Jordan JordanShapeFiles/RB   RB      J_RB   2    18.64    Inf        1934
%  J-EC   Emigration Creek             Jordan JordanShapeFiles/EC   EC      J_EC   3    41.0     Inf        [1911 1934 1961 1992]
%  J-PC   Parleys Creek                Jordan JordanShapeFiles/PC   PC      J_PC   4   135.0     Inf        1934
%  J-MC   Mill Creek                   Jordan JordanShapeFiles/MC   MC      J_MC   5    56.0     Inf        1934
%  J-BC   Big Cottonwood Creek         Jordan JordanShapeFiles/BC   BC      J_BC   6   127.2     Inf        []
%  J-LC   Little Cottonwood Creek      Jordan JordanShapeFiles/LC   LC      J_LC   7    71.0     Inf        []
%  W-ECJ  East Canyon Ck, Jeremy Ranch Weber  WeberShapeFiles/EC    EC      W_EC   8   148.77    Inf        []
%  W-CC   Chalk Creek                  Weber  WeberShapeFiles/CC    CC      W_CC   9   642.58    Inf        []
%  W-LC   Lost Creek                   Weber  WeberShapeFiles/LC    LC      W_LC  10   325.26    1965       []
%  W-OSF  South Fork Ogden River       Weber  WeberShapeFiles/OSF   OSF     W_OSF 11   356.33    Inf        1977
%  W-WO   Weber River at Oakley        Weber  WeberShapeFiles/WO    WO      W_WO  12   420.13    Inf        []
%  B-BCR  Big Creek nr Randolph        Bear   BearShapeFiles/BCR    BCR     B_BCR  0    NaN      Inf        []
%  B-SF   Smiths Fork                  Bear   BearShapeFiles/SF     SF      B_SF   0    NaN      Inf        []
%  B-BSF  Blacksmith Fork              Bear   BearShapeFiles/BSF    BSF     B_BSF  0    NaN      Inf        []
%  B-LR   Logan River                  Bear   BearShapeFiles/LR     LR      B_LR   0    NaN      Inf        []
%  B-BRH  Bear River nr UT-WY line     Bear   BearShapeFiles/BH     BH      B_BRH  0    NaN      Inf        []
%  B-LBC  Little Bear River            Bear   BearShapeFiles/LBR    LBR     B_LBC  0    NaN      Inf        []
%
%  logan = logan_col (0 -> set logan_dailyq_file = '').
%  area_km2 = area_km2_override (Logan's areas, so CSV years match his
%  record; NaN -> shapefile area). bad_years and last_valid_WY are the
%  site-years Logan removed (bad data; Lost Creek dam).
%% =====================================================================
