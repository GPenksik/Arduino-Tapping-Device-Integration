%% arduino_trigger_spacing_test.m
% Arduino trigger timing precision test
% Sends triggers at regular intervals and analyzes timing accuracy through the communication chain

clear; clc;

%% Configuration
arduino_port = 'COM5';  % Adjust for your Arduino port
arduino_baudrate = 115200;
sampling_rate = 1000;   % Fixed at 1000 Hz for this test
record_duration = 10.0;  % Total recording time in seconds
trigger_interval = 0.1;  % Send trigger every 0.5 seconds
trigger_start_code = 100; % Starting trigger code

fprintf('=== Arduino Trigger Timing Precision Test ===\n');
fprintf('Port: %s\n', arduino_port);
fprintf('Sampling rate: %d Hz (fixed)\n', sampling_rate);
fprintf('Recording duration: %.1f seconds\n', record_duration);
fprintf('Trigger interval: %.3f seconds\n', trigger_interval);
fprintf('Expected triggers: %d\n', floor(record_duration / trigger_interval));
fprintf('Expected packet format: 9 bytes [timestamp(4), force(2), trigger(1), press(1), marker(1)]\n\n');

%% Connect to Arduino
try
    % Use same configuration as original working test
    port = IOPort('OpenSerialPort', arduino_port, sprintf('BaudRate=%d', arduino_baudrate));
    
    % Configure for continuous background reading with large buffer
    % Arduino sends 9000 bytes/sec (9 bytes * 1000 Hz), so 450KB buffer allows ~50 seconds
    IOPort('ConfigureSerialPort', port, 'InputBufferSize=450000 StartBackgroundRead=1');
    
    fprintf('✓ Connected to Arduino\n');
    
    % Set sampling rate to 1000 Hz (rate code 3)
    fprintf('Setting sampling rate to %d Hz...\n', sampling_rate);
    IOPort('Write', port, uint8([250, 3]));  % Command: [250, 3] for 1000Hz
    
    % Wait for Arduino to stabilize
    WaitSecs(2.0);
    fprintf('✓ Arduino stabilized at %d Hz, buffer cleared\n\n', sampling_rate);
    
catch ME
    fprintf('❌ Connection failed: %s\n', ME.message);
    return;
end

%% Trigger Timing Test
fprintf('=== STARTING TRIGGER TIMING TEST ===\n');
IOPort('Purge', port);  % Clear initial data

% Calculate trigger schedule
expected_triggers = floor(record_duration / trigger_interval);
nominal_times = (0:expected_triggers-1) * trigger_interval;

% Pre-allocate arrays for timing data
actual_send_times = zeros(1, expected_triggers);
trigger_codes_sent = zeros(1, expected_triggers);

fprintf('Starting %d-second recording with %d triggers at %.3f-second intervals...\n', ...
    record_duration, expected_triggers, trigger_interval);

% Start recording
start_time = GetSecs();
end_time = start_time + record_duration;

trigger_index = 1;
next_trigger_time = start_time + trigger_interval;

fprintf('Recording started at %.3f\n', start_time);
fprintf('Triggers will be sent at: ');

% Main timing loop
while GetSecs() < end_time && trigger_index <= expected_triggers
    current_time = GetSecs();
    
    % Check if it's time to send the next trigger
    if current_time >= next_trigger_time
        % Record actual send time
        
        % Generate unique trigger code
        trigger_code = trigger_start_code + trigger_index;
        trigger_codes_sent(trigger_index) = trigger_code;
        
        % Send trigger
        actual_send_times(trigger_index) = GetSecs();
        IOPort('Write', port, uint8(trigger_code));
        
        % Debug output
        elapsed = current_time - start_time;
        fprintf('%.3fs ', elapsed);
        
        % Schedule next trigger
        trigger_index = trigger_index + 1;
        next_trigger_time = start_time + trigger_index * trigger_interval;
    end
    
    % Small sleep to prevent excessive CPU usage
    WaitSecs(0.001);
end

fprintf('\n');

% Wait for any remaining data
WaitSecs(0.5);
final_time = GetSecs();

fprintf('Recording completed at %.3f (duration: %.3fs)\n', final_time, final_time - start_time);
fprintf('Triggers sent: %d/%d\n\n', trigger_index - 1, expected_triggers);

%% Data Collection and Parsing
fprintf('=== ANALYZING RECEIVED DATA ===\n');

% Read and parse Arduino data
[raw_data, ~] = IOPort('Read', port);
fprintf('Raw data received: %d bytes\n', length(raw_data));

