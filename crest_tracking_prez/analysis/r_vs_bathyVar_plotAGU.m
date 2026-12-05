
dates     = {'10/1/13','10/2/13','8/29/21','9/4/21'};
bathy_var = [0.061 0.124 0.008 0.024];

useEdgeRemoved = true;
r_edge_removed = [0.35 0.46 0.17 0.23];
r_all_bins     = [0.30 0.37 0.17 0.23];
if useEdgeRemoved, r = r_edge_removed; else, r = r_all_bins; end

p    = polyfit(bathy_var, r, 1);
xfit = linspace(0, max(bathy_var)*1.05, 100);
colors = lines(4);

figure('Color','w'); hold on; box on; grid on
plot(xfit, polyval(p, xfit), 'k--', 'LineWidth', 1.5, 'HandleVisibility','off');

h = gobjects(1,4);
for i = 1:4
    h(i) = scatter(bathy_var(i), r(i), 90, colors(i,:), 'filled', 'MarkerEdgeColor','k');
end

xlabel('Bathymetric variance');
ylabel('Correlation coefficient, r (curlF_{br} vs. PIV vorticity)');
legend(h, dates, 'Location','southeast', 'Box','off');
set(gca, 'FontSize', 12);
exportgraphics(gcf, 'r_vs_bathy_var.png', 'Resolution', 300);