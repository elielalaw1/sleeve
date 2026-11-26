use <ModulinoRail.scad>
// Sleeve V1 — all dimensions in mm. Flat, support-free parts.
// Select assembly, plate1, plate2, base, uno, hub, modules, camera.
part = "assembly";
case_length = 160;
case_width = 82;
base_length = case_length + 30;
base_width = case_width + 12;
strap_width = 25;
wall = 3.2;
$fn = 32;

module rounded(l,w,h,r=3) {
    linear_extrude(h) hull() for(x=[r,l-r],y=[r,w-r]) translate([x,y]) circle(r=r);
}
module slot(l,w,h=20) { hull() for(x=[w/2,l-w/2]) translate([x,w/2,-1]) cylinder(d=w,h=h); }
module hole(x,y,d=3.6) { translate([x,y,-1]) cylinder(d=d,h=30); }

module base() {
 difference() {
  union() {
   // Open ladder; raised side ribs stiffen it without a solid floor.
   for(y=[0,base_width-10]) translate([0,y,0]) rounded(base_length,10,6);
   for(x=[0,base_length/2-7,base_length-14]) translate([x,0,0]) rounded(14,base_width,3.2);
   // Case support bars; case is mechanically tied through these slots.
   for(x=[22,base_length-34]) translate([x,8,0]) rounded(12,base_width-16,4);
   for(x=[20,base_length-48],y=[-8,base_width-1]) translate([x,y,0]) rounded(32,9,5,2);
  }
  for(x=[22,base_length-46],y=[-5,base_width+1]) translate([x,y,-1]) slot(strap_width+1,3.6);
  for(x=[28,base_length-28],y=[15,base_width-27]) translate([x,y,-1]) rotate([0,0,90]) slot(12,3.6);
  // Visible wire guides and accessory bolts.
  for(x=[48,70,112,134],y=[3,base_width-7]) translate([x,y,-1]) slot(12,4);
  for(y=[base_width/2-15,base_width/2+15]) hole(base_length-7,y);
 }
}

module tray(l,w) {
 difference() {
  union() {
   for(y=[0,w-9]) translate([0,y,0]) rounded(l,9,3.2);
   for(x=[0,l/2-5,l-10]) translate([x,0,0]) rounded(10,w,3.2);
   for(y=[0,w-3.2]) translate([0,y,0]) rounded(l,3.2,7,1.4);
   for(x=[0,l-3.2]) translate([x,0,0]) rounded(3.2,w,7,1.4);
  }
  // Retention ties around the body; open centre and side walls expose ports.
  for(x=[15,l-30],y=[2,w-7]) translate([x,y,-1]) slot(14,4);
  for(x=[3,l-7]) translate([x,w/2-13,-1]) rotate([0,0,90]) slot(strap_width+1,3.6);
 }
}
module uno() {
 // Universal cradle: insulating foam + ties, no assumed board-hole coordinates.
 // 76 x 59 interior; verify board, connectors and solder joints before use.
 difference() {
  tray(84,67);
  // Ports remain clear above the low retention rim; cut the USB-C end fully.
  translate([-1,19,3.2]) cube([6,29,12]);
 }
}
module hub() {
 // 123 x 31 interior for the documented 119 x 27.8 mm hub.
 difference() {
  tray(131,39);
  translate([-1,7,3.2]) cube([6,25,12]);
  translate([126,7,3.2]) cube([6,25,12]);
  for(y=[-1,34]) translate([25,y,3.2]) cube([81,6,12]);
 }
}
module modules() { modulino_rail(); }
module camera() {
 // Docking blade for the camera's EXISTING clip, not a camera-sized clamp.
 // Bolt to distal base using M3 screws at 30 mm spacing.
 difference() {
  union() {
   rounded(18,44,3.2);
   translate([3,2,0]) rounded(3.2,40,17,1.2);
   for(y=[3,37]) translate([6,y,3.2]) rotate([90,0,0]) linear_extrude(3)
     polygon([[0,0],[10,0],[0,10]]);
  }
  for(y=[7,37]) hole(12,y);
 }
}
module plate1() {
 base();
 translate([0,104,0]) modules();
 translate([0,158,0]) hub();
}
module plate2() {
 uno(); translate([98,0,0]) camera();
}
module mock(l,w,h,c) { color(c,0.55) rounded(l,w,h); }
module assembly() {
 color("#393f42") base();
 translate([15,6,7]) mock(case_length,case_width,12,"#737e82");
 // Side pods shown flat beside base; mount on straps around the arm in use.
 translate([12,base_width+12,0]) { color("#393f42") uno(); translate([7,7,10]) mock(69,53,12,"#008f88"); }
 translate([24,-52,0]) { color("#393f42") hub(); translate([6,6,4]) mock(119,27.8,16,"#777777"); }
 translate([0,base_width+91,0]) color("#393f42") modules();
 translate([base_length-19,base_width/2-22,6]) color("#e0a147") camera();
 // Watch envelope only; actual position is set by wearer.
 translate([base_length+12,base_width/2-17,0]) mock(40,34,10.7,"#9eabae");
}
if(part=="assembly") assembly();
else if(part=="plate1") plate1();
else if(part=="plate2") plate2();
else if(part=="base") base();
else if(part=="uno") uno();
else if(part=="hub") hub();
else if(part=="modules") modules();
else if(part=="camera") camera();
