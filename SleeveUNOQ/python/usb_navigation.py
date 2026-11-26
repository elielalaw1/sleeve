"""Local monocular USB-camera map. Approximate scale from reference distance.

No GPS, phone camera, fiducial marker or synthetic movement. The camera must move
with Sleeve and see stationary textured scene details. Tracking loss clears guidance.
"""
import json
import logging
import math
import time
from pathlib import Path
from threading import Lock, Event, Thread


class TrackingLost(ValueError):
    pass


def camera_matrix(width, height):
    import numpy as np
    focal=math.hypot(width,height)/(2*math.tan(math.radians(80)/2))
    return np.array([[focal,0,width/2],[0,focal,height/2],[0,0,1.]],float)


def direction_to_base(rotation, translation):
    import numpy as np
    center=(-rotation.T@translation.reshape(3))
    # Frame axes start at the base camera: XY is the reference viewing plane.
    distance=float(np.linalg.norm(center))
    delta=rotation@(-center)
    visible_projection=math.hypot(float(delta[0]),float(delta[1]))
    angle=math.degrees(math.atan2(float(delta[0]),-float(delta[1])))
    return distance,angle,visible_projection,center


class VisualMap:
    def __init__(self):
        import cv2
        self.orb=cv2.ORB_create(nfeatures=1800,fastThreshold=9,edgeThreshold=19)
        self.reset()

    def reset(self):
        self.reference=None;self.points=None;self.descriptors=None;self.keyframe=None
        self.reference_distance=1.5;self.k=None;self.rvec=None;self.tvec=None
        self.last_success=0;self.base_count=0

    def features(self,frame):
        import cv2
        gray=cv2.cvtColor(frame,cv2.COLOR_BGR2GRAY)
        if float(gray.mean())<28:raise TrackingLost('Add light. The USB camera image is too dark.')
        if cv2.Laplacian(gray,cv2.CV_64F).var()<25:raise TrackingLost('Image blurred. Hold still, let autofocus settle and keep the scene more than 20 cm from the lens.')
        kp,des=self.orb.detectAndCompute(gray,None)
        if des is None or len(kp)<60:raise TrackingLost('Not enough visual details. Aim at a lit, textured stationary scene.')
        return kp,des

    @staticmethod
    def matches(a,b):
        import cv2
        if a is None or b is None or len(b)<2:return []
        matches=[m for pair in cv2.BFMatcher(cv2.NORM_HAMMING).knnMatch(a,b,k=2) if len(pair)==2 for m,n in [pair] if m.distance<.72*n.distance]
        # One current feature must not represent several independent map points.
        unique={}
        for m in sorted(matches,key=lambda x:x.distance):unique.setdefault(m.trainIdx,m)
        return list(unique.values())

    def set_reference(self,frame,distance):
        import numpy as np
        if not math.isfinite(distance) or not .2<=distance<=5:raise ValueError('Reference distance must be 20–500 cm.')
        kp,des=self.features(frame)
        self.reset();self.reference_distance=distance
        self.k=camera_matrix(frame.shape[1],frame.shape[0])
        self.reference=(kp,des,frame.shape[:2]);self.rvec=np.zeros((3,1));self.tvec=np.zeros((3,1))

    def triangulate(self,kp1,des1,kp2,des2,r1,t1,r2,t2):
        import cv2
        import numpy as np
        good=self.matches(des1,des2)
        if len(good)<20:return None
        a=np.float64([kp1[m.queryIdx].pt for m in good]);b=np.float64([kp2[m.trainIdx].pt for m in good])
        p1=self.k@np.column_stack((r1,t1.reshape(3)));p2=self.k@np.column_stack((r2,t2.reshape(3)))
        homogeneous=cv2.triangulatePoints(p1,p2,a.T,b.T)
        with np.errstate(divide='ignore',invalid='ignore'):
            xyz=(homogeneous[:3]/homogeneous[3]).T
        c1=-r1.T@t1.reshape(3);c2=-r2.T@t2.reshape(3)
        rays1=xyz-c1;rays2=xyz-c2
        with np.errstate(divide='ignore',invalid='ignore'):
            cosine=np.sum(rays1*rays2,axis=1)/(np.linalg.norm(rays1,axis=1)*np.linalg.norm(rays2,axis=1))
        parallax=np.degrees(np.arccos(np.clip(cosine,-1,1)))
        z1=(r1@xyz.T+t1.reshape(3,1))[2];z2=(r2@xyz.T+t2.reshape(3,1))[2]
        rv1,_=cv2.Rodrigues(r1);rv2,_=cv2.Rodrigues(r2)
        q1,_=cv2.projectPoints(xyz,rv1,t1,self.k,None);q2,_=cv2.projectPoints(xyz,rv2,t2,self.k,None)
        e1=np.linalg.norm(q1.reshape(-1,2)-a,axis=1);e2=np.linalg.norm(q2.reshape(-1,2)-b,axis=1)
        valid=np.isfinite(xyz).all(axis=1)&(z1>0)&(z2>0)&(parallax>1)&(e1<2)&(e2<2)
        indices=np.where(valid)[0]
        if len(indices)<16:return None
        return xyz[indices],np.array([des2[good[i].trainIdx] for i in indices],np.uint8),a[indices],b[indices]

    def bootstrap(self,frame,kp,des,now):
        import cv2
        import numpy as np
        base_kp,base_des,_=self.reference
        good=self.matches(base_des,des)
        if len(good)<30:raise TrackingLost('Keep the original scene in view and move Sleeve sideways about 20–30 cm.')
        a=np.float64([base_kp[m.queryIdx].pt for m in good]);b=np.float64([kp[m.trainIdx].pt for m in good])
        essential,mask=cv2.findEssentialMat(a,b,self.k,method=cv2.RANSAC,prob=.999,threshold=1)
        if essential is None or essential.shape!=(3,3):raise TrackingLost('Move sideways slowly; rotating in place cannot initialize distance.')
        count,r,t,mask=cv2.recoverPose(essential,a,b,self.k,mask=mask)
        if count<25:raise TrackingLost('Need more parallax. Translate Sleeve slowly while keeping the scene in view.')
        result=self.triangulate(base_kp,base_des,kp,des,np.eye(3),np.zeros((3,1)),r,t)
        if result is None:raise TrackingLost('Move sideways slowly rather than only turning the camera.')
        xyz,descriptors,_,current_points=result
        depths=xyz[:,2]
        median=float(np.median(depths))
        if median<=0 or not math.isfinite(median):raise TrackingLost('Could not establish a stable visual reference.')
        scale=self.reference_distance/median
        xyz*=scale;t*=scale
        self.points=xyz.astype(np.float64);self.descriptors=descriptors
        self.base_count=len(xyz);self.rvec=cv2.Rodrigues(r)[0];self.tvec=t
        self.keyframe=(kp,des,r.copy(),t.copy())
        self.last_success=now
        return self.result(r,t,len(xyz),'Map initialized')

    def result(self,r,t,inliers,phase='Tracking'):
        distance,angle,projection,center=direction_to_base(r,t)
        if not math.isfinite(distance) or distance>25:raise TrackingLost('Visual position is implausible. Stop and set the base again.')
        direction_valid=distance<=.25 or projection>=distance*.35
        return dict(distance=distance,angle=angle,inliers=int(inliers),mapPoints=int(len(self.points)),phase=phase,directionValid=direction_valid,
                    estimated=True,center=center)

    def track(self,frame,now=None):
        import cv2
        import numpy as np
        now=time.monotonic() if now is None else now
        if self.reference is None:raise TrackingLost('Set the base before navigating.')
        if frame.shape[:2]!=self.reference[2]:raise TrackingLost('Camera resolution changed. Set the base again.')
        kp,des=self.features(frame)
        if self.points is None:return self.bootstrap(frame,kp,des,now)
        good=self.matches(self.descriptors,des)
        if len(good)<20:raise TrackingLost('Map not recognized. Move slowly back toward a previously seen area.')
        obj=np.float64([self.points[m.queryIdx] for m in good]);img=np.float64([kp[m.trainIdx].pt for m in good])
        recent=now-self.last_success<1.5
        ok,rv,tv,inliers=cv2.solvePnPRansac(obj,img,self.k,None,self.rvec.copy(),self.tvec.copy(),useExtrinsicGuess=recent,
                                            iterationsCount=150,reprojectionError=3,confidence=.999,flags=cv2.SOLVEPNP_ITERATIVE)
        if not ok or inliers is None or len(inliers)<18 or len(inliers)/len(good)<.45:raise TrackingLost('Visual tracking uncertain. Keep textured stationary details in view.')
        indices=inliers.ravel();selected=img[indices]
        if cv2.contourArea(cv2.convexHull(selected.astype(np.float32)))<frame.shape[0]*frame.shape[1]*.025:
            raise TrackingLost('Tracking details are too clustered. Include more of the room.')
        rv,tv=cv2.solvePnPRefineLM(obj[indices],selected,self.k,None,rv,tv)
        projected,_=cv2.projectPoints(obj[indices],rv,tv,self.k,None)
        error=float(np.median(np.linalg.norm(projected.reshape(-1,2)-selected,axis=1)))
        if not math.isfinite(error) or error>2:raise TrackingLost('Image alignment unstable. Hold Sleeve steadier.')
        r=cv2.Rodrigues(rv)[0];result=self.result(r,tv,len(indices))
        old_r=cv2.Rodrigues(self.rvec)[0];old_center=-old_r.T@self.tvec.reshape(3)
        if recent and np.linalg.norm(result['center']-old_center)>max(.35,(now-self.last_success)*3):
            raise TrackingLost('Visual position jumped. Move slowly back to a known scene or reset the base.')
        self.rvec,self.tvec=rv,tv;self.last_success=now
        if self.keyframe is not None:
            old_kp,old_des,kr,kt=self.keyframe
            kc=-kr.T@kt.reshape(3)
            if np.linalg.norm(result['center']-kc)>.08:
                added=self.triangulate(old_kp,old_des,kp,des,kr,kt,r,tv)
                if added is not None:
                    xyz,new_des,_,_=added
                    # Bound growth; retain initial anchor points for returning to base.
                    cells={tuple(v) for v in np.round(self.points/.04).astype(int)}
                    keep=[]
                    for i,point in enumerate(xyz):
                        cell=tuple(np.round(point/.04).astype(int))
                        if cell not in cells and np.linalg.norm(point)<25:keep.append(i);cells.add(cell)
                        if len(keep)>=250:break
                    if keep:
                        self.points=np.concatenate((self.points,xyz[keep]));self.descriptors=np.concatenate((self.descriptors,new_des[keep]))
                        if len(self.points)>4500:
                            retain=np.r_[np.arange(self.base_count),np.arange(len(self.points)-(4500-self.base_count),len(self.points))]
                            self.points=self.points[retain];self.descriptors=self.descriptors[retain]
                    self.keyframe=(kp,des,r.copy(),tv.copy())
        result.pop('center',None)
        result['mapPoints']=int(len(self.points))
        return result


