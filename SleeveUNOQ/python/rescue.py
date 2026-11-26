"""Session-scoped state shared by the phone HTTP controls and rescue BLE service."""
from threading import Lock
from uuid import uuid4

SERVICE = "e78cbc10-c911-4d6c-828d-b22aeec3e701"
MESSAGE = "e78cbc11-c911-4d6c-828d-b22aeec3e701"
RECEIPT = "e78cbc12-c911-4d6c-828d-b22aeec3e701"


class Beacon:
    def __init__(self):
        self.lock = Lock()
        self.session = ""
        self.message = ""
        self.sound = False
        self.online = False
        self.received = False

    def update(self, body):
        with self.lock:
            action = body.get("action")
            if action == "start":
                if self.session:
                    return
                message = body.get("message", "")
                if not isinstance(message, str) or not 1 <= len(message.strip().encode()) <= 120:
                    raise ValueError("Enter a distress message of 1 to 120 bytes.")
                self.message = message.strip()
                self.session = uuid4().hex[:16]
                self.received = self.online = False
                self.sound = body.get("sound") == "on"
            elif action == "stop":
                if body.get("session") == self.session:
                    self.session = self.message = ""
                    self.online = self.sound = self.received = False
            else:
                raise ValueError("Unknown rescue action")

    def radio(self, session, ready):
        with self.lock:
            if session == self.session:
                self.online = ready

    def packet(self, session):
        with self.lock:
            if not session or session != self.session:
                return b""
            return (session + "\n" + self.message).encode()

    def acknowledge(self, session, receipt):
        with self.lock:
            if session and self.session == session and receipt == session.encode():
                self.received = True

    def status(self):
        with self.lock:
            phase = ("idle" if not self.session else "received" if self.received else
                     "broadcasting" if self.online else "starting")
            return dict(session=self.session, phase=phase, message=self.message, sound=self.sound)
