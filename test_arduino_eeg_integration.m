%% test_arduino_eeg_integration.m
% Standalone test script for Arduino + EEG trigger integration
% Tests the serial communication and trigger synchronization without full experiment setup
%
% Requirements:
% - Arduino running MatlabIntegrationWithTriggerReceiver.ino
% - EEG device (Neurospec) connected via serial
% - PsychToolbox IOPort functions
 
clear; clc; 

%% Configuration
cfg = struct();
cfg.arduino_port = 'COM5';        % Adjust for your Arduino port
cfg.eeg_port = 'COM3';             % Adjust for your EEG device port
cfg.arduino_baudrate = 115200;     % Arduino baud rate
cfg.eeg_baudrate = 9600;           % EEG device baud rate (typical for Neurospec)
cfg.enable_eeg = false;            % Set to true to test EEG device, false for Arduino-only testing

% PTB display settings (from main experiment)
cfg.debug_no_screen = false;       % Set to true to run without display for testing
cfg.skipSyncTests = 1;             % Skip PTB sync tests for development
cfg.ptbVerbosity = 1;              % PTB verbosity level
cfg.fontName = 'Helvetica';
cfg.fontSize = 34;
cfg.forceScreenNumber = 0;         % 0=main display, 1=external
cfg.windowedRect = [100 100 1200 800]; % Windowed mode if fullscreen fails

cfg.trial_duration_sec = 4.0;      % Each trial duration
cfg.sync_interval_sec = 1.0;       % Sync trigger every 1 second
cfg.num_trials = 1;                % Test with 3 trials
cfg.iti_sec = 1.5;                 % Inter-trial interval
cfg.trial_buffer_sec = 0.1;        % Extra time before/after trial for data collection

% Trigger codes (matching your experiment)
cfg.trial_start_code = 101;
cfg.trial_end_code = 102;           % Trial end trigger code
cfg.sync_base_code = 110;          % sync events = sync_base_code + 10*sync_level + event_order

% Colors (from main experiment)
col = struct();
col.bg = 0;         % Black background
col.white = 255;    % White fixation
col.gray = 160;     % Gray text
col.green = [0 255 0]; % Green fixation during 'audio'

AssertOpenGL;
KbName('UnifyKeyNames');

fprintf('=== Arduino + EEG Integration Test ===\n\n');

%% Initialize Serial Ports
fprintf('Initializing serial ports...\n');

try
    % Initialize Arduino port (continuous reading)
    arduino_port = init_arduino_serial(cfg.arduino_port, cfg.arduino_baudrate);
    fprintf('✓ Arduino connected on %s\n', cfg.arduino_port);
    
    % Configure Arduino sampling rate to 500Hz
    set_arduino_sampling_rate(arduino_port, 500);
    
    % Initialize EEG port (trigger sending only) - conditional
    eeg_port = [];
    if cfg.enable_eeg
        eeg_port = init_eeg_serial(cfg.eeg_port, cfg.eeg_baudrate);
        fprintf('✓ EEG device connected on %s\n', cfg.eeg_port);
    else
        fprintf('○ EEG testing disabled (cfg.enable_eeg = false)\n');
    end
    
catch ME
    fprintf('❌ Serial port initialization failed: %s\n', ME.message);
    fprintf('Please check:\n');
    fprintf('  - Arduino is connected and running the correct sketch\n');
    fprintf('  - EEG device is connected\n');
    fprintf('  - Port names are correct (check Device Manager)\n');
    fprintf('  - No other applications are using these ports\n');
    return;
end

% If arduino port is not initialized, abort
if isempty(arduino_port)
    fprintf('❌ Arduino port not initialized. Aborting test.\n');
    return;
end

%% Initialize PTB Screen
win = [];
try
    if ~cfg.debug_no_screen
        Screen('Preference','SkipSyncTests', cfg.skipSyncTests);
        Screen('Preference','Verbosity', cfg.ptbVerbosity);
        
        [win, ~] = open_window_robust(cfg);
        
        Screen('TextFont', win, cfg.fontName);
        Screen('TextSize', win, cfg.fontSize);
        
        HideCursor;
        fprintf('✓ PTB screen initialized\n');
    else
        fprintf('○ Running without display (cfg.debug_no_screen = true)\n');
    end
