SLEEVE V3 — TRANSVERSE PHONE / COMPACT 3+2 MODULINOS / UNO Q SCREWS

Open Sleeve-V3-Allt-i-en.scad: single file, no dependencies.
X is across the arm; Y runs from elbow to wrist. The phone's long 160 mm
edge is ACROSS X. The phone occupies only 82 mm along the arm (case estimate).
The assembly includes a translucent arm envelope to make this unambiguous.
The watch remains on its own band in a 44 mm wide x 20 mm deep open
U-notch at the wrist. The notch is clearance, not a retaining clip.
The 34 mm watch body has 5 mm nominal side clearance; check the actual
crown and band positions. Camera dock is offset to the left to avoid it.
UNO Q and hub side trays are shown exploded beside the main frame; attach
these to the side of the arm with ties around the main hook-and-loop straps.
The default exploded assembly is NOT a print plate.

COMPACT MODULINOS
147 x 74.72 mm, 3+2 layout. All five PCB component faces point outward/up.
Chain path: upper row left -> middle -> right; lower row right -> middle.
Lower two boards rotate 180 degrees IN PLANE, never upside down.
Default example order: Buttons, Buzzer, Movement, Light, Thermo.
Keep your chain order: all station mounts are identical.
6 mm board spacing, 12 mm between rows are design allowances; actual Qwiic
plugs and cable bends still need a physical fit test. Adjust SCAD parameters
if necessary, then regenerate and reslice. Do not force a cable bend.

VERIFIED BOARD DIMENSIONS
All five Modulinos: 41 x 25.36 mm PCB, nominal 1.6 mm thick,
4 x 3.2 mm holes on 32 x 16 mm centre grid. Printed clearance holes 3.4 mm.
UNO Q: 68.58 x 53.34 mm. From the TOP VIEW with USB-C at left and origin
at lower-left, hole centres are:
(13.97,2.54), (15.24,50.80), (66.04,7.62), (66.04,35.56).
The new UNO mount has FOUR real through holes, M3 through holes and
6 mm of clearance between the base top and the bottom of the PCB.
It is an open screw-mounted frame, not the old universal tie cradle.
Hub body: 119 x 27.8 x 16 mm. Open cradle with two retention ties.
Phone case: estimated 160 x 82 mm; not a measured/snap-fit phone holder.
Camera dock reuses camera's existing clip; grip has not been physically tested.

ASSEMBLY
1. Thread two 25 mm hook-and-loop straps through the main frame's reinforced
   side slots. Add padding on the arm side and clear any bolt tips.
2. Fix the old phone case MECHANICALLY through the four slots in the phone
   support crossbars. Remove the phone before drilling the old case. Ties
   or screws through the CASE are the retention; glue is only supplementary.
3. Attach the Modulino panel to the main frame at its four dedicated holes.
   Both parts have matching coordinates. Use separate M3 nuts beneath the
   base; pad the underside so nuts and screw tips do not contact the arm. Mount the five PCBs on the panel standoffs.
4. Screw UNO Q onto its four pillars with M3 fasteners and small insulating
   washers. Check head clearance next to headers before tightening. All
   four hole positions are visible in SCAD and the STL. Keep the LED matrix out.
5. Attach the UNO side tray and hub to the arm straps using the tie slots.
   The hub needs its own retention ties around the body. Leave ports clear.
6. Bolt the camera dock to the distal crossbar (two holes 30 mm apart).
   Its holes match the base. Secure the camera's existing clip and provide
   a secondary tie plus cable strain relief.
7. Fit the watch on its own band past the distal edge. Powerbank is assumed
   in a pocket; this version does not include a powerbank holder.

HARDWARE
Two broad 25 mm hook-and-loop straps; padding; small cable ties.
M3 nuts and bolts for UNO Q, module PCBs, module-panel/base and camera dock.
Choose lengths for actual stack thickness: approx. 10-12 mm for PCB pillars,
8-10 mm for panel/base/dock, checking for protruding tips and washer thickness.
The four UNO pillars are required; do not substitute a guessed rectangular grid.
No heat-set inserts or captive nut pockets. Use separate M3 nuts and washers
on the underside; cover with padding and check that screw tips are clear.

PRINT
MK4S, 0.6 mm nozzle, PLA, 0.32 STRUCTURAL, 3 walls, 15% gyroid, no supports.
part="plate1": main base only.
part="plate2": module panel, UNO mount, hub cradle, camera dock.
part="uno_check": thin four-hole drilling template, optional first fit check.
Transparent hardware and arm are preview-only and excluded from these plates.
The default STL/3MF filenames are separate from V1/V2; old versions preserved.

Physical fit, cable reach and on-arm comfort have NOT been verified. Geometry,
hole coordinates, plate bounds and slicer estimates are checked digitally.

PRIMARY SOURCES
UNO Q: https://docs.arduino.cc/resources/datasheets/ABX00162-datasheet.pdf
Mechanical Information p35, modified 19 Nov 2026.
Buttons: https://docs.arduino.cc/resources/datasheets/ABX00110-datasheet.pdf
Buzzer: https://docs.arduino.cc/resources/datasheets/ABX00108-datasheet.pdf
Movement: https://docs.arduino.cc/resources/datasheets/ABX00101-datasheet.pdf
Light: https://docs.arduino.cc/resources/datasheets/ABX00111-datasheet.pdf
Thermo: https://docs.arduino.cc/resources/datasheets/ABX00103-datasheet.pdf
Hub: https://docs.arduino.cc/resources/datasheets/TPX00241-datasheet.pdf
