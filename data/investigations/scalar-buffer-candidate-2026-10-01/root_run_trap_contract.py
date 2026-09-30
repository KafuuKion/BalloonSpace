#!/usr/bin/env python3
"""Explicit future execution only. Build one isolated raw executable, then compare both modes' termination contracts."""
from pathlib import Path
import argparse,hashlib,json,os,signal,subprocess
HERE=Path(__file__).resolve().parent
SOURCES=['Kernel.swift','PortableSparseCholesky.swift','P3ContactMath.swift','P3GasMediumMath.swift','P3RetreatController.swift','BoundedIslandExecutor.swift','WorldGas.swift','World.swift','probe/AssetAdapter.swift','probe/Metrics.swift','candidate-local-inflation/CandidateLocalInflationAdapter.swift','candidate-shared-inflation-reference/SharedInflationAdapter.swift','TrapProbe.swift']
SCENARIOS=['signed-zero-drag-valid','nonzero-drag-no-slots','nan-drag-no-slots','negative-diagonal-slot','upper-diagonal-slot','invalid-drag-slot','short-diagonal-source','empty-values','short-material-slots','bad-material-target','invalid-row-pattern-index']
def call(argv,cwd,log,timeout):
 with log.open('wb') as handle:
  proc=subprocess.Popen(argv,cwd=cwd,stdout=handle,stderr=subprocess.STDOUT,start_new_session=True)
  try:return proc.wait(timeout=timeout)
  except subprocess.TimeoutExpired:os.killpg(proc.pid,signal.SIGKILL);proc.wait();return 124
def main():
 p=argparse.ArgumentParser(description=__doc__);p.add_argument('--execute',action='store_true');p.add_argument('--output',type=Path,required=True);a=p.parse_args()
 if not a.execute:raise SystemExit('--execute required; do not overlap native measurements or other test jobs')
 out=a.output.resolve();out.mkdir(parents=True,exist_ok=False);src=HERE/'harness/standalone-sources';binary=out/'trap-probe'
 argv=['swiftc','-swift-version','6','-O','-whole-module-optimization','-num-threads','4','-framework','Accelerate','-module-cache-path',str(out/'module-cache')]+[str(src/n) for n in SOURCES]+['-o',str(binary)]
 inputs={str((src/n).relative_to(HERE)):hashlib.sha256((src/n).read_bytes()).hexdigest() for n in SOURCES}
 (out/'input-hashes.json').write_text(json.dumps(inputs,indent=2)+'\n')
 (out/'build-command.json').write_text(json.dumps(dict(argv=argv,timeout_s=300,runner_sha256=hashlib.sha256(Path(__file__).read_bytes()).hexdigest()),indent=2)+'\n')
 code=call(argv,out,out/'build.log',300)
 if any(hashlib.sha256((HERE/n).read_bytes()).hexdigest()!=sha for n,sha in inputs.items()):raise SystemExit('Input drift during compile')
 if code:raise SystemExit('Standalone probe build failed; preserve log and repair draft before judging traps')
 results=[]
 for scenario in SCENARIOS:
  modes=[]
  for mode in ['reference','buffered']:
   log=out/(scenario+'-'+mode+'.log');code=call([str(binary),scenario,mode],out,log,10);text=log.read_text(errors='replace')
   expected_success=scenario=='signed-zero-drag-valid'
   valid=(code==0 and 'TRAP_PROBE_COMPLETED' in text) if expected_success else (code<0 and 'TRAP_PROBE_START' in text and 'TRAP_PROBE_COMPLETED' not in text)
   modes.append(dict(mode=mode,exit_code=code,contract_valid=valid,log=str(log)))
  results.append(dict(scenario=scenario,modes=modes,both_modes_contract_valid=all(r['contract_valid'] for r in modes)))
 if any(hashlib.sha256((HERE/n).read_bytes()).hexdigest()!=sha for n,sha in inputs.items()):raise SystemExit('Input drift during traps')
 (out/'result.json').write_text(json.dumps(dict(results=results,compiled=True,tests_run=True),indent=2)+'\n')
 if not all(r['both_modes_contract_valid'] for r in results):raise SystemExit(1)
if __name__=='__main__':main()
