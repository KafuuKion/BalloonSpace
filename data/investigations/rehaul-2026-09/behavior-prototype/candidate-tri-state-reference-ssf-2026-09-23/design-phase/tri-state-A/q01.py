import numpy as np, json
from annulus import analytic, discrete, smax, kappa
R0=1.0; a0=np.sqrt(0.1/1.1)
print(json.dumps({'Q0=0.1 (a^2/(R^2-a^2))':{'analytic':analytic(R0,a0,smax,kappa),'discrete':discrete(R0,a0,smax,kappa),
 'poisson_close_s':(1.1*np.log(1.1)-0.1*np.log(0.1)),'poisson_net_at_close':float(np.exp(1.1*np.log(1.1)-0.1*np.log(0.1)))}},indent=1,default=float))
