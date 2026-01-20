%% simple_arduino_test.m
% Arduino data collection test with configurable sampling rate testing
% Tests multiple sampling frequencies and validates timing accuracy

clear; clc;

%% Configuration
arduino_port = 'COM4';  % Adjust for your Arduino port
arduino_baudrate = 115200;
record_duration = 4.0;   % Record for 4 seconds per test
test_frequencies = [200, 500, 1000];  % Hz - frequencies to test

fprintf('=== Arduino Sampling Rate Test ===\n');
fprintf('Port: %s\n', arduino_port);
fprintf('Recording duration: %.1f seconds per frequency\n', record_duration);
fprintf('Test frequencies: %s Hz\n', mat2str(test_frequencies));
fprintf('Expected packet format: 9 bytes [timestamp(4), force(2), trigger(1), press(1), marker(1)]\n\n');

% Display frequency to rate code mapping
fprintf('Frequency to Rate Code Mapping:\n');
for freq = test_frequencies
    rate_code = hz_to_rate_code(freq);
    fprintf('  %d Hz -> rate code %d\n', freq, rate_code);
end
fprintf('\n');

%% Connect to Arduino
try
    % Use same configuration as original working test
    port = IOPort('OpenSerialPort', arduino_port, sprintf('BaudRate=%d', arduino_baudrate));
    
    % Configure for continuous background reading with large buffer (same as original)
    % Arduino sends 9000 bytes/sec (9 bytes * 1000 Hz), so 450KB buffer allows ~50 seconds
    IOPort('ConfigureSerialPort', port, 'InputBufferSize=450000 StartBackgroundRead=1');
    
    fprintf('✓ Connected to Arduino\n');
    
    % Wait for Arduino to stabilize
    WaitSecs(2.0);
    IOPort('Purge', port);  % Clear initial data
    fprintf('✓ Arduino stabilized, buffer cleared\n\n');
    
catch ME
    fprintf('❌ Connection failed: %s\n', ME.message);
    return;
end

%% Test Each Frequency
test_results = struct();

