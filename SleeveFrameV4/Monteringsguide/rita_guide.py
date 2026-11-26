from pathlib import Path
from collections import defaultdict
import struct,math
import numpy as np
import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt
from matplotlib.collections import PolyCollection
from matplotlib.patches import Circle,Rectangle,FancyBboxPatch

root=Path(__file__).resolve().parents[1];out=Path(__file__).resolve().parent
raw=(root/'stl/ALLT-EN-PLATTA.stl').read_bytes()
if len(raw)>84 and 84+struct.unpack_from('<I',raw,80)[0]*50==len(raw):
 ts=np.array([[struct.unpack_from('<3f',raw,84+i*50+12+j*12) for j in range(3)] for i in range(struct.unpack_from('<I',raw,80)[0])])
else:
 vs=[list(map(float,l.split()[1:])) for l in raw.decode().splitlines() if l.strip().startswith('vertex ')];ts=np.array(vs).reshape(-1,3,3)
parent=list(range(len(ts)));edges={}
def find(i):
 while parent[i]!=i:parent[i]=parent[parent[i]];i=parent[i]
 return i
for i,t in enumerate(ts):
 v=[tuple(np.round(x,5)) for x in t]
 for a,b in zip(v,v[1:]+v[:1]):
  k=tuple(sorted((a,b)))
  if k in edges:parent[find(i)]=find(edges[k])
  else:edges[k]=i
groups=defaultdict(list)
for i,t in enumerate(ts):groups[find(i)].append(t)
placements=[('A1',2,2,188,14,True),('B2',2,192,174,14,False),('F',178,2,104.58,67.34,True),('D2',178,108.58,65,14,False),('E',18,2,150,77.72,False),('A2',18,124.58,188,14,False),('B1',18,140.58,174,14,False),('G',18,81.72,131,39,False),('C2',18,156.58,174,14,False),('C1',18,172.58,174,14,False),('H',194,140.58,44,18,False),('D1',178,188.58,65,14,False)]
colors={'A':'#456c9c','B':'#d99743','C':'#248d87','D':'#9667a5','E':'#65a98a','F':'#527b83','G':'#8b919b','H':'#dc794a'}
local={};world={}
for g in groups.values():
 g=np.array(g);lo=g.min((0,1));p=min(placements,key=lambda p:math.hypot(lo[0]-p[1],lo[1]-p[2]));assert math.hypot(lo[0]-p[1],lo[1]-p[2])<.01
 name,x,y,w,h,rot=p;world[name]=g[:,:,:2];q=g[:,:,:2]-[x,y]
 if rot:q=np.stack((q[:,:,1],h-q[:,:,0]),axis=2)
 local[name]=q
assert len(local)==12
plt.rcParams.update({'font.family':'DejaVu Sans','font.size':11,'text.color':'#26323e','axes.labelcolor':'#26323e','savefig.facecolor':'#f5f3ef'})
bg='#f5f3ef';ink='#26323e'
def mesh(ax,tris,c):
 area=np.abs(np.cross(tris[:,1]-tris[:,0],tris[:,2]-tris[:,0]));polys=tris[area>1e-7]
 ax.add_collection(PolyCollection(polys,facecolors=c,edgecolors='none',antialiased=False))
def part(ax,name,at=(0,0),rot=0):
 a=math.radians(rot);R=np.array([[math.cos(a),-math.sin(a)],[math.sin(a),math.cos(a)]])
 mesh(ax,local[name]@R.T+at,colors[name[0]])
def badge(ax,text,x,y,c):
 ax.text(x,y,text,ha='center',va='center',fontsize=10,fontweight='bold',color='white',bbox=dict(boxstyle='round,pad=.25',fc=c,ec='white',lw=1),zorder=15)
def save(fig,name):
 fig.savefig(out/(name+'.png'),dpi=170,bbox_inches='tight',pad_inches=.25)
 fig.savefig(out/(name+'.svg'),bbox_inches='tight',pad_inches=.25)
 plt.close(fig)

