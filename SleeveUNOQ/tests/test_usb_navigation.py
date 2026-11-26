import sys,math,tempfile,time,unittest
from pathlib import Path
import numpy as np
import cv2
sys.path.insert(0,str(Path(__file__).parents[1]/'python'))
from usb_navigation import VisualMap,TrackingLost,USBNavigation,camera_matrix,direction_to_base


def scene(center=(0,0,0),yaw=0,wide=False,flat=False):
    h,w=480,640;k=camera_matrix(w,h)
    r,_=cv2.Rodrigues(np.array([0.,yaw,0.]));t=-r@np.array(center,dtype=float)
    image=np.full((h,w,3),180,np.uint8)
    rng=np.random.default_rng(123)
    objects=[]
    for row in range(7):
        for col in range(41 if wide else 11):
            x=(col-(20 if wide else 5))*.28;y=(row-3)*.22;z=float(rng.uniform(1.8,2.4))
            if flat:z=2.1
            texture=(rng.integers(0,2,(8,8),dtype=np.uint8)*220+15)
            texture=cv2.resize(texture,(64,64),interpolation=cv2.INTER_NEAREST)
            objects.append((z,x,y,texture))
    for z,x,y,texture in sorted(objects,reverse=True,key=lambda v:v[0]):
        half=.085
        obj=np.array([[x-half,y-half,z],[x+half,y-half,z],[x+half,y+half,z],[x-half,y+half,z]],float)
        points,_=cv2.projectPoints(obj,cv2.Rodrigues(r)[0],t,k,None);points=points.reshape(4,2)
        if not np.isfinite(points).all():continue
        left,top=np.floor(points.min(axis=0)).astype(int);right,bottom=np.ceil(points.max(axis=0)).astype(int)
        if left<0 or top<0 or right>=w or bottom>=h:continue
        hom=cv2.getPerspectiveTransform(np.float32([[0,0],[63,0],[63,63],[0,63]]),(points-[left,top]).astype(np.float32))
        patch=cv2.warpPerspective(texture,hom,(right-left+1,bottom-top+1),borderValue=180)
        mask=cv2.warpPerspective(np.full((64,64),255,np.uint8),hom,(right-left+1,bottom-top+1))>200
        region=image[top:bottom+1,left:right+1];region[mask]=np.repeat(patch[:,:,None],3,axis=2)[mask]
    return image


class USBNavigationTests(unittest.TestCase):
    def test_camera_map_bootstrap_translation_and_return_to_base(self):
        tracker=VisualMap();tracker.set_reference(scene(),2.1)
        result=tracker.track(scene((.2,0,0)),now=1)
        self.assertGreater(result['mapPoints'],25)
        result=tracker.track(scene((.35,.08,0)),now=1.5)
        self.assertAlmostEqual(result['distance'],math.hypot(.35,.08),delta=.15)
        self.assertLess(result['angle'],-30)
        result=tracker.track(scene(),now=2)
        self.assertLess(result['distance'],.12)

    def test_blank_and_pure_rotation_cannot_invent_translation(self):
        tracker=VisualMap();tracker.set_reference(scene(),2.1)
        with self.assertRaises(TrackingLost):tracker.track(np.full((480,640,3),180,np.uint8))
        with self.assertRaises(TrackingLost):tracker.track(scene(yaw=.08))

    def test_map_expands_and_recovers_after_occlusion(self):
        tracker=VisualMap();tracker.set_reference(scene(),2.1)
        tracker.track(scene((.2,0,0)),now=1)
        initial=len(tracker.points)
        for i,x in enumerate([.3,.4,.5,.6]):tracker.track(scene((x,0,0)),now=1.4+i*.4)
        self.assertGreater(len(tracker.points),initial)
        with self.assertRaises(TrackingLost):tracker.track(np.zeros((480,640,3),np.uint8),now=3)
        result=tracker.track(scene((.5,0,0)),now=5)
        self.assertAlmostEqual(result['distance'],.5,delta=.2)

    def test_can_leave_the_original_view_and_return_using_extended_map(self):
        tracker=VisualMap();tracker.set_reference(scene(wide=True),2.1)
        tracker.track(scene((.2,0,0),wide=True),now=1)
        for i,x in enumerate(np.arange(.35,3.36,.15)):
            result=tracker.track(scene((float(x),0,0),wide=True),now=1.4+i*.4)
        kp,des=tracker.features(scene((3.35,0,0),wide=True))
        self.assertLess(len(tracker.matches(tracker.reference[1],des)),20)
        self.assertGreater(result['inliers'],18)
        self.assertAlmostEqual(result['distance'],3.35,delta=.7)

    def test_flat_table_reference_and_camera_axis_distance(self):
        tracker=VisualMap();tracker.set_reference(scene(flat=True),2.1)
        tracker.track(scene((.2,0,0),flat=True),now=1)
        result=tracker.track(scene((.5,0,0),flat=True),now=1.5)
        self.assertAlmostEqual(result['distance'],.5,delta=.15)
        distance,angle,projection,_=direction_to_base(np.eye(3),np.array([0.,0.,-.7]))
        self.assertAlmostEqual(distance,.7)
        self.assertEqual(projection,0)
        result=tracker.result(np.eye(3),np.array([0.,0.,-.7]),30)
        self.assertFalse(result['directionValid'])
        self.assertGreater(result['distance'],.25)

    def test_settings_validation_and_stale_results(self):
        for value in [float('nan'),0,.1,9,True]:
            with self.assertRaises(ValueError):USBNavigation.validate(dict(rotation=0,mirror=False,height=value))
        with tempfile.TemporaryDirectory() as folder:
            commands=[]
            nav=USBNavigation(folder,lambda:None,lambda:False,commands.append)
            try:
                nav.action(dict(action='configure',rotation=2,mirror=False,height=1.5))
                nav.action(dict(action='start'))
                time.sleep(.3)
                self.assertEqual(nav.summary()['state'],1)
                self.assertIsNone(nav.summary()['distance'])
                nav.action(dict(action='stop'))
                self.assertEqual(commands[-1],bytes([7,0,0,0]))
                self.assertFalse(nav.owns_matrix)
            finally:nav.close()

if __name__=='__main__':unittest.main()