class USBNavigation:
    def __init__(self,folder,get_frame,ready,publish):
        self.path=Path(folder)/'usb-navigation.json';self.get_frame,self.ready,self.publish=get_frame,ready,publish
        self.lock=Lock();self.stop_event=Event();self.enabled=False;self.rotation=3;self.mirror=True;self.height=1.5
        self.testing_until=0;self.last_frame_at=0;self.streak=0;self.reset_requested=False;self.has_base=False
        self.value=dict(state=0,title='USB camera navigation',detail='Set a base while viewing a textured stationary scene.',distance=None,angle=0,mapPoints=0,inliers=0)
        if self.path.exists():
            try:
                config=json.loads(self.path.read_text());self.validate(config)
                self.rotation=config['rotation'];self.mirror=config['mirror'];self.height=config['height']
            except (ValueError,KeyError,TypeError,OSError):pass
        self.thread=Thread(target=self._loop,name='usb-navigation',daemon=True);self.thread.start()

    @staticmethod
    def validate(body):
        if type(body.get('rotation')) is not int or not 0<=body['rotation']<4:raise ValueError('Invalid LED rotation.')
        if type(body.get('mirror')) is not bool:raise ValueError('Invalid LED mirror setting.')
        height=body.get('height')
        if isinstance(height,bool) or not isinstance(height,(int,float)) or not math.isfinite(height) or not .2<=height<=5:raise ValueError('Reference distance must be 20–500 cm.')

    @property
    def owns_matrix(self):
        with self.lock:return self.enabled or time.monotonic()<self.testing_until

    def action(self,body):
        action=body.get('action')
        with self.lock:
            if action=='start':self.enabled=True;self.streak=0
            elif action=='base':
                self.enabled=True;self.reset_requested=True;self.streak=0;self.has_base=False;self.last_frame_at=0
                self._status(1,'Capturing base','Hold still briefly, then move Sleeve sideways 20–30 cm.')
            elif action=='stop':
                self.enabled=False;self.testing_until=0;self.streak=0;self._status(0,'Navigation stopped','USB camera remains available for scanning.')
            elif action=='test':self.testing_until=time.monotonic()+5
            elif action=='configure':
                self.validate(body)
                if self.height!=body['height']:
                    self.has_base=False;self.reset_requested=False;self.enabled=False
                    self._status(0,'Scale changed','Set the base again with the new reference distance.')
                self.rotation=body['rotation'];self.mirror=body['mirror'];self.height=body['height'];self.streak=0
                temporary=self.path.with_suffix('.tmp');temporary.write_text(json.dumps(dict(rotation=self.rotation,mirror=self.mirror,height=self.height)));temporary.replace(self.path)
            else:raise ValueError('Unknown navigation action.')
        if action in ('stop','configure'):self.publish(bytes([7,0,0,0]))
        return self.summary()

    def _status(self,state,title,detail):
        self.value=dict(state=state,title=title,detail=detail,distance=None,angle=0,mapPoints=0,inliers=0)

    def summary(self):
        with self.lock:
            result=dict(self.value,enabled=self.enabled,rotation=self.rotation,mirror=self.mirror,height=self.height,hasBase=self.has_base,
                        source='usb',estimated=True,updatedAt=time.time(),testing=time.monotonic()<self.testing_until,cameraReady=self.ready())
            if self.enabled and (not self.last_frame_at or time.monotonic()-self.last_frame_at>1.5):
                result.update(state=1,title='Waiting for USB tracking',detail='Keep the USB camera on and Sleeve connected.',distance=None)
            return result

    def _loop(self):
        tracker=None;was_testing=False
        while not self.stop_event.wait(.2):
            with self.lock:
                enabled=self.enabled;testing=time.monotonic()<self.testing_until;rotation=self.rotation;mirror=self.mirror;height=self.height
                reset=self.reset_requested
            if tracker is not None and tracker.reference_distance!=height:tracker=None
            if testing:self.publish(bytes([7,3,0,rotation]));was_testing=True;continue
            if not enabled:
                if was_testing:self.publish(bytes([7,0,0,0]))
                was_testing=False;continue
            was_testing=False
            try:
                if not self.ready():raise TrackingLost('Enable the USB camera and reconnect Sleeve.')
                frame=self.get_frame()
                captured_at=time.monotonic()
                if reset:
                    tracker=VisualMap();tracker.set_reference(frame,height)
                    with self.lock:
                        self.reset_requested=False;self.last_frame_at=time.monotonic()
                        self._status(1,'Move Sleeve sideways','Move the USB camera 20–30 cm while keeping the original scene in view.')
                    self.publish(bytes([7,1,0,rotation]));continue
                if tracker is None:raise TrackingLost('Set the base to begin mapping the scene.')
                result=tracker.track(frame,now=captured_at)
                if time.monotonic()-captured_at>1.5:raise TrackingLost('Position processing is slow. Hold Sleeve still while tracking catches up.')
                with self.lock:
                    if not self.enabled or self.reset_requested or height!=self.height:continue
                    self.has_base=True;self.last_frame_at=captured_at;self.streak+=1
                    state=1 if self.streak<3 or not result['directionValid'] else (2 if result['distance']<=.25 else 3)
                    self.value=dict(state=state,title='Checking visual position' if state==1 else 'Near recorded base' if state==2 else 'USB return to base',
                                    detail=('Approximate camera-map position. Keep the camera moving with Sleeve and view stationary details.' if result['directionValid'] else 'The base is along the camera axis. Tilt Sleeve gently while keeping scene details visible.'),
                                    distance=result['distance'],angle=result['angle'],mapPoints=result['mapPoints'],inliers=result['inliers'])
                    angle=self.value['angle']
                sector=int(math.floor((((-angle if mirror else angle)%360)/45)+.5))%8
                self.publish(bytes([7,state,sector,rotation]))
            except Exception as error:
                with self.lock:
                    if not self.enabled:continue
                    self.streak=0;self.last_frame_at=time.monotonic()
                    detail=str(error) if isinstance(error,(TrackingLost,RuntimeError)) else 'Tracking unavailable. Hold the camera steady and reset the base.'
                    if not isinstance(error,(TrackingLost,RuntimeError)):logging.exception('USB visual navigation failed')
                    self._status(1,'USB guidance paused',detail)
                self.publish(bytes([7,1,0,rotation]))

    def close(self):
        self.stop_event.set();self.thread.join(timeout=3)