if length(raw_data) < 18  % Need at least 2 packets
    fprintf('❌ Insufficient data received\n');
    IOPort('Close', port);
    return;
end

% Parse data packets
[timestamps, force_values, trigger_states, press_detected] = parse_arduino_packets_simple(raw_data);

if isempty(timestamps)
    fprintf('❌ Failed to parse Arduino data\n');
    IOPort('Close', port);
    return;
end

fprintf('✓ Parsed %d data samples\n', length(timestamps));
fprintf('✓ Time range: %.3f to %.3f seconds (%.3fs duration)\n', ...
    timestamps(1), timestamps(end), timestamps(end) - timestamps(1));

%% Cleanup
IOPort('Close', port);
fprintf('\n✓ Arduino trigger timing test completed\n');

%% Trigger Detection and Analysis
fprintf('\n=== TRIGGER DETECTION ===\n');

% Find trigger events in received data
triggers_sent = trigger_index - 1;  % Actual number sent
received_trigger_times = [];
received_trigger_codes = [];

for i = 1:triggers_sent
    expected_code = trigger_start_code + i;
    
    % Find where this trigger appears in the data
    trigger_indices = find(trigger_states == expected_code);
    
    if ~isempty(trigger_indices)
        % Use first occurrence of this trigger code
        trigger_time = timestamps(trigger_indices(1));
        received_trigger_times(end+1) = trigger_time;
        received_trigger_codes(end+1) = expected_code;
        
        fprintf('Trigger %d (code %d): received at %.3fs\n', i, expected_code, trigger_time);
    else
        fprintf('⚠️  Trigger %d (code %d): NOT FOUND in data\n', i, expected_code);
    end
end

triggers_received = length(received_trigger_times);
fprintf('\nTriggers sent: %d, received: %d (%.1f%% success rate)\n', ...
    triggers_sent, triggers_received, 100*triggers_received/triggers_sent);

if triggers_received < 2
    fprintf('❌ Insufficient triggers received for interval analysis\n');
    IOPort('Close', port);
    return;
end

%% Interval Timing Analysis
fprintf('\n=== INTERVAL TIMING ANALYSIS ===\n');

% Calculate intervals for each timing method
n_intervals = triggers_received - 1;

if n_intervals >= 1
    % 1. Nominal intervals (target spacing)
    nominal_intervals = repmat(trigger_interval, 1, n_intervals);
    
    % 2. Actual send intervals (MATLAB timing)
    send_times_subset = actual_send_times(1:triggers_received);
    actual_send_intervals = diff(send_times_subset);
    
    % 3. Received intervals (Arduino data timing)
    received_intervals = diff(received_trigger_times);
    
    % Convert Arduino timestamps to same time base as MATLAB for comparison
    % Use first trigger as time alignment point
    matlab_first_trigger = send_times_subset(1);
    arduino_first_trigger = received_trigger_times(1);
    time_offset = matlab_first_trigger - arduino_first_trigger;
    
    fprintf('Time alignment: MATLAB first trigger at %.3f, Arduino at %.3f (offset: %.3f)\n', ...
        matlab_first_trigger, arduino_first_trigger, time_offset);
    
    % Statistics for each timing method
    fprintf('\nInterval Statistics:\n');
    
    % Nominal
    fprintf('  NOMINAL (target %.3f s):\n', trigger_interval);
    fprintf('    Mean: %.3f s, Std: %.3f s\n', mean(nominal_intervals), std(nominal_intervals));
    
    % Actual send timing
    fprintf('  MATLAB SEND timing:\n');
    fprintf('    Mean: %.3f s, Std: %.3f s\n', mean(actual_send_intervals), std(actual_send_intervals));
    fprintf('    Min: %.3f s, Max: %.3f s, Range: %.3f s\n', ...
        min(actual_send_intervals), max(actual_send_intervals), range(actual_send_intervals));
    
    % Received timing  
    fprintf('  ARDUINO RECEIVED timing:\n');
    fprintf('    Mean: %.3f s, Std: %.3f s\n', mean(received_intervals), std(received_intervals));
    fprintf('    Min: %.3f s, Max: %.3f s, Range: %.3f s\n', ...
        min(received_intervals), max(received_intervals), range(received_intervals));
    
    % Error analysis
    fprintf('\nTiming Errors (vs nominal %.3f s):\n', trigger_interval);
    
    % MATLAB send errors
    send_errors = actual_send_intervals - trigger_interval;
    send_error_ms = send_errors * 1000;
    fprintf('  MATLAB SEND errors:\n');
    fprintf('    Mean: %.3f ms, Std: %.3f ms, Max: %.3f ms\n', ...
        mean(send_error_ms), std(send_error_ms), max(abs(send_error_ms)));
    
    % Arduino receive errors
    receive_errors = received_intervals - trigger_interval;
    receive_error_ms = receive_errors * 1000;
    fprintf('  ARDUINO RECEIVED errors:\n');
    fprintf('    Mean: %.3f ms, Std: %.3f ms, Max: %.3f ms\n', ...
        mean(receive_error_ms), std(receive_error_ms), max(abs(receive_error_ms)));
    
    % Communication delay analysis
    fprintf('\nCommunication Analysis:\n');
    if triggers_received == triggers_sent
        % Calculate send-to-receive delays for each trigger
        arduino_times_aligned = received_trigger_times + time_offset;
        communication_delays = arduino_times_aligned - send_times_subset;
        delay_ms = communication_delays * 1000;
        
        fprintf('  Send-to-receive delays:\n');
        fprintf('    Mean: %.3f ms, Std: %.3f ms\n', mean(delay_ms), std(delay_ms));
        fprintf('    Min: %.3f ms, Max: %.3f ms, Range: %.3f ms\n', ...
            min(delay_ms), max(delay_ms), range(delay_ms));
    end
    