catch ME
    fprintf('❌ PTB screen initialization failed: %s\n', ME.message);
    if ~isempty(win)
        try Screen('Close', win); catch, end
    end
    cleanup_serial_ports(arduino_port, eeg_port);
    return;
end

%% Instructions and Setup
if ~cfg.debug_no_screen
    Screen('FillRect', win, col.bg);
    
    msg = [ ...
        'Arduino + EEG Integration Test' '\n\n' ...
        'This test simulates the main experiment display' '\n\n' ...
        'You will see:' '\n' ...
        '- White fixation cross (waiting)' '\n' ...
        '- GREEN fixation cross (during "audio")' '\n\n' ...
        'Arduino data and triggers will be recorded' '\n\n' ...
        'Trials: ' num2str(cfg.num_trials) '\n\n' ...
        'Press SPACE to start (ESC to abort)' ...
    ];
    
    DrawFormattedText(win, msg, 'center', 'center', col.white);
    Screen('Flip', win);
else
    fprintf('\n=== Instructions ===\n');
    fprintf('Running %d trials with Arduino integration\n', cfg.num_trials);
    fprintf('Press SPACE to start, ESC to abort...\n');
end

% Keyboard setup
keysOfInterest = zeros(1,256);
keysOfInterest(KbName('ESCAPE')) = 1;
keysOfInterest(KbName('SPACE')) = 1;
KbQueueCreate([], keysOfInterest);
KbQueueStart;
KbQueueFlush;

wait_for_space_ptb();

%% Main Test Loop
trial_results = cell(cfg.num_trials, 1);

for trial_idx = 1:cfg.num_trials
    fprintf('\n--- Trial %d/%d ---\n', trial_idx, cfg.num_trials);
    
    % Block break simulation (every 3 trials)
    if trial_idx > 1 && mod(trial_idx-1, 3) == 0
        if ~cfg.debug_no_screen
            Screen('FillRect', win, col.bg);
            DrawFormattedText(win, "Break\n\nPress SPACE to continue", 'center', 'center', col.white);
            Screen('Flip', win);
        end
        fprintf('Block break - press SPACE to continue\n');
        wait_for_space_ptb();
    end
    
    % Clear any buffered data before trial
    IOPort('Purge', arduino_port);
    
    % Show white fixation (idle state)
    if ~cfg.debug_no_screen
        Screen('FillRect', win, col.bg);
        DrawFormattedText(win, '+', 'center', 'center', col.white);
        Screen('Flip', win);
    end
    
    % Pre-trial delay
    fprintf('Starting in 2 seconds...\n');
    WaitSecs(2.0);
    
    % Show GREEN fixation ("audio" playing)
    if ~cfg.debug_no_screen
        Screen('FillRect', win, col.bg);
        DrawFormattedText(win, '+', 'center', 'center', col.green);
        Screen('Flip', win);
    end
    
    % === TRIAL START ===
    trial_start_time = GetSecs();
    fprintf('Trial start (%.3f)\n', trial_start_time);
    
    % Send trial start trigger to both devices
    send_dual_trigger(cfg.trial_start_code, arduino_port, eeg_port);
    
    % Calculate sync event times
    sync_times = trial_start_time + (1:floor(cfg.trial_duration_sec/cfg.sync_interval_sec)) * cfg.sync_interval_sec;
    sync_sent = false(size(sync_times));
    
    % Trial loop with sync triggers
    tEnd = trial_start_time + cfg.trial_duration_sec;
    sync_level = mod(trial_idx-1, 3);  % Cycle through sync levels 0,1,2
    
    fprintf('  Sync level: %d, Expected sync times: [', sync_level);
    fprintf('%.1f ', sync_times - trial_start_time);
    fprintf('] sec\n');
    
    while GetSecs() < tEnd
        current_time = GetSecs();
        
        % Check for sync trigger timing
        for sync_idx = 1:length(sync_times)
            if ~sync_sent(sync_idx) && current_time >= sync_times(sync_idx)
                sync_code = cfg.sync_base_code + 10*sync_level + sync_idx;
                send_dual_trigger(sync_code, arduino_port, eeg_port);
                sync_sent(sync_idx) = true;
                fprintf('  Sync %d sent (code %d) at %.3f\n', sync_idx, sync_code, current_time - trial_start_time);
            end
        end
        
        % Check for keyboard input (ESC to abort)
        [pressed, firstPress] = KbQueueCheck();
        if pressed
            if firstPress(KbName('ESCAPE')) > 0
                fprintf('\n❌ Test aborted by user\n');
                cleanup_all_ptb(arduino_port, eeg_port, win);
                return;
            end
            KbQueueFlush;
        end
        
        WaitSecs(0.005);  % Small delay to prevent busy waiting
    end
    
    % Record trial end time and send trial end trigger
    tEnd = GetSecs();
    send_dual_trigger(cfg.trial_end_code, arduino_port, eeg_port);

    % === TRIAL END ===
    % Return to white fixation
    if ~cfg.debug_no_screen
        Screen('FillRect', win, col.bg);
        DrawFormattedText(win, '+', 'center', 'center', col.white);
        Screen('Flip', win);
    end
    fprintf('Trial end, collecting data...\n');
    
    % Wait a moment for any final data
    WaitSecs(0.2);
    
    % Extract and parse Arduino data for this trial
    trial_data = extract_trial_arduino_data(arduino_port, trial_start_time, tEnd, cfg.trial_buffer_sec, cfg.trial_start_code);
    trial_results{trial_idx} = trial_data;
    
    % Display trial summary
    display_trial_summary(trial_data, trial_idx, sync_times - trial_start_time);
    
    % Plot trial data
    plot_trial_data(trial_data, trial_idx, cfg);
    
    % Inter-trial interval
    if trial_idx < cfg.num_trials
        fprintf('Inter-trial interval (%.1f sec)...\n', cfg.iti_sec);
        WaitSecs(cfg.iti_sec);
    end
