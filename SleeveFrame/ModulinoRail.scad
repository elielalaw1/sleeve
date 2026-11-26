// Modulino rail V2. All five boards face UP with SHORT EDGES adjacent.
// Official Arduino mechanical drawings, checked 2026-11-24:
// Buttons ABX00110, Buzzer ABX00108, Movement ABX00101,
// Light ABX00111, Thermo ABX00103.
// PCB: 41 x 25.36 x 1.6 mm; hole grid 32 x 16 mm; holes 3.2 mm.
// https://docs.arduino.cc/resources/datasheets/ABX00110-datasheet.pdf
// https://docs.arduino.cc/resources/datasheets/ABX00108-datasheet.pdf
// https://docs.arduino.cc/resources/datasheets/ABX00101-datasheet.pdf
// https://docs.arduino.cc/resources/datasheets/ABX00111-datasheet.pdf
// https://docs.arduino.cc/resources/datasheets/ABX00103-datasheet.pdf
// mode: preview (PCBs/cable concept), print (full rail), coupon (one station).
mode = "preview";
board_gap = 6; // Design allowance, NOT a verified plug/bend dimension.
board_names = ["BUTTONS", "BUZZER", "MOVEMENT", "LIGHT", "THERMO"];
$fn=32;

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
if(mode=="preview") modulino_rail(gap=board_gap,preview=true,names=board_names);
else if(mode=="print") modulino_rail(gap=board_gap,names=board_names);
else if(mode=="coupon") modulino_rail(count=1,gap=board_gap,names=board_names);