else
    fprintf('❌ Not enough trigger intervals for analysis\n');
end

%% Overall Assessment
fprintf('\n=== OVERALL ASSESSMENT ===\n');

% Timing precision thresholds
excellent_threshold = 2.0;  % ms
good_threshold = 5.0;       % ms
acceptable_threshold = 10.0; % ms

if n_intervals >= 1
    % Assess MATLAB send timing
    send_precision_ms = std(send_error_ms);
    if send_precision_ms <= excellent_threshold
        send_rating = '🟢 EXCELLENT';
    elseif send_precision_ms <= good_threshold
        send_rating = '🟡 GOOD';
    elseif send_precision_ms <= acceptable_threshold
        send_rating = '🟠 ACCEPTABLE';
    else
        send_rating = '🔴 POOR';
    end
    
    % Assess Arduino receive timing
    receive_precision_ms = std(receive_error_ms);
    if receive_precision_ms <= excellent_threshold
        receive_rating = '🟢 EXCELLENT';
    elseif receive_precision_ms <= good_threshold
        receive_rating = '🟡 GOOD';
    elseif receive_precision_ms <= acceptable_threshold
        receive_rating = '🟠 ACCEPTABLE';
    else
        receive_rating = '🔴 POOR';
    end
    
    % Success rate assessment
    success_rate = 100 * triggers_received / triggers_sent;
    if success_rate >= 100
        success_rating = '🟢 PERFECT';
    elseif success_rate >= 95
        success_rating = '🟡 VERY GOOD';
    elseif success_rate >= 90
        success_rating = '🟠 ACCEPTABLE';
    else
        success_rating = '🔴 POOR';
    end
    
    fprintf('Trigger Success Rate: %.1f%% (%d/%d) - %s\n', success_rate, triggers_received, triggers_sent, success_rating);
    fprintf('MATLAB Send Precision: %.3f ms std - %s\n', send_precision_ms, send_rating);
    fprintf('Arduino Receive Precision: %.3f ms std - %s\n', receive_precision_ms, receive_rating);
    
    % Overall recommendation
    fprintf('\nRecommendations:\n');
    if send_precision_ms > good_threshold
        fprintf('⚠️  MATLAB timing variability is high - consider using higher priority or real-time scheduling\n');
    end
    if receive_precision_ms > good_threshold
        fprintf('⚠️  Arduino receive timing variability is high - check serial communication and Arduino load\n');
    end
    if success_rate < 100
        fprintf('⚠️  Some triggers were lost - check serial buffer sizes and communication stability\n');
    end
    if send_precision_ms <= good_threshold && receive_precision_ms <= good_threshold && success_rate >= 95
        fprintf('✅ Trigger timing system is working well for experimental use\n');
    end
    
else
    fprintf('❌ Cannot provide assessment - insufficient data\n');
end


%% Helper Functions

function [timestamps, force_values, trigger_states, press_detected] = parse_arduino_packets_simple(raw_data)
    % Parse Arduino 9-byte packets: [timestamp(4), force(2), trigger(1), press_detected(1), marker(1)]
    % Uses exact same logic as the working original test
    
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