end
%% Test Summary
fprintf('\n=== Test Complete ===\n');
for i = 1:cfg.num_trials
    data = trial_results{i};
    fprintf('Trial %d: %d samples, %.1f sec duration, %d triggers detected\n', ...
        i, length(data.timestamps_matlab), data.duration_sec, sum(data.triggers_detected));
end

%% Cleanup
cleanup_all_ptb(arduino_port, eeg_port, win);
fprintf('\n✓ Test completed successfully\n');

%% ===== HELPER FUNCTIONS (can be copied to main experiment) =====

function wait_for_space_ptb()
    % Wait for spacebar press using PTB keyboard queue
    while true
        [pressed, firstPress] = KbQueueCheck();
        if pressed
            if firstPress(KbName('SPACE')) > 0
                break;
            elseif firstPress(KbName('ESCAPE')) > 0
                error('Test aborted by user');
            end
        end
        WaitSecs(0.01);
    end
    KbQueueFlush;
end

function cleanup_all_ptb(arduino_port, eeg_port, win)
    % Clean up all resources (serial ports + PTB)
    try KbQueueRelease; catch, end
    try ShowCursor; catch, end
    
    cleanup_serial_ports(arduino_port, eeg_port);
    
    if ~isempty(win)
        try Screen('Close', win); catch, end
    end
end

function [win, rect] = open_window_robust(cfg)
    % Robust window opening (from main experiment)
    screens = Screen('Screens');
    fprintf("[PTB] Available screens: %s\n", mat2str(screens));
    
    cand = unique(screens);
    cand = sort(cand,'descend'); % external first
    
    if isfield(cfg,'forceScreenNumber') && ~isempty(cfg.forceScreenNumber)
        s0 = cfg.forceScreenNumber;
        cand = [s0, cand(cand~=s0)];
    end
    
    useRect = [];
    if isfield(cfg,'windowedRect') && ~isempty(cfg.windowedRect)
        useRect = cfg.windowedRect;
    end
    if isempty(useRect)
        useRect = [100 100 1200 800];
    end
    
    lastME = [];
    for s = cand
        % try fullscreen
        try
            fprintf("[PTB] Trying fullscreen on screen %d...\n", s);
            [win, rect] = Screen('OpenWindow', s, 0);
            fprintf("[PTB] Opened fullscreen on screen %d.\n", s);
            return;
        catch ME1
            fprintf("[PTB] Fullscreen failed on screen %d: %s\n", s, ME1.message);
            lastME = ME1;
        end
        
        % try windowed
        try
            fprintf("[PTB] Trying windowed rect on screen %d...\n", s);
            [win, rect] = Screen('OpenWindow', s, 0, useRect);
            fprintf("[PTB] Opened windowed on screen %d.\n", s);
            return;
        catch ME2
            fprintf("[PTB] Windowed failed on screen %d: %s\n", s, ME2.message);
            lastME = ME2;
        end
    end
    
    if isempty(lastME)
        error("OpenWindow failed for unknown reason.");
    else
        rethrow(lastME);
    end
