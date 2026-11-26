"""Local field research: measured guidance, site comparison and geometric image matching."""
from collections import deque
from contextlib import nullcontext
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timezone
import json
import logging
import math
from pathlib import Path
import sqlite3
from statistics import mean, median
from threading import Lock, Event
import time
from uuid import uuid4

METRICS = ('temperature', 'humidity', 'lux')


def stamp():
    return datetime.now(timezone.utc).isoformat()


def text(value, label='Name', limit=60):
    if not isinstance(value, str) or not 1 <= len(value.strip()) <= limit:
        raise ValueError(f'{label} must contain 1-{limit} characters.')
    return value.strip()


def finite(value):
    return isinstance(value, (float, int)) and not isinstance(value, bool) and math.isfinite(value)


class AdaptiveGuidance:
    def __init__(self):
        self.samples = deque(maxlen=120)
        self.last_sample = -1
        self.dark_since = None
        self.dark = False

    def update(self, status, now=None):
        now = time.monotonic() if now is None else now
        if not status:
            return dict(code='LINK_LOST', title='Sensor link unavailable',
                        instruction='Check UNO Q power and Qwiic connections.', caution=True)
        sample_id = status.get('uptimeMs') if status.get('uptimeMs') is not None else int(now * 2)
        if sample_id != self.last_sample:
            self.last_sample = sample_id
            self.samples.append((now, dict(status)))
        while self.samples and now - self.samples[0][0] > 60:
            self.samples.popleft()
        lux = status.get('lux')
        if finite(lux) and lux < 10:
            self.dark_since = self.dark_since if self.dark_since is not None else now
            if now - self.dark_since >= 2:
                self.dark = True
        elif finite(lux) and lux > 15:
            self.dark_since = None
            self.dark = False
        elif not finite(lux):
            self.dark_since = None
            self.dark = False
        rotation = status.get('rotation')
        moving = bool(rotation) and any(finite(v) and abs(v) > 25 for v in rotation)
        if self.dark:
            instruction = 'Pause, add light and hold steady before scanning.' if moving else 'Add light before scanning; keep the camera steady.'
            return dict(code='LOW_LIGHT', title='Low light', instruction=instruction, caution=True)
        if moving:
            return dict(code='MOVING', title='Steady your arm',
                        instruction='Pause your movement to collect a clearer observation.', caution=False)
        if len(self.samples) >= 15 and now - self.samples[0][0] >= 8:
            for key, threshold, title in [('temperature', 2, 'Temperature is rising'),
                                           ('humidity', 8, 'Humidity is increasing')]:
                old = [s[key] for _, s in list(self.samples)[:8] if finite(s.get(key))]
                recent = [s[key] for _, s in list(self.samples)[-4:] if finite(s.get(key))]
                if len(old) >= 3 and len(recent) >= 3 and mean(recent) - mean(old) >= threshold:
                    return dict(code='WARMING' if key == 'temperature' else 'MORE_HUMID', title=title,
                                instruction='Record this location and compare it with another site.', caution=True)
        missing = [key for key in METRICS if not finite(status.get(key))]
        if not status.get('rotation'):
            missing.append('movement')
        if missing:
            return dict(code='MISSING_SENSOR', title='Some readings unavailable',
                        instruction='Check modules: ' + ', '.join(missing) + '.', caution=True)
        return dict(code='OBSERVING', title='Observe your surroundings',
                    instruction='Scan an object or record a site. These measurements do not establish safety.', caution=False)


def average_samples(samples):
    averages, statistics = {}, {}
    for key in METRICS:
        values = [s[key] for s in samples if finite(s.get(key))]
        averages[key] = round(mean(values), 2) if len(values) >= 3 else None
        statistics[key] = dict(count=len(values), minimum=min(values) if values else None,
                               maximum=max(values) if values else None)
    return averages, statistics


