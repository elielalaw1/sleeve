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

## Return to base

NAVIGATE uses the iPhone GPS and true-north compass while the app is open. Enable precise location, SET BASE with a fresh fix within 15 m reported accuracy, then RETURN TO BASE. Direction and distance appear on phone and Watch; the UNO Q matrix shows eight-way arrows over the existing Bluetooth link. Use TEST ↑ and ROTATE LED to align the vertical matrix mounting with screen-up. Near the base, a ring indicates GPS uncertainty rather than claiming an exact arrival. Stale location/heading or Bluetooth updates clear the arrow. Coordinates remain on the phone. This is a direct bearing, not obstacle routing or an indoor positioning system. See the backend README for protocol, thresholds and validation commands.

### Indoor demo

Choose INDOOR · PHONE CAMERA in NAVIGATE, start camera tracking, mark the session base, then return to it using the estimated visual-inertial distance and direction. The ARKit camera session detects room-scale movement independently of GPS. Keep the rear camera uncovered, point at a lit textured floor/desk and keep Sleeve open. Lost/interrupted/reset tracking invalidates the session base. A near-base circle covers approximately 0.65 m. The same arrows drive the UNO Q matrix and the Watch labels this as camera tracking. This is real camera/motion estimation, not a fake GPS demo or a stored map.
