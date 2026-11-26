# Sleeve — Stranded expedition assistant

Wearable Arduino UNO Q prototype for exploring an unknown planet. A landscape iPhone provides the camera interface and saved records; Apple Watch shows status, measurements and tactile feedback. Qwiic Modulinos measure light, temperature/humidity and movement, provide buttons and a buzzer, and UNO Q's blue LED matrix reacts to activity.

## Main interaction

1. Hold **A** for 650 ms to enable the USB camera.
2. Centre one object and press **B** to scan.
3. If no personal reference matches, the phone asks **What is this?** Enter a name and tap **LEARN & SAVE**.
4. Scan a similar view again: Sleeve checks your saved visual references first and displays the name you taught it. A generic detector suggestion cannot override that name.
5. Press **C** to save subsequent recognized discoveries. Logbook holds discoveries and completed field recordings.

Personal recognition uses ORB features and geometric verification, not retraining a universal object classifier. Different appearances can require extra views. Sensor values describe measurements; they do not establish environmental safety.

Explore combines camera, measurements, scanning and naming in one screen. RESULT/LIVE changes the image within that screen. Reference matching handles feature geometry and a guarded local colour/shape fallback for low-texture coloured objects; duplicate names do not compete as different identities.

Phone/Watch screens use fixed pages and explicit page controls. From Logbook, **FIELD TOOLS** opens Site A/B measurement comparison, scene change detection and reference management. Recordings stop automatically and can be cancelled before saving. Confirmation, errors and cancellation have visible status and hardware/haptic feedback.

## Repository

- `SleeveUNOQ/`: App Lab backend, Arduino MCU sketch, model/runtime assets, service startup and recovery, tests and detailed setup notes.
- `SleeveApps/`: native SwiftUI iPhone/Apple Watch apps and shared Bluetooth/WatchConnectivity protocol. Open `Sleeve.xcodeproj` in Xcode; choose your own signing team.
- `SleeveButtonTest/`, `SleeveModulinoTest/`, `SleeveQwiicTest/`: hardware diagnostic sketches where available.
- `SleeveFrame/`, `SleeveFrameV3/`, `SleeveFrameV4/`: OpenSCAD designs, STL/3MF exports, printer profiles, historical G-code and assembly illustrations. G-code targets the documented printer/profile; re-slice CAD for your own printer.

## Run

Import `SleeveUNOQ` in Arduino App Lab on UNO Q, install the indicated libraries, and run it once to compile/upload. Its README explains the Bluetooth D-Bus/RouterBridge Compose overlay and startup services. Keep all five Modulinos on Wire1. Phone and board need the same local network for camera images and stored records; Bluetooth carries controls and telemetry.

The backend loads the bundled ARM64 OpenCV wheel on UNO Q. Host vision tests require a compatible host OpenCV installation; preload `cv2` before discovering `SleeveUNOQ/tests` to avoid selecting the ARM wheel on a Mac. Tests cover storage compatibility, HTTP contracts, learned-name precedence and persistence, obsolete scan rejection, cancellation rollback, retained site history, geometric matching, scene alignment and runtime recovery decisions.

## Included assets

Bundled MobileNet-SSD model provenance and MIT license are in `SleeveUNOQ/models/LICENSE` and the backend README. The ARM64 OpenCV wheel includes its upstream distribution metadata/licenses. The model remains a source of generic suggestions; personal names come from saved user references.

No runtime databases, private photos, Wi-Fi passwords, signing certificates, provisioning profiles or local caches are included. Existing records remain on the board.

## USB camera return to base

Navigation runs on UNO Q using the USB camera, not the phone camera or GPS. SET BASE records a textured scene; translate Sleeve/camera slowly sideways 20–30 cm to initialize the map, then move through overlapping stationary scene details. The local landmark map can extend beyond the original view. Loss of visual tracking pauses the arrow. The phone and Watch display the board's results; mapping can continue without the phone app in front.

Set the approximate camera-to-reference-scene distance under SCALE / ALIGN LED (default 150 cm). This provides approximate map scale, not calibrated ranging. Rotate/mirror the LED direction to match the physical mounting. The camera must move with Sleeve. Maps are transient and must be set again after restart. See the backend README for limitations, protocol and validation details. This prototype still needs a successful physical walk test in the intended room.

## Powerbank operation

The configured board starts Sleeve headlessly, reconnects to its saved Wi-Fi, and advertises Bluetooth. Keep hub/camera connected and replace the computer's power with suitable USB-C powerbank power. If using the hub's power input, use its PD port. Phone and board use the same saved local Wi-Fi for live video and results. The full matrix lights at maximum brightness in connected idle; navigation/effects take priority. Startup configuration has been checked; the actual powerbank cold-start test must be confirmed physically.

## Rescue Beacon

On the iPhone, tap **Rescue Beacon** in the bottom bar. Enter a short distress message, optionally enable the locator buzzer, and tap **Start broadcasting SOS**. The phone controls the board over its configured local network. After activation the UNO Q can continue transmitting if the phone leaves range. The LED matrix flashes SOS. Rescue mode temporarily switches the board’s Bluetooth service from ordinary Sleeve telemetry to a dedicated rescue service so the demo receiver can connect. Stop the beacon from the phone to restore normal Bluetooth operations. Restarting the board or its backend clears the beacon.

On a Bluetooth-equipped laptop, install Bleak in a virtual environment and run `python3 rescue_receiver.py`. Grant Bluetooth access when prompted. The receiver can start before or after activation and needs no shared Wi-Fi. It reads the distress message and writes a receipt for that specific session. The phone reports pickup and the connected Watch gives a success haptic when it receives the update. A receipt confirms local radio pickup only. This classroom protocol is unencrypted and unauthenticated; keep the message fictional.

To exercise the whole flow, install the updated board backend and sketch and rebuild both companion apps. Start with the receiver stopped, verify Broadcasting on the phone, run the receiver, check the printed message and pickup on the Watch, then stop and restart the beacon to obtain a fresh session.