def compare_sites(a, b):
    differences, lines = {}, []
    for key, unit, lower, higher, tolerance in [
        ('temperature', '°C', 'cooler', 'warmer', .5),
        ('humidity', '% RH', 'less humid', 'more humid', 3),
        ('lux', 'lx', 'darker', 'brighter', 5),
    ]:
        av, bv = a['averages'].get(key), b['averages'].get(key)
        if not finite(av) or not finite(bv):
            differences[key] = None
            lines.append(f'{key.capitalize()}: insufficient readings at one or both sites.')
            continue
        delta = round(bv - av, 2)
        differences[key] = delta
        if abs(delta) < tolerance:
            lines.append(f'{key.capitalize()}: similar readings.')
        else:
            lines.append(f'Site B is {abs(delta):.1f} {unit} {lower if delta < 0 else higher}.')
    return dict(title='Site B compared with Site A', detail=' '.join(lines),
                differences=differences, lines=lines)


def encode(frame):
    import cv2
    ok, data = cv2.imencode('.jpg', frame, [cv2.IMWRITE_JPEG_QUALITY, 90])
    if not ok:
        raise RuntimeError('Could not encode the camera image.')
    return data.tobytes()


def decode(data):
    import cv2
    import numpy as np
    frame = cv2.imdecode(np.frombuffer(data, dtype=np.uint8), cv2.IMREAD_COLOR)
    if frame is None:
        raise ValueError('Reference image could not be decoded.')
    return frame


def centre(frame):
    h, w = frame.shape[:2]
    return frame[int(h*.15):int(h*.85), int(w*.15):int(w*.85)].copy()


def geometry(reference, current, minimum=12):
    """Return reference->current homography only after feature and geometry checks."""
    import cv2
    import numpy as np
    orb = cv2.ORB_create(nfeatures=1800, fastThreshold=12)
    kp1, des1 = orb.detectAndCompute(cv2.cvtColor(reference, cv2.COLOR_BGR2GRAY), None)
    kp2, des2 = orb.detectAndCompute(cv2.cvtColor(current, cv2.COLOR_BGR2GRAY), None)
    if des1 is None or des2 is None or len(kp1) < minimum or len(kp2) < minimum:
        return None
    pairs = cv2.BFMatcher(cv2.NORM_HAMMING).knnMatch(des1, des2, k=2)
    good = [a for pair in pairs if len(pair) == 2 for a, b in [pair] if a.distance < .72*b.distance]
    if len(good) < minimum:
        return None
    src = np.float32([kp1[m.queryIdx].pt for m in good]).reshape(-1, 1, 2)
    dst = np.float32([kp2[m.trainIdx].pt for m in good]).reshape(-1, 1, 2)
    matrix, mask = cv2.findHomography(src, dst, cv2.RANSAC, 3.5)
    if matrix is None or mask is None or not np.isfinite(matrix).all():
        return None
    inliers = int(mask.sum())
    agreement = inliers / len(good)
    h, w = reference.shape[:2]
    corners = cv2.perspectiveTransform(np.float32([[0, 0], [w, 0], [w, h], [0, h]]).reshape(-1, 1, 2), matrix)
    area = abs(cv2.contourArea(corners))
    if inliers < minimum or agreement < .5 or not cv2.isContourConvex(corners):
        return None
    if not .08 < area / (current.shape[0] * current.shape[1]) < 2.5:
        return None
    return dict(matrix=matrix, inliers=inliers, agreement=agreement)



