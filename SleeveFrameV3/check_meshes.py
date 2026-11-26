from pathlib import Path
from collections import defaultdict
import struct

def triangles(p):
 data=p.read_bytes()
 if len(data)>84 and 84+struct.unpack_from('<I',data,80)[0]*50==len(data):
  n=struct.unpack_from('<I',data,80)[0]
  return [tuple(tuple(round(v,5) for v in struct.unpack_from('<3f',data,84+i*50+12+j*12)) for j in range(3)) for i in range(n)]
 vs=[tuple(round(float(v),5) for v in l.split()[1:]) for l in data.decode().splitlines() if l.strip().startswith('vertex ')]
 return [tuple(vs[i:i+3]) for i in range(0,len(vs),3)]

def check(p,expected):
 ts=triangles(p);edges=defaultdict(list)
 for i,t in enumerate(ts):
  assert len(set(t))==3,(p,'degenerate triangle')
  for a,b in zip(t,t[1:]+t[:1]):edges[tuple(sorted((a,b)))].append(i)
 assert all(len(x)==2 for x in edges.values()),(p,'nonmanifold edges')
 parent=list(range(len(ts)))
 def root(i):
  while parent[i]!=i:parent[i]=parent[parent[i]];i=parent[i]
  return i
 for ids in edges.values():parent[root(ids[0])]=root(ids[1])
 groups=defaultdict(list)
 for i,t in enumerate(ts):groups[root(i)].extend(t)
 # Closed internal nut-pocket shells can be counted separately; these designs have through holes.
 assert len(groups)==expected,(p,len(groups),expected)
 bounds=[]
 for vs in groups.values():
  lo=[min(v[k] for v in vs) for k in range(3)];hi=[max(v[k] for v in vs) for k in range(3)]
  assert abs(lo[2])<.001,(p,'component not on bed',lo)
  bounds.append([round(hi[k]-lo[k],2) for k in range(3)])
 vs=[v for t in ts for v in t];size=[max(v[k] for v in vs)-min(v[k] for v in vs) for k in range(3)]
 assert size[0]<=250 and size[1]<=210,(p,'does not fit MK4S bed',size)
 print(p.name,'PASS: watertight; components',len(groups),'part sizes',bounds,'plate bounds',[round(x,2) for x in size])
for name,n in [('plate1.stl',1),('plate2.stl',4),('uno-check.stl',1)]:check(Path(__file__).parent/'stl'/name,n)
