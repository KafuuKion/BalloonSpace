import sys,os; sys.path.insert(0,os.path.dirname(__file__))
from alloc import *
# notes: chain LH - LS1 - LS2 - B1 - B2 - B3 - RS2 - RS1 - RH (capacities = standard-volume shares, sum 1)
names=["LH","LS1","LS2","B1","B2","B3","RS2","RS1","RH"]
cap=[0.30,0.04,0.04,0.08,0.08,0.08,0.04,0.04,0.30]
rn,rs,rb=0.25,0.15,0.08   # kPa: head->stem neck, stem-internal/stem-beam, beam-internal
edges=[(0,1,rn),(1,2,rs),(2,3,rs),(3,4,rb),(4,5,rb),(5,6,rs),(6,7,rs),(7,8,rn)]
notes=Shape(names,cap,edges)
mode=sys.argv[1] if (len(sys.argv)>1 and __name__=="__main__") else ("none" if __name__!="__main__" else "all")
if mode in("all","notesL"): run(notes,{0:1.0},1.0,400,20,"notes: nozzle at left head, inject to V=1 (standard total)")
if mode in("all","notesR"): run(notes,{8:1.0},1.0,400,20,"notes: cursor at right head")
# bunny: tree  EarLt-EarLb-Head-EarRb-EarRt ; Head-Body(nozzle side)
bn=["EarLt","EarLb","Head","EarRb","EarRt","Body"]
bc=[0.035,0.035,0.28,0.035,0.035,0.58]
rt,re,rh=0.50,0.10,0.20   # ear throat (narrow), ear internal, head-body neck
be=[(0,1,re),(1,2,rt),(2,3,rt),(3,4,re),(2,5,rh)]
bunny=Shape(bn,bc,be)
if mode in("all","bunnyE"): run(bunny,{0:1.0},1.0,400,20,"bunny: cursor at left ear tip")
if mode in("all","bunnyN"): run(bunny,{5:1.0},1.0,400,20,"bunny: nozzle at body")

if mode=="notesRgeo": run(notes,{8:1.0},1.0,400,20,"notes: cursor at right head, geometry coupling K=40 kPa, lag 12 segments",kg=40.0)
if mode=="notesRshift": run(notes,{8:0.97,7:0.03},1.0,400,20,"notes: cursor moved slightly toward the right stem (3% share)")
if mode=="notesLgeo": run(notes,{0:1.0},1.0,400,20,"notes: nozzle left, geometry coupling K=40 kPa",kg=40.0)
if mode=="bunnyEgeo": run(bunny,{0:1.0},1.0,400,20,"bunny: cursor at left ear tip, geometry coupling K=40 kPa",kg=40.0)

import alloc
if mode=="bunnyEopen":
    alloc.FOPEN=0.5; run(bunny,{0:1.0},1.0,400,20,"bunny: ear tip, openness saturates only at f=0.5")
if mode=="notesLopen":
    alloc.FOPEN=0.5; run(notes,{0:1.0},1.0,400,20,"notes: nozzle left, openness saturates only at f=0.5")
if mode=="notesLhyst":
    alloc.HYST=True; run(notes,{0:1.0},1.0,400,20,"notes: nozzle left, hysteresis-convexified (load plateau Ppeak, unload plateau Pvalley)")
if mode=="bunnyEhyst":
    alloc.HYST=True; run(bunny,{0:1.0},1.0,400,20,"bunny: ear tip, hysteresis-convexified")

if mode.startswith("final_"):
    alloc.FOPEN=0.5
    which=mode[6:]
    if which=="notesL": run(notes,{0:1.0},1.1,440,20,"FINAL notes nozzle left (clip, max-openness to 0.5)")
    if which=="notesR": run(notes,{8:1.0},1.1,440,20,"FINAL notes cursor right head")
    if which=="bunnyE": run(bunny,{0:1.0},1.1,440,20,"FINAL bunny cursor left ear tip")
    if which=="bunnyN": run(bunny,{5:1.0},1.1,440,20,"FINAL bunny nozzle body")
    if which=="notesRs": run(notes,{8:0.97,7:0.03},1.1,440,20,"FINAL notes cursor shifted 3% toward right stem")
