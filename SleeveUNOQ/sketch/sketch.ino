#include <Arduino_Modulino.h>
#include <Arduino_LED_Matrix.h>
#include <stdio.h>
#include "navigation_matrix.h"
#define UPDATE_THREAD_STACK_SIZE 16384
#include <Arduino_RouterBridge.h>
#include <atomic>

std::atomic<int> pendingCommand{0};
std::atomic<int> pendingUICue{-1};
std::atomic<int> pendingVisual{-1};
std::atomic<unsigned long> hostSeenAt{0};
std::atomic<bool> phoneConnected{false};
std::atomic<unsigned long> connectionStartedAt{0};
std::atomic<int> matrixLitPixels{0};
std::atomic<unsigned long> matrixReport{0};
std::atomic<int> rescueMode{0};
std::atomic<unsigned long> rescueUpdated{0};

bool rescuePulse(unsigned long now) {
  // SOS: three short, three long, three short, followed by a seven-unit gap.
  const char pattern[] = "1010100011101110111000101010000000";
  return pattern[(now / 200) % (sizeof(pattern)-1)] == '1';
}

unsigned long matrixFrames = 0;
std::atomic<int> navigationCommand{0};
std::atomic<unsigned long> navigationSeenAt{0};
std::atomic<int> navigationReport{0};
Arduino_LED_Matrix matrix;
static uint8_t matrixPixels[104];
int visualMode = 0;
unsigned long visualStarted, lastMatrixFrame;

void drawFeedback(unsigned long now) {
  if (now - lastMatrixFrame < 100) return;
  lastMatrixFrame = now;
  int event = pendingVisual.exchange(-1);
  if (event >= 0) { visualMode = event; visualStarted = now; }
  const unsigned long age = now - visualStarted;
  if ((visualMode == 1 && age > 25000) || (visualMode > 1 && age > 1800)) visualMode = 0;
  memset(matrixPixels, 0, sizeof(matrixPixels));
  for (int y = 0; y < 8; ++y) for (int x = 0; x < 13; ++x) {
    const int distance = abs(x-6) + abs(y-3);
    uint8_t brightness = 0;
    if (visualMode == 1) {
      const int beam = (now/100)%13;
      brightness = x == beam ? 5 : (abs(x-beam) == 1 ? 2 : 0);
    } else if (visualMode == 2) {
      const int radius = age/120;
      if (distance <= radius && distance >= radius-3) brightness = 7;
      else if (distance < radius) brightness = age < 700 ? 3 : 1;
    } else if (visualMode == 3) {
      if ((x >= 3 && x <= 5 && y == x-1) || (x >= 5 && x <= 9 && y == 9-x)) brightness = 7;
      else if (distance == (int)(age/180)%8) brightness = 2;
    } else if (visualMode == 4) {
      if ((x == 6 && y >= 1 && y <= 4) || (x == 6 && y == 6)) brightness = 5;
      else if (distance == 5) brightness = 1;
    } else {
      const int ripple = ((int)(now/180) - distance + 28)%14;
      brightness = ripple == 0 ? 2 : (ripple == 1 ? 1 : 0);
      if (distance == 0) brightness = ((now/900)%2) + 1;
    }
    if (hostSeenAt.load() && now-hostSeenAt.load() > 8000) brightness = (x == 6 && y == 3) ? 1 : 0;
    matrixPixels[y*13+x] = brightness;
  }
  if(visualMode==0 && phoneConnected.load()) drawConnectedIdle(matrixPixels);
  const int nav = navigationCommand.load();
  int navState = navigationState(nav, now, navigationSeenAt.load());
  // Short detection/save signals take priority, then arrows resume.
  if(navState && (visualMode==0 || (visualMode==1 && age>1800))) drawNavigation(matrixPixels,navState,nav%8,now);
  if(phoneConnected.load() && now-connectionStartedAt.load()<1000) drawConnectedIdle(matrixPixels);
  if(hostSeenAt.load() && now-hostSeenAt.load()>8000) {
    memset(matrixPixels,0,sizeof(matrixPixels)); matrixPixels[3*13+6]=1;
    if(navState) navState=1;
  }
  if (rescueMode.load() && now - rescueUpdated.load() < 7000) {
    memset(matrixPixels, rescuePulse(now) ? 5 : 0, sizeof(matrixPixels));
  }
  navigationReport.store(navState*8+nav%8);
  uint8_t peak = 0;
  int lit=0;
  for (uint8_t pixel : matrixPixels) { if(pixel>peak) peak=pixel; if(pixel) ++lit; }
  matrixLitPixels.store(lit);
  matrix.draw(matrixPixels);
  ++matrixFrames;
  matrixReport.store(0x5A000000UL | ((matrixFrames & 0xffffUL) << 8) | ((visualMode & 15) << 4) | peak);
}

