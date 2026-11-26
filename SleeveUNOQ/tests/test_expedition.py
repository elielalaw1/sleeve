"""Storage migration, HTTP contract and MCU compatibility without physical hardware."""
import importlib.util
import json
from pathlib import Path
import sqlite3
import sys
import tempfile
import threading
import time
import types
import unittest
import urllib.error
import urllib.request
from unittest.mock import Mock

# Only hardware transports are substituted. Storage and HTTP run unmodified.
bridge = Mock()
arduino = types.ModuleType('arduino')
utils = types.ModuleType('arduino.app_utils')
utils.Bridge = bridge
bless = types.ModuleType('bless')
for name in ('BlessServer', 'GATTAttributePermissions', 'GATTCharacteristicProperties'):
    setattr(bless, name, Mock())
sys.modules.update({'arduino': arduino, 'arduino.app_utils': utils, 'bless': bless})
sys.path.insert(0, str(Path(__file__).parents[1] / 'python'))
spec = importlib.util.spec_from_file_location('sleeve_service', Path(__file__).parents[1] / 'python/main.py')
service = importlib.util.module_from_spec(spec)
spec.loader.exec_module(service)


class ExpeditionTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        root = Path(self.temp.name)
        service.MATCH_DB = root / 'matches.sqlite3'
        service.MISSION_FILE = root / 'mission.json'
        service.PHOTO_DIR = root / 'photos'
        service.latest_status = None
        service.status_updated = 0
        service.last_save_event = None
        self.id = 'a' * 32
        service.scan_state = ({'id': self.id, 'phase': 'SCAN COMPLETE',
            'capturedAt': '2026-11-25T10:00:00+00:00',
            'objects': [{'label': 'bottle', 'score': .91, 'x': .1, 'y': .2, 'width': .3, 'height': .4}],
            'sensors': {'temperature': 21.5, 'humidity': 43, 'lux': 100}}, b'original-jpeg')
        self.server = service.ThreadingHTTPServer(('127.0.0.1', 0), service.PhotoHandler)
        self.thread = threading.Thread(target=self.server.serve_forever, daemon=True)
        self.thread.start()
        self.base = 'http://127.0.0.1:' + str(self.server.server_port)
        bridge.reset_mock()

    def tearDown(self):
        self.server.shutdown()
        self.server.server_close()
        self.thread.join()
        self.temp.cleanup()

    def request(self, path, body=None):
        data = None if body is None else json.dumps(body).encode()
        with urllib.request.urlopen(urllib.request.Request(self.base + path, data=data,
            headers={'Content-Type': 'application/json'})) as response:
            content = response.read()
            return response.status, json.loads(content) if response.headers.get_content_type() == 'application/json' else content

    def test_personal_name_overrides_wrong_detector_and_unknown_asks_for_name(self):
        from unittest.mock import patch
        fake = Mock()
        bottle = dict(label='bottle', score=.9, x=0, y=0, width=1, height=1)
        with patch.object(service, 'get_field', return_value=fake), patch.object(service, 'detect', return_value=([bottle], b'frame')):
            fake.match_personal.return_value = dict(name='snus')
            objects, _, suggestions, personal = service.classify_scan(None)
            self.assertEqual(objects[0]['label'], 'snus')
            self.assertEqual(objects[0]['source'], 'personal')
            self.assertTrue(personal)
            fake.match_personal.return_value = None
            objects, _, suggestions, personal = service.classify_scan(None)
            self.assertEqual(objects, [])
            self.assertFalse(personal)
            self.assertEqual(suggestions[0]['label'], 'bottle')

    def test_name_prompt_learns_scanned_image_and_saves_named_discovery(self):
        from unittest.mock import patch
        from test_research import textured
        from research import FieldResearch, encode
        frame = textured()
        service.scan_state = (dict(service.scan_state[0], phase='NAME THIS OBJECT', objects=[]), encode(frame))
        engine = FieldResearch(self.temp.name, lambda: {}, lambda: frame, lambda: True)
        with patch.object(service, 'get_field', return_value=engine):
            response = self.request('/scan/learn', dict(id=self.id, name='snus'))[1]
            self.assertEqual(response['name'], 'snus')
            self.assertEqual(service.scan_state[0]['objects'][0]['label'], 'snus')
            self.assertEqual(self.request('/discoveries')[1][0]['objects'][0]['label'], 'snus')
            self.assertEqual(engine.match_personal(frame)['name'], 'snus')
            self.assertEqual(engine.history()[0]['kind'], 'learn')
            with self.assertRaises(urllib.error.HTTPError):
                self.request('/scan/learn', dict(id='old', name='wrong frame'))
            self.assertEqual(len(engine.summary()['specimens']), 1)
        engine.worker.shutdown()

    def test_navigation_packets_rotation_validation_and_staleness(self):
        from unittest.mock import patch
        for direction in range(8):
            for rotation in range(4):
                self.assertEqual(service.navigation_command(bytes([7,3,direction,rotation])), 24+(direction+2*rotation)%8)
        for bad in [b'', bytes([7,3,0]), bytes([7,4,0,0]), bytes([7,3,8,0]), bytes([7,3,0,4]), bytes([6,3,0,0])]:
            self.assertIsNone(service.navigation_command(bad))
        before = dict(service.navigation_status)
        try:
            service.navigation_status.update(state=3,direction=2,updatedAt=100)
            with patch.object(service.time, 'time', return_value=102):self.assertEqual(service.navigation_health()['state'],3)
            with patch.object(service.time, 'time', return_value=104):self.assertEqual(service.navigation_health()['state'],1)
        finally:service.navigation_status.update(before)

    def test_usb_navigation_http_controls_and_scale_validation(self):
        from unittest.mock import patch
        from usb_navigation import USBNavigation
        nav=USBNavigation(self.temp.name,lambda:None,lambda:False,lambda value:None)
        try:
            with patch.object(service,'get_usb_navigation',return_value=nav), patch.object(service,'sensor_online',return_value=True), patch.object(service,'board_call',return_value=True):
                summary=self.request('/navigation')[1]
                self.assertEqual(summary['source'],'usb')
                self.assertEqual(summary['height'],1.5)
                self.request('/navigation/action',dict(action='configure',rotation='2',mirror='false',height='0.5'))
                self.assertEqual(self.request('/navigation')[1]['height'],.5)
                started=self.request('/navigation/action',dict(action='base'))[1]
                self.assertTrue(started['enabled'])
                self.assertIsNone(started['distance'])
                with self.assertRaises(urllib.error.HTTPError):
                    self.request('/navigation/action',dict(action='configure',rotation='2',mirror='false',height='nan'))
                stopped=self.request('/navigation/action',dict(action='stop'))[1]
                self.assertFalse(stopped['enabled'])
        finally:nav.close()

    def test_complete_discovery_loop_and_idempotence(self):
        self.assertEqual(self.request('/scan/save/' + self.id, {})[0], 204)
        self.assertEqual(self.request('/scan/save/' + self.id, {})[0], 204)
        entries = self.request('/discoveries')[1]
        self.assertEqual(len(entries), 1)
        self.assertEqual(entries[0]['number'], 1)
        self.assertEqual(entries[0]['objects'][0]['label'], 'bottle')
        self.assertEqual(self.request('/discoveries/' + self.id + '/photo.jpg')[1], b'original-jpeg')
        self.request('/discoveries/' + self.id + '/note', {'note': 'Near the landing site'})
        self.assertEqual(self.request('/discoveries')[1][0]['note'], 'Near the landing site')
        self.assertEqual(self.request('/scan/status')[1]['saveEvent']['number'], 1)
        bridge.call.assert_called_with('sleeve_photo_feedback', True, timeout=2)

    def test_legacy_database_migrates_without_losing_photo(self):
        with sqlite3.connect(service.MATCH_DB) as db:
            db.execute('CREATE TABLE matches (id TEXT PRIMARY KEY,captured_at TEXT,saved_at TEXT,objects_json TEXT,sensors_json TEXT,jpeg BLOB)')
            db.execute('INSERT INTO matches VALUES (?,?,?,?,?,?)', (self.id, 'date', 'date', '[]', '{}', b'old-photo'))
        entry = self.request('/discoveries')[1][0]
        self.assertEqual(entry['note'], '')
        self.assertEqual(entry['missionName'], 'Expedition 01')
        self.assertEqual(self.request('/discoveries/' + self.id + '/photo.jpg')[1], b'old-photo')

    def test_missing_scan_is_rejected_and_feedback_is_failure(self):
        with self.assertRaises(urllib.error.HTTPError) as error:
            self.request('/scan/save/' + 'b' * 32, {})
        self.assertEqual(error.exception.code, 409)
        self.assertEqual(self.request('/discoveries')[1], [])
        self.assertEqual(self.request('/scan/status')[1]['saveEvent']['phase'], 'NOTHING TO SAVE')
        bridge.call.assert_called_with('sleeve_photo_feedback', False, timeout=2)

    def test_mission_name_and_clock_persist(self):
        before = self.request('/mission')[1]
        self.request('/mission', {'name': 'Europa field test'})
        after = self.request('/mission')[1]
        self.assertEqual(after['name'], 'Europa field test')
        self.assertEqual(before['startedAt'], after['startedAt'])
        self.request('/scan/save/' + self.id, {})
        self.assertEqual(self.request('/discoveries')[1][0]['missionName'], 'Europa field test')
        self.assertEqual(self.request('/mission')[1]['discoveryCount'], 1)

    def test_invalid_notes_and_ids_are_rejected(self):
        for path, body, expected in [('/mission', {'name': ''}, 400),
                                     ('/scan/save/../../', {}, 404),
                                     ('/discoveries/' + self.id + '/note', {'note': 'x' * 2001}, 400)]:
            with self.assertRaises(urllib.error.HTTPError) as error:
                self.request(path, body)
            self.assertEqual(error.exception.code, expected)

    def test_field_http_contract_and_image_validation(self):
        from research import FieldResearch
        service.field = FieldResearch(Path(self.temp.name), lambda: {}, lambda: None, lambda: False)
        try:
            status, payload = self.request('/field')
            self.assertEqual(status, 200)
            self.assertEqual(payload['adaptive']['code'], 'LINK_LOST')
            self.assertEqual(payload['specimens'], [])
            with self.assertRaises(urllib.error.HTTPError) as error:
                self.request('/field/action', {'action': 'baseline', 'name': 'Camp'})
            self.assertEqual(error.exception.code, 400)
            with self.assertRaises(urllib.error.HTTPError) as error:
                self.request('/field/image/baseline/not-a-valid-id')
            self.assertEqual(error.exception.code, 404)
        finally:
            service.field.worker.shutdown()
            service.field = None

    def test_mcu_old_and_new_payloads_and_stale_status(self):
        old = [21, 40, 80, [0, 0, 1], [0, 0, 0], 24, 0, 1, 2]
        self.assertIsNone(service.decode_status(json.dumps(old))['saveRequests'])
        decoded = service.decode_status(json.dumps(old + [7]))
        self.assertEqual(decoded['saveRequests'], 7)
        self.assertEqual(len(service.pack_status(decoded)), 20)
        service.push_status(json.dumps(old + [7]))
        self.assertEqual(self.request('/status')[1]['saveRequests'], 7)
        service.status_updated = time.monotonic() - 4
        self.assertFalse(self.request('/scan/status')[1]['sensorOnline'])
        with self.assertRaises(urllib.error.HTTPError) as error:
            self.request('/status')
        self.assertEqual(error.exception.code, 503)


if __name__ == '__main__':
    unittest.main()
