import numpy as np
from lf import P as P0, V as V0
FG=np.linspace(0,1,40001); PG=np.array([P0(f) for f in FG]); VG=np.array([V0(f) for f in FG])
def finv(v): return float(np.interp(v,VG,FG))
def P(f): return float(np.interp(f,FG,PG))

import os
if os.environ.get("CLIP"):
    PC=0.98*float(np.interp(0.5,FG,PG)); FVV=0.23
    PG=np.where((FG<=FVV)&(PG>PC),PC,PG)
