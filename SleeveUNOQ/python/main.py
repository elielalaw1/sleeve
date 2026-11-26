"""Advertise the Sleeve BLE service and relay commands to the UNO Q sketch."""

import asyncio
import json
import logging
import struct
import sqlite3
import time
import sys
from zipfile import ZipFile
import tempfile
from datetime import datetime, timezone
from uuid import uuid4
from pathlib import Path
from urllib.parse import urlsplit
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from threading import Event, Lock, Thread, Timer

from arduino.app_utils import Bridge
import rescue
from research import FieldResearch, decode
from usb_navigation import USBNavigation
from bless import BlessServer, GATTAttributePermissions, GATTCharacteristicProperties

SERVICE = "e78cbc00-c911-4d6c-828d-b22aeec3e701"
STATUS = "e78cbc01-c911-4d6c-828d-b22aeec3e701"
COMMAND = "e78cbc02-c911-4d6c-828d-b22aeec3e701"
UNAVAILABLE = 32767
beacon = rescue.Beacon()
board_rpc_lock = Lock()
field_lock = Lock()
field = None
pending_visual = (None, 0)
navigation_status = {"state": 0, "direction": 0, "updatedAt": 0}
last_ble_contact = 0
pending_navigation = (0, None)
usb_nav = None
usb_nav_lock = Lock()


def navigation_command(value):
    if len(value) != 4 or value[0] != 7 or value[1] > 3 or value[2] >= 8 or value[3] >= 4:
        return None
    return value[1]*8 + (value[2]+2*value[3])%8


def navigation_health():
    result = dict(navigation_status)
    age = time.time()-result['updatedAt'] if result['updatedAt'] else None
    result['age'] = age
    if result['state'] and (age is None or age > 3.5):
        result['state'] = 1
    return result


def publish_usb_navigation(value):
    global pending_navigation
    pending_navigation = (time.monotonic(), value)


def get_usb_navigation():
    global usb_nav
    with usb_nav_lock:
        if usb_nav is None:
            usb_nav = USBNavigation(APP_DIR, video.frame, lambda: camera_enabled.is_set() and sensor_online(), publish_usb_navigation)
    return usb_nav


def queue_visual(mode):
    global pending_visual
    pending_visual = (uuid4().hex, mode)


def get_field():
    global field
    with field_lock:
        if field is None:
            field = FieldResearch(APP_DIR, lambda: decode_status(board_call("sleeve_status")),
                                  video.frame, camera_enabled.is_set, queue_visual)
    return field

camera_enabled = Event()
APP_DIR = Path(__file__).resolve().parent.parent
MODEL_DIR = APP_DIR / "models"


def configure_opencv():
    wheels = sorted(MODEL_DIR.glob("opencv_python_headless-*.whl"))
    if not wheels:
        return
    wheel = wheels[0]
    target = APP_DIR / ".cache" / wheel.stem
    if not (target / "cv2" / "cv2.abi3.so").exists():
        target.mkdir(parents=True, exist_ok=True)
        with ZipFile(wheel) as archive:
            archive.extractall(target)
    sys.path.insert(0, str(target))


configure_opencv()
PHOTO_DIR = APP_DIR / "photos"
MATCH_DB = APP_DIR / "matches.sqlite3"
MISSION_FILE = APP_DIR / "mission.json"
storage_lock = Lock()
last_save_event = None


def sensor_online():
    return latest_status is not None and time.monotonic() - status_updated <= 3


def mission_info():
    with storage_lock:
        if not MISSION_FILE.exists():
            mission = {"name": "Expedition 01", "startedAt": datetime.now(timezone.utc).isoformat()}
            temporary = MISSION_FILE.with_suffix(".tmp")
            temporary.write_text(json.dumps(mission))
            temporary.replace(MISSION_FILE)
        mission = json.loads(MISSION_FILE.read_text())
    with open_logbook() as db:
        mission["discoveryCount"] = db.execute("SELECT COUNT(*) FROM matches").fetchone()[0]
    return mission


