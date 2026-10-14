from pathlib import Path
import difflib
import hashlib
import json
from datetime import datetime, timezone

ROOT = Path(__file__).resolve().parents[3]
OUT = Path(__file__).resolve().parent / 'implementation'
path = 'Sources/BalloonSpace/AppDelegate.swift'
before = (ROOT / path).read_text()
after = before

def replace(old, new):
    global after
    assert after.count(old) == 1, f'Expected unique AppDelegate integration anchor: {old[:90]}'
    after = after.replace(old, new, 1)

replace('    private var pendingCommands: [WorldCommand] = []\n', '    private var pendingCommands: [WorldCommand] = []\n    private var scopedConnectionCommands = ScopedConnectionCommandQueue()\n')
replace('    private var latestSnapshot: WorldSnapshot?\n', '    private var latestSnapshot: WorldSnapshot?\n    /// UI identity published with its accepted snapshot; read and written under lock.\n    private var latestConnectionScope: AnyObject?\n')
replace('        nextSpawnGas = GasSpecies(rawValue: startupArchive?.nextGasSpeciesID ?? "air") ?? .air\n', '        lock.lock()\n        latestConnectionScope = nil\n        lock.unlock()\n        nextSpawnGas = GasSpecies(rawValue: startupArchive?.nextGasSpeciesID ?? "air") ?? .air\n')
replace('        contextMenu.snapshot = router.snapshot\n', '''        contextMenu.snapshot = router.snapshot
        let readConnectionState: () -> ConnectionInteractionState = { [weak self] in
            guard let self else { return .init(snapshot: nil, scope: nil) }
            self.lock.lock(); defer { self.lock.unlock() }
            return .init(snapshot: self.latestSnapshot, scope: self.latestConnectionScope)
        }
        router.connectionState = readConnectionState
        contextMenu.connectionState = readConnectionState
        contextMenu.connectionScope = { readConnectionState().scope }
        router.connectionScope = contextMenu.connectionScope
        router.openConnectionMenu = { [weak self] connection, scope, point, done in
            guard let self else { done(); return }
            self.contextMenu.showConnection(connection, scope: scope, at: point, onClose: done)
        }
        contextMenu.sendScopedConnectionCommand = { [weak self] command, scope in
            guard let self else { return }
            self.lock.lock()
            let queued = self.scopedConnectionCommands.enqueue(command, scope: scope)
            self.lock.unlock()
            if queued { self.wakeFromQuiet() }
        }
''')
replace('                let commands = self.pendingCommands\n', '''                let scopedBatch = self.scopedConnectionCommands.drain()
                // This is the physics thread's actual owner, never a UI read of candidate.scene.
                let executionScope: AnyObject? = self.world2AuthorityRequested
                    ? self.world2BackendCandidate?.connectionScope : self.world
                let commands = self.pendingCommands + ScopedConnectionCommandQueue.commands(
                    in: scopedBatch, matching: executionScope)
''')
replace('                let lastArchive = self.latestWorld2Archive\n', '                let lastArchive = self.latestWorld2Archive\n                let lastConnectionScope = self.latestConnectionScope\n')
replace('                var world2Archive = self.world2AuthorityRequested ? lastArchive : nil\n', '                var nextConnectionScope: AnyObject? = self.world2AuthorityRequested ? lastConnectionScope : self.world\n                var world2Archive = self.world2AuthorityRequested ? lastArchive : nil\n')
replace('                let snapshot = nextSnapshot ?? WorldSnapshot(tick: 0, simTime: 0, balloons: [],\n', '''                if self.world2AuthorityRequested {
                    // Archive success is part of acceptance, including a recovered gesture-termination frame.
                    let actualScope = self.world2BackendCandidate?.connectionScope
                    if acceptedWorld2Cadence != nil || recoveredTerminationPublished {
                        nextConnectionScope = actualScope
                    } else if let previous = lastConnectionScope, let actualScope, previous === actualScope {
                        nextConnectionScope = previous
                    } else {
                        // Retain the old pixels while preventing their IDs from targeting a replacement scene.
                        nextConnectionScope = nil
                    }
                }
                let snapshot = nextSnapshot ?? WorldSnapshot(tick: 0, simTime: 0, balloons: [],
''')
replace('                self.latestSnapshot = snapshot\n', '                self.latestSnapshot = snapshot\n                self.latestConnectionScope = nextConnectionScope\n')
replace('        latestSnapshot = nil\n', '        latestSnapshot = nil\n        latestConnectionScope = nil\n        scopedConnectionCommands.clear()\n')
OUT.mkdir(parents=True, exist_ok=True)
(OUT / 'appdelegate-scoped-baseline.swift').write_text(before)
(OUT / 'appdelegate-scoped-unapplied.patch').write_text(''.join(difflib.unified_diff(before.splitlines(True), after.splitlines(True), fromfile='a/' + path, tofile='b/' + path)))
(OUT / 'appdelegate-scoped-integration-manifest.json').write_text(json.dumps({
    'prepared_at_utc': datetime.now(timezone.utc).isoformat(),
    'baseline_sha256': hashlib.sha256(before.encode()).hexdigest(),
    'production_file_modified': False,
    'historical_9_line_patch': 'appdelegate-minimal-unapplied.patch is historical and must not be applied',
    'new_patch': 'appdelegate-scoped-unapplied.patch',
    'baseline': 'appdelegate-scoped-baseline.swift',
    'production_requirements': ['App.lock owns enqueue/drain/clear and atomic snapshot/scope read/publication', 'physics thread alone reads actual candidate.connectionScope', 'filter at actual command extraction before candidate.step', 'accepted frame requires archive success', 'recovered termination requires archive success', 'changed or missing scene with retained old snapshot withholds scope', 'release clears scoped queue independently of existing pendingCommands', 'sender enqueues then wakeFromQuiet; no empty generic enqueue'],
}, ensure_ascii=False, indent=2) + '\n')
print('Prepared new unapplied scoped integration patch; AppDelegate production untouched.')
