#include <Wire.h>
#include <Arduino_RouterBridge.h>

void setup() {
  Bridge.begin();
  Monitor.begin();
  Wire1.begin();
}

void loop() {
  Monitor.println("Qwiic scan (Wire1)");
  unsigned int found = 0;
  for (uint8_t address = 0x08; address < 0x78; ++address) {
    Wire1.beginTransmission(address);
    if (Wire1.endTransmission() == 0) {
      Monitor.print("Found 0x");
      Monitor.println(address, HEX);
      ++found;
    }
  }
  Monitor.print("Devices found: ");
  Monitor.println(found);
  delay(3000);
}