def appearance(reference, current):
    """Conservative colour/shape fallback for low-texture coloured objects.

    Isolate an internal saturated component so a shared desk/background cannot
    alone count as an object match. Compare its local shape at several scales.
    """
    import cv2
    import numpy as np
    rh, rw = reference.shape[:2]
    small = cv2.resize(reference, (max(1,int(rw*min(1,240/rw))), max(1,int(rh*min(1,240/rw)))))
    hsv = cv2.cvtColor(small, cv2.COLOR_BGR2HSV)
    mask = ((hsv[:,:,1] > 75) & (hsv[:,:,2] > 65)).astype(np.uint8)*255
    mask = cv2.morphologyEx(mask, cv2.MORPH_OPEN, np.ones((3,3),np.uint8))
    n, labels, stats, _ = cv2.connectedComponentsWithStats(mask)
    sh, sw = mask.shape
    components = [tuple(v) for v in stats[1:] if v[4] >= max(40,sw*sh*.004) and v[0]>2 and v[1]>2 and v[0]+v[2]<sw-2 and v[1]+v[3]<sh-2]
    if not components:
        return None
    # Central components are more likely to belong to the centred subject.
    x,y,w,h,area = max(components, key=lambda v: v[4]/(1+3*((v[0]+v[2]/2-sw/2)**2+(v[1]+v[3]/2-sh/2)**2)/(sw*sh)))
    x1,y1=max(0,x-int(w*.4)),max(0,y-int(h*.25))
    x2,y2=min(sw,x+w+int(w*.4)),min(sh,y+h+int(h*1.5))
    template=small[y1:y2,x1:x2]
    thsv=cv2.cvtColor(template,cv2.COLOR_BGR2HSV)
    if template.shape[0]<10 or template.shape[1]<10 or np.std(thsv[:,:,1])<18:
        return None
    factor=min(1,480/current.shape[1])
    scene=cv2.resize(current,None,fx=factor,fy=factor)
    chsv=cv2.cvtColor(scene,cv2.COLOR_BGR2HSV)
    best=None
    for scale in np.geomspace(.55,3.0,27):
        t=cv2.resize(template,None,fx=float(scale),fy=float(scale))
        hh,ww=t.shape[:2]
        if hh<16 or ww<12 or hh>scene.shape[0] or ww>scene.shape[1]:continue
        hsvp=cv2.cvtColor(t,cv2.COLOR_BGR2HSV)
        scoremap=cv2.matchTemplate(chsv[:,:,1],hsvp[:,:,1],cv2.TM_CCOEFF_NORMED)
        _,sat,_,loc=cv2.minMaxLoc(scoremap)
        if sat<.88:continue
        xx,yy=loc;patch=scene[yy:yy+hh,xx:xx+ww]
        gray=float(cv2.matchTemplate(cv2.cvtColor(patch,cv2.COLOR_BGR2GRAY),cv2.cvtColor(t,cv2.COLOR_BGR2GRAY),cv2.TM_CCOEFF_NORMED)[0,0])
        salient=(hsvp[:,:,1]>75)&(hsvp[:,:,2]>65)
        phsv=chsv[yy:yy+hh,xx:xx+ww]
        delta=np.abs(phsv[:,:,0].astype(float)-hsvp[:,:,0].astype(float));delta=np.minimum(delta,180-delta)
        colour=float(np.mean((delta[salient]<14)&(phsv[:,:,1][salient]>60)))
        if gray<.68 or colour<.85:continue
        score=(float(sat)+gray)/2
        if best is None or score>best['score']:
            best=dict(score=score,inliers=0,method='appearance',box=dict(x=xx/scene.shape[1],y=yy/scene.shape[0],width=ww/scene.shape[1],height=hh/scene.shape[0]))
    return best


