#!/usr/bin/env python3
"""Review package for root. Default verifies only; --apply is an explicit later root action."""
from pathlib import Path
import argparse,hashlib,json
HERE=Path(__file__).resolve().parent;ROOT=HERE.parents[2]
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def main():
 p=argparse.ArgumentParser(description=__doc__);p.add_argument('--apply',action='store_true');a=p.parse_args();m=json.loads((HERE/'manifest.json').read_text())
 for relative,h in m['baseline_module_source_sha256'].items():
  if sha(ROOT/relative)!=h:raise SystemExit('Root module source changed; reject stale package: '+relative)
 for n,h in m['baseline_source_sha256'].items():
  if sha(ROOT/'Sources/BalloonWorld2'/n)!=h:raise SystemExit('Root source changed; reject stale candidate: '+n)
  if sha(HERE/'candidate'/n)!=m['candidate_source_sha256'][n]:raise SystemExit('Candidate SHA mismatch: '+n)
 if sha(HERE/'candidate.diff')!=m['patch_sha256']:raise SystemExit('Candidate patch drift')
 if not a.apply:print(json.dumps({'verified':True,'applied':False,'baseline_commit':m['baseline_head']}));return
 # Preserve explicit before/after artifact; no canonical mirror or root Tests writes.
 archive=HERE/'root-application';archive.mkdir(exist_ok=False);before={}
 for n in m['baseline_source_sha256']:
  source=ROOT/'Sources/BalloonWorld2'/n;before[n]=sha(source);(archive/(n+'.before')).write_bytes(source.read_bytes());source.write_bytes((HERE/'candidate'/n).read_bytes())
 after={n:sha(ROOT/'Sources/BalloonWorld2'/n) for n in before}
 if after!=m['candidate_source_sha256']:raise SystemExit('Post-write SHA verification failed; preserve application evidence')
 (archive/'applied.json').write_text(json.dumps({'before_source_sha256':before,'after_source_sha256':after,'only_two_Source_files_written':True,'tests_or_canonical_modified':False},indent=2)+'\n')
 print(json.dumps({'applied':True,'after_source_sha256':after}))
if __name__=='__main__':main()
