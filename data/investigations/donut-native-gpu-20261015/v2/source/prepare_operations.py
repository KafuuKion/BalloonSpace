from pathlib import Path
from fractions import Fraction as Q
import random,json,struct,hashlib
import operation_model as m
r=Path(__file__).resolve().parents[1];d=r/'prepared/operation-model';assert not d.exists();d.mkdir();cases=[];expected=[]
def add(code,a,b,c=0):
 vals=[m.from_word(x) for x in [a,b,c]];f=[lambda:a+b]
 x,y,z=vals
 t=[x+y,x-y,x*y,x/y if y else Q(0),x*y+z,m.rn32(x*y)+z][code]
 if code==3 and y==0:return
 try:pred=m.rn32(t)
 except ValueError:return
 cases.append(struct.pack('<8I',a,b,c,0,code,0,0,0));expected.append({'code':code,'words':[f'{v:08x}' for v in [a,b,c]],'predictedWord':m.to_word(pred),'zeroNumericOnly':pred==0,'exactTarget':str(t)})
edge=[0,0x80000000,1,0x80000001,0x7fffff,0x800000,0x80800000,0x3f000000,0x3f800000,0xbf800000,0x3f800001,0x33800000,0x34000000]
for code in range(6):
 for a in edge:
  for b in edge:add(code,a,b,0xbf800000 if code in [4,5] else 0)
rng=random.Random(118285)
for code in range(6):
 for _ in range(200):add(code,rng.randrange(0x30000000,0x48000000)|(rng.randrange(2)<<31),rng.randrange(0x30000000,0x48000000)|(rng.randrange(2)<<31),rng.randrange(0x30000000,0x48000000)|(rng.randrange(2)<<31))
b=b''.join(cases);(d/'ops.bin').write_bytes(b);(d/'expected.json').write_text(json.dumps(expected,indent=2)+'\n');job={'version':'current-chart-fixture-metal-barycentric/2','kernel':'operationOracle','count':len(cases),'resultStride':16,'bindings':{'0':'ops.bin'},'files':{'ops.bin':{'bytes':len(b),'sha256':hashlib.sha256(b).hexdigest()}},'preGPUOperationModel':'source/operation_model.py; gradual underflow, RN-even; zero numeric-only'};(d/'job.json').write_text(json.dumps(job,indent=2)+'\n');print(len(cases))
