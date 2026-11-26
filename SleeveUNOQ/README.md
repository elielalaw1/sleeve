## Latest update: unified Explore and recognition robustness

Explore now combines camera, measurements, scan controls and naming. RESULT/LIVE switches between the analyzed frame and live video without changing tabs. Reference matching groups duplicate names case-insensitively, so two saved Snus records do not compete as different identities. It first uses ORB geometry, then a conservative local colour/shape template check across scales for low-texture coloured subjects; this fallback requires matching saturation structure, local grayscale structure and hue. It rejects blank same-background and differently shaped same-colour controls in regression tests. One view still cannot establish every appearance of a category. New scans pick the sharpest of three steady camera frames to reduce autofocus blur.

# Current interaction (26 November 2026)

B scans the object in the centre of the camera image. The service first compares saved personal references using ORB and geometric verification. If a personal appearance matches, its user-assigned name is displayed. Otherwise SCAN asks **What is this?**: enter a name and tap **LEARN & SAVE**. The exact analyzed frame is registered, and a named discovery is saved automatically. Generic MobileNet detections are suggestions and never override a learned personal name. Existing records are retained.

This is appearance matching from a few reference views, not retraining MobileNet or learning a universal category from one image. Another brand, back view, occlusion or plain surface can require another named reference. Reusing a name adds a view (up to six per name). Names and image references persist in field.sqlite3. POST /scan/learn takes the current scan id and name and rejects obsolete scan IDs.

Phone and Watch use fixed pages instead of scroll containers. On phone the main tabs are Explore, Scan and Logbook. Field tools for sites, scene comparisons and reference management are available from Logbook. Saved details, notes, settings and longer text use explicit page controls.

The sections below also document earlier prototype interactions and the retained service interfaces.

# Sleeve HUD

Import this folder into Arduino App Lab on UNO Q and run it. Stop the previous Modulino test first. Keep the five modules on the Wire1 Qwiic chain. The first setup needs access to the Arduino library and Python package registries if their packages are missing.

Enable Bluetooth on iPhone and allow Sleeve access when asked. The app finds the board's Sleeve service automatically. The HUD is online once the board reports valid sensor status.

Tap the HUD for a short beep. Hold button A for about 0.65 seconds to toggle the camera. With the camera on, tap A to capture a photo. The app stores each JPEG and its sensor metadata together under photos/ on UNO Q. Button C remains available for another action.

On App Lab versions that omit the host Bluetooth socket from the app container, first start the app once to generate its Compose file and upload the sketch. Then run the following from the imported app folder on UNO Q.

```sh
docker compose -f .cache/app-compose.yaml -f bluetooth.compose.yaml up -d
```

The green user LED indicates an active connection to the board's Bluetooth adapter. UNO Q's on-screen status indicates whether sensor data is also reaching the iPhone.

The iPhone HUD switches to Live View automatically when A enables the camera. The preview uses the local network and still photos stay on UNO Q. The Mac and iPhone may fetch images from port 7000 on the board.

Sound cues distinguish HUD taps, camera on, camera off, successful saves, capture failures, alerts and acknowledgments. A repeating alert takes priority over camera sounds.

With the camera enabled, press B to scan. Increase lighting if the HUD shows LOW LIGHT, then hold the sleeve steady. The board runs the bundled MobileNet-SSD model locally and returns labeled boxes on the exact frame it analyzed. Turn the camera off or press B again to leave the previous result. Apple Watch relays scan steps and environmental readings through the iPhone.

Model source and MIT license: https://github.com/chuanqi305/MobileNet-SSD

Tap SAVE MATCH in the iPhone HUD after a detection to store its JPEG, objects and sensor readings in matches.sqlite3 on UNO Q. The button is available until the next scan or until the camera is turned off.

## MCU communication

Sleeve uses Arduino RouterBridge, not direct access to `/dev/ttyHS1`.
Keep `arduino-router` running. The sketch publishes `sleeve_push_status`
every 500 ms. Python receives these notifications without making nested RPC
calls. Buzzer commands are queued by Bridge callbacks and executed by the
sketch loop, keeping Qwiic operations on one thread. The Bridge worker has
16 KiB of stack for RPC encoding and decoding.

`GET /status` on port 7000 returns the most recent MCU sensor data and returns
503 if it is more than three seconds old. This checks the running service,
not a separate test connection. The Compose overlay mounts the router socket
and the Bluetooth system bus. Use it after App Lab regenerates its Compose
configuration. OpenCV loads from the bundled wheel; do not also install the
base image's unavailable vendor version through pip.

## Expedition interface (build 4)

The phone now has **Explore**, **Scan**, and **Logbook** views. Explore shows the live camera and measured environmental data. Scan guides the user through lighting and movement checks, then displays labels and model confidence on the exact analyzed frame. A scan result remains available until the next scan or camera shutdown.

- Hold **A** for 650 ms: camera on/off. Tap A with the camera on: photo capture.
- Press **B**: scan an object.
- Press **C**: save the current successful scan as a numbered discovery. Success/failure has a sound cue. C presses are latched by an MCU counter so quick presses are not lost between status updates.
- The phone also offers camera, scan and save buttons.
- Logbook reads saved images, object confidence, capture time and sensor metadata from UNO Q. Open an entry to add a field note (up to 2,000 characters).
- Settings allows an expedition name. Mission time is elapsed wall-clock time since the persistent expedition was created; it continues across app/board restarts. Each discovery records the mission name at save time. Mission names are narrative labels; sensor values remain real measurements.
- Existing `matches.sqlite3` data is migrated in place without deleting photos or detections. The logbook shows the latest 200 entries; older entries remain stored on the board.

Apple Watch shows a large next-step instruction, the strongest result with model confidence, discovery-save feedback, and a second page for temperature, humidity and light. Haptics distinguish hold-steady, scan start, scan completion, save confirmation and retry. Open both apps for live updates. The Watch marks the link paused after six seconds without a fresh phone update; the iPhone clears unavailable sensor readings and retries BLE connections automatically.

The USB camera and logbook require the phone and UNO Q on the same local network. Bluetooth carries sensor telemetry and physical-action commands. No atmospheric safety assessment or unknown-material identification is performed.

After clicking Run in App Lab, execute `./start-sleeve.sh` on UNO Q if App Lab regenerated its Compose configuration. This restores the Bluetooth socket and exposes port 7000. The resulting container uses `restart: unless-stopped` so Docker can restore it after a board reboot. Starting it through App Lab can still regenerate the configuration; Python reports the missing socket and retries while the HTTP service remains available.

### Added HTTP endpoints

- `GET /mission`: persistent name, start time and discovery count.
- `POST /mission` with `{"name":"Expedition 01"}`: rename the expedition.
- `GET /discoveries`: latest 200 entries, newest first.
- `GET /discoveries/<id>/photo.jpg`: original analyzed JPEG.
- `POST /discoveries/<id>/note` with `{"note":"..."}`: update a field note.
- `GET /scan/status`: also includes sensor freshness and the latest save event.
- `GET /health`: MCU age, Bluetooth state and backend version.

BLE command bytes 3, 4 and 5 request camera toggle, scan and save. The fixed 20-byte sensor packet remains compatible with earlier phone builds. The Python decoder also accepts the previous nine-field MCU payload.

Run hardware-independent migration and HTTP contract tests with:

```sh
python3 -m unittest discover -s SleeveUNOQ/tests -v
```

### Screen sounds

Each control action has its own short buzzer tone: Explore, Scan, Logbook, camera on/off, scan, save discovery, open discovery, save note, settings open/close, mission save/edit, green/amber theme, motion show/hide, text size, address editing, retry, camera view and individual sensor tiles. Watch page changes, sensor taps and acknowledgment use the same shared cue IDs. Watch sound requests travel through the active iPhone app over WatchConnectivity and then BLE; they require the phone to reach UNO Q. Physical scan/save success cues remain separate from tap feedback. UI cues cannot displace a pending hardware action and never interrupt an active alert.

## Field Lab (build 5)

The **LAB** tab adds three recording workflows. Explore also shows adaptive guidance from real sensor readings. The Watch has a Field Lab page with current instructions, results and Site A/B recording controls. Recordings in LAB save automatically; physical B remains object scanning and C remains saving a successful object scan.