end

function arduino_port = init_arduino_serial(port_name, baudrate)
    % Initialize Arduino serial port for continuous data streaming
    % 
    % INTEGRATION NOTE: Add this function to your main experiment file
    % Call during setup phase in ptb_run_trials_task2.m after audio initialization
    
    try
        arduino_port = IOPort('OpenSerialPort', port_name, sprintf('BaudRate=%d', baudrate));
        
        % Configure for continuous background reading with large buffer
        % Arduino sends 9000 bytes/sec (9 bytes * 1000 Hz), so 450KB buffer allows ~50 seconds of data
        IOPort('ConfigureSerialPort', arduino_port, 'InputBufferSize=450000 StartBackgroundRead=1');
        
        % Wait for Arduino to initialize
        WaitSecs(2.0);
        
        % Clear any initial data
        IOPort('Purge', arduino_port);
        
    catch ME
        if exist('arduino_port', 'var')
            try IOPort('Close', arduino_port); catch, end
        end
        rethrow(ME);
    end
end

function eeg_port = init_eeg_serial(port_name, baudrate)
    % Initialize EEG device serial port for trigger sending
    %
    % INTEGRATION NOTE: Add this function to your main experiment file
    % Call during setup phase in ptb_run_trials_task2.m after Arduino init
    
    try
        eeg_port = IOPort('OpenSerialPort', port_name, sprintf('BaudRate=%d', baudrate));
        
        % Configure for trigger sending (no background reading needed)
        IOPort('ConfigureSerialPort', eeg_port, 'OutputBufferSize=1000');
        
        % Small delay for EEG device initialization
        WaitSecs(1.0);
        
    catch ME
        if exist('eeg_port', 'var')
            try IOPort('Close', eeg_port); catch, end
        end
        rethrow(ME);
    end
end

function send_dual_trigger(trigger_code, arduino_port, eeg_port)
    % Send trigger to both Arduino and EEG device simultaneously
    %
    % INTEGRATION NOTE: Replace the send_trigger_console function in run_task2_session1.m
    % with this function. Update cfg.send_trigger = @(code, pulse_sec) send_dual_trigger(code, arduino_port, eeg_port);
    
    trigger_time = GetSecs();
    
    try
        % Send trigger code to Arduino (Arduino will echo it back in data stream)
        IOPort('Write', arduino_port, uint8(trigger_code));
        
        % Send to EEG device (trigger code as byte) - only if EEG port is available
        if ~isempty(eeg_port)
            IOPort('Write', eeg_port, uint8(trigger_code));
        end
        
    catch ME
        fprintf('Warning: Trigger send failed: %s\n', ME.message);
    end
end

