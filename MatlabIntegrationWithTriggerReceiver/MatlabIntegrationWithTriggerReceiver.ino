const int triggerPin = 2;  // TTL sync input
const int forcePin = A7;   // Force sensor analog input

const int pressThreshold = 300;
const int repeatFilter = 200;  // Refractory period in samples (adjust with rate)

// Configurable sampling rate
unsigned int samplingInterval = 1000;  // Default 1000µs = 1kHz
const unsigned int minInterval = 250;   // Max 4kHz
const unsigned int maxInterval = 10000; // Min 100Hz

// Command protocol constants
const byte CMD_SET_RATE = 250;  // Command to set sampling rate
// Trigger codes: 1-249 (normal triggers)
// Commands: 250-254 (special commands)  
// Marker: 255 (packet end marker)

// Press detection state variables
bool currentlyPressed = false;  // Current press state (for hysteresis)
bool newPressDetected = false; // Flag for new press detection
int samplesSinceLastPress = 0;  // Counter for refractory period

unsigned long lastMicros = 0;
byte commandBuffer = 0;  // For 2-byte command processing
bool waitingForCommandValue = false;

void setup() {
  pinMode(triggerPin, INPUT);
  pinMode(forcePin, INPUT_PULLUP);
  Serial.begin(115200);
}

void loop() {

  if (micros() - lastMicros >= samplingInterval) {
    uint16_t forceValue = 1025 - analogRead(forcePin);
    byte triggerVal = 2;
    lastMicros += samplingInterval;

    // === PRESS DETECTION LOGIC ===
    newPressDetected = false;
    
    // Increment refractory counter
    if (samplesSinceLastPress < repeatFilter) {
      samplesSinceLastPress++;
    }
    
    if (forceValue > pressThreshold) {
      // Force is above threshold
      if (!currentlyPressed && samplesSinceLastPress >= repeatFilter) {
        // New press detected: transition from unpressed to pressed AND refractory period passed
        newPressDetected = true;
        currentlyPressed = true;
        samplesSinceLastPress = 0;  // Reset refractory counter
      }
    } else {
      // Force is below threshold - allow future presses (hysteresis)
      currentlyPressed = false;
    }

    unsigned long t = micros();

    // === SERIAL COMMAND/TRIGGER PROCESSING ===
    while (Serial.available()) {
      byte receivedByte = Serial.read();
      
      if (waitingForCommandValue) {
        // Process command value
        processCommand(commandBuffer, receivedByte);
        waitingForCommandValue = false;
        commandBuffer = 0;
      } else if (receivedByte == CMD_SET_RATE) {
        // Start of 2-byte command sequence
        commandBuffer = receivedByte;
        waitingForCommandValue = true;
      } else if (receivedByte >= 1 && receivedByte <= 249) {
        // Normal trigger code (1-249)
        triggerVal = receivedByte;
      }
      // Ignore bytes 251-255 (reserved/invalid)
    }

    // Create 9-byte packet: [timestamp(4), force(2), trigger(1), press_detected(1), marker(1)]
    byte buffer[9];

    // Pack timestamp (4 bytes, little-endian)
    buffer[0] = t & 0xFF;
    buffer[1] = (t >> 8) & 0xFF;
    buffer[2] = (t >> 16) & 0xFF;
    buffer[3] = (t >> 24) & 0xFF;
    
    // Pack force value (2 bytes, little-endian)
    buffer[4] = forceValue & 0xFF;
    buffer[5] = (forceValue >> 8) & 0x03;  // only 2 bits used
    
    // Pack trigger value (1 byte)
    buffer[6] = byte(triggerVal);
    
    // Pack press detection flag (1 byte)
    buffer[7] = newPressDetected ? 1 : 0;
    
    // Packet marker (1 byte)
    buffer[8] = byte(255);

    // Send all 9 bytes
    Serial.write(buffer, 9);

  }
}

void processCommand(byte command, byte value) {
  switch (command) {
    case CMD_SET_RATE:
      setSamplingRate(value);
      break;
    // Add more commands here in the future if needed
    default:
      // Unknown command - ignore
      break;
  }
}

void setSamplingRate(byte rateCode) {
  unsigned int newInterval;
  
  // Predefined sampling rates for easy use
  switch (rateCode) {
    case 1:  newInterval = 4000;  break;  // 250 Hz
    case 2:  newInterval = 2000;  break;  // 500 Hz  
    case 3:  newInterval = 1000;  break;  // 1000 Hz (default)
    case 4:  newInterval = 500;   break;  // 2000 Hz
    case 5:  newInterval = 250;   break;  // 4000 Hz
    
    // Custom rate: value 10-255 sets interval directly as value*40 microseconds
    // This allows 400µs (2.5kHz) to 10200µs (98Hz) in 40µs steps
    default:
      if (rateCode >= 10) {
        newInterval = rateCode * 40;
      } else {
        return;  // Invalid rate code - ignore
      }
      break;
  }
  
  // Validate interval bounds
  if (newInterval >= minInterval && newInterval <= maxInterval) {
    samplingInterval = newInterval;
    
    // Optional: Send confirmation back to MATLAB
    // Format: [CMD_SET_RATE, actual_rate_code, current_interval_low, current_interval_high]
    Serial.write(CMD_SET_RATE);
    Serial.write(rateCode);
    Serial.write(lowByte(samplingInterval));
    Serial.write(highByte(samplingInterval));
  }
}