- **Adaptive guidance:** persistent light below 10 lx prompts extra lighting, with hysteresis until above 15 lx; movement prompts steadiness. A rolling temperature/humidity history can suggest recording a location when conditions rise. Missing/stale values are identified rather than treated as zero. These are observation prompts, not atmospheric or shelter safety assessments.
- **Sites:** capture ten readings at 600 ms intervals, average each metric only with at least three valid samples, then capture a steady photo. Record A and B to see differences and images. Allow sensors to settle before recording. No automatic site winner is asserted.
- **Specimens:** place one textured object inside the centre guide, name it, and register it. Add up to six angles per specimen. Matching uses ORB features and a RANSAC homography, with minimum inliers, geometric agreement and an ambiguity check. A candidate is visual resemblance, not an identified alien substance or calibrated probability. Plain, reflective and occluded objects may fail. Names, notes and reference views persist on UNO Q. The prototype supports 40 specimens.
- **Changes:** save a named scene baseline, then return to the same viewpoint with similar light. The comparison aligns the current view to the baseline, requires at least 65% overlap, compensates for a modest global exposure shift, and highlights sufficiently large changed regions. It rejects insufficient alignment and large lighting changes. Marked areas are possible image changes, not proof of theft, damage or danger. The prototype supports 40 baselines.

Field data and completed analyses persist separately in `field.sqlite3`; existing `matches.sqlite3` discoveries remain unchanged. `GET /field` returns guidance, recording progress and saved references. `POST /field/action` accepts `site`, `compare`, `register`, `addView`, `recognize`, `baseline`, `changes` and `updateSpecimen`. Photos are under `/field/image/<site|specimen|baseline|job|reference>/<id>`; site IDs are A and B.

The UNO Q matrix uses the core's 8x13 grayscale interface at levels 0-7. Idle ripples are dim (peak 2), recording/scanning runs a brighter sweep, detections create an expanding level-7 pulse, saves show a level-7 checkmark, and retry conditions show an exclamation mark. Effects run without animation delays. `/health` also reports the rendered matrix frame counter, mode and peak brightness when the matching firmware is installed.

Telemetry now uses bounded buffers and publishes every 500 ms, with an MCU uptime counter for sampling. Outgoing Python Bridge RPCs are serialized. `sleeve-runtime.timer` checks for a persistent lost MCU stream, skips normal App Lab starts/stops, and requests recovery only after a sustained failure with a two-minute cooldown. This is a recovery mechanism; it does not prove the original intermittent fault's root cause.

### Short demo

1. Open Sleeve on phone and Watch. Hold A for camera, then B to scan a person/bottle/chair; show the matrix's detection pulse. C saves the object discovery.
2. In LAB, record Site A. Shade the **light sensor** while keeping the camera scene well lit, let readings settle, then record B. Explain the measured light difference.
3. Register a textured printed object as an expedition specimen; add another angle and match it. Compare the returned reference and current image visually.
4. Save a scene with fixed textured background details. Move one foreground object, return to the same view, and check for changes.

If location or lighting prevents a reliable match, demonstrate the retry guidance honestly. Background apps and disconnected camera/Wi-Fi cannot provide live recordings; the interface exposes those states.

### Recording completion and history

LAB recordings finish automatically after sampling and a steady capture. CANCEL RECORDING on phone or Watch stops an active job and rolls back its database transaction; an aborted job does not replace a site or add a partial reference. A finished recording displays SAVED TO LOGBOOK, emits a confirmation tone and sends phone/Watch haptic feedback. Cancelled/error states explicitly say nothing was saved.

LOGBOOK now has DISCOVERIES and FIELD RECORDINGS. Completed field jobs retain their own image and measured snapshot in chronological history, including older Site A/B recordings after the current comparison slots are replaced. Site recordings made with both slots available include the comparison and both measured snapshots. The list shows the latest 200 field entries; older entries remain in SQLite. GET /field/history returns this history. POST /field/action with action=cancel and the current job id requests cancellation.

## USB visual navigation (current, app build 9 / backend 10)