# 1: exact projected geometry of the actual printed STL, no AI redrawing.
fig=plt.figure(figsize=(16,11),facecolor=bg)
ax=fig.add_axes([.035,.105,.65,.78]);ax.set_aspect('equal');ax.set_xlim(-3,252);ax.set_ylim(-3,213);ax.set_facecolor('#fffefd')
ax.add_patch(Rectangle((0,0),250,210,fill=False,ec='#afb5ba',lw=1.4))
for v in range(0,251,10):ax.axvline(v,color='#ebe9e5',lw=.5,zorder=0)
for v in range(0,211,10):ax.axhline(v,color='#ebe9e5',lw=.5,zorder=0)
for name,t in world.items():mesh(ax,t,colors[name[0]])
for name,x,y,w,h,rot in placements:
 if name=='A1':pos=(9,100)
 elif name=='E':pos=(80,40)
 elif name=='F':pos=(212,52)
 elif name=='G':pos=(83,102)
 else:pos=(x+(h if rot else w)/2,y+(w if rot else h)/2)
 badge(ax,name,*pos,colors[name[0]])
ax.set_xticks([]);ax.set_yticks([])
fig.text(.04,.94,'1  Hitta dina 12 printdelar',fontsize=25,fontweight='bold')
fig.text(.04,.905,'V4 · samma geometri och placering som på utskriftsplattan',fontsize=13,color='#5b646c')
legend=[('A1 / A2','Två längsgående skenor','Längd 188 mm. Markera L / R innan du tar loss dem.'),('B1 / B2','Tvärstycken för Modulino-panelen','Ett runt centrumhål. Inga avlånga skalspår.'),('C1 / C2','Tvärstycken under telefonen','Två avlånga spår för att fästa ditt gamla skal.'),('D1 / D2','Vänster / höger handledsvinge','D1 har två extra hål för kamerafästet.'),('E','Panel för fem Modulinos','3 + 2 kort. Fyra distanser per kort.'),('F','Skruvfäste för UNO Q','Fyra distanser med kortets ojämna hålmönster.'),('G','Hållare för USB-C-hubben','Hubben säkras med två buntband.'),('H','Fäste för kamerans befintliga clip','Litet stående blad med två skruvhål.')]
for i,(key,title,desc) in enumerate(legend):
 y=.84-i*.088
 fig.text(.71,y,key,fontsize=12,fontweight='bold',color=colors[key[0]])
 fig.text(.71,y-.024,title,fontsize=11,fontweight='bold')
 # manually wrap short text
 import textwrap
 fig.text(.71,y-.044,'\n'.join(textwrap.wrap(desc,42)),fontsize=9.5,color='#626b72',va='top',linespacing=1.3)
fig.text(.04,.045,'Bilden är en ovanvy av den faktiska STL-filen. Bokstäverna finns i guiden, inte ingraverade i plasten.',fontsize=11)
save(fig,'01-printdelar')

# 2: assembled frame from exactly the same projected meshes, with correct joints.
fig=plt.figure(figsize=(16,11),facecolor=bg)
ax=fig.add_axes([.04,.10,.55,.76]);ax.set_aspect('equal');ax.set_xlim(-25,200);ax.set_ylim(209,-18);ax.axis('off')
part(ax,'A1',(26,0),90);part(ax,'A2',(166,0),90)
for n,y in [('B1',2),('B2',70.72),('C1',88),('C2',158)]:part(ax,n,(0,y));badge(ax,n,70,y+7,colors[n[0]])
part(ax,'D1',(0,174));part(ax,'D2',(109,174));badge(ax,'D1',42,181,colors['D']);badge(ax,'D2',133,181,colors['D'])
badge(ax,'A1',19,113,colors['A']);badge(ax,'A2',159,113,colors['A'])
# Ten intersections, exactly two M3 screw locations per joint.
for y in [2,70.72,88,158,174]:
 for x in [12,152]:
  for dx,dy in [(4,4),(10,10)]:
   ax.add_patch(Circle((x+dx,y+dy),1.45,fc='#fff',ec=ink,lw=.55,zorder=10))