def open_logbook(db_path=None):
    db = sqlite3.connect(db_path or MATCH_DB, timeout=10)
    with storage_lock:
        db.execute("""CREATE TABLE IF NOT EXISTS matches (
            id TEXT PRIMARY KEY, captured_at TEXT NOT NULL, saved_at TEXT NOT NULL,
            objects_json TEXT NOT NULL, sensors_json TEXT NOT NULL, jpeg BLOB NOT NULL,
            note TEXT NOT NULL DEFAULT '', mission_name TEXT NOT NULL DEFAULT 'Expedition 01'
        )""")
        columns = {row[1] for row in db.execute("PRAGMA table_info(matches)")}
        for name, definition in [("note", "TEXT NOT NULL DEFAULT ''"),
                                 ("mission_name", "TEXT NOT NULL DEFAULT 'Expedition 01'")]:
            if name not in columns:
                db.execute(f"ALTER TABLE matches ADD COLUMN {name} {definition}")
        db.commit()
    return db


def list_discoveries(db_path=None):
    with open_logbook(db_path) as db:
        rows = db.execute("""SELECT rowid, id, captured_at, objects_json, sensors_json, note,
                             mission_name FROM matches ORDER BY rowid DESC LIMIT 200""").fetchall()
    return [{"number": r[0], "id": r[1], "capturedAt": r[2], "objects": json.loads(r[3]),
             "sensors": json.loads(r[4]), "note": r[5], "missionName": r[6]} for r in rows]


def scan_payload():
    return dict(scan_state[0], sensorOnline=sensor_online(), saveEvent=last_save_event)


def valid_id(value):
    return len(value) == 32 and all(c in "0123456789abcdef" for c in value)

GREEN_LED = Path("/dev/leds/builtin/led1_g/brightness")


def decode_status(payload):
    status = json.loads(payload)
    if isinstance(status, dict):
        return status
    temperature, humidity, lux, acceleration, rotation, flags, alert, photos, scans = status[:9]
    return {
        "temperature": temperature, "humidity": humidity, "lux": lux,
        "acceleration": acceleration, "rotation": rotation,
        "buttons": [bool(flags & (1 << index)) for index in range(3)],
        "buttonsReady": bool(flags & 8), "buzzerReady": bool(flags & 16),
        "cameraEnabled": bool(flags & 32), "alert": alert,
        "photoRequests": photos, "scanRequests": scans,
        "saveRequests": status[9] if len(status) > 9 else None,
        "uptimeMs": status[10] if len(status) > 10 else None,
    }


latest_status = None
status_updated = 0
ble_reads = 0
ble_writes = 0
ble_online = False
matrix_info = None


def push_status(payload):
    global latest_status, status_updated
    if latest_status is None:
        print("MCU status received; sensor link is online", flush=True)
    latest_status = decode_status(payload)
    status_updated = time.monotonic()


def board_call(method, *args, **kwargs):
    if method == "sleeve_status":
        if latest_status is None or time.monotonic() - status_updated > 3:
            raise RuntimeError("Waiting for MCU status")
        return json.dumps(latest_status)
    with board_rpc_lock:
        return Bridge.call(method, *args, **kwargs)


def scaled(value, factor):
    return UNAVAILABLE if value is None else max(-32768, min(32766, round(value * factor)))


def pack_status(status):
    light = status.get("lux")
    flags = sum(int(down) << index for index, down in enumerate(status.get("buttons", [])))
    flags |= int(status.get("buttonsReady", False)) << 3
    flags |= int(status.get("buzzerReady", False)) << 4
    flags |= int(bool(status)) << 5
    flags |= int(status.get("cameraEnabled", False)) << 6
    return struct.pack(
        "<hhH6hBB",
        scaled(status.get("temperature"), 100),
        scaled(status.get("humidity"), 100),
        65535 if light is None else max(0, min(65534, round(light))),
        *(scaled(value, 100) for value in (status.get("acceleration") or [None] * 3)),
        *(scaled(value, 10) for value in (status.get("rotation") or [None] * 3)),
        flags,
        status.get("alert", 0),
    )


