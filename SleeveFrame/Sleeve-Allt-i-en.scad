// COMPLETE SINGLE-FILE SLEEVE V2
// Default: exploded assembly. Select part="plate1" or "plate2" for printing.
// Side trays attach around the arm with straps; preview is laid out flat.
// Component blocks are visual envelopes, excluded from print plates.

// Sleeve V2 — all dimensions in mm. Flat, support-free parts.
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

// Integrated measured Modulino rail — no external dependencies.
module modulino_rail(count=5,gap=6,preview=false,names=["BUTTONS","BUZZER","MOVEMENT","LIGHT","THERMO"]) {
    pcb_l=41; pcb_w=25.36;
    end_margin=6; side_margin=12;
    length=2*end_margin+count*pcb_l+(count-1)*gap;
    width=pcb_w+2*side_margin;
    base_h=2.8; stand_h=5; stand_d=7;
    drill=3.4; // M3 clearance in print; PCB itself has 3.2 mm holes.
    function bx(i)=end_margin+i*(pcb_l+gap);
    module rr(l,w,h,r=2) {
        linear_extrude(h) hull() for(x=[r,l-r],y=[r,w-r]) translate([x,y]) circle(r=r,$fn=24);
    }
    module slot(l,w,h=15) {
        hull() for(x=[w/2,l-w/2]) translate([x,w/2,-1]) cylinder(d=w,h=h,$fn=24);
    }
    module supports(i) {
        for(x=[4.5,36.5],y=[4.68,20.68])
            translate([bx(i)+x,side_margin+y,0]) cylinder(d=stand_d,h=base_h+stand_h);
    }
    module body() {
        difference() {
            union() {
                // Continuous rails are OUTSIDE the boards: free Qwiic access.
                for(y=[0,width-7]) translate([0,y,0]) rr(length,7,base_h);
                for(i=[0:count-1]) {
                    // Two bars and four standoffs under mounting-hole regions.
                    for(x=[4.5,36.5]) translate([bx(i)+x-4,3,0]) rr(8,width-6,base_h);
                    supports(i);
                }
                // End bridges carry hook-and-loop straps.
                for(x=[0,length-5]) translate([x,0,0]) rr(5,width,base_h);
            }
            for(i=[0:count-1]) {
                for(x=[4.5,36.5],y=[4.68,20.68]) {
                    translate([bx(i)+x,side_margin+y,-1]) cylinder(d=drill,h=base_h+stand_h+3);
                    // M3 nut recess from underside (6 mm across flats).
                    translate([bx(i)+x,side_margin+y,-0.1]) cylinder(d=7,h=2.4,$fn=6);
                }
                for(y=[1.8,width-5.2]) translate([bx(i)+12,y,0]) slot(17,3.4);
            }
            // Strap slots at ends, clear of every board and connector.
            for(x=[3.8,length-1.2]) translate([x,11,0]) rotate([0,0,90]) slot(27,2.6);
        }
    }
    module wire(p,q) {
        hull() {translate(p) sphere(d=1.3,$fn=10);translate(q) sphere(d=1.3,$fn=10);}
    }
    color("#41484b") body();
    if(preview) {
        for(i=[0:count-1]) {
            translate([bx(i),side_margin,base_h+stand_h]) {
                color("#008b85",0.8) difference() {
                    rr(pcb_l,pcb_w,1.6,4.5);
                    for(x=[4.5,36.5],y=[4.68,20.68]) translate([x,y,-1]) cylinder(d=3.2,h=4);
                }
                // Only PCB envelopes, connector envelopes and labels.
                // Actual component heights/positions are not modelled.
                color("#eeeeee") for(x=[0,pcb_l-5]) translate([x,pcb_w/2-3,1.6]) cube([5,6,3]);
                color("white") translate([pcb_l/2,pcb_w/2+6,1.7]) linear_extrude(.2)
                    text(names[i],size=2.7,halign="center",valign="center");
            }
        }
        // Cable sketch is illustrative, not a verified plug model or cut length.
        for(i=[0:count-2]) {
            x=bx(i)+pcb_l; nx=bx(i+1);
            y=side_margin+pcb_w/2; out_y=(i%2==0)?width-3:3;
            z=base_h+stand_h+3;
            points=[[x,y,z],[x+1,out_y,z],[nx-1,out_y,z],[nx,y,z]];
            color("#e8a445") for(j=[0:2]) wire(points[j],points[j+1]);
        }
    }
    echo(rail_mm=[length,width,base_h+stand_h]);
}