ax.annotate('',xy=(109,196),xytext=(65,196),arrowprops=dict(arrowstyle='<->',color=colors['D'],lw=1.5))
ax.text(87,203,'44 mm öppning för klockan',ha='center',fontsize=10,color=colors['D'])
ax.text(87,-10,'MOT ARMBÅGEN',ha='center',fontsize=12,fontweight='bold')
ax.text(87,213,'MOT HANDEN',ha='center',fontsize=12,fontweight='bold')
# positions table, all starts measured from elbow end
for y,label in [(2,'2'),(70.72,'70,72'),(88,'88'),(158,'158'),(174,'174')]:
 ax.plot([176,184],[y,y],color='#a5abb0',lw=.7);ax.text(187,y+1,label,fontsize=9,color='#666f77')
fig.text(.04,.94,'2  Skruva ihop stommen först',fontsize=25,fontweight='bold')
fig.text(.04,.905,'Ovanvy · färgerna och bokstäverna matchar printdelarna',fontsize=13,color='#5b646c')
fig.text(.63,.83,'Alla B-, C- och D-delar ligger\nOVANPÅ A-skenorna.',fontsize=17,fontweight='bold',linespacing=1.4)
fig.text(.63,.725,'10 korsningar × 2 diagonala skruvar\n= 20 M3-skruvar + muttrar.',fontsize=14,linespacing=1.5)
fig.text(.63,.635,'1. Lägg A1 och A2 parallellt.\n2. Lägg dit B1, B2, C1 och C2.\n3. Sätt D1 till vänster och D2 till höger.\n4. Sätt i alla skruvar löst först.\n5. Rikta stommen och dra åt försiktigt.',fontsize=12,linespacing=1.7,va='top')
# Joint cross-section inset, new schematic not a measured hardware drawing
j=fig.add_axes([.64,.17,.31,.24]);j.set_xlim(0,100);j.set_ylim(-8,16);j.axis('off')
j.add_patch(Rectangle((15,0),50,4.8,fc=colors['A']));j.add_patch(Rectangle((5,4.8),72,3.2,fc=colors['C']))
j.add_patch(Rectangle((36,-4),3,12,fc='#59626a'));j.add_patch(FancyBboxPatch((32.5,8),10,2.3,boxstyle='round,pad=0',fc='#59626a'))
j.add_patch(Rectangle((31.5,-2.6),12,2.4,fc='#59626a'));j.add_patch(Rectangle((5,-7),72,2.3,fc='#c3b6a4'))
j.text(82,6.2,'Tvärstycke\n3,2 mm',fontsize=9,va='center');j.text(82,2.3,'Skena\n4,8 mm',fontsize=9,va='center')
j.text(0,13,'Sidovy av ett skruvförband',fontsize=11,fontweight='bold')
j.annotate('Mutter under',xy=(43,-1.2),xytext=(68,-2),fontsize=9,arrowprops=dict(arrowstyle='->',color=ink))
j.text(5,-9,'Padding mot armen, även över muttrar/skruvtoppar.',fontsize=9)
fig.text(.04,.04,'Siffrorna till höger är tvärstyckenas startlägen i mm från skenans armbågsände. Hålen bestämmer placeringen.',fontsize=10)
save(fig,'02-skruva-stommen')

# 3: accurate placement schematic, side pods exploded rather than pretending to be bolted.
fig=plt.figure(figsize=(16,11),facecolor=bg)
ax=fig.add_axes([.03,.09,.76,.78]);ax.set_aspect('equal');ax.set_xlim(-110,305);ax.set_ylim(230,-20);ax.axis('off')
# two straps behind device, approximate routing, not a printed part
for y in [38,133]:ax.add_patch(FancyBboxPatch((-68,y-9),330,18,boxstyle='round,pad=0,rounding_size=8',fc='#d5cfc5',alpha=.6,zorder=-2))
for n,pos,rot in [('A1',(26,0),90),('A2',(166,0),90),('B1',(0,2),0),('B2',(0,70.72),0),('C1',(0,88),0),('C2',(0,158),0),('D1',(0,174),0),('D2',(109,174),0)]:part(ax,n,pos,rot)
part(ax,'E',(12,4.5));badge(ax,'E',-5,37,colors['E'])
for i,name in enumerate(['Buttons','Buzzer','Movement','Light','Thermo']):
 x=13.5+6+(i if i<3 else 5-i)*47;y=6+(6 if i<3 else 43.36)
 ax.add_patch(FancyBboxPatch((x,y),41,25.36,boxstyle='round,pad=0,rounding_size=4.5',fc='#008b85',ec='white',lw=.7,zorder=5))
 ax.text(x+20.5,y+12.68,name,ha='center',va='center',fontsize=7.3,color='white',zorder=6,rotation=0 if i<3 else 180)