class USBVideo:
    def __init__(self):
        self.lock = Lock()
        self.camera = None
        self.idle_timer = None

    def close_when_idle(self, timer):
        with self.lock:
            if self.idle_timer is timer and self.camera is not None:
                self.camera.release()
                self.camera = None

    def frame(self):
        import cv2

        with self.lock:
            fresh = self.camera is None
            if fresh:
                devices = sorted(Path("/dev/v4l/by-id").glob("*-video-index0"))
                if not devices:
                    raise RuntimeError("USB camera is unavailable.")
                self.camera = cv2.VideoCapture(str(devices[0]), cv2.CAP_V4L2)
                self.camera.set(cv2.CAP_PROP_FOURCC, cv2.VideoWriter_fourcc(*"MJPG"))
                self.camera.set(cv2.CAP_PROP_FRAME_WIDTH, 640)
                self.camera.set(cv2.CAP_PROP_FRAME_HEIGHT, 480)
                self.camera.set(cv2.CAP_PROP_BUFFERSIZE, 1)

            if self.idle_timer is not None:
                self.idle_timer.cancel()
            timer = Timer(3, lambda: self.close_when_idle(timer))
            timer.daemon = True
            self.idle_timer = timer
            timer.start()

            for _ in range(9 if fresh else 1):
                success, frame = self.camera.read()
                if not success:
                    self.camera.release()
                    self.camera = None
                    raise RuntimeError("USB camera could not deliver a frame.")
            return frame


video = USBVideo()


def capture_photo(status):
    import cv2

    frame = video.frame()
    captured_at = datetime.now(timezone.utc)
    name = captured_at.strftime("%Y%m%dT%H%M%S") + "-" + uuid4().hex[:8]
    PHOTO_DIR.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix=".capture-", dir=PHOTO_DIR) as temporary:
        staged = Path(temporary) / name
        staged.mkdir()
        if not cv2.imwrite(str(staged / "photo.jpg"), frame):
            raise RuntimeError("Could not save JPEG.")
        metadata = {
            "capturedAt": captured_at.isoformat(),
            "photo": "photo.jpg",
            "sensors": {key: status.get(key) for key in (
                "temperature", "humidity", "lux", "acceleration", "rotation"
            )},
        }
        (staged / "metadata.json").write_text(json.dumps(metadata, indent=2) + "\n")
        staged.rename(PHOTO_DIR / name)
    print(f"PHOTO SAVED: {PHOTO_DIR / name}", flush=True)


LABELS = (
    "background", "airplane", "bicycle", "bird", "boat", "bottle", "bus", "car",
    "cat", "chair", "cow", "dining table", "dog", "horse", "motorbike", "person",
    "potted plant", "sheep", "sofa", "train", "monitor",
)
detector = None
detector_lock = Lock()
scan_state = ({"phase": "READY TO SCAN", "objects": []}, None)


def detect(frame):
    import cv2

    global detector
    with detector_lock:
        if detector is None:
            detector = cv2.dnn.readNetFromCaffe(
                str(MODEL_DIR / "deploy.prototxt"),
                str(MODEL_DIR / "mobilenet_iter_73000.caffemodel"),
            )
        detector.setInput(cv2.dnn.blobFromImage(frame, 1 / 127.5, (300, 300), (127.5,) * 3))
        predictions = detector.forward()[0, 0]
    objects = []
    for _, label, score, left, top, right, bottom in predictions:
        label = int(label)
        if score < 0.55 or not 0 < label < len(LABELS):
            continue
        x1, y1, x2, y2 = (min(1.0, max(0.0, float(v))) for v in (left, top, right, bottom))
        if x2 > x1 and y2 > y1:
            objects.append(dict(label=LABELS[label], score=float(score),
                                x=x1, y=y1, width=x2-x1, height=y2-y1))
    ok, jpeg = cv2.imencode(".jpg", frame)
    if not ok:
        raise RuntimeError("Could not encode scan frame.")
    return sorted(objects, key=lambda item: -item["score"])[:6], jpeg.tobytes()


def classify_scan(frame):
    personal = get_field().match_personal(frame)
    suggestions, jpeg = detect(frame)
    objects = [dict(label=personal['name'], source='personal', score=0, **(personal.get('box') or dict(x=.15, y=.15, width=.7, height=.7)))] if personal else []
    return objects, jpeg, suggestions, personal is not None


async def scan_feedback(cue):
    try:
        await asyncio.to_thread(board_call, "sleeve_scan_feedback", cue, timeout=2)
    except Exception as error:
        logging.warning("Scan sound unavailable: %s", error)


