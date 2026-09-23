from ccd import *
I=load('treble'); nb=I['nb']; P=np.load('/var/folders/61/xkzbh2bd0v7_m0vjv_cr0q940000gr/T/tri-state-A/path_treble.npz')['path']
N,M=P[16][:nb],P[-1][:nb].copy(); E=edges(I['loops'])
h=I['loops'][1]['start']; c=M[:96].mean(0); M[h]=c+3.0*(M[h]-c)
print('red: hole vertex pushed outside, contacts',len(ccd(N,M,E)))