function trial_data = extract_trial_arduino_data(arduino_port, trial_start_time_matlab, trial_end_time_matlab, buffer_sec, trial_start_code)
    % Extract and parse Arduino data for a specific trial using trigger-based alignment
    % 
    % Inputs:
    %   arduino_port - Serial port handle
    %   trial_start_time_matlab - MATLAB time when trial_start_code was sent
    %   trial_end_time_matlab - MATLAB time when trial ended
    %   buffer_sec - Buffer time before/after trial
    %   trial_start_code - Trigger code sent at trial start (for time alignment)
    %
    % INTEGRATION NOTE: Call this function after each trial in ptb_run_trials_task2.m
    % Add the returned data to your logs structure: logs.arduino_data{trial_idx} = trial_data;
    
    % Read all available data from buffer
    [raw_data, ~] = IOPort('Read', arduino_port);
    
    % If we got a lot of data, show buffer status
    if length(raw_data) > 20000
        fprintf('    Large data buffer read: %d bytes\n', length(raw_data));
    end
    
    % Parse packets into structured data (raw Arduino timestamps)
    [arduino_timestamps, force_values, trigger_states, press_detected] = parse_arduino_packets(raw_data);
    
    fprintf('    Parsed %d samples from buffer\n', length(arduino_timestamps));
    if ~isempty(arduino_timestamps)
        fprintf('    Arduino timestamp range: %.3f to %.3f sec\n', min(arduino_timestamps), max(arduino_timestamps));
    end
    
    % Find trial_start_code trigger in Arduino data for time alignment
    trial_start_trigger_idx = find(trigger_states == trial_start_code, 1, 'first');
    
    if ~isempty(trial_start_trigger_idx)
        % Found trial start trigger - use it for time alignment
        arduino_trial_start_time = arduino_timestamps(trial_start_trigger_idx);
        
        % Calculate time offset between MATLAB and Arduino clocks
        time_offset = trial_start_time_matlab - arduino_trial_start_time;
        
        fprintf('    Trial start trigger found at Arduino time %.3f sec\n', arduino_trial_start_time);
        fprintf('    MATLAB-Arduino time offset: %.6f sec\n', time_offset);
        
        % Convert Arduino timestamps to MATLAB time base
        matlab_aligned_timestamps = arduino_timestamps + time_offset;
        
        % Calculate trial duration from MATLAB times
        trial_duration = trial_end_time_matlab - trial_start_time_matlab;
        trial_end_arduino_time = arduino_trial_start_time + trial_duration;
        
        % Extract samples from trial start to trial end (with buffer)
        trial_mask = (arduino_timestamps >= (arduino_trial_start_time - buffer_sec)) & ...
                     (arduino_timestamps <= (trial_end_arduino_time + buffer_sec));
        
        fprintf('    Trial window (Arduino time): %.3f to %.3f sec (with %.1fs buffer)\n', ...
            arduino_trial_start_time - buffer_sec, trial_end_arduino_time + buffer_sec, buffer_sec);
    else
        % No trial start trigger found - fall back to time-based filtering
        fprintf('    Warning: Trial start trigger (code %d) not found in Arduino data\n', trial_start_code);
        fprintf('    Falling back to time-based filtering (may be inaccurate)\n');
        
        % Rough time alignment (assume minimal delay)
        time_offset = 0;
        matlab_aligned_timestamps = arduino_timestamps;
        
        % Use original time window approach
        trial_mask = (arduino_timestamps >= (min(arduino_timestamps) + buffer_sec)) & ...
                     (arduino_timestamps <= (max(arduino_timestamps) - buffer_sec));
    end
    
    if ~isempty(arduino_timestamps)
        trial_timestamps_arduino = arduino_timestamps(trial_mask);
        trial_timestamps_matlab = matlab_aligned_timestamps(trial_mask);
        trial_force = force_values(trial_mask);
        trial_triggers = trigger_states(trial_mask);
        trial_press_detected = press_detected(trial_mask);
        
        fprintf('    Samples in trial window: %d (%.1f%% of total)\n', ...
            length(trial_timestamps_arduino), 100 * length(trial_timestamps_arduino) / length(arduino_timestamps));
    else
        trial_timestamps_arduino = [];
        trial_timestamps_matlab = [];
        trial_force = [];
        trial_triggers = [];
        trial_press_detected = [];
    end
    
    % Create trial data structure
    trial_data = struct();
    trial_data.timestamps_arduino = trial_timestamps_arduino;  % Raw Arduino time
    trial_data.timestamps_matlab = trial_timestamps_matlab;    % MATLAB-aligned time
    trial_data.force_values = trial_force;
    trial_data.force_values_normalized = trial_force / 1023;   % Normalize 0-1023 -> 0-1
    trial_data.trigger_states = trial_triggers;
    trial_data.press_detected = trial_press_detected;          % New press detection flags
    trial_data.triggers_detected = trial_triggers > 10;  % Detect any significant trigger codes (experiment codes are 101+)
    trial_data.trial_start_time_matlab = trial_start_time_matlab;
    trial_data.trial_end_time_matlab = trial_end_time_matlab;
    trial_data.duration_sec = trial_end_time_matlab - trial_start_time_matlab;
    trial_data.n_samples = length(trial_timestamps_arduino);
    
    % Time alignment info
    if ~isempty(trial_start_trigger_idx)
        trial_data.time_offset_sec = time_offset;
        trial_data.trial_start_code = trial_start_code;
        trial_data.trial_start_arduino_time = arduino_timestamps(trial_start_trigger_idx);
        trial_data.time_alignment_method = 'trigger_based';
    else
        trial_data.time_offset_sec = NaN;
        trial_data.trial_start_code = trial_start_code;
        trial_data.trial_start_arduino_time = NaN;
        trial_data.time_alignment_method = 'fallback';
    end