async def scan_object(current_status):
    global scan_state
    loop = asyncio.get_running_loop()
    scan_id = uuid4().hex
    phase = None
    queue_visual(1)
    steady_since = None
    deadline = loop.time() + 18
    try:
        while camera_enabled.is_set() and loop.time() < deadline:
            import cv2

            frame = await asyncio.to_thread(video.frame)
            status = current_status()
            gray = cv2.cvtColor(frame, cv2.COLOR_BGR2GRAY)
            lux = status.get("lux")
            dark = gray.mean() < (48 if lux is not None and lux < 8 else 28)
            next_phase = "LOW LIGHT" if dark else ("MOTION SENSOR UNAVAILABLE" if status.get("rotation") is None else "HOLD STEADY")
            if phase != next_phase:
                phase = next_phase
                scan_state = ({"id": scan_id, "phase": phase, "objects": []}, None)
                if dark:
                    await scan_feedback(1)
            rotation = status.get("rotation")
            if dark or rotation is None or max(abs(axis) for axis in rotation) > 12:
                steady_since = None
            elif steady_since is None:
                steady_since = loop.time()
            elif loop.time() - steady_since >= 0.6:
                scan_state = ({"id": scan_id, "phase": "SCANNING", "objects": []}, None)
                # Let autofocus settle and keep the sharpest of three steady frames.
                frames = [frame]
                for _ in range(2):
                    await asyncio.sleep(.12)
                    fresh = current_status()
                    if not camera_enabled.is_set() or fresh.get('rotation') is None or max(abs(v) for v in fresh['rotation']) > 12:
                        break
                    frames.append(await asyncio.to_thread(video.frame))
                frame = max(frames, key=lambda image: cv2.Laplacian(cv2.cvtColor(image, cv2.COLOR_BGR2GRAY), cv2.CV_64F).var())
                objects, jpeg, suggestions, personal = await asyncio.to_thread(classify_scan, frame)
                if not camera_enabled.is_set():
                    return
                scan_state = ({
                    "id": scan_id,
                    "phase": "SCAN COMPLETE" if objects else "NAME THIS OBJECT",
                    "suggestions": suggestions,
                    "personal": personal,
                    "objects": objects,
                    "capturedAt": datetime.now(timezone.utc).isoformat(),
                    "sensors": {key: status.get(key) for key in (
                        "temperature", "humidity", "lux", "acceleration", "rotation"
                    )},
                }, jpeg)
                queue_visual(2 if objects else 4)
                await scan_feedback(2 if objects else 3)
                return
            await asyncio.sleep(0.15)
        if camera_enabled.is_set():
            scan_state = ({"id": scan_id, "phase": "TRY AGAIN", "objects": []}, None)
            await scan_feedback(3)
    except asyncio.CancelledError:
        raise
    except Exception as error:
        logging.warning("Scan failed: %s", error)
        scan_state = ({"id": scan_id, "phase": "SCAN UNAVAILABLE", "objects": []}, None)
        await scan_feedback(3)


def save_match(scan_id, db_path=None):
    result, jpeg = scan_state
    with open_logbook(db_path) as db:
        if db.execute("SELECT 1 FROM matches WHERE id = ?", (scan_id,)).fetchone():
            return True
        if result.get("id") != scan_id or not result.get("objects") or jpeg is None:
            return False
        mission_name = "Expedition 01" if db_path else mission_info()["name"]
        db.execute("""INSERT OR IGNORE INTO matches
            (id, captured_at, saved_at, objects_json, sensors_json, jpeg, mission_name)
            VALUES (?, ?, ?, ?, ?, ?, ?)""", (
            scan_id, result["capturedAt"], datetime.now(timezone.utc).isoformat(),
            json.dumps(result["objects"]), json.dumps(result["sensors"]), jpeg, mission_name,
        ))
    return True


def save_discovery(scan_id):
    global last_save_event
    saved = save_match(scan_id) if scan_id else False
    number = None
    if saved:
        with open_logbook() as db:
            number = db.execute("SELECT rowid FROM matches WHERE id = ?", (scan_id,)).fetchone()[0]
    queue_visual(3 if saved else 4)
    last_save_event = {"eventID": uuid4().hex, "id": scan_id, "number": number,
                       "phase": "DISCOVERY SAVED" if saved else "NOTHING TO SAVE",
                       "createdAt": time.time()}
    try:
        board_call("sleeve_photo_feedback", saved, timeout=2)
    except Exception as error:
        logging.warning("Save sound unavailable: %s", error)
    return saved


