from front import *
def notes():
    names=["LH","LS1","LS2","BL","BR","RS2","RS1","RH"]
    A=[63,10,10,12,12,10,10,63]; w=[8,1.6,1.6,2.5,2.5,1.6,1.6,8]
    c=[(0,0),(3.5,5),(3.5,11),(6,15),(11,15),(13.5,11),(13.5,5),(10,0)]
    e=[(0,1,1.6),(1,2,1.6),(2,3,1.6),(3,4,2.5),(4,5,1.6),(5,6,1.6),(6,7,1.6)]
    return Shape(names,A,w,c,e)
def bunny():
    names=["BODY","HEAD","EAR_L","EAR_R"]
    A=[200,90,22,22]; w=[14,10,3.2,3.2]
    c=[(0,0),(0,11),(-3,20),(3,20)]
    e=[(0,1,7.0),(1,2,2.0),(1,3,2.0)]
    return Shape(names,A,w,c,e)
def ramp(sh, A1_over_std, secs, h=1/240, mode='in', A0=None):
    A0 = sh.Adef.sum() if A0 is None else A0
    n=int(secs/h); A1=A1_over_std*sh.A.sum()
    return [(A0+(A1-A0)*(i+1)/n, mode) for i in range(n)]
