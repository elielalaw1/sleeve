SLEEVE V2 — MEASURED MODULINO ROW

Printer reference: Original Prusa MK4S, 0.6 mm nozzle, PLA.
Profile: 0.32 mm STRUCTURAL, 3 perimeters, 15% gyroid, no supports.
Confirm the actual nozzle and material before using any G-code.

Open SleeveFrame.scad in OpenSCAD. Default view is an EXPLODED LAYOUT,
not the final width on the arm. Grey/teal transparent blocks are component
envelopes and are excluded from the print plates. They are not detailed
component CAD models. Camera body, cables and Modulinos are not modelled.
Choose part="plate1" or "plate2" to see the print layouts.

ASSUMPTIONS
Phone case: 160 x 82 mm (rounded estimate from user; not measured).
Main frame: 190 x 94 mm, plus external strap ears.
Universal UNO cradle: 84 x 67 mm outside. This is NOT a hole-matched PCB mount.
Hub: documented body 119 x 27.8 x 16 mm. Cable/plug space must be checked.
The V2 module rail uses official 41 x 25.36 mm PCB envelopes and 32 x 16 mm
mounting-hole centres for ALL FIVE modules. PCB hole diameter is 3.2 mm;
printed M3 clearance is 3.4 mm. Rail is 241 x 49.36 x 7.8 mm.
All boards face up with their 25.36 mm short edges adjacent. Gap is 6 mm.
The gap is a design allowance, NOT a verified connector/plug dimension.
Side slots allow exposed cable loops. Cable drawing is illustrative.
Default order is an example: all stations are identical, retain your actual
chain order. Never flip alternate PCBs upside down.

Open ModulinoRail.scad for the standalone holder. mode=preview shows PCB
envelopes; mode=print exports only the rail; mode=coupon exports one station.
Print the 53 x 49.36 mm coupon first and check four holes, underside clearance
and the actual Qwiic plugs. If you increase board_gap, recheck printer bed fit.
Use M3 bolts/nuts and insulating washers; check bolt length against the arm.
Two diagonally opposed screws per PCB can be used initially; four for each
board are available. Do not overtighten the PCB.
Wristwatch stays on its own strap; position it after fitting the frame.
Powerbank is assumed in a pocket; there is no powerbank mount in V1.

ASSEMBLY
1. Thread two 25 mm hook-and-loop straps through the main frame's ears.
   Put soft padding between the frame and the arm; adjust the straps.
2. Fix the OLD CASE to the two support bars using ties through its back and
   the print slots. Remove the phone before drilling the case. Use adhesive
   only as a supplement. Insert the phone after securing and checking the case.
3. Mount UNO Q in the open cradle using insulating corner spacers and ties.
   Keep solder joints from rubbing, leave the cooling area open, and keep
   the LED matrix outward. Check tie positions against the actual PCB.
4. Fit the hub in its tray with ties. Both ends and the middle port regions
   are open. Check plugged-in cables before tightening.
5. Attach side trays to the SAME straps around the sides of the arm. They
   do not bolt edge-to-edge into a wide, flat panel. Straps attach
   the module strip along a suitable position; M3 screws fasten each module. Movement must be rigid;
   Light needs exposure, Thermo airflow, Buttons access, Buzzer an opening.
6. Bolt the small camera docking blade to the distal frame with two M3
   screws/nuts (30 mm spacing). Use the camera's existing clip on the blade.
   Add a retention tie and cable strain relief. Clip fit is not yet tested.
   This blade mounts to the FRAME rather than gluing camera weight to the case.
7. Route exposed cables through rounded slots, leaving slack at the wrist.
   Use tie anchors for strain relief, not the electrical connectors.

HARDWARE
Two 25 mm hook-and-loop straps long enough to encircle the arm and side pods.
Small cable ties, insulating spacers/pads, soft arm padding.
Two M3 bolts with nuts for camera dock (length depends on washers used).

FIT CHECK BEFORE WEARING
This is a first prototype, not a physically validated mount. Check the case,
board clearances, all connectors, camera clip and strap paths on the table.
Adjust the SCAD parameters before committing if the case is larger.
Print plate2 first to check the UNO cradle and camera docking blade.

Sources:
https://docs.arduino.cc/resources/datasheets/TPX00241-datasheet.pdf
https://store.arduino.cc/products/usb-camera
https://www.apple.com/iphone-17/specs/
https://support.apple.com/en-us/111853
Printer context: earlier keychain chats, MK4S / 0.6 / PLA.

VERIFIED MODULINO SOURCES (all five mechanical drawings visually checked)
Buttons: https://docs.arduino.cc/resources/datasheets/ABX00110-datasheet.pdf
Buzzer: https://docs.arduino.cc/resources/datasheets/ABX00108-datasheet.pdf
Movement: https://docs.arduino.cc/resources/datasheets/ABX00101-datasheet.pdf
Light: https://docs.arduino.cc/resources/datasheets/ABX00111-datasheet.pdf
Thermo: https://docs.arduino.cc/resources/datasheets/ABX00103-datasheet.pdf

SLICER ESTIMATE V2 — MK4S 0.6 PLA 0.32 STRUCTURAL
Standalone Modulino rail: 45 min 53 s, 21.82 g.
One-station fit coupon: 12 min 22 s, 5.22 g.
Whole sleeve plate1 (INCLUDES rail): 2 h 14 min 04 s, 76.82 g.
Whole sleeve plate2: 34 min 31 s, 19.04 g.
WHOLE SLEEVE TOTAL: 2 h 48 min 35 s, 95.86 g. Do not add standalone rail again.
Fit testing and assembly are additional. Earlier V1 package remains unchanged.