class PhotoHandler(BaseHTTPRequestHandler):
    def log_message(self, format, *args):
        if len(args) > 1 and args[1] == "200":
            return
        super().log_message(format, *args)

    def json_body(self):
        length = int(self.headers.get("Content-Length", "0"))
        if length < 0 or length > 8192:
            raise ValueError("Request is too large")
        value = json.loads(self.rfile.read(length))
        if not isinstance(value, dict):
            raise ValueError("Expected an object")
        return value

    def send_json(self, value, status=200):
        body = json.dumps(value).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        try:
            self.wfile.write(body)
        except (BrokenPipeError, ConnectionResetError):
            pass

    def do_POST(self):
        global scan_state
        path = urlsplit(self.path).path
        try:
            if path == "/rescue":
                beacon.update(self.json_body())
                self.send_json(beacon.status())
                return
            if path == "/navigation/action":
                body = self.json_body()
                try:
                    if body.get('action') in ('start','base'):
                        if not sensor_online():
                            self.send_json({'error':'Connect Sleeve and wait for live sensor data.'},409)
                            return
                        if not camera_enabled.is_set() and not board_call('sleeve_action',4,timeout=2):
                            self.send_json({'error':'Camera command busy. Try again.'},409)
                            return
                    if body.get('action') == 'configure':
                        if body.get('mirror') not in ('true','false'):
                            raise ValueError('Invalid mirror setting.')
                        body = dict(action='configure', rotation=int(body.get('rotation','-1')), mirror=body['mirror']=='true',height=float(body.get('height','nan')))
                    self.send_json(get_usb_navigation().action(body))
                except (ValueError,TypeError) as error:
                    self.send_json({'error':str(error)},400)
                return
            if path == "/scan/learn":
                body = self.json_body()
                result, jpeg = scan_state
                if jpeg is None or result.get('id') != body.get('id'):
                    raise ValueError('This scan is no longer current. Scan the object again.')
                try:
                    learned = get_field().learn_frame(decode(jpeg), body.get('name'))
                except (ValueError, RuntimeError) as error:
                    self.send_json({'error': str(error)}, 400)
                    return
                if scan_state[0].get('id') == result.get('id'):
                    updated = dict(result, phase='SCAN COMPLETE', personal=True,
                                   objects=[dict(label=learned['name'], source='personal', score=0, x=.15, y=.15, width=.7, height=.7)])
                    scan_state = (updated, jpeg)
                    save_discovery(result['id'])
                    with open_logbook() as db:
                        db.execute('UPDATE matches SET objects_json=? WHERE id=?', (json.dumps(updated['objects']), result['id']))
                self.send_json(learned)
                return
            if path == "/field/action":
                try:
                    job = get_field().submit(self.json_body())
                except RuntimeError as error:
                    self.send_json({"error": str(error)}, 409)
                    return
                self.send_json(job, 202)
                return
            if path == "/mission":
                body = self.json_body()
                name = body.get("name")
                if not isinstance(name, str) or not 1 <= len(name.strip()) <= 60:
                    raise ValueError("Mission name must contain 1-60 characters")
                mission_info()
                with storage_lock:
                    mission = json.loads(MISSION_FILE.read_text())
                    mission["name"] = name.strip()
                    temporary = MISSION_FILE.with_suffix(".tmp")
                    temporary.write_text(json.dumps(mission))
                    temporary.replace(MISSION_FILE)
                self.send_json(mission_info())
                return
            if path.startswith("/discoveries/") and path.endswith("/note"):
                discovery_id = path.split("/")[2]
                if not valid_id(discovery_id):
                    raise ValueError("Invalid discovery")
                note = self.json_body().get("note")
                if not isinstance(note, str) or len(note) > 2000:
                    raise ValueError("Notes must contain at most 2000 characters")
                with open_logbook() as db:
                    changed = db.execute("UPDATE matches SET note = ? WHERE id = ?", (note, discovery_id)).rowcount
                if not changed:
                    self.send_error(404)
                    return
                self.send_json({"saved": True})
                return
            prefix = "/scan/save/"
            scan_id = path.removeprefix(prefix)
            if not path.startswith(prefix) or not valid_id(scan_id):
                self.send_error(404)
                return
            if not save_discovery(scan_id):
                self.send_error(409, "No matching scan is available.")
                return
        except (ValueError, UnicodeDecodeError) as error:
            self.send_error(400, str(error))
            return
        except (sqlite3.Error, OSError):
            logging.exception("Could not save discovery")
            self.send_error(500, "Could not save discovery.")
            return
        self.send_response(204)
        self.end_headers()

    def do_GET(self):
        content_type = "image/jpeg"
        if self.path == "/rescue":
            self.send_json(beacon.status())
            return
        if self.path == "/navigation":
            self.send_json(get_usb_navigation().summary())
            return
        elif self.path == "/field":
            self.send_json(get_field().summary())
            return
        elif self.path == "/field/history":
            self.send_json(get_field().history())
            return
        elif self.path.startswith("/field/image/"):
            parts = urlsplit(self.path).path.split("/")
            image = get_field().image(parts[3], parts[4]) if len(parts) == 5 else None
            if image is None:
                self.send_error(404)
                return
        elif self.path == "/mission":
            self.send_json(mission_info())
            return
        elif self.path == "/discoveries":
            self.send_json(list_discoveries())
            return
        elif self.path.startswith("/discoveries/") and self.path.endswith("/photo.jpg"):
            discovery_id = self.path.split("/")[2]
            if not valid_id(discovery_id):
                self.send_error(404)
                return
            with open_logbook() as db:
                row = db.execute("SELECT jpeg FROM matches WHERE id = ?", (discovery_id,)).fetchone()
            if row is None:
                self.send_error(404)
                return
            image = row[0]
        elif self.path == "/health":
            content_type = "application/json"
            image = json.dumps({"mcuAge": time.monotonic() - status_updated if status_updated else None,
                                "bleReads": ble_reads, "bleWrites": ble_writes, "bleOnline": ble_online,
                                "phoneRecent": time.monotonic()-last_ble_contact<5,
                                "version": "usb-navigation-v10", "matrix": matrix_info, "navigation": navigation_health(),
                                "usbNavigation": usb_nav.summary() if usb_nav is not None else None}).encode()
        elif self.path == "/status":
            content_type = "application/json"
            try:
                image = board_call("sleeve_status").encode()
            except RuntimeError as error:
                self.send_error(503, str(error))
                return
        elif self.path == "/scan/status":
            content_type = "application/json"
            image = json.dumps(scan_payload()).encode()
        elif self.path.startswith("/scan/frame.jpg?id="):
            result, image = scan_state
            if image is None or self.path.partition("=")[2] != result.get("id"):
                self.send_error(404)
                return
        elif self.path == "/photos/latest.jpg":
            photos = sorted(PHOTO_DIR.glob("*/photo.jpg"))
            if not photos:
                self.send_error(404, "No saved photo")
                return
            image = photos[-1].read_bytes()
        elif self.path == "/video/frame.jpg":
            if not camera_enabled.is_set():
                self.send_error(423, "Camera is off")
                return
            try:
                import cv2

                success, encoded = cv2.imencode(
                    ".jpg", video.frame(), [cv2.IMWRITE_JPEG_QUALITY, 72]
                )
                if not success:
                    raise RuntimeError("Could not encode live frame.")
                image = encoded.tobytes()
            except (ImportError, RuntimeError) as error:
                self.send_error(503, str(error))
                return
        else:
            self.send_error(404)
            return
        self.send_response(200)
        self.send_header("Content-Type", content_type)
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(image)))
        self.end_headers()
        try:
            self.wfile.write(image)
        except (BrokenPipeError, ConnectionResetError):
            pass


