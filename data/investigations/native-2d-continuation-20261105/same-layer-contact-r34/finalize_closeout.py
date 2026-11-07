"""Incremental metadata-first closeout; no physics, archive restore or stable hash rerun."""
from pathlib import Path
import ast,datetime,hashlib,json,re,shutil,subprocess,sys
sys.dont_write_bytecode=True
ROOT=Path.cwd();H=ROOT/'data/investigations/native-2d-continuation-20261105/same-layer-contact-r34'
sys.path.insert(0,str(H));from resolve_raw import resolve
def read(n):return json.loads((H/n).read_text())
storage=read('STORAGE-FINAL.json');assert storage['ok'] and not any(x['level']=='error' for x in storage['issues'])
assert (H/'STORAGE-FINAL.stderr').stat().st_size==0
assert read('CANDIDATE-DECISION.json')['decision']=='REJECTED_AS_INSUFFICIENT_NOT_APPLIED'
identity={}
for name in ['APP-SOURCE-IDENTITY.json','CORE-SOURCE-IDENTITY.json']:
    m=json.loads((H.parent/'foreground-pointer-windows-r33'/name).read_text())['files']
    for rel,row in m.items():
        st=(ROOT/rel).stat();assert st.st_size==row['bytes'] and st.st_mtime_ns==row['mtimeNS'],rel
    identity[name]=len(m)
mapping=read('RAW-PATH-MIGRATION.json')
for row in mapping['mappings']:
    old=Path(row['oldFrozenTmpRoot']);current=Path(row['currentCanonicalRoot'])
    assert not old.exists() and resolve(old)==current
    for item in row['files']:
        p=current/item['name'];st=p.stat();assert st.st_size==item['bytes'] and st.st_mtime_ns==item['mtimeNS']
conservation=read('CACHE-CONSERVATION.json');assert conservation['fullIndependentRestoreVerified']
assert not Path(conservation['originalRoot']).exists()
carrier=Path(conservation['carrier']);assert carrier.stat().st_size==conservation['carrierBytes']
processes=[]
for p in sorted(H.rglob('*.process.json')):
    j=json.loads(p.read_text());assert j['status']=='ENDED_CONFIRMED' and j['groupAbsent'] and not j['signals'] and not j['denials'],str(p)
    processes.append({'receipt':str(p.relative_to(H)),'pid':j['pid'],'pgid':j['pgid'],'status':j['status'],'exitCode':j['exitCode'],'groupAbsent':j['groupAbsent']})
assert len(processes)==9
cleanup=read('PROCESS-CLEANUP.json');cleanup['ownProcesses']=processes;cleanup['allKnownGroupsEnded']=True;cleanup['ownNecessaryProcessesRemaining']=0
cleanup['includesCacheConservationGroup']=True;(H/'PROCESS-CLEANUP.json').write_text(json.dumps(cleanup,indent=2)+'\n')
for p in list(H.glob('*.py'))+list((H/'diagnose-stalled-r31').glob('*.py')):ast.parse(p.read_text(),filename=str(p))
for label,target in re.findall(r'\[([^\]]+)\]\(([^)]+)\)',(H/'README.md').read_text()):
    if target!='CLOSEOUT.json':assert (H/target).exists(),target
paths=['PROJECT_STATUS.md','PROJECT_MAP.md','data/README.md','data/indexes/data-lifecycle.json',str((H.parent/'.gitignore').relative_to(ROOT)),str((H.parent/'README.md').relative_to(ROOT)),str((H.parent/'r33-c37-integration-review/README.md').relative_to(ROOT))]
check=subprocess.run(['git','diff','--check','--',*paths],capture_output=True,text=True);assert check.returncode==0,check.stdout+check.stderr
index=hashlib.sha256((ROOT/'.git/index').read_bytes()).hexdigest();assert index=='30a9e63942ef02c5d8a3d39bc548f2d884a9a4d70758ed50409b7ef8be7ee839'
head=subprocess.check_output(['git','rev-parse','HEAD'],text=True).strip();assert head=='47e0d4cc8db32ddbe6e64242a861f3bc0ae1cd68'
def size(p):
    files=[q for q in p.rglob('*') if q.is_file()];return {'files':len(files),'logicalBytes':sum(q.stat().st_size for q in files),'fileAllocatedBytes':sum(q.stat().st_blocks*512 for q in files)}