bool queueCommand(int command) {
  int empty = 0;
  return pendingCommand.compare_exchange_strong(empty, command);
}

ModulinoButtons buttons;
ModulinoBuzzer buzzer;
ModulinoMovement movement;
ModulinoLight light;
ModulinoThermo thermo;

bool buttonsReady, buzzerReady, movementReady, lightReady, thermoReady;
bool buttonA, buttonB, buttonC, motionSampleValid, lightSampleValid;
int activeAlert;
unsigned long photoRequests, scanRequests, saveRequests, buttonAPressedAt;
bool cameraEnabled, buttonAHeld;
constexpr unsigned long cameraHoldMs = 650;
unsigned long lastSample, lastMotionSample, lastLightSample;
float temperature, humidity, lux, acceleration[3], rotation[3];

// Fixed buffers avoid repeated String allocation in the long-running telemetry loop.
static char statusBuffer[512], jsonNumbers[9][24], accJSON[80], rotJSON[80];
void jsonNumber(float value, bool valid, char* output, size_t size) {
  if (!valid || !isfinite(value) || fabs(value) > 1000000) { snprintf(output, size, "null"); return; }
  const long scaled = lroundf(value * 100);
  const unsigned long magnitude = scaled < 0 ? -scaled : scaled;
  snprintf(output, size, "%s%lu.%02lu", scaled < 0 ? "-" : "", magnitude/100, magnitude%100);
}

const char* sleeveStatus() {
  jsonNumber(temperature, thermoReady, jsonNumbers[0], 24);
  jsonNumber(humidity, thermoReady, jsonNumbers[1], 24);
  jsonNumber(lux, lightSampleValid, jsonNumbers[2], 24);
  for (int i=0; i<3; ++i) {
    jsonNumber(acceleration[i], motionSampleValid, jsonNumbers[3+i], 24);
    jsonNumber(rotation[i], motionSampleValid, jsonNumbers[6+i], 24);
  }
  if (motionSampleValid) {
    snprintf(accJSON, sizeof(accJSON), "[%s,%s,%s]", jsonNumbers[3],jsonNumbers[4],jsonNumbers[5]);
    snprintf(rotJSON, sizeof(rotJSON), "[%s,%s,%s]", jsonNumbers[6],jsonNumbers[7],jsonNumbers[8]);
  } else { strcpy(accJSON,"null"); strcpy(rotJSON,"null"); }
  const int flags = buttonA | (buttonB << 1) | (buttonC << 2) |
                   (buttonsReady << 3) | (buzzerReady << 4) | (cameraEnabled << 5);
  snprintf(statusBuffer,sizeof(statusBuffer),"[%s,%s,%s,%s,%s,%d,%d,%lu,%lu,%lu,%lu]",
           jsonNumbers[0],jsonNumbers[1],jsonNumbers[2],accJSON,rotJSON,flags,activeAlert,
           photoRequests,scanRequests,saveRequests,millis());
  return statusBuffer;
}

