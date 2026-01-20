# Arduino-MATLAB Integration for Force Sensor Data Collection

This repository contains MATLAB scripts for integrating Arduino-based force sensor data collection into PsychToolbox experiments. The Arduino continuously samples force sensor data at 1kHz and streams it to MATLAB via serial communication.

## Quick Start: Connection Testing

### `simple_arduino_test.m`

Use this script to quickly verify that your Arduino is working correctly and that data communication is functioning as expected.

**Before running:**
1. **Set the correct COM port** on line 8: `arduino_port = 'COM5';` (check Device Manager for your Arduino's port)
2. Ensure Arduino is running the `MatlabIntegrationWithTriggerReceiver.ino` sketch

**What it does:**
- Connects to Arduino using the same configuration as the main experiment
- Records 3 seconds of continuous data
- Parses and validates the data packets
- Provides a connection quality assessment with clear pass/fail indicators

**Expected results:**
- ✅ Data rate: ~1000 Hz (samples per second)
- ✅ Force values: 0-1023 range with some variation
- ✅ Consistent timing: ~1ms intervals between samples
- ✅ Valid packet format with 255 end markers

Run this test first whenever troubleshooting Arduino connectivity issues.

## Configurable Sampling Rate

The Arduino firmware supports configurable sampling rates from 100Hz to 4kHz. The default rate is 1000Hz, but you can change this for your specific experimental needs.

### Setting Sampling Rate

**Important**: Always set the desired sampling rate immediately after connecting to Arduino and before starting your experiment. This should probably be set to match the sampling rate of the EEG device, or a multiple of it. Sampling rates above 1000Hz have not been tested. 

```matlab
% After initializing Arduino connection:
set_arduino_sampling_rate(arduino_port, 500);  % Set to 500Hz
```

### Rate Code Conversion

The system automatically converts Hz to Arduino rate codes using `hz_to_rate_code()`:
- Common frequencies (250Hz, 500Hz, 1000Hz, 2000Hz, 4000Hz) use predefined codes
- Other frequencies are calculated automatically
- Valid range: 100Hz to 4000Hz

### Trigger Code Restrictions  

**Important**: Only use trigger codes **1-249** in your experiments. Codes **250-255** are reserved for system commands (like sampling rate changes) and cannot be used as experiment triggers.

```matlab
% Valid trigger codes for your experiment:
trial_start_trigger = 101;    % ✓ Valid
sync_trigger = 150;           % ✓ Valid  
command_code = 250;           % ❌ Reserved - Do not use
```

## Main Integration: `test_arduino_eeg_integration.m`

This script replicates the structure of a complete PsychToolbox experiment with Arduino data collection. It demonstrates how to integrate Arduino force sensor data into your experimental workflow.

### Key Components

#### Configuration
Set your hardware ports in the configuration section:
```matlab
cfg.arduino_port = 'COM5';        % Arduino connection
cfg.eeg_port = 'COM3';             % EEG device (optional)
cfg.enable_eeg = false;            % Set true to test EEG integration
```

#### Main Functions and Usage

**1. Serial Port Initialization**
- `init_arduino_serial()` - Sets up continuous background data collection
- `init_eeg_serial()` - Configures EEG device for trigger sending (optional)

**2. During Experiment Trials**
```matlab
% Before each trial:
IOPort('Purge', arduino_port);              % Clear buffer

% During trial:
send_dual_trigger(trigger_code, arduino_port, eeg_port);  % Send triggers

% After trial:
trial_data = extract_trial_arduino_data(arduino_port, trial_start_time, 
                                       trial_end_time, buffer_sec, trial_start_code);
```

**3. Data Processing and Visualization**
- `parse_arduino_packets()` - Converts raw serial data into structured format
- `plot_trial_data()` - Visualizes force, triggers, and press events
- `display_trial_summary()` - Shows trial statistics

### Integration Points for Your Experiment

The helper functions are designed to be copied into your main experiment. Key integration points:

1. **Setup Phase**: Call `init_arduino_serial()` after PsychToolbox initialization
2. **Trial Start**: Call `IOPort('Purge', arduino_port)` to clear buffer
3. **Event Triggers**: Use `send_dual_trigger()` instead of your existing trigger function
4. **Trial End**: Call `extract_trial_arduino_data()` to collect and parse trial data
5. **Data Storage**: Save `trial_data` structure alongside your existing experimental data

## Arduino Data Format

The Arduino streams data as 9-byte packets at 1000 Hz:

### Packet Structure
| Bytes | Field | Description |
|-------|--------|-------------|
| 1-4 | `arduino_timestamp` | Microsecond timestamp from Arduino `micros()` |
| 5-6 | `force_value` | 10-bit force sensor reading (0-1023) |
| 7 | `trigger_state` | Echo of last received trigger code |
| 8 | `press_detected` | Press detection flag (0=no press, 1=press detected) |
| 9 | `marker` | Packet end marker (always 255) |

### Data Interpretation

**Arduino Timestamp**: 
- Raw Arduino microsecond counter
- Converted to seconds for analysis
- Used for precise timing alignment with MATLAB events

**Force Value**:
- `0`: Minimum force (no pressure)
- `1023`: Maximum force (full sensor range)
- Intermediate values represent proportional force levels
- Normalized to 0-1 range in analysis: `force_normalized = force_value / 1023`

**Trigger State**:
- Echoes the last trigger code sent from MATLAB
- Remains at last value until new trigger received
- Used for event synchronization and time alignment
- Common codes: 101 (trial start), 102 (trial end), 110+ (sync events)

**Press Detection**:
- `0`: No button press detected
- `1`: Button press event detected
- Includes debouncing and refractory period
- Edge detection: transitions from 0→1 indicate new press events

### Timing and Synchronization

The system uses trigger-based time alignment:
1. MATLAB sends trigger at trial start
2. Arduino echoes trigger in data stream
3. MATLAB finds trigger in Arduino data post-trial
4. Time offset calculated for precise synchronization
5. All Arduino timestamps converted to MATLAB time base

## Files Overview

- **`simple_arduino_test.m`** - Quick connection and data validation test
- **`test_arduino_eeg_integration.m`** - Complete integration demonstration with PTB
- **`plot_trial_data.m`** - Standalone data visualization function (see ExamplePlot.png)
- **Arduino sketch**: `MatlabIntegrationWithTriggerReceiver.ino` (see Arduino folder)

## Requirements

- MATLAB with PsychToolbox
- Arduino with force sensor hardware
- Serial communication via USB
- `MatlabIntegrationWithTriggerReceiver.ino` sketch uploaded to Arduino

## Troubleshooting

1. **Connection issues**: Run `simple_arduino_test.m` first
2. **Wrong COM port**: Check Device Manager, update port settings
3. **Low data rate**: Verify Arduino sketch and serial cable
4. **Timing issues**: Ensure `StartBackgroundRead=1` in IOPort configuration
5. **Parse errors**: Check packet format and end markers (should be 255)