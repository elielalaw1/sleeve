// SLEEVE V3 — COMPLETE, SINGLE-FILE MODEL (mm)
// X = across forearm; Y = elbow -> wrist. Phone's 160 mm edge runs along X.
// part: assembly, plate1, plate2, base, modules, uno, hub, camera, uno_check
// Transparent blocks are illustrative hardware envelopes, NEVER print geometry.
part="assembly";
show_hardware=true;
show_arm=true;
case_length=160; case_width=82; // estimated case OUTSIDE dimensions
board_gap=6; row_gap=12; // unverified plug/cable allowances; test actual cables
base_w=174; base_l=188; base_h=3.2;
module_w=3*41+2*board_gap+12;
module_l=2*25.36+row_gap+12;
module_x=(base_w-module_w)/2; module_y=6;
phone_x=(base_w-case_length)/2; phone_y=90;
watch_clearance_w=44; watch_notch_depth=20; watch_y=175;
$fn=28;

// Arduino UNO Q top-view coordinates, origin at bottom-left of PCB.
// 68.58 x 53.34; mounting holes 4 x R1.6.
// Official ABX00162 datasheet, Mechanical Information, p35 (19 Nov 2026).
// https://docs.arduino.cc/resources/datasheets/ABX00162-datasheet.pdf
uno_holes=[[13.97,2.54],[15.24,50.80],[66.04,7.62],[66.04,35.56]];
// All five Modulinos: PCB 41 x 25.36 x 1.6, hole grid 32 x 16, holes 3.2.
// ABX00110, ABX00108, ABX00101, ABX00111 p9; ABX00103 p18.
function mp(i)=i<3?[6+i*(41+board_gap),6]:[6+(5-i)*(41+board_gap),6+25.36+row_gap];
function mounts()=[[3,module_l/2],[module_w-3,module_l/2],[module_w/2,3],[module_w/2,module_l-3]];
module rr(l,w,h,r=2){linear_extrude(h)hull()for(x=[r,l-r],y=[r,w-r])translate([x,y])circle(r=r);}
module bore(x,y,d=3.4,h=40){translate([x,y,-1])cylinder(d=d,h=h);}
module slot(l,w,h=40){hull()for(x=[w/2,l-w/2])translate([x,w/2,-1])cylinder(d=w,h=h);}
module nut(x,y,z=0){translate([x,y,z-.1])cylinder(d=7,h=2.5,$fn=6);}
module bar(a,b,w=8,h=3.2){hull(){translate([a[0],a[1],0])cylinder(d=w,h=h);translate([b[0],b[1],0])cylinder(d=w,h=h);}}

module base(){
 difference(){
  union(){
   // Two forearm rails; crossbars carry the transverse phone and module panel.
   for(x=[12,base_w-22])translate([x,0,0])rr(10,base_l,5);
   for(y=[6,38,72,90,160,178])translate([0,y,0])rr(base_w,10,base_h);
   for(x=[0,base_w-8],y=[20,142])translate([x-9,y,0])rr(26,34,5);
   // Bosses for four module-panel screws.
   for(p=mounts())translate([module_x+p[0],module_y+p[1],0])cylinder(d=10,h=base_h);
  }
  for(p=mounts()){bore(module_x+p[0],module_y+p[1]);}
  // Two 25 mm straps, running across/around the forearm, through side ears.
  for(x=[-2,base_w-4],y=[24,146])translate([x,y,0])rotate([0,0,90])slot(26,3.6);
  // Case attachment ties: two support bars, all four slots are INSIDE frame.
  for(x=[34,128],y=[93,163])translate([x,y,0])slot(13,3.6);
  // Visible cable routing on the longitudinal rails.
  for(x=[15,base_w-19],y=[109,130])translate([x,y,0])rotate([0,0,90])slot(13,3.6);
  // Camera dock: 30 mm centre spacing across X, at distal end.
  for(x=[7,37])bore(x,183);
  // Open wrist notch: 44 mm wide, 20 mm deep. Watch retains its own band.
  translate([(base_w-watch_clearance_w)/2,base_l-watch_notch_depth,-1])
   cube([watch_clearance_w,watch_notch_depth+2,30]);
 }
}

module modules(){
 difference(){
  union(){
   // Continuous outer rails and a middle cable/structural rail.
   for(y=[0,module_l-6,module_l/2-3])translate([0,y,0])rr(module_w,6,base_h);
   for(x=[0,module_w-6])translate([x,0,0])rr(6,module_l,base_h);
   for(i=[0:4])let(p=mp(i)){
    for(x=[4.5,36.5])translate([p[0]+x-4,p[1],0])rr(8,25.36,base_h);
    for(x=[4.5,36.5],y=[4.68,20.68])translate([p[0]+x,p[1]+y,0])cylinder(d=7,h=base_h+5);
   }
   // Connect every mounting station to the adjacent outer/middle rail.
   for(i=[0:4])let(p=mp(i))for(x=[4.5,36.5])
    bar([p[0]+x,p[1]+4.68],[p[0]+x,i<3?3:module_l-3],8,base_h);
   for(p=mounts())translate([p[0],p[1],0])cylinder(d=9,h=base_h);
  }
  for(i=[0:4])let(p=mp(i))for(x=[4.5,36.5],y=[4.68,20.68]){
   bore(p[0]+x,p[1]+y);
  }
  for(p=mounts())bore(p[0],p[1]);
  for(x=[15,62,109],y=[1.4,module_l-4.6])translate([x,y,0])slot(16,3.2);
  // Alternate cable ties around the accessible middle lane.
  for(x=[22,69,116])translate([x,module_l/2-1.6,0])slot(12,3.2);
 }
}

module uno(){
 // 6 mm border; 6 mm clearance ABOVE base. All 4 mounting points are drilled.
 off=6; w=80.58; l=65.34;
 difference(){
  union(){
   for(y=[0,l-7])translate([0,y,0])rr(w,7,base_h);
   for(x=[0,w-7])translate([x,0,0])rr(7,l,base_h);
   // Each pillar is connected to frame via a 9 mm structural web.
   for(p=uno_holes){
    q=[p[0]+off,p[1]+off];
    bar(q,[q[0],q[1]<l/2?3.5:l-3.5],9,base_h);
    translate([q[0],q[1],0])cylinder(d=8,h=base_h+6);
   }
   // Cable-tie/strap ears outside PCB envelope, clear of board connectors.
   for(y=[18,43])translate([-12,y,0])rr(18,12,base_h);
   for(y=[18,43])translate([w-6,y,0])rr(18,12,base_h);
  }
  for(p=uno_holes){bore(p[0]+off,p[1]+off);}
  for(x=[-6,w+6],y=[20,45])translate([x,y,0])rotate([0,0,90])slot(8,3.2);
 }
}

module hub(){
 difference(){
  union(){
   for(y=[0,31])translate([0,y,0])rr(131,8,base_h);
   for(x=[0,61,123])translate([x,0,0])rr(8,39,base_h);
   // End stops with cable cutouts; hub remains retained with two ties.
   for(x=[0,127])translate([x,0,0])rr(4,39,7,1.5);
  }
  for(x=[15,100],y=[2,33])translate([x,y,0])slot(14,3.2);
  for(x=[-1,126])translate([x,8,base_h])cube([7,23,12]);
 }
}
module camera(){
 // Existing webcam clip grips upright blade; not a dimensioned camera clamp.
 difference(){
  union(){
   rr(44,18,base_h);
   translate([2,2,0])rr(40,3.2,17,1.2);
   for(x=[3,37])translate([x,5.2,base_h])rotate([90,0,90])linear_extrude(3)
    polygon([[0,0],[10,0],[0,10]]);
  }
  for(x=[7,37])bore(x,12);
 }
}
module uno_check(){
 // A light drilling template to check the exact UNO Q hole pattern first.
 difference(){
  union(){
   for(i=[0:3])bar(uno_holes[i],uno_holes[(i+1)%4],7,1.6);
   for(p=uno_holes)translate([p[0],p[1],0])cylinder(d=8,h=1.6);
  }
  for(p=uno_holes)bore(p[0],p[1]);
 }
}
module board_preview(i){
 p=mp(i); names=["BUTTONS","BUZZER","MOVEMENT","LIGHT","THERMO"];
 translate([p[0],p[1],base_h+5]){
  color("#008b85",.7)rr(41,25.36,1.6,4.5);
  // Lower two rotate IN PLANE, never upside down; preserves a snake chain.
  translate([20.5,12.68,1.6])rotate([0,0,i<3?0:180]){
   color("white")linear_extrude(.15)text(names[i],size=2.8,halign="center",valign="center");
   color("#eeeeee")for(x=[-20.5,15.5])translate([x,-3,0])cube([5,6,3]);
  }
 }
}
module arrow_label(s,x,y,angle=0){
 color("#e6a348")translate([x,y,0])rotate([0,0,angle]){
  linear_extrude(.6)text(s,size=5,halign="center");
  translate([0,-4,0])linear_extrude(.6)polygon([[-3,0],[3,0],[0,-7]]);
 }
}
module assembly(){
 color("#424a4f")base();
 translate([module_x,module_y,base_h]){
  color("#424a4f")modules();
  if(show_hardware)for(i=[0:4])board_preview(i);
 }
 // Phone long edge across arm, short edge along arm.
 if(show_hardware){
  color("#7c8b94",.55)translate([phone_x,phone_y,6])rr(case_length,case_width,12,8);
  color("#202a30",.7)translate([phone_x+4,phone_y+4,18])rr(case_length-8,case_width-8,.5,6);
 }
 translate([0,171,5])color("#e6a348")camera();
 // Side pods shown OUTSIDE base. Straps secure these around sides of arm.
 translate([base_w+15,67,0]){
  color("#424a4f")uno();
  if(show_hardware){
   color("#008b85",.6)translate([6,6,base_h+6])rr(68.58,53.34,1.6);
   for(p=uno_holes)color("silver")translate([p[0]+6,p[1]+6,base_h+8])cylinder(d=3,h=3);
   color("#339cff")translate([39,19,base_h+8])cube([18,12,1]);
  }
 }
 translate([-54,42,0])rotate([0,0,90]){
  color("#424a4f")hub();
  if(show_hardware)color("#9eaaae",.5)translate([6,5,base_h])rr(119,27.8,16);
 }
 if(show_arm){
  // Illustration only; not a measured arm or printed component.
  color("#ba9c86",.18)translate([base_w/2,0,-34])rotate([-90,0,0])cylinder(d=68,h=240,$fn=48);
  arrow_label("MOT ARMBAGE",base_w/2,-15);
  arrow_label("MOT HANDLED",base_w/2,221,180);
 }
 if(show_hardware)color("#88969d",.6)translate([base_w/2-17,watch_y,-1])rr(34,40,10.7,7);
}
module plate1(){base();}
module plate2(){
 modules();
 translate([10,86,0])uno();
 translate([110,86,0])hub();
 translate([110,135,0])camera();
}
assert(case_length<=base_w-6,"Case too wide: enlarge base_w and recheck plates.");
assert(module_w<=base_w-10,"Module gap too large for base.");
assert(module_y+module_l+5<phone_y,"Modules overlap phone region.");
if(part=="assembly")assembly();
else if(part=="plate1")plate1();
else if(part=="plate2")plate2();
else if(part=="base")base();
else if(part=="modules")modules();
else if(part=="uno")uno();
else if(part=="hub")hub();
else if(part=="camera")camera();
else if(part=="uno_check")uno_check();
echo(phone_cross_arm_mm=case_length,module_group_mm=[module_w,module_l],uno_hole_centres=uno_holes);