for freq_idx = 1:length(test_frequencies)
    target_freq = test_frequencies(freq_idx);
    fprintf('=== TESTING %d Hz ===\n', target_freq);
    
    % Set sampling rate
    rate_code = hz_to_rate_code(target_freq);
    fprintf('Setting sampling rate to %d Hz (rate code %d)...\n', target_freq, rate_code);
    
    % Send rate change command: [250, rate_code]
    IOPort('Write', port, uint8([250, rate_code]));
    
    % Wait for rate change to take effect and stabilize
    WaitSecs(1.0);
    IOPort('Purge', port);  % Clear buffer after rate change
    fprintf('Rate changed, buffer cleared\n');
    
    % Record data at this frequency
    fprintf('Recording data for %.1f seconds...\n', record_duration);
    start_time = GetSecs();
    end_time = start_time + record_duration;
    
    % Send a test trigger halfway through
    trigger_sent_time = start_time + record_duration/2;
    trigger_sent = false;
    
    while GetSecs() < end_time
        current_time = GetSecs();
        
        % Send test trigger at halfway point
        if ~trigger_sent && current_time >= trigger_sent_time
            fprintf('Sending test trigger (code %d)...\n', 100 + freq_idx);
            IOPort('Write', port, uint8(100 + freq_idx));  % Different trigger per frequency
            trigger_sent = true;
        end
        
        WaitSecs(0.01);
    end
    
    % Wait for final data
    WaitSecs(0.2);
    
    % Read and analyze data
    [raw_data, ~] = IOPort('Read', port);
    fprintf('Raw data received: %d bytes\n', length(raw_data));
    
    if length(raw_data) < 18  % Need at least 2 packets
        fprintf('❌ Insufficient data for %d Hz test\n\n', target_freq);
        continue;
    end
    
    % Parse data
    [timestamps, force_values, trigger_states, press_detected] = parse_arduino_packets_simple(raw_data);
    
    if isempty(timestamps)
        fprintf('❌ Failed to parse data for %d Hz test\n\n', target_freq);
        continue;
    end
    
    % Analyze timing
    if length(timestamps) > 1
        actual_duration = timestamps(end) - timestamps(1);
        actual_rate = length(timestamps) / actual_duration;
        time_diffs = diff(timestamps);
        
        % Expected interval
        expected_interval = 1.0 / target_freq;
        mean_interval = mean(time_diffs);
        timing_error = abs(mean_interval - expected_interval);
        
        % Store results
        test_results.(sprintf('freq_%d', target_freq)) = struct(...
            'target_freq', target_freq, ...
            'actual_rate', actual_rate, ...
            'expected_interval', expected_interval, ...
            'mean_interval', mean_interval, ...
            'timing_error', timing_error, ...
            'n_samples', length(timestamps), ...
            'trigger_detected', any(trigger_states == (100 + freq_idx)));
        
        % Display results
        fprintf('Results for %d Hz:\n', target_freq);
        fprintf('  Samples collected: %d\n', length(timestamps));
        fprintf('  Expected rate: %d Hz\n', target_freq);
        fprintf('  Actual rate: %.1f Hz\n', actual_rate);
        fprintf('  Expected interval: %.6f sec\n', expected_interval);
        fprintf('  Actual interval: %.6f sec\n', mean_interval);
        fprintf('  Timing error: %.6f sec (%.1f%%)\n', timing_error, 100*timing_error/expected_interval);
        
        % Rate accuracy check
        rate_error_pct = 100 * abs(actual_rate - target_freq) / target_freq;
        if rate_error_pct < 2.0  % Allow 2% error
            fprintf('  ✓ Rate accuracy: GOOD (error: %.1f%%)\n', rate_error_pct);
        elseif rate_error_pct < 5.0
            fprintf('  ⚠️  Rate accuracy: MODERATE (error: %.1f%%)\n', rate_error_pct);
        else
            fprintf('  ❌ Rate accuracy: POOR (error: %.1f%%)\n', rate_error_pct);
        end
        
        % Trigger detection
        if any(trigger_states == (100 + freq_idx))
            fprintf('  ✓ Test trigger detected\n');
        else
            fprintf('  ⚠️  Test trigger not found\n');
        end
        
    else
        fprintf('❌ Insufficient samples for analysis\n');
    end
    
    fprintf('\n');
end

%% Overall Test Summary
fprintf('=== OVERALL TEST SUMMARY ===\n');
if ~isempty(fieldnames(test_results))
    fprintf('Frequency tests completed:\n');
    
    all_passed = true;
    for freq = test_frequencies
        field_name = sprintf('freq_%d', freq);
        if isfield(test_results, field_name)
            result = test_results.(field_name);
            rate_error_pct = 100 * abs(result.actual_rate - result.target_freq) / result.target_freq;
            
            if rate_error_pct < 2.0 && result.trigger_detected
                status = '✓ PASS';
            elseif rate_error_pct < 5.0
                status = '⚠️  MARGINAL';
                all_passed = false;
            else
                status = '❌ FAIL';
                all_passed = false;
            end
            
            if result.trigger_detected
                trigger_status = 'OK';
            else
                trigger_status = 'MISSING';
            end
            fprintf('  %d Hz: %s (error: %.1f%%, trigger: %s)\n', ...
                freq, status, rate_error_pct, trigger_status);
        else
            fprintf('  %d Hz: ❌ NO DATA\n', freq);
            all_passed = false;
        end
    end
    
    fprintf('\n');
    if all_passed
        fprintf('🎉 ALL TESTS PASSED - Arduino sampling rate control working correctly!\n');
    else
        fprintf('⚠️  Some tests had issues - check Arduino firmware and connections\n');
    end
else
    fprintf('❌ No tests completed successfully\n');
end

%% Cleanup
IOPort('Close', port);
fprintf('\n✓ Arduino frequency test completed\n');

%% Helper Functions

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

%% Helper Function (exact copy from original working test)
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