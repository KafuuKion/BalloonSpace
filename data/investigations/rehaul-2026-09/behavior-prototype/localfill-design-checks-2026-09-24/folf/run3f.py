import sys
from shapes import *
Pi=float(sys.argv[1]); which=sys.argv[2]; stride=int(sys.argv[3])
if which.startswith('notes'): sh=notes(); noz=(0,(-2,-4))
else: sh=bunny(); noz=(0,(0,-8))
src={'notesL':noz,'notesR':(7,(12,-1)),'bunnyEar':(2,(-3,22)),'bunnyNoz':noz}[which]
sh.fade=True; sh.Dhalf=float(np.median(sh.dist(noz,sh.Adef)))
D=sh.dist(src,sh.Adef)
print(which,"Pi",Pi,"Dhalf",round(sh.Dhalf),"premium at deflated",np.round(Pi*D/(D+sh.Dhalf),4))
rows,a=run(sh,src,ramp(sh,1.10,10),Pi,log_every=24)
show(which,sh,rows,stride=stride)
np.save(f"a_{which}.npy",a)
