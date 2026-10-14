from pathlib import Path
from fractions import Fraction as Q
import struct,json,time
import numpy as np
r=Path(__file__).resolve().parents[1];p=r/'prepared/current-v1-final';results=[];start=time.monotonic()
for frame in [1,1560,1561,489,495,508,1569,1920]:
 d=p/f'frame-{frame:04d}';verts=list(struct.iter_unpack('<6f6I',(d/'vertices.bin').read_bytes()));out=[]
 for v in json.loads((d/'views.json').read_text()):
  scale=list(map(Q,v['scaleFloat']));offset=list(map(Q,v['offsetClipFloat']));triangles=[];K=9
  for i in range(0,len(verts),3):
   t=[(Q(x[0])*scale[0]+offset[0],Q(x[1])*scale[1]+offset[1]) for x in verts[i:i+3]];triangles.append(t)
   K=max(K,*(q.denominator.bit_length()-1 for xy in t for q in xy))
  unit=1<<K;step=1<<(K-9);mask=np.zeros((512,512),dtype=bool)
  for t in triangles:
   a=[(int(x*unit),int(y*unit)) for x,y in t];orientation=(a[1][0]-a[0][0])*(a[2][1]-a[0][1])-(a[1][1]-a[0][1])*(a[2][0]-a[0][0]);assert orientation!=0
   direction=1 if orientation>0 else -1
   # q_y=(511-2*row)*step; exact closed geometric coverage.
   ylow=max(0,-(-(511*step-max(y for x,y in a))//(2*step)));yhigh=min(511,(511*step-min(y for x,y in a))//(2*step))
   for row in range(ylow,yhigh+1):
    py=(511-2*row)*step;low=0;high=511
    for j in range(3):
     ax,ay=a[j];bx,by=a[(j+1)%3];dx=bx-ax;dy=by-ay
     A=direction*(-dy*2*step);B=direction*(dx*(py-ay)-dy*(-511*step-ax))
     if A>0:low=max(low,-(B//A))
     elif A<0:high=min(high,(-B)//A)
     elif B<0:high=-1
     if low>high:break
    if low<=high:mask[row,low:high+1]=True
  status=np.fromfile(r/f'results/native/frame-{frame:04d}/{v["name"]}-3.rgba32f',dtype='<f4').reshape(512,512,4);actual=status[:,:,0]>0;missing=np.argwhere(mask&~actual);extra=np.argwhere(actual&~mask)
  out.append({'view':v['name'],'idealCovered':int(mask.sum()),'GPUCovered':int(actual.sum()),'idealMissingOnGPU':len(missing),'GPUExtraVsIdeal':len(extra),'missingWitnessYX':missing[:12].tolist(),'extraWitnessYX':extra[:12].tolist(),'exactDyadicCoordinateBits':K,'scope':'exact transformed local-Float geometry at ideal pixel center; transform exact before GPU vertex FMA rounding; closed edges; no epsilon, top-left raster ownership analyzed separately'})
 results.append({'frame':frame,'views':out});print(frame,[(x['view'],x['idealMissingOnGPU'],x['GPUExtraVsIdeal']) for x in out],flush=True)
(r/'prepared/ideal-coverage.json').write_text(json.dumps({'schema':'current-ideal-center-coverage/1','frames':results,'seconds':time.monotonic()-start,'acceptance':'measured discrepancies retained; no automatic acceptance tolerance'},indent=2)+'\n')
