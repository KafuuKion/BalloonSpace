from chk3 import *
import sys
neg_mh=front.mh_for(sh,0)  # =0.9/neg, h-independent in FOLF script
for scale,h in [(1.0,1/240),(0.5,1/240),(0.25,1/240),(1.0,1/480)]:
    front_mh=front.mh_for
    front.mh_for=lambda s,hh,scale=scale: neg_mh*scale/(120*hh)  # so that run() gives mh=neg_mh*scale
    a,o,tg=run(sh,noz,ramp(sh,0.75,5,h=h),h=h,log=10**9)
    front.mh_for=front_mh
    # opening order: record first time each region > 0.2
    print("mh scale",scale,"h=1/%d"%round(1/h),"final",fillnorm(sh,a))
