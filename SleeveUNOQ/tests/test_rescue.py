import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'python'))
from rescue import Beacon


class RescueTest(unittest.TestCase):
    def test_pickup_only_for_current_session(self):
        beacon = Beacon()
        command = {"action": "start", "message": "At the wreck", "sound": "on"}
        beacon.update(command)
        session = beacon.status()["session"]
        beacon.update(command)
        self.assertEqual(beacon.status()["phase"], "starting")
        beacon.radio(session, True)
        self.assertEqual(beacon.packet(session), (session + "\nAt the wreck").encode())
        beacon.acknowledge(session, b"wrong")
        self.assertEqual(beacon.status()["phase"], "broadcasting")
        beacon.acknowledge(session, session.encode())
        self.assertEqual(beacon.status()["phase"], "received")
        beacon.update({"action": "stop", "session": session})
        self.assertEqual(beacon.status()["phase"], "idle")
        beacon.update(command)
        beacon.acknowledge(session, session.encode())
        beacon.update({"action": "stop", "session": session})
        self.assertEqual(beacon.status()["phase"], "starting")
        self.assertEqual(beacon.packet(session), b"")

    def test_invalid_message_keeps_radio_idle(self):
        beacon = Beacon()
        for message in (" ", "é"*61, None):
            with self.assertRaises(ValueError):
                beacon.update({"action": "start", "message": message})
        self.assertEqual(beacon.status()["phase"], "idle")
