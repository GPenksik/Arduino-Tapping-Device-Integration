
function plot_trial_data(trial_data, trial_idx, cfg)
    % Plot trial data with force values and triggers
    %
    % Inputs:
    %   trial_data - Trial data structure from extract_trial_arduino_data
    %   trial_idx - Trial number for plot title
    %   cfg - Configuration structure with trigger codes
    
    if isempty(trial_data.timestamps_matlab) || isempty(trial_data.force_values_normalized)
        fprintf('    No data to plot for trial %d\n', trial_idx);
        return;
    end
    
    % Create figure
    figure('Name', sprintf('Trial %d Data', trial_idx), 'Position', [100 100 1200 600]);
    hold on;
    
    % Plot force values as line
    plot(trial_data.timestamps_matlab, trial_data.force_values_normalized, 'k-', 'LineWidth', 1.5, 'DisplayName', 'Force (normalized)');
    
    % Find different types of triggers
    trigger_mask = trial_data.triggers_detected;
    if any(trigger_mask)
        trigger_times = trial_data.timestamps_matlab(trigger_mask);
        trigger_codes = trial_data.trigger_states(trigger_mask);
        
        % Trial start/end triggers (blue, height 1)
        trial_start_mask = trigger_codes == cfg.trial_start_code;
        if any(trial_start_mask)
            stem(trigger_times(trial_start_mask), ones(sum(trial_start_mask), 1), 'b', ...
                'LineWidth', 2, 'MarkerSize', 8, 'DisplayName', sprintf('Trial Start (code %d)', cfg.trial_start_code));
        end
        
        % Check for trial end code if it exists
        if isfield(cfg, 'trial_end_code')
            trial_end_mask = trigger_codes == cfg.trial_end_code;
            if any(trial_end_mask)
                stem(trigger_times(trial_end_mask), ones(sum(trial_end_mask), 1), 'b--', ...
                    'LineWidth', 2, 'MarkerSize', 8, 'DisplayName', sprintf('Trial End (code %d)', cfg.trial_end_code));
            end
        end
        
        % Sync triggers (green, height 0.5)
        % Sync codes are typically cfg.sync_base_code + variations (110, 111, 112, etc.)
        sync_mask = trigger_codes >= cfg.sync_base_code & trigger_codes < (cfg.sync_base_code + 50);
        sync_mask = sync_mask & ~trial_start_mask;  % Exclude trial start
        if isfield(cfg, 'trial_end_code')
            sync_mask = sync_mask & (trigger_codes ~= cfg.trial_end_code);  % Exclude trial end
        end
        
        if any(sync_mask)
            sync_heights = 0.5 * ones(sum(sync_mask), 1);
            stem(trigger_times(sync_mask), sync_heights, 'g', ...
                'LineWidth', 2, 'MarkerSize', 6, 'DisplayName', 'Sync Triggers');
            
            % Add trigger code labels for sync events
            sync_times_plot = trigger_times(sync_mask);
            sync_codes_plot = trigger_codes(sync_mask);
            for i = 1:length(sync_times_plot)
                text(sync_times_plot(i), 0.55, sprintf('%d', sync_codes_plot(i)), ...
                    'HorizontalAlignment', 'center', 'VerticalAlignment', 'bottom', ...
                    'FontSize', 8, 'Color', 'g');
            end
        end
    end
    
    % Plot press detection events (dark red stems, height 0.5)
    if isfield(trial_data, 'press_detected') && any(trial_data.press_detected)
        press_times = trial_data.timestamps_matlab(trial_data.press_detected);
        press_heights = 0.5 * ones(sum(trial_data.press_detected), 1);
        stem(press_times, press_heights, 'Color', [0.6 0.1 0.1], ...
            'LineWidth', 2, 'MarkerSize', 6, 'DisplayName', 'Press Events');
    end
    
    % Add trial boundaries as vertical lines
    ylims = ylim;
    line([trial_data.trial_start_time_matlab, trial_data.trial_start_time_matlab], ylims, ...
        'Color', [0.7 0.7 0.7], 'LineStyle', '--', 'DisplayName', 'Trial Start Time');
    line([trial_data.trial_end_time_matlab, trial_data.trial_end_time_matlab], ylims, ...
        'Color', [0.7 0.7 0.7], 'LineStyle', '--', 'DisplayName', 'Trial End Time');
    
    % Formatting
    xlabel('Time (MATLAB seconds)');
    ylabel('Force (normalized 0-1)');
    title(sprintf('Trial %d: Force Data and Triggers\nAlignment: %s, Offset: %.3f ms', ...
        trial_idx, trial_data.time_alignment_method, trial_data.time_offset_sec*1000));
    
    % Set axis limits
    xlim([trial_data.trial_start_time_matlab - 0.5, trial_data.trial_end_time_matlab + 0.5]);
    ylim([-0.1, 1.1]);
    
    % Add grid and legend
    grid on;
    legend('Location', 'best');
    
    % Add text info
    n_presses = 0;
    if isfield(trial_data, 'press_detected')
        n_presses = sum(trial_data.press_detected);
    end
    info_text = sprintf('Samples: %d\nDuration: %.2f s\nTriggers: %d\nPresses: %d', ...
        trial_data.n_samples, trial_data.duration_sec, sum(trial_data.triggers_detected), n_presses);
    text(0.02, 0.98, info_text, 'Units', 'normalized', 'VerticalAlignment', 'top', ...
        'FontSize', 9, 'BackgroundColor', 'white', 'EdgeColor', 'black');
    
    hold off;
end