# a local PCB endpoint chain, lower row rotates in its plane
centres=[(40,24),(87,24),(134,24),(134,61),(87,61)]
for a,b in zip(centres,centres[1:]):ax.annotate('',xy=b,xytext=a,arrowprops=dict(arrowstyle='->',color='#eeaf53',lw=1.3),zorder=8)
# phone and case transverse
ax.add_patch(FancyBboxPatch((7,90),160,82,boxstyle='round,pad=0,rounding_size=8',fc='#2c3741',ec='#86929a',lw=2,zorder=9))
ax.text(87,119,'iPHONE · LIGGANDE HUD',ha='center',va='center',fontsize=11,color='#90d7ba',fontweight='bold',zorder=10)
ax.text(87,141,'Gamla skalet fästs i C1 och C2',ha='center',va='center',fontsize=8.5,color='white',zorder=10)
# watch original band and wrist gap
ax.add_patch(Rectangle((76,172),22,54,fc='#777a7d',zorder=1))
ax.add_patch(FancyBboxPatch((70,175),34,40,boxstyle='round,pad=0,rounding_size=7',fc='#333c42',ec='#bac0c3',lw=2,zorder=11))
ax.text(87,196,'WATCH',ha='center',va='center',fontsize=7.5,color='white',zorder=12)
part(ax,'H',(0,171));badge(ax,'H',23,200,colors['H'])
# side mounts use normalized coordinates; show beside arm for clarity
part(ax,'F',(190,92));badge(ax,'F',245,165,colors['F'])
ax.add_patch(Rectangle((208,99),68.58,53.34,fc='#008b85',alpha=.5,zorder=5))
ax.text(242,126,'UNO Q',ha='center',va='center',fontsize=11,color='white',zorder=6)
part(ax,'G',(-58,34),90);badge(ax,'G',-76,178,colors['G'])
ax.text(-78,96,'USB-C-HUBB',ha='center',va='center',fontsize=9,rotation=90,color=ink,zorder=6)
ax.text(87,-11,'ARMBÅGE',ha='center',fontsize=12,fontweight='bold');ax.text(87,231,'HAND',ha='center',fontsize=12,fontweight='bold')
# panel screw markers four matching mounts
for x,y in [(16.5,43.36),(157.5,43.36),(87,9),(87,77.72)]:ax.add_patch(Circle((x,y),2,fc='white',ec=ink,lw=.8,zorder=12))
fig.text(.04,.94,'3  Montera elektronik, kamera och remmar',fontsize=25,fontweight='bold')
fig.text(.04,.905,'Placeringen sedd uppifrån. Sidofästena visas utlagda för att synas.',fontsize=13,color='#5b646c')
notes=[('E · Modulinos','Skruva panelen i fyra fästhål.\nSkruva sedan korten på distanserna.\nBehåll ordningen i din Qwiic-kedja.'),('Telefon','Fäst det tomma gamla skalet först.\nAnvänd spåren i C1/C2 + buntband\neller skruvar. Sätt i telefonen sist.'),('F / G · Armens sidor','UNO Q skruvas i fyra distanser.\nUNO-fäste och hubbhållare fästs\ni remmarna med buntband.'),('H · Kamera','Skruva i D1:s två extra hål.\nKamerans befintliga clip griper\nom det stående bladet.'),('Klocka + komfort','Klockan behåller sitt eget band.\nTvå breda kardborreband håller\nsleeven. Lägg padding underst.')]
for i,(title,body) in enumerate(notes):
 y=.83-i*.145;fig.text(.79,y,title,fontsize=12,fontweight='bold');fig.text(.79,y-.025,body,fontsize=10,va='top',linespacing=1.5)
fig.text(.04,.035,'Kamera, kontakter och kablar behöver provläggas fysiskt. Dra åt lätt runt PCB:er och avlasta kablarna vid kontakterna.',fontsize=10)
save(fig,'03-elektronikens-placering')
print('Created 3 exact STL-based PNG/SVG guides in',out)
