#include <Arduino_Modulino.h>
#include <Arduino_RouterBridge.h>

ModulinoButtons buttons;
ModulinoBuzzer buzzer;
ModulinoMovement movement;
ModulinoLight light;
ModulinoThermo thermo;

bool buttonsReady, buzzerReady, movementReady, lightReady, thermoReady;
bool buttonWasPressed;
unsigned long lastReport;

void setup() {
  Bridge.begin();
  Monitor.begin();
  Modulino.begin(Wire1);
  buttonsReady = buttons.begin();
  buzzerReady = buzzer.begin();
  movementReady = movement.begin();
  lightReady = light.begin();
  thermoReady = thermo.begin();
}

void loop() {
  if (buttonsReady && buttons.update()) {
    const bool pressed = buttons.isPressed(0) == HIGH;
    if (pressed && !buttonWasPressed) {
      Monitor.println("Button A pressed");
      if (buzzerReady) buzzer.tone(880, 150);
    }
    buttonWasPressed = pressed;
  }

  if (millis() - lastReport >= 1000) {
    lastReport = millis();
    Monitor.print(buttonsReady ? "Buttons OK | " : "Buttons missing | ");
    Monitor.print(buzzerReady ? "Buzzer OK | " : "Buzzer missing | ");
    if (thermoReady) {
      Monitor.print(thermo.getTemperature());
      Monitor.print(" C, ");
      Monitor.print(thermo.getHumidity());
      Monitor.print(" % RH | ");
    } else {
      Monitor.print("Thermo missing | ");
    }
    if (lightReady && light.update()) {
      Monitor.print(light.getLux());
      Monitor.print(" lux | ");
    } else {
      Monitor.print("Light unavailable | ");
    }
    if (movementReady && movement.update()) {
      Monitor.print("XYZ: ");
      Monitor.print(movement.getX());
      Monitor.print(", ");
      Monitor.print(movement.getY());
      Monitor.print(", ");
      Monitor.println(movement.getZ());
    } else {
      Monitor.println("Movement unavailable");
    }
  }
  delay(20);
}