end

function [timestamps, force_values, trigger_states, press_detected] = parse_arduino_packets(raw_data)
    % Parse Arduino 9-byte packets: [timestamp(4), force(2), trigger(1), press_detected(1), marker(1)]
    % timestamp: micros() from Arduino (4 bytes, little-endian)
    % force: 10-bit force sensor value (2 bytes, little-endian) 
    % trigger: trigger state value (1 byte)
    % press_detected: new press detection flag (1 byte, 0 or 1)
    % marker: packet end marker = 255 (1 byte)
    %
    % INTEGRATION NOTE: This function can be used in the main experiment
    % for real-time monitoring or post-trial analysis
    
    if isempty(raw_data)
        timestamps = [];
        force_values = [];
        trigger_states = [];
        press_detected = [];
        return;
    end
    
    % Ensure we have complete 9-byte packets
    n_complete_packets = floor(length(raw_data) / 9);
    if n_complete_packets == 0
        timestamps = [];
        force_values = [];
        trigger_states = [];
        press_detected = [];
        return;
    end
    
    % Reshape data into 9-byte packets
    packet_data = raw_data(1:n_complete_packets*9);
    packets = reshape(packet_data, 9, n_complete_packets)';
    
    % Validate packet format (last byte should be 255)
    valid_packets = packets(:,9) == 255;
    packets = packets(valid_packets, :);
    
    if isempty(packets)
        timestamps = [];
        force_values = [];
        trigger_states = [];
        press_detected = [];
        return;
    end
    
    % Extract Arduino timestamps (4 bytes, little-endian, convert to seconds)
    timestamp_bytes = double(packets(:,1:4));
    arduino_micros = timestamp_bytes(:,1) + timestamp_bytes(:,2)*256 + ...
                     timestamp_bytes(:,3)*65536 + timestamp_bytes(:,4)*16777216;
    
    % Convert Arduino micros to seconds (raw Arduino time)
    timestamps = arduino_micros / 1000000;  % Convert micros to seconds
    
    % Extract force values (2 bytes, little-endian)
    force_low = double(packets(:,5));
    force_high = double(packets(:,6));
    force_values = force_low + force_high * 256;  % Reconstruct 10-bit value
    
    % Extract trigger states
    trigger_states = double(packets(:,7));
    
    % Extract press detection flags
    press_detected = logical(packets(:,8));
end

function cleanup_serial_ports(arduino_port, eeg_port)
    % Clean up serial port connections
    %
    % INTEGRATION NOTE: Add this to the cleanup_all function in ptb_run_trials_task2.m
    
    try
        if exist('arduino_port', 'var') && ~isempty(arduino_port)
            IOPort('Close', arduino_port);
        end
    catch
        % Silent cleanup
    end
    
    try
        if exist('eeg_port', 'var') && ~isempty(eeg_port)
            IOPort('Close', eeg_port);
        end
    catch
        % Silent cleanup
    end
end