def find_changes(reference, current):
    import cv2
    import numpy as np
    # Warp the current image into the baseline's coordinates.
    match = geometry(current, reference, minimum=18)
    if match is None:
        raise ValueError('Could not align the scene. Return to the original viewpoint and include fixed background details.')
    h, w = reference.shape[:2]
    aligned = cv2.warpPerspective(current, match['matrix'], (w, h))
    valid = cv2.warpPerspective(np.full(current.shape[:2], 255, np.uint8), match['matrix'], (w, h))
    valid = cv2.erode(valid, np.ones((15, 15), np.uint8)) > 250
    overlap = float(valid.mean())
    if overlap < .65:
        raise ValueError('Not enough shared scene. Move back to the baseline viewpoint.')
    before = cv2.GaussianBlur(cv2.cvtColor(reference, cv2.COLOR_BGR2GRAY), (5, 5), 0).astype(np.float32)
    after = cv2.GaussianBlur(cv2.cvtColor(aligned, cv2.COLOR_BGR2GRAY), (5, 5), 0).astype(np.float32)
    shift = float(np.median((after-before)[valid]))
    if abs(shift) > 55:
        raise ValueError('Lighting changed too much. Match the original lighting and retry.')
    difference = np.abs(after-before-shift)
    mask = ((difference > 28) & valid).astype(np.uint8)*255
    mask = cv2.morphologyEx(mask, cv2.MORPH_OPEN, np.ones((3, 3), np.uint8))
    mask = cv2.morphologyEx(mask, cv2.MORPH_CLOSE, np.ones((9, 9), np.uint8))
    mask[~valid] = 0
    contours, _ = cv2.findContours(mask, cv2.RETR_EXTERNAL, cv2.CHAIN_APPROX_SIMPLE)
    boxes = []
    for contour in contours:
        if cv2.contourArea(contour) < max(160, valid.sum()*.0025):
            continue
        x, y, bw, bh = cv2.boundingRect(contour)
        boxes.append(dict(x=x/w, y=y/h, width=bw/w, height=bh/h))
        cv2.rectangle(aligned, (x, y), (x+bw, y+bh), (0, 200, 255), 2)
    percent = round(float((mask > 0).sum()/valid.sum()*100), 1)
    changed = bool(boxes) and percent >= 1
    return dict(title='Possible changes found' if changed else 'No clear change',
                detail=f'{percent:.1f}% of the overlapping image differs. Check the marked areas visually; this does not establish what caused the change.',
                changedPercent=percent, inliers=match['inliers'], boxes=boxes,
                overlap=round(overlap, 3)), aligned


class ObservationCancelled(Exception):
    pass


