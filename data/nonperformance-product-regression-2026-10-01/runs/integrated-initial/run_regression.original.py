"""Reuse the reviewed functional runner, extending its explicit suite and method inventory."""
from pathlib import Path
import sys,hashlib,json
HERE=Path(__file__).resolve().parent
OLD=HERE.parent/'rope-and-settings-entry-regression-2026-10-01'
sys.path.insert(0,str(OLD))
import root_run_features as runner
runner.HERE=HERE
runner.PARALLEL += ['ConnectionReconnectCommandTests','ConnectionReconnectTests','ConnectionReconnectPersistenceTests']
runner.SERIAL += ['ConnectionFollowupInteractionTests','OverlayCanvasDragTests','EDRLayerContractTests','EDRHighlightTests','EDRMSAACoverageTests','OverlayEditorTests','PatternCanvasPreviewTests','PatternRenderPreviewTests','OverlayCanvasRealPreviewTests']
runner.NEW_FILES += ['Tests/BalloonCoreTests/ConnectionReconnectCommandTests.swift','Tests/BalloonWorld2Tests/ConnectionReconnectTests.swift','Tests/BalloonSpaceTests/ConnectionReconnectPersistenceTests.swift','Tests/BalloonSpaceTests/ConnectionFollowupInteractionTests.swift','Tests/BalloonSpaceTests/OverlayCanvasDragTests.swift','Tests/BalloonSpaceTests/EDRLayerContractTests.swift']
# Keep actual UI/Metal resources serial, and reject unavailable suite names before building.
import re
all_tests='\n'.join(p.read_text() for p in (runner.ROOT/'Tests').rglob('*.swift'))
for suite in runner.PARALLEL+runner.SERIAL: assert re.search(r'final class '+suite+r'\b',all_tests),suite
(HERE/'runner-provenance.json').write_text(json.dumps({'wrapper_sha256':hashlib.sha256(Path(__file__).read_bytes()).hexdigest(),'reused_runner':str(OLD/'root_run_features.py'),'reused_runner_sha256':hashlib.sha256((OLD/'root_run_features.py').read_bytes()).hexdigest(),'performance_sampling':False,'build_jobs':4,'functional_workers':9,'shared_UI_and_Metal_serial':True},indent=2)+'\n')
runner.main()
