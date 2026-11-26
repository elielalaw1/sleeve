import importlib.util
import json
from pathlib import Path
import sys
import tempfile
import time
import unittest
import cv2
import numpy as np

sys.path.insert(0, str(Path(__file__).parents[1] / 'python'))
from research import AdaptiveGuidance, average_samples, compare_sites, geometry, find_changes, FieldResearch, encode, appearance, centre
cv2.setNumThreads(1)


def textured(seed=12):
    rng = np.random.default_rng(seed)
    frame = np.full((480, 640, 3), 100, np.uint8)
    for _ in range(230):
        x, y = rng.integers([10, 10], [630, 470])
        colour = tuple(int(c) for c in rng.integers(20, 240, 3))
        cv2.circle(frame, (int(x), int(y)), int(rng.integers(3, 10)), colour, -1)
    cv2.putText(frame, 'FIELD SAMPLE 42', (40, 250), cv2.FONT_HERSHEY_SIMPLEX, 1, (240, 240, 240), 2)
    return frame


class ResearchTests(unittest.TestCase):
    def test_adaptive_hysteresis_and_missing_data(self):
        guide = AdaptiveGuidance()
        state = dict(temperature=20, humidity=40, lux=5, rotation=[0, 0, 0])
        self.assertEqual(guide.update(state, 0)['code'], 'OBSERVING')
        self.assertEqual(guide.update(state, 3)['code'], 'LOW_LIGHT')
        state['lux'] = 12
        self.assertEqual(guide.update(state, 4)['code'], 'LOW_LIGHT')
        state['lux'] = 20
        self.assertEqual(guide.update(state, 5)['code'], 'OBSERVING')
        self.assertEqual(guide.update(None, 6)['code'], 'LINK_LOST')
        state['humidity'] = None
        self.assertEqual(guide.update(state, 7)['code'], 'MISSING_SENSOR')

    def test_temperature_trend_uses_a_history(self):
        guide = AdaptiveGuidance()
        for index in range(20):
            value = guide.update(dict(temperature=20 if index < 10 else 24, humidity=40, lux=100, rotation=[0]*3), index)
        self.assertEqual(value['code'], 'WARMING')

    def test_averages_require_samples_and_compare_missing(self):
        averages, stats = average_samples([dict(temperature=20, humidity=None, lux=10), dict(temperature=22, humidity=40, lux=12), dict(temperature=24, humidity=None, lux=14)])
        self.assertEqual(averages['temperature'], 22)
        self.assertIsNone(averages['humidity'])
        a = dict(averages=averages)
        b = dict(averages=dict(temperature=19, humidity=42, lux=30))
        result = compare_sites(a, b)
        self.assertEqual(result['differences']['temperature'], -3)
        self.assertIsNone(result['differences']['humidity'])
        self.assertIn('cooler', result['detail'])
        self.assertIn('insufficient', result['detail'])

    def test_specimen_geometry_survives_angle_change(self):
        reference = textured()
        h = cv2.getPerspectiveTransform(np.float32([[0,0],[639,0],[639,479],[0,479]]), np.float32([[25,20],[615,0],[630,460],[5,470]]))
        current = cv2.warpPerspective(reference, h, (640,480))
        result = geometry(reference, current)
        self.assertIsNotNone(result)
        self.assertGreater(result['inliers'], 30)

    def test_plain_and_unrelated_objects_do_not_match(self):
        self.assertIsNone(geometry(np.zeros((480,640,3),np.uint8), textured()))
        unrelated = np.random.default_rng(100).integers(0,256,(480,640,3),np.uint8)
        self.assertIsNone(geometry(textured(), unrelated))

    def test_change_detection_aligns_camera_movement(self):
        reference = textured()
        shifted = cv2.warpAffine(reference, np.float32([[1,0,10],[0,1,8]]), (640,480))
        result, image = find_changes(reference, shifted)
        self.assertEqual(result['title'], 'No clear change')
        self.assertEqual(image.shape, reference.shape)
        changed = reference.copy()
        cv2.rectangle(changed, (280,60), (390,160), (255,255,255), -1)
        changed = cv2.warpAffine(changed, np.float32([[1,0,10],[0,1,8]]), (640,480))
        result, _ = find_changes(reference, changed)
        self.assertEqual(result['title'], 'Possible changes found')
        self.assertGreater(result['changedPercent'], 1)
        self.assertTrue(result['boxes'])

    def test_unrelated_scene_is_rejected(self):
        with self.assertRaisesRegex(ValueError, 'align'):
            find_changes(textured(), np.zeros((480,640,3),np.uint8))

    def test_library_and_references_survive_restart_and_names_are_validated(self):
        with tempfile.TemporaryDirectory() as folder:
            status = dict(temperature=20,humidity=40,lux=100,rotation=[0,0,0])
            service = FieldResearch(folder, lambda: status, textured, lambda: True)
            # Skip only the physical steadiness wait; all image matching/storage runs unmodified.
            service._steady_frame = textured
            job = service.submit(dict(action='register',name='Blue crystal',note='Near camp'))
            deadline = time.monotonic()+5
            while service.busy and time.monotonic()<deadline:time.sleep(.02)
            self.assertEqual(service.job['phase'],'DONE',service.job)
            specimens = service.summary()['specimens']
            self.assertEqual(specimens[0]['name'],'Blue crystal')
            self.assertEqual(specimens[0]['note'],'Near camp')
            self.assertIsNotNone(service.image('specimen',specimens[0]['id']))
            with self.assertRaises(ValueError): service.submit(dict(action='register',name=''))
            service.worker.shutdown()
            again = FieldResearch(folder,lambda:status,textured,lambda:True)
            self.assertEqual(again.summary()['specimens'][0]['name'],'Blue crystal')
            again.submit(dict(action='recognize'))
            again._steady_frame = textured
            deadline=time.monotonic()+5
            while again.busy and time.monotonic()<deadline:time.sleep(.02)
            self.assertEqual(again.job['phase'],'DONE',again.job)
            self.assertIn('Visual candidate',again.job['title'])
            again.worker.shutdown()

    def test_low_texture_colour_shape_match_handles_blur_scale_and_rejects_background(self):
        reference = np.full((480,640,3), 175, np.uint8)
        cv2.rectangle(reference, (295,150), (325,325), (120,220,220), -1)
        cv2.rectangle(reference, (290,130), (330,190), (35,20,220), -1)
        blurred = centre(cv2.GaussianBlur(reference, (9,9), 2))
        transform = cv2.getRotationMatrix2D((320,240), 0, 1.3)
        transform[:,2] += [70,15]
        current = cv2.warpAffine(reference, transform, (640,480), borderValue=(175,175,175))
        self.assertIsNotNone(appearance(blurred, current))
        self.assertIsNone(appearance(blurred, np.full_like(current,175)))
        wrong = np.full_like(current,175)
        cv2.circle(wrong, (340,240), 55, (35,20,220), -1)
        self.assertIsNone(appearance(blurred, wrong))

    def test_duplicate_names_do_not_compete_as_different_objects(self):
        with tempfile.TemporaryDirectory() as folder:
            engine = FieldResearch(folder, lambda: {}, textured, lambda: True)
            engine.learn_frame(textured(), 'Snus')
            with engine.db() as db:
                db.execute("INSERT INTO specimens VALUES (?,?,?,?)", ('d'*32,'SNUS','','now'))
                view = db.execute('SELECT jpeg FROM specimen_views LIMIT 1').fetchone()[0]
                db.execute('INSERT INTO specimen_views VALUES (?,?,?)', ('e'*32,'d'*32,view))
            self.assertEqual(engine.match_personal(textured())['name'].casefold(),'snus')
            engine.worker.shutdown()

    def test_named_object_learns_exact_frame_and_survives_restart(self):
        with tempfile.TemporaryDirectory() as folder:
            engine = FieldResearch(folder, lambda: {}, textured, lambda: True)
            self.assertIsNone(engine.match_personal(textured()))
            saved = engine.learn_frame(textured(), 'snus')
            self.assertEqual(saved['name'], 'snus')
            self.assertEqual(engine.match_personal(textured())['name'], 'snus')
            self.assertIsNone(engine.match_personal(np.zeros((480,640,3), np.uint8)))
            self.assertEqual(engine.history()[0]['kind'], 'learn')
            engine.worker.shutdown()
            again = FieldResearch(folder, lambda: {}, textured, lambda: True)
            self.assertEqual(again.match_personal(textured())['name'], 'snus')
            again.learn_frame(textured(), 'SNUS')
            self.assertEqual(len(again.summary()['specimens']), 1)
            self.assertEqual(again.summary()['specimens'][0]['views'], 2)
            with self.assertRaisesRegex(ValueError, 'detail'):
                again.learn_frame(np.zeros((480,640,3), np.uint8), 'plain')
            again.worker.shutdown()

    def test_cancel_rolls_back_reference_and_history(self):
        from threading import Event
        with tempfile.TemporaryDirectory() as folder:
            entered, release = Event(), Event()
            service = FieldResearch(folder, lambda: dict(rotation=[0,0,0]), textured, lambda: True)
            def capture():
                entered.set()
                release.wait(3)
                return textured()
            service._steady_frame = capture
            job = service.submit(dict(action='baseline', name='Cancelled camp'))
            self.assertTrue(entered.wait(2))
            service.cancel(job['id'])
            release.set()
            service.worker.shutdown()
            self.assertEqual(service.job['phase'], 'CANCELLED')
            self.assertEqual(service.summary()['baselines'], [])
            self.assertEqual(service.history(), [])
            self.assertEqual(service.cancel('old-id')['phase'], 'CANCELLED')

    def test_site_history_preserves_replaced_readings_and_photos(self):
        from unittest.mock import patch
        from uuid import uuid4
        with tempfile.TemporaryDirectory() as folder:
            status = dict(temperature=20, humidity=40, lux=100, rotation=[0,0,0])
            service = FieldResearch(folder, lambda: status, textured, lambda: True)
            service._steady_frame = textured
            def record(action, **values):
                identifier = uuid4().hex
                service.job = dict(id=identifier, kind=action, phase='RUNNING')
                service.busy = True
                with patch('research.time.sleep', return_value=None):
                    service._perform(dict(action=action, **values), identifier)
                self.assertEqual(service.job['phase'], 'DONE', service.job)
                return identifier
            first = record('site', site='A')
            record('site', site='B')
            status['temperature'] = 30
            record('site', site='A')
            record('compare')
            history = service.history()
            self.assertEqual(len(history), 4)
            self.assertEqual(history[-1]['result']['site']['averages']['temperature'], 20)
            self.assertEqual(service.summary()['sites'][0]['averages']['temperature'], 30)
            self.assertIsNotNone(service.image('job', first))
            service.worker.shutdown()
            again = FieldResearch(folder, lambda: status, textured, lambda: True)
            self.assertEqual(len(again.history()), 4)
            self.assertEqual(again.history()[0]['result']['sites'][0]['averages']['temperature'], 30)
            again.worker.shutdown()

    def test_camera_off_and_concurrent_jobs_are_rejected(self):
        with tempfile.TemporaryDirectory() as folder:
            service=FieldResearch(folder,lambda:{},textured,lambda:False)
            with self.assertRaisesRegex(ValueError,'camera'):service.submit(dict(action='baseline',name='Camp'))
            service.busy=True
            with self.assertRaises(RuntimeError):service.submit(dict(action='compare'))
            self.assertIsNone(service.image('baseline','../../etc/passwd'))
            service.worker.shutdown()


class RuntimeRecoveryTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        spec=importlib.util.spec_from_file_location('runtime_check',Path(__file__).parents[1]/'startup/check-runtime.py')
        cls.runtime=importlib.util.module_from_spec(spec)
        spec.loader.exec_module(cls.runtime)

    def test_transient_stale_data_does_not_restart_mcu(self):
        recover,state=self.runtime.should_recover({'mcuAge':9},{},10,'boot-a')
        self.assertFalse(recover)
        recover,state=self.runtime.should_recover({'mcuAge':.1},state,20,'boot-a')
        self.assertFalse(recover)
        self.assertNotIn('staleSince',state)

    def test_persistent_failure_recovers_and_cooldown_is_enforced(self):
        _,state=self.runtime.should_recover({'mcuAge':30},{},10,'boot-a')
        recover,state=self.runtime.should_recover({'mcuAge':45},state,26,'boot-a')
        self.assertTrue(recover)
        state['lastRecovery']=26
        recover,_=self.runtime.should_recover({'mcuAge':55},state,40,'boot-a')
        self.assertFalse(recover)

    def test_reboot_clears_previous_boot_cooldown(self):
        recover,state=self.runtime.should_recover(None,{'boot':'old','lastRecovery':99999,'staleSince':90000},2,'new')
        self.assertFalse(recover)
        self.assertEqual(state['staleSince'],2)
        recover,_=self.runtime.should_recover(None,state,18,'new')
        self.assertTrue(recover)

if __name__=='__main__':unittest.main()