class FieldResearch:
    def __init__(self, folder, get_status, get_frame, camera_on, feedback=lambda mode: None):
        self.path = Path(folder) / 'field.sqlite3'
        self.get_status, self.get_frame, self.camera_on = get_status, get_frame, camera_on
        self.feedback = feedback
        self.lock = Lock()
        self.worker = ThreadPoolExecutor(max_workers=1, thread_name_prefix='field-research')
        self.guidance = AdaptiveGuidance()
        self.adaptive = self.guidance.update(None)
        self.job = None
        self.busy = False
        self.cancelled = Event()
        self.last_guidance_code = None
        self.last_guidance_cue = 0
        with self.db() as db:
            db.executescript('''
                CREATE TABLE IF NOT EXISTS sites (id TEXT PRIMARY KEY, metadata TEXT NOT NULL, jpeg BLOB NOT NULL);
                CREATE TABLE IF NOT EXISTS specimens (id TEXT PRIMARY KEY, name TEXT NOT NULL, note TEXT NOT NULL, created TEXT NOT NULL);
                CREATE TABLE IF NOT EXISTS specimen_views (id TEXT PRIMARY KEY, specimen_id TEXT NOT NULL, jpeg BLOB NOT NULL);
                CREATE TABLE IF NOT EXISTS baselines (id TEXT PRIMARY KEY, name TEXT NOT NULL, created TEXT NOT NULL, jpeg BLOB NOT NULL);
                CREATE TABLE IF NOT EXISTS analyses (id TEXT PRIMARY KEY, metadata TEXT NOT NULL, jpeg BLOB, reference BLOB);
            ''')

    def db(self):
        return sqlite3.connect(self.path, timeout=10)

    def update(self, status):
        value = self.guidance.update(status)
        with self.lock:
            self.adaptive = value
        now = time.monotonic()
        if value['caution'] and value['code'] != self.last_guidance_code and now-self.last_guidance_cue > 20:
            self.feedback(4)
            self.last_guidance_cue = now
        self.last_guidance_code = value['code']

    def summary(self):
        with self.db() as db:
            sites = [json.loads(r[0]) for r in db.execute('SELECT metadata FROM sites ORDER BY id')]
            specimens = [dict(id=r[0], name=r[1], note=r[2], createdAt=r[3], views=r[4]) for r in db.execute('''
                SELECT s.id,s.name,s.note,s.created,COUNT(v.id) FROM specimens s
                LEFT JOIN specimen_views v ON v.specimen_id=s.id GROUP BY s.id ORDER BY s.created DESC''')]
            baselines = [dict(id=r[0], name=r[1], createdAt=r[2]) for r in db.execute('SELECT id,name,created FROM baselines ORDER BY created DESC')]
            last = db.execute('SELECT metadata FROM analyses ORDER BY rowid DESC LIMIT 1').fetchone()
        with self.lock:
            job = dict(self.job) if self.job else (json.loads(last[0]) if last else None)
            adaptive = dict(self.adaptive)
        comparison = compare_sites(sites[0], sites[1]) if len(sites) == 2 else None
        return dict(adaptive=adaptive, job=job, sites=sites, specimens=specimens,
                    baselines=baselines, comparison=comparison)

    def match_personal(self, frame):
        current = centre(frame)
        with self.db() as db:
            views = db.execute('SELECT s.id,s.name,v.jpeg FROM specimens s JOIN specimen_views v ON v.specimen_id=s.id').fetchall()
        candidates = {}
        for sid, name, data in views:
            reference = decode(data)
            evidence = geometry(reference, current)
            if evidence:
                evidence = dict(evidence, score=.88+min(evidence['inliers'],60)/600, method='features')
            else:
                evidence = appearance(reference, frame)
            key = name.casefold().strip()
            if evidence and (key not in candidates or evidence['score'] > candidates[key][2]['score']):
                candidates[key] = (sid, name, evidence)
        ranked = sorted(candidates.values(), key=lambda item: item[2]['score'], reverse=True)
        if not ranked or (len(ranked) > 1 and ranked[0][2]['score'] < ranked[1][2]['score']+.05):
            return None
        sid, name, evidence = ranked[0]
        return dict(id=sid, name=name, inliers=evidence['inliers'], method=evidence['method'], box=evidence.get('box'))

    def learn_frame(self, frame, name):
        name = text(name)
        import cv2
        cropped = centre(frame)
        points, descriptors = cv2.ORB_create(nfeatures=1800, fastThreshold=12).detectAndCompute(cv2.cvtColor(cropped, cv2.COLOR_BGR2GRAY), None)
        if (descriptors is None or len(points) < 20) and appearance(cropped, frame) is None:
            raise ValueError('Not enough image detail. Fill the centre with the label, add light and scan again.')
        jpeg = encode(cropped)
        identifier = uuid4().hex
        with self.lock:
            if self.busy:
                raise RuntimeError('Finish or cancel the active recording first.')
            with self.db() as db:
                row = next((r for r in db.execute('SELECT id,name FROM specimens') if r[1].casefold() == name.casefold()), None)
                if row:
                    sid, name = row
                    if db.execute('SELECT COUNT(*) FROM specimen_views WHERE specimen_id=?', (sid,)).fetchone()[0] >= 6:
                        raise ValueError('Six views already saved. Use an existing view or a different name.')
                else:
                    if db.execute('SELECT COUNT(*) FROM specimens').fetchone()[0] >= 40:
                        raise ValueError('The library holds up to 40 named objects.')
                    sid = uuid4().hex
                    db.execute('INSERT INTO specimens VALUES (?,?,?,?)', (sid, name, '', stamp()))
                db.execute('INSERT INTO specimen_views VALUES (?,?,?)', (uuid4().hex, sid, jpeg))
                result = dict(title='Learned: '+name, detail='Saved to your object library and logbook. Scan a similar view to recognise this appearance.', specimenId=sid)
                finished = dict(id=identifier, kind='learn', phase='DONE', title=result['title'], detail=result['detail'], progress=1, result=result, updatedAt=time.time())
                db.execute('INSERT INTO analyses VALUES (?,?,?,?)', (identifier, json.dumps(finished), jpeg, None))
        self.feedback(3)
        return dict(id=sid, name=name)

    def history(self):
        with self.db() as db:
            rows = db.execute('SELECT metadata FROM analyses ORDER BY rowid DESC LIMIT 200').fetchall()
        return [json.loads(row[0]) for row in rows]

    def cancel(self, identifier):
        with self.lock:
            if not self.busy or not self.job or self.job['id'] != identifier or self.job['phase'] != 'RUNNING':
                return dict(self.job) if self.job else None
            self.cancelled.set()
            self.job = dict(self.job, title='Cancelling observation', detail='Stopping recording; nothing will be saved.', updatedAt=time.time())
            return dict(self.job)

    def _check_cancel(self):
        if self.cancelled.is_set():
            raise ObservationCancelled()

    def image(self, kind, identifier):
        if kind == 'site' and identifier in ('A', 'B'):
            query, args = 'SELECT jpeg FROM sites WHERE id=?', (identifier,)
        elif kind in ('specimen', 'baseline', 'job', 'reference') and len(identifier) == 32 and all(c in '0123456789abcdef' for c in identifier):
            if kind == 'specimen':
                query, args = 'SELECT jpeg FROM specimen_views WHERE specimen_id=? ORDER BY rowid LIMIT 1', (identifier,)
            elif kind == 'baseline':
                query, args = 'SELECT jpeg FROM baselines WHERE id=?', (identifier,)
            else:
                query, args = 'SELECT '+('reference' if kind == 'reference' else 'jpeg')+' FROM analyses WHERE id=?', (identifier,)
        else:
            return None
        with self.db() as db:
            row = db.execute(query, args).fetchone()
        return row[0] if row else None

    def submit(self, body):
        action = body.get('action')
        if action == 'cancel':
            return self.cancel(body.get('id'))
        if action not in ('site', 'compare', 'register', 'addView', 'recognize', 'baseline', 'changes', 'updateSpecimen'):
            raise ValueError('Unknown field action.')
        if action == 'site' and body.get('site') not in ('A', 'B'):
            raise ValueError('Choose Site A or Site B.')
        if action in ('register', 'baseline', 'updateSpecimen'):
            text(body.get('name'))
        if action not in ('compare', 'updateSpecimen') and not self.camera_on():
            raise ValueError('Turn on the camera with A first.')
        with self.lock:
            if self.busy:
                raise RuntimeError('An observation is already running.')
            self.busy = True
            self.cancelled.clear()
            job = dict(id=uuid4().hex, kind=action, phase='RUNNING', title='Preparing observation',
                       detail='Keep the camera on and hold steady.', progress=0, updatedAt=time.time())
            self.job = job
        self.worker.submit(self._perform, dict(body), job['id'])
        return job

    def _progress(self, title, detail, progress):
        with self.lock:
            self._check_cancel()
            self.job = dict(self.job, title=title, detail=detail, progress=progress, updatedAt=time.time())

    def _fresh(self):
        self._check_cancel()
        if not self.camera_on():
            raise ValueError('Camera was turned off. Turn it on and retry.')
        status = self.get_status()
        if not status:
            raise ValueError('Sensor data is unavailable. Check the connection.')
        return status

    def _steady_frame(self):
        until, steady = time.monotonic()+12, None
        while time.monotonic() < until:
            status = self._fresh()
            rotation = status.get('rotation')
            if rotation is None:
                raise ValueError('Movement sensor unavailable. Reconnect the module.')
            if max(abs(v) for v in rotation) < 12:
                steady = steady if steady is not None else time.monotonic()
                if time.monotonic()-steady >= .6:
                    frame = self.get_frame()
                    import cv2
                    if cv2.cvtColor(frame, cv2.COLOR_BGR2GRAY).mean() < 28:
                        raise ValueError('Too dark. Add light and retry.')
                    return frame
            else:
                steady = None
            self._progress('Hold steady', 'Keep your arm still to record a clear reference.', .1)
            time.sleep(.15)
        raise ValueError('Movement continued. Hold your arm still and try again.')

    def _perform(self, body, identifier):
        jpeg = reference = None
        transaction = self.db()
        try:
            transaction.execute("BEGIN")
            action = body['action']
            self.feedback(1)
            if action == 'site':
                samples, seen = [], set()
                for index in range(10):
                    status = self._fresh()
                    token = status.get('uptimeMs') if status.get('uptimeMs') is not None else index
                    if token not in seen:
                        seen.add(token)
                        samples.append(status)
                    self._progress('Recording Site '+body['site'], 'Stay at this location while readings are averaged.', (index+1)/11)
                    time.sleep(.6)
                averages, statistics = average_samples(samples)
                if not any(finite(v) for v in averages.values()):
                    raise ValueError('Not enough valid readings. Check the sensor modules.')
                jpeg = encode(self._steady_frame())
                metadata = dict(id=body['site'], capturedAt=stamp(), averages=averages,
                                statistics=statistics, samples=len(samples), duration=6)
                with nullcontext(transaction) as db:
                    db.execute('INSERT OR REPLACE INTO sites VALUES (?,?,?)', (body['site'], json.dumps(metadata), jpeg))
                result = dict(title='Site '+body['site']+' recorded', detail=f'{len(samples)} samples averaged with a camera image. Allow sensors to settle before recording another site.', site=metadata)
                sites = [json.loads(r[0]) for r in transaction.execute('SELECT metadata FROM sites ORDER BY id')]
                if len(sites) == 2:
                    result['comparison'] = compare_sites(sites[0], sites[1])
                    result['sites'] = sites
            elif action == 'compare':
                sites = [json.loads(r[0]) for r in transaction.execute('SELECT metadata FROM sites ORDER BY id')]
                result = compare_sites(sites[0], sites[1]) if len(sites) == 2 else None
                if result is None:
                    raise ValueError('Record both Site A and Site B first.')
                result = dict(result, sites=sites)
                reference = transaction.execute("SELECT jpeg FROM sites WHERE id='A'").fetchone()[0]
                jpeg = transaction.execute("SELECT jpeg FROM sites WHERE id='B'").fetchone()[0]
            elif action in ('register', 'addView'):
                frame = centre(self._steady_frame())
                import cv2
                points, descriptors = cv2.ORB_create(nfeatures=1800, fastThreshold=12).detectAndCompute(cv2.cvtColor(frame, cv2.COLOR_BGR2GRAY), None)
                if descriptors is None or len(points) < 20:
                    raise ValueError('Not enough visual detail. Use a textured object, improve light and fill the centre guide.')
                jpeg = encode(frame)
                with nullcontext(transaction) as db:
                    if action == 'register':
                        if db.execute('SELECT COUNT(*) FROM specimens').fetchone()[0] >= 40:
                            raise ValueError('This prototype supports 40 specimens.')
                        specimen_id = uuid4().hex
                        name = text(body.get('name'))
                        note = body.get('note', '')
                        if not isinstance(note, str) or len(note) > 2000:
                            raise ValueError('Notes must contain at most 2000 characters.')
                        db.execute('INSERT INTO specimens VALUES (?,?,?,?)', (specimen_id, name, note, stamp()))
                    else:
                        specimen_id = body.get('id')
                        row = db.execute('SELECT name FROM specimens WHERE id=?', (specimen_id,)).fetchone()
                        if row is None:
                            raise ValueError('Choose an existing specimen.')
                        name = row[0]
                        if db.execute('SELECT COUNT(*) FROM specimen_views WHERE specimen_id=?', (specimen_id,)).fetchone()[0] >= 6:
                            raise ValueError('Six reference views are already saved for this specimen.')
                    db.execute('INSERT INTO specimen_views VALUES (?,?,?)', (uuid4().hex, specimen_id, jpeg))
                result = dict(title='Reference saved: '+name, detail='Add another angle to improve matching. Recognition compares visual details; it does not identify material or safety.', specimenId=specimen_id)
            elif action == 'recognize':
                current = centre(self._steady_frame())
                jpeg = encode(current)
                self._progress('Comparing specimens', 'Checking saved views for matching visual details.', .5)
                with nullcontext(transaction) as db:
                    views = db.execute('SELECT s.id,s.name,v.jpeg FROM specimens s JOIN specimen_views v ON v.specimen_id=s.id').fetchall()
                if not views:
                    raise ValueError('Register a specimen before matching.')
                candidates = {}
                for sid, name, data in views:
                    self._fresh()
                    evidence = geometry(decode(data), current)
                    if evidence and (sid not in candidates or evidence['inliers'] > candidates[sid][1]['inliers']):
                        candidates[sid] = (name, evidence, data)
                ranked = sorted(candidates.items(), key=lambda item: item[1][1]['inliers'], reverse=True)
                if not ranked or (len(ranked) > 1 and ranked[0][1][1]['inliers'] < ranked[1][1][1]['inliers']*1.3):
                    result = dict(title='No reliable visual match', detail='Try another angle or add more reference views. Plain, reflective or heavily obscured objects may not match.')
                else:
                    sid, (name, evidence, reference) = ranked[0]
                    result = dict(title='Visual candidate: '+name, detail=f"{evidence['inliers']} matching details. Compare the reference and current image yourself.", specimenId=sid, inliers=evidence['inliers'])
            elif action == 'baseline':
                jpeg = encode(self._steady_frame())
                name, bid = text(body.get('name')), uuid4().hex
                with nullcontext(transaction) as db:
                    if db.execute('SELECT COUNT(*) FROM baselines').fetchone()[0] >= 40:
                        raise ValueError('This prototype supports 40 scene baselines.')
                    db.execute('INSERT INTO baselines VALUES (?,?,?,?)', (bid, name, stamp(), jpeg))
                result = dict(title='Scene baseline saved', detail='Return to the same viewpoint and lighting to check for changes.', baselineId=bid)
            elif action == 'changes':
                current = self._steady_frame()
                with nullcontext(transaction) as db:
                    row = db.execute('SELECT jpeg FROM baselines WHERE id=?', (body.get('id'),)).fetchone()
                if row is None:
                    raise ValueError('Select a saved baseline first.')
                reference = row[0]
                self._progress('Aligning scene', 'Comparing only the overlapping, aligned area.', .5)
                result, aligned = find_changes(decode(reference), current)
                jpeg = encode(aligned)
            else:
                name, note = text(body.get('name')), body.get('note', '')
                if not isinstance(note, str) or len(note) > 2000:
                    raise ValueError('Notes must contain at most 2000 characters.')
                with nullcontext(transaction) as db:
                    if db.execute('UPDATE specimens SET name=?,note=? WHERE id=?', (name, note, body.get('id'))).rowcount != 1:
                        raise ValueError('Specimen not found.')
                result = dict(title='Specimen updated', detail='Your name and field note have been saved.')
            finished = dict(id=identifier, kind=action, phase='DONE', title=result['title'],
                            detail=result['detail'], progress=1, result=result, updatedAt=time.time())
            finished['detail'] = 'Saved to logbook. ' + finished['detail']
            with self.lock:
                self._check_cancel()
                transaction.execute('INSERT INTO analyses VALUES (?,?,?,?)', (identifier, json.dumps(finished), jpeg, reference))
                transaction.commit()
                self.job = finished
            detected = (action == 'recognize' and result.get('specimenId')) or (action == 'changes' and result.get('boxes'))
            self.feedback(2 if detected else 3)
        except ObservationCancelled:
            transaction.rollback()
            with self.lock:
                self.job = dict(id=identifier, kind=body.get('action', ''), phase='CANCELLED',
                                title='Recording cancelled', detail='Nothing saved. Existing logbook entries are unchanged.', progress=0, updatedAt=time.time())
            self.feedback(0)
        except Exception as error:
            transaction.rollback()
            if isinstance(error, (ValueError, RuntimeError)):
                detail = str(error)
            else:
                logging.exception('Field observation failed')
                detail = 'Recording failed. Check camera, sensor connections and storage, then retry.'
            with self.lock:
                self.job = dict(id=identifier, kind=body.get('action', ''), phase='ERROR',
                                title='Observation needs another try', detail=detail, progress=0, updatedAt=time.time())
            self.feedback(4)
        finally:
            transaction.close()
            with self.lock:
                self.busy = False