bool sleeveBeep() {
  if (!buzzerReady) return false;
  buzzer.tone(1100, 65);
  return true;
}

bool sleevePhotoFeedback(bool saved) {
  if (!buzzerReady || activeAlert) return false;
  if (saved) buzzer.tone(1560, 125);
  else buzzer.tone(280, 300);
  return true;
}

bool sleeveAcknowledge(int alert) {
  if (alert == 0 || alert != activeAlert) return false;
  activeAlert = 0;
  if (buzzerReady) {
    buzzer.noTone();
    buzzer.tone(480, 100);
  }
  return true;
}

bool sleeveScanFeedback(int cue) {
  if (!buzzerReady || activeAlert) return false;
  if (cue == 1) buzzer.tone(390, 220);
  else if (cue == 2) buzzer.tone(1850, 180);
  else buzzer.tone(520, 140);
  return true;
}

void setup() {
  matrix.begin();
  matrix.setGrayscaleBits(3);
  drawFeedback(millis());
  Bridge.begin();
  Bridge.provide("sleeve_heartbeat", []() {
    hostSeenAt.store(millis());
    return matrixReport.load();
  });
  Bridge.provide("sleeve_heartbeat_v2", [](bool connected) {
    const unsigned long now=millis();
    if(connected && !phoneConnected.load()) connectionStartedAt.store(now);
    phoneConnected.store(connected);
    hostSeenAt.store(now);
    return matrixReport.load();
  });
  Bridge.provide("sleeve_rescue", [](int mode) {
    if (mode < 0 || mode > 2) return false;
    rescueUpdated.store(millis());
    rescueMode.store(mode);
    return true;
  });
  Bridge.provide("sleeve_matrix_lit", []() { return matrixLitPixels.load(); });
  Bridge.provide("sleeve_navigation", [](int command) {
    if(command<0 || command>31) return false;
    navigationSeenAt.store(millis());
    navigationCommand.store(command);
    return true;
  });
  Bridge.provide("sleeve_nav_status", []() { return navigationReport.load(); });
  Bridge.provide("sleeve_visual", [](int mode) {
    if (mode < 0 || mode > 4) return false;
    hostSeenAt.store(millis());
    pendingVisual.store(mode);
    return true;
  });
  Bridge.provide("sleeve_ui_feedback", [](int cue) {
    if (cue < 0 || cue >= 40) return false;
    pendingUICue.store(cue);
    return true;
  });
  Bridge.provide("sleeve_beep", []() { return queueCommand(1); });
  Bridge.provide("sleeve_photo_feedback", [](bool saved) { return queueCommand(saved ? 2 : 3); });
  Bridge.provide("sleeve_scan_feedback", [](int cue) { return queueCommand(10 + cue); });
  Bridge.provide("sleeve_ack", [](int alert) { return queueCommand(256 + alert); });
  Bridge.provide("sleeve_action", [](int action) { return action >= 4 && action <= 6 && queueCommand(action); });
  Modulino.begin(Wire1);
  buttonsReady = buttons.begin();
  buzzerReady = buzzer.begin();
  movementReady = movement.begin();
  lightReady = light.begin();
  thermoReady = thermo.begin();
  temperature = NAN;
  humidity = NAN;


}