async def save_photo(status):
    saved = False
    try:
        await asyncio.to_thread(capture_photo, status)
        saved = True
    except Exception as error:
        logging.warning("Photo capture failed: %s", error)
    try:
        await asyncio.to_thread(board_call, "sleeve_photo_feedback", saved, timeout=2)
    except Exception as error:
        logging.warning("Photo sound unavailable: %s", error)


async def run():
    global scan_state, ble_online, matrix_info
    session = beacon.status()["session"]
    loop = asyncio.get_running_loop()
    server = BlessServer(name="Sleeve SOS" if session else "Sleeve UNO Q", loop=loop)
    commands = asyncio.Queue(maxsize=32)
    packet = pack_status({})
    led_on = None
    last_visual_id = None
    last_heartbeat = 0
    last_guidance_update = 0
    last_bridge_warning = 0
    last_scan_request = None
    last_save_request = None
    previous_save_button = False
    save_task = None
    scan_task = None
    status = {}
    last_navigation_at = 0
    last_photo_request = None
    photo_task = None

    def set_connection_led(on):
        nonlocal led_on
        if on == led_on:
            return
        led_on = on
        try:
            GREEN_LED.write_text("1" if on else "0")
        except OSError as error:
            logging.warning("Could not set the connection LED: %s", error)

    def enqueue(value):
        global pending_navigation
        if len(value) == 4 and value[0] == 7:
            if usb_nav is not None and usb_nav.owns_matrix:
                return
            if navigation_command(value) is not None:
                pending_navigation = (time.monotonic(), value)
            return
        if not commands.full():
            commands.put_nowait(value)

    def receive(_characteristic, value, **_kwargs):
        if session:
            beacon.acknowledge(session, bytes(value))
            return
        global ble_writes, last_ble_contact
        ble_writes += 1
        last_ble_contact = time.monotonic()
        loop.call_soon_threadsafe(enqueue, bytes(value))

    def read_packet(_characteristic, **_kwargs):
        if session:
            return bytearray(beacon.packet(session))
        global ble_reads, last_ble_contact
        ble_reads += 1
        last_ble_contact = time.monotonic()
        return bytearray(packet)

    server.read_request_func = read_packet
    server.write_request_func = receive
    service = rescue.SERVICE if session else SERVICE
    await server.add_new_service(service)
    await server.add_new_characteristic(
        service, rescue.MESSAGE if session else STATUS, GATTCharacteristicProperties.read, bytearray(beacon.packet(session) if session else packet),
        GATTAttributePermissions.readable,
    )
    await server.add_new_characteristic(
        service, rescue.RECEIPT if session else COMMAND, GATTCharacteristicProperties.write, None,
        GATTAttributePermissions.writeable,
    )
    await server.start()
    beacon.radio(session, True)
    ble_online = True
    print("Sleeve UNO Q is advertising over Bluetooth", flush=True)
    bluez = server.bus.get_proxy_object("org.bluez", "/", await server.bus.introspect("org.bluez", "/"))
    devices = bluez.get_interface("org.freedesktop.DBus.ObjectManager")
    set_connection_led(False)
    bluetooth_failures = 0
    try:
        while beacon.status()["session"] == session:
            try:
                objects = await devices.call_get_managed_objects()
                bluetooth_failures = 0
                set_connection_led(any(
                    interfaces.get("org.bluez.Device1", {}).get("Connected").value
                    for interfaces in objects.values()
                    if "Connected" in interfaces.get("org.bluez.Device1", {})
                ))
            except Exception as error:
                set_connection_led(False)
                logging.warning("Bluetooth connection status unavailable: %s", error)
                bluetooth_failures += 1
                if bluetooth_failures >= 5:
                    raise ConnectionError("Bluetooth adapter disconnected") from error
            try:
                status = decode_status(await asyncio.to_thread(board_call, "sleeve_status", timeout=2))
                packet = pack_status(status)
                if loop.time() - last_guidance_update >= .5:
                    get_field().update(status)
                    last_guidance_update = loop.time()
                if status.get("cameraEnabled", False):
                    camera_enabled.set()
                else:
                    camera_enabled.clear()
                if not camera_enabled.is_set():
                    if scan_task is not None and not scan_task.done():
                        scan_task.cancel()
                    scan_state = ({"phase": "READY TO SCAN", "objects": []}, None)
                requested_scan = status.get("scanRequests", 0)
                if last_scan_request is None:
                    last_scan_request = requested_scan
                if requested_scan != last_scan_request:
                    start_scan = requested_scan > last_scan_request and camera_enabled.is_set()
                    last_scan_request = requested_scan
                    if start_scan and (scan_task is None or scan_task.done()):
                        scan_task = asyncio.create_task(scan_object(lambda: decode_status(board_call("sleeve_status"))))
                requested_save = status.get("saveRequests")
                save_button = bool((status.get("buttons") or [False] * 3)[2])
                # Counters latch quick C presses; edge detection supports the previous sketch.
                save_pressed = (requested_save is not None and last_save_request is not None
                                and requested_save > last_save_request)
                if requested_save is None:
                    save_pressed = save_button and not previous_save_button
                last_save_request = requested_save
                previous_save_button = save_button
                if save_pressed and (save_task is None or save_task.done()):
                    save_task = asyncio.create_task(asyncio.to_thread(save_discovery, scan_state[0].get("id")))
                request = status.get("photoRequests", 0)
                if last_photo_request is None:
                    last_photo_request = request
                if request < last_photo_request:
                    last_photo_request = 0
                if request > last_photo_request and (photo_task is None or photo_task.done()):
                    last_photo_request += 1
                    photo_task = asyncio.create_task(save_photo(status))
            except Exception as error:
                if loop.time() - last_bridge_warning >= 5:
                    logging.warning("Sensor bridge unavailable: %s", error)
                    last_bridge_warning = loop.time()
                get_field().update(None)
                packet = pack_status({})
                camera_enabled.clear()
                if scan_task is not None and not scan_task.done():
                    scan_task.cancel()
                scan_state = ({"phase": "SENSOR LINK LOST", "objects": []}, None)

            # Navigation is latest-only; stale queued headings must never replay.
            nav_at, nav_value = pending_navigation
            if nav_value is not None and nav_at != last_navigation_at and time.monotonic()-nav_at < 2 and sensor_online():
                try:
                    command = navigation_command(nav_value)
                    direction = command%8
                    if await asyncio.to_thread(board_call, "sleeve_navigation", command, timeout=2):
                        navigation_status.update(state=nav_value[1], direction=direction, updatedAt=time.time())
                        last_navigation_at = nav_at
                except Exception as error:
                    logging.warning("Navigation feedback unavailable: %s", error)
            # A single serialized RPC path serves worker jobs and UI feedback.
            visual_id, visual_mode = pending_visual
            try:
                if visual_id is not None and visual_id != last_visual_id and sensor_online():
                    if await asyncio.to_thread(board_call, "sleeve_visual", visual_mode, timeout=2):
                        last_visual_id = visual_id
                        if visual_mode in (0, 2, 3):
                            await asyncio.to_thread(board_call, "sleeve_scan_feedback", 1 if visual_mode == 0 else 2, timeout=2)
                if sensor_online() and loop.time() - last_heartbeat >= 2:
                    if session:
                        await asyncio.to_thread(board_call, "sleeve_rescue", int(bool(session)) + int(bool(session) and beacon.status()["sound"]), timeout=2)
                    report = await asyncio.to_thread(board_call, "sleeve_heartbeat_v2", time.monotonic()-last_ble_contact<5, timeout=2)
                    if isinstance(report, int) and report >> 24 == 0x5A:
                        matrix_info = {"frames": (report >> 8) & 0xffff, "mode": (report >> 4) & 15, "peak": report & 15}
                    last_heartbeat = loop.time()
            except Exception as error:
                logging.warning("Matrix feedback unavailable: %s", error)
            until = loop.time() + 0.2
            while loop.time() < until:
                try:
                    value = await asyncio.wait_for(commands.get(), until - loop.time())
                except asyncio.TimeoutError:
                    break
                try:
                    if value == b"\x01":
                        await asyncio.to_thread(board_call, "sleeve_beep", timeout=2)
                    elif len(value) == 2 and value[0] == 6 and value[1] < 40:
                        await asyncio.to_thread(board_call, "sleeve_ui_feedback", value[1], timeout=2)
                    elif value in (b"\x03", b"\x04", b"\x05"):
                        await asyncio.to_thread(board_call, "sleeve_action", value[0] + 1, timeout=2)
                    elif len(value) == 2 and value[0] == 2:
                        await asyncio.to_thread(board_call, "sleeve_ack", value[1], timeout=2)
                except Exception as error:
                    logging.warning("Buzzer command failed: %s", error)
    finally:
        beacon.radio(session, False)
        if session:
            try:
                await asyncio.to_thread(board_call, "sleeve_rescue", 0, timeout=2)
            except Exception as error:
                logging.warning("Rescue feedback unavailable: %s", error)
        ble_online = False
        camera_enabled.clear()
        set_connection_led(False)
        await server.stop()


if __name__ == "__main__":
    Bridge.provide("sleeve_push_status", push_status)
    with ThreadingHTTPServer(("0.0.0.0", 7000), PhotoHandler) as photos:
        Thread(target=photos.serve_forever, daemon=True).start()
        try:
            while True:
                try:
                    asyncio.run(run())
                except Exception as error:
                    logging.error("Bluetooth unavailable (%s). Check the host D-Bus socket mount; retrying in 3 seconds.", error)
                    time.sleep(3)
        finally:
            photos.shutdown()