Navigation now runs on UNO Q using the existing USB camera. The iPhone is a display/controller; its own camera, ARKit and GPS are not used. The Watch displays the same camera-relative direction. START USB NAV enables the USB camera if needed; SET BASE records an initial textured stationary scene. Keep the initial scene in view and translate Sleeve/camera slowly sideways 20–30 cm to initialize depth. Rotating in place does not establish distance.

The tracker uses ORB landmarks, essential-matrix/recoverPose initialization, triangulation, PnP-RANSAC camera poses, and additional triangulated keyframes. It can leave the original base view while continuing through overlapping mapped scene details, and relocalize against retained landmarks. It pauses on insufficient/clustered matches, darkness, blur, implausible pose jumps or stale processing. This is an experimental bounded local map, not a globally optimized SLAM system or certified navigation aid. Textureless/repeating/moving scenery, rapid motion and lost overlap can fail. No direction is invented when tracking fails.

SCALE / ALIGN LED contains the approximate distance from the camera to the initially viewed scene (20–500 cm, default 150 cm). This sets the median initial feature-depth scale. Intrinsics are approximated from an 80-degree diagonal FOV, not a calibrated lens model; reported distances are approximate and accumulate drift. Enter the actual approximate reference distance: a table 40 cm away must not use 150 cm. Cameras may point at a table, room or ceiling; scenery must remain stationary. The return vector is projected into the current camera viewing plane. When the base is nearly along the lens axis, distance may remain visible while the direction pauses. The near-base radius is 25 cm in the estimated map scale.

ROTATE and Mirror LED left/right align camera-relative directions to the physical matrix mounting. TEST ↑ verifies only the render direction. Validate physical alignment by moving Sleeve right of its recorded base: the return arrow should point back left. The USB camera and Sleeve must move together; moving only the phone cannot move the USB-camera map.

GET /navigation returns tracking state, estimated distance, camera-relative angle, readiness and bounded map diagnostics. POST /navigation/action accepts start, stop, base, test, configure. Configure uses string fields rotation (0...3), mirror (true/false), height (reference distance in metres). Only scale/alignment settings persist in usb-navigation.json. The visual map is RAM-only and must be recreated after service/board restart. Stopping navigation preserves the in-memory map until reset/restart. Mapping continues on UNO Q when the phone app is backgrounded. Images and landmark maps are not uploaded or written to the logbook.

USB navigation owns the LED directions while enabled, preventing old phone navigation packets from overriding it. BLE/MCU commands remain [7,state,sector,rotation], and firmware clears stale arrows after 3.5 seconds. States are stopped, waiting, near base, and direction. All 104 pixels illuminate at brightness 7 during a fresh phone-app connection in idle mode; navigation and brief sensor/camera signals take priority. A one-second full-panel flash confirms a new live app connection. A live app means recent GATT activity, rather than merely an advertised Bluetooth adapter. Host heartbeat loss dims the matrix.

Validation includes synthetic multidepth and flat-table scenes, translation/return-to-base, map extension beyond the original view, recovery after occlusion, pure-rotation/blank rejection, optical-axis handling, scale validation and HTTP contracts. The synthetic sequence also ran on UNO Q at roughly 0.3 seconds per step. These checks do not substitute for a successful physical walk test in the intended room.

## Powerbank startup

Sleeve is the configured default App Lab application. Docker, RouterBridge, Bluetooth, mDNS, NetworkManager and the Sleeve startup/recovery units are enabled on the configured board. The existing home Wi-Fi profile is set to autoconnect with priority 100. No Wi-Fi password is stored in this repository. The Compose overlay restores Bluetooth/router sockets and exposes HTTP port 7000; the service restarts unless explicitly stopped.

Keep the USB camera and hub connected to UNO Q. Replace the computer's power supply with an appropriate USB-C powerbank supply; if feeding through the hub, use its PD/power input. UNO Q's documented supply is 5 V / 3 A. Keep the phone on the same saved Wi-Fi and open Sleeve; Bluetooth connects automatically. Wait for fresh sensor data before recording a new navigation base. A visual map is not carried across a power cycle. A cold start on the user's actual powerbank must be verified physically.

Reference: [UNO Q power and connectivity](https://docs.arduino.cc/tutorials/uno-q/user-manual).