void loop() {
  static bool previousPulse = false;
  const auto rescueNow = millis();
  const bool pulse = rescueMode.load() == 2 && rescueNow-rescueUpdated.load() < 7000 && rescuePulse(rescueNow);
  if (pulse && !previousPulse && buzzerReady && !activeAlert) buzzer.tone(1000, 140);
  previousPulse = pulse;
  // Retry modules that were absent or still booting during setup.
  static unsigned long lastModuleRetry;
  if (millis() - lastModuleRetry >= 2000) {
    lastModuleRetry = millis();
    if (!buttonsReady) buttonsReady = buttons.begin();
    if (!buzzerReady) buzzerReady = buzzer.begin();
    if (!movementReady) movementReady = movement.begin();
    if (!lightReady) lightReady = light.begin();
    if (!thermoReady) thermoReady = thermo.begin();
  }
  // Keep sensor I2C and RPC handlers on the same sketch thread.
  const int command = pendingCommand.exchange(0);
  if (command == 1) sleeveBeep();
  else if (command == 2) sleevePhotoFeedback(true);
  else if (command == 3) sleevePhotoFeedback(false);
  else if (command == 4) {
    cameraEnabled = !cameraEnabled;
    if (buzzerReady && !activeAlert) buzzer.tone(cameraEnabled ? 980 : 580, 165);
  }
  else if (command == 5 && cameraEnabled) ++scanRequests;
  else if (command == 6) ++saveRequests;
  else if (command >= 10 && command <= 13) sleeveScanFeedback(command - 10);
  else if (command >= 256) sleeveAcknowledge(command - 256);

  // UI sounds use their own slot so a tap cannot displace a camera/scan/save command.
  const int cue = pendingUICue.exchange(-1);
  if (cue >= 0 && buzzerReady && !activeAlert) {
    constexpr int frequencies[] = {
      620, 740, 860, 980, 500, 1100, 1220, 1340,
      1460, 1580, 1700, 1820, 1940, 2060, 2180, 2300,
      2420, 560, 680, 800, 920, 1040, 1160, 1280,
      1400, 1520, 1640, 1760, 1880, 2000, 2120, 2240
    };
    const int frequency = cue < 32 ? frequencies[cue] : 2600 + (cue-32)*120;
    buzzer.tone(frequency, 55);
  }

  if (buttonsReady && buttons.update()) {
    const bool pressed = buttons.isPressed(0) == HIGH;
    if (pressed && !buttonA) {
      buttonAPressedAt = millis();
      buttonAHeld = false;
    } else if (!pressed && buttonA && !buttonAHeld && cameraEnabled) {
      ++photoRequests;
    }
    buttonA = pressed;

    const bool scanPressed = buttons.isPressed(1) == HIGH;
    if (scanPressed && !buttonB) {
      if (cameraEnabled) {
        ++scanRequests;
        if (buzzerReady && !activeAlert) buzzer.tone(740, 80);
      } else if (buzzerReady && !activeAlert) {
        buzzer.tone(310, 110);
      }
    }
    buttonB = scanPressed;
    const bool savePressed = buttons.isPressed(2) == HIGH;
    if (savePressed && !buttonC) ++saveRequests;
    buttonC = savePressed;
  }

  const unsigned long now = millis();
  drawFeedback(now);
  if (buttonA && !buttonAHeld && now - buttonAPressedAt >= cameraHoldMs) {
    buttonAHeld = true;
    cameraEnabled = !cameraEnabled;
    if (buzzerReady && !activeAlert) buzzer.tone(cameraEnabled ? 980 : 580, 165);
  }
  if (now - lastSample >= 500) {
    lastSample = now;
    if (movementReady && movement.update()) {
      acceleration[0] = movement.getX();
      acceleration[1] = movement.getY();
      acceleration[2] = movement.getZ();
      rotation[0] = movement.getRoll();
      rotation[1] = movement.getPitch();
      rotation[2] = movement.getYaw();
      motionSampleValid = true;
      lastMotionSample = now;
    }
    if (thermoReady) {
      temperature = thermo.getTemperature();
      humidity = thermo.getHumidity();
    }
    if (lightReady && light.update()) {
      lux = light.getLux();
      lightSampleValid = true;
      lastLightSample = now;
    }
  }
  if (now - lastMotionSample > 3000) motionSampleValid = false;
  if (now - lastLightSample > 3000) lightSampleValid = false;
  static unsigned long lastStatus;
  if (millis() - lastStatus >= 500) {
    lastStatus = millis();
    Bridge.notify("sleeve_push_status", sleeveStatus());
  }
  delay(20);
}