build=read('CANDIDATE-BUILD-RESULT.json');diag=read('diagnose-stalled-r31/ANALYSIS.json');baseline=read('ANALYSIS.json');candidate=read('CANDIDATE-ANALYSIS.json')
closed={'atUTC':datetime.datetime.now(datetime.timezone.utc).isoformat(),'phase':'COMPLETED_INVESTIGATION_NO_ACCEPTED_FIX','parentReservation':'ACTIVE',
    'owner':'root sole shared product writer/UI owner; no UI used in this phase',
    'result':'real persistent same-layer contact/recovery defect confirmed; isolated first candidate rejected as insufficient; production remains R33 App/R31 Core',
    'sourceWorldSHA256':'e8353fff96c26f623a6989bd9d10fc983f4b130e3c780c4c86ff1db62ec09cb6',
    'rejectedCandidateWorldSHA256':build['candidateWorldSHA256'],'productionSourceWrites':0,
    'validation':{'newWorldExecutions':3,'oldApproachReleaseReplays':0,'acceptedNewFrames':193,'newSubsteps':385,
        'baselineAcceptedFrames':96,'baselineTerminalExactCrossings':len(baseline['records'][-1]['properCrossingsExact']),
        'candidateAcceptedFrames':96,'candidateTerminalExactCrossings':len(candidate['records'][-1]['properCrossingsExact']),
        'bothContinuationsFullRestorationCPDifferences':0,'diagnosticNewSubsteps':1,'diagnosticFullRestorationCPEqualSource':diag['fullRestorationCPEqualSource'],
        'diagnosticAcceptedPoseBitsUnchanged':diag['allAcceptedPositionBitsUnchanged'],'diagnosticSystemCount':3,'diagnosticZeroFieldEventFraction':1,
        'coarseRecoveryFieldRepresentation':diag['coarseRecoveryInActualFieldSpan'],'isolatedCoreBuilds':1,'isolatedCoreSeconds':build['events'][-1]['seconds'],
        'tinyHostBuilds':3,'AppBuilds':0,'AppLaunches':0,'UI':0,'C40ProductAdopted':False},
    'remainingGates':['coherent initial-overlap recovery admissibility across full contact domain','actual achieved transport/history ownership under shared endpoint holds and filters','normal nonoverlap, third-body/wall/self-contact regression after a real candidate repair','C31 reference inventory/checkpoint/knot compatibility before C40 product promotion','real App event/feel/presented FPS'],
    'processes':{'knownGroups':9,'allEndedConfirmedAndAbsent':True,'ownNecessaryProcessesRemaining':0,'signals':0,'denials':0,'otherProcessesTouched':0,'newSessions':0,'pendingUIActions':[],
        'sharedLock':'R34 compiler and diagnostic released normally; no R34 lock held; peer C41/followups own their separate processes',
        'busyDiagnosticAttempts':2,'busyOutcome':'0Worlds; third nonblocking attempt completed one substep; historical LOCK-PENDING is resolved'},
    'currentInputsMetadataUnchanged':identity,'R31ReturnGuardAndR33ProfilePreserved':True,'currentR31NativeSignedAppsAndPriorRollbackValues':'retained in place under active parent; not covered by new cache release',
    'rawMigration':mapping,'cacheSettlement':{'manifest':'CACHE-CONSERVATION.json','carrier':str(carrier),'carrierBytes':conservation['carrierBytes'],
        'carrierAllocatedBytes':conservation['carrierAllocatedBytes'],'ownOriginalLogicalRetired':conservation['ownOriginalLogicalRetired'],'ownOriginalAllocatedRetired':conservation['ownOriginalAllocatedRetired'],
        'allocationOnlyDifferenceBytes':conservation['ownOriginalAllocatedRetired']-conservation['carrierAllocatedBytes'],'fullIndependentRestoreVerified':True,'pastCarrierRecompressed':False,'normalRestore':'restore_cli_cache.py'},
    'classification':{'sourcePatchHostsScriptsBriefs':'unique reviewable source and conclusions retained in canonical topic',
        'preimageCandidate':'exact source recovery/provenance kept ignored locally; candidate not deployed',
        'rawCheckpoints':'unique accepted-state/recovery evidence moved intact, metadata-first final check; 0B physical reclamation',
        'fullResultsLogs':'unique raw causal/negative evidence ignored and indexed, not retired',
        'newOwnStoppedCache':'no remaining consumer after candidate rejection/diagnostic closure; exact cold carrier + independent restore before retiring original89files',
        'otherOwners':'no payload/process mutation'},
    'retainedTopicPayload':size(H),'freeBeforeCacheSettlementBytes':conservation['freeBeforeBytes'],'freeAfterCacheSettlementBytes':conservation['freeAfterBytes'],
    'freeAtFinalStorageBytes':storage['available_bytes'],'freeAfterCloseoutBytes':shutil.disk_usage(ROOT).free,'freeFloorBytes':10*2**30,
    'physicalReclamationAttributedBytes':None,'spaceQualification':'shared Mac: allocation arithmetic and actual free readings are separate; no attribution of the user19.7GB change',
    'storageCheck':{'ok':True,'errors':0,'warnings':[x['code'] for x in storage['issues'] if x['level']=='warning'],'receipt':'STORAGE-FINAL.json'},
    'technicallyClearableNewPathsRemaining':[],'HEAD':head,'GitIndexSHA256Unchanged':index,'GitHistoryCloudCURRENTUserStateChanged':False,
    'whitespaceAndPythonSyntax':'PASS','latestLowFill':'C40 read-only CAS passed, C38/C39/C41 failed or behavior rejected; original owner continues independent candidates; no new target silently adopted',
    'payloadTotalQualification':'retainedTopicPayload sampled before self-describing CLOSEOUT; concise current indexes continue to grow; no repeat stable archive restore'}
(H/'CLOSEOUT.json').write_text(json.dumps(closed,ensure_ascii=False,indent=2)+'\n')
assert (H/'CLOSEOUT.json').exists()
print(json.dumps({'phase':closed['phase'],'World':closed['sourceWorldSHA256'],'acceptedFrames':193,'candidateAdopted':False,'groupsEnded':9,'freeGiB':storage['available_bytes']/2**30,'storage':closed['storageCheck'],'CoreAppInputsMetadata':identity}))
