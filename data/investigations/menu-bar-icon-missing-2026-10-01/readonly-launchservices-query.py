from pathlib import Path
import subprocess, json, re
from datetime import datetime, timezone
HERE=Path(__file__).resolve().parent
TOOL='/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Versions/A/Support/lsregister'
result=subprocess.run([TOOL,'-dump'],capture_output=True,text=True,timeout=30)
# Keep only records containing this project's exact bundle identity, not adjacent app records.
records=re.split(r'(?m)^-{8,}\s*$',result.stdout)
owned=[record.strip() for record in records if re.search(r'dev\.kion\.balloonspace(?=[\s,;\)\]]|$)',record,re.I)]
(HERE/'readonly-launchservices-owned-records.txt').write_text('\n\n'.join(owned)+'\n')
meta={'checked_at_utc':datetime.now(timezone.utc).isoformat(),'command':[TOOL,'-dump'],'read_only':True,'registration_or_reset':False,'returncode':result.returncode,'stdout_char_count':len(result.stdout),'owned_record_count':len(owned),'other_application_records_saved':False,'stderr_char_count':len(result.stderr),'stderr_owned_lines':[line for line in result.stderr.splitlines() if 'dev.kion.balloonspace' in line.lower()]}
(HERE/'readonly-launchservices-query-result.json').write_text(json.dumps(meta,ensure_ascii=False,indent=2)+'\n')
print(json.dumps(meta,ensure_ascii=False))