function display_trial_summary(trial_data, trial_idx, expected_sync_times)
    % Display summary of trial data
    
    fprintf('  Trial %d Summary:\n', trial_idx);
    fprintf('    Samples collected: %d\n', trial_data.n_samples);
    fprintf('    Duration: %.2f sec\n', trial_data.duration_sec);
    fprintf('    Triggers detected: %d\n', sum(trial_data.triggers_detected));    
    % Press detection summary
    if isfield(trial_data, 'press_detected')
        n_presses = sum(trial_data.press_detected);
        fprintf('    Presses detected: %d\n', n_presses);
    end    
    % Time alignment info
    fprintf('    Time alignment: %s\n', trial_data.time_alignment_method);
    if strcmp(trial_data.time_alignment_method, 'trigger_based')
        fprintf('    MATLAB-Arduino offset: %.6f sec\n', trial_data.time_offset_sec);
    end
    
    if ~isempty(trial_data.force_values)
        fprintf('    Force range: %.0f - %.0f (raw), %.3f - %.3f (normalized)\n', ...
            min(trial_data.force_values), max(trial_data.force_values), ...
            min(trial_data.force_values_normalized), max(trial_data.force_values_normalized));
    end
    
    % Show trigger timing if detected (using MATLAB-aligned timestamps)
    if any(trial_data.triggers_detected) && isfield(trial_data, 'timestamps_matlab')
        trigger_times = trial_data.timestamps_matlab(trial_data.triggers_detected) - trial_data.trial_start_time_matlab;
        fprintf('    Trigger times (relative): [');
        fprintf('%.2f ', trigger_times);
        fprintf('] sec\n');
        
        fprintf('    Expected: [');
        fprintf('%.1f ', expected_sync_times);
        fprintf('] sec\n');
    end
end

function rate_code = hz_to_rate_code(frequency_hz)
    % Convert frequency in Hz to Arduino rate code byte
    % 
    % Predefined rates (recommended):
    %   200 Hz -> rate code 125 (custom: 5000µs interval)
    %   500 Hz -> rate code 2   (predefined: 2000µs interval)  
    %  1000 Hz -> rate code 3   (predefined: 1000µs interval)
    %
    % Arduino rate code mapping:
    %   1: 250 Hz   (4000µs)
    %   2: 500 Hz   (2000µs)  
    %   3: 1000 Hz  (1000µs) - default
    %   4: 2000 Hz  (500µs)
    %   5: 4000 Hz  (250µs)
    %   10-255: Custom interval = rate_code * 40µs
    %           (allows 400µs to 10200µs = 2.5kHz to 98Hz)
    
    switch frequency_hz
        case 250
            rate_code = 1;
        case 500
            rate_code = 2;
        case 1000
            rate_code = 3;
        case 2000
            rate_code = 4;
        case 4000
            rate_code = 5;
        otherwise
            % Custom rate: calculate interval and convert to rate code
            interval_us = 1000000 / frequency_hz;  % Convert Hz to microseconds
            
            % Custom rates use: interval = rate_code * 40µs
            % So: rate_code = interval / 40
            rate_code = round(interval_us / 40);
            
            % Clamp to valid custom range (10-255)
            if rate_code < 10
                warning('Frequency %d Hz too high for custom range, using rate_code=10 (2.5kHz)', frequency_hz);
                rate_code = 10;
            elseif rate_code > 255
                warning('Frequency %d Hz too low for custom range, using rate_code=255 (98Hz)', frequency_hz);
                rate_code = 255;
            end
    end
end

function set_arduino_sampling_rate(arduino_port, frequency_hz)
    % Set Arduino sampling rate using command protocol
    %
    % INTEGRATION NOTE: Add this function to your main experiment file
    % Call during setup phase after Arduino initialization
    
    rate_code = hz_to_rate_code(frequency_hz);
    
    fprintf('Setting Arduino sampling rate to %d Hz (rate code %d)...\n', frequency_hz, rate_code);
    
    try
        % Send rate change command: [250, rate_code]
        IOPort('Write', arduino_port, uint8([250, rate_code]));
        
        % Wait for rate change to take effect
        WaitSecs(1.0);
        
        % Clear buffer after rate change to remove any transition data
        IOPort('Purge', arduino_port);
        
        fprintf('✓ Arduino sampling rate set to %d Hz\n', frequency_hz);
        
    catch ME
        fprintf('❌ Failed to set Arduino sampling rate: %s\n', ME.message);
        rethrow(ME);
    end
end
