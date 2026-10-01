#!/usr/bin/env python3
"""Prepare isolated variants. Build only on Root's explicit --compile invocation."""
import argparse, hashlib, json, plistlib, shutil, subprocess
from pathlib import Path
HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
NATIVE = HERE.parent / 'native-ui'
parser = argparse.ArgumentParser()
parser.add_argument('--variant', choices=['baseline', 'interaction-layer', 'rectangle'], default='baseline')
parser.add_argument('--compile', action='store_true')
args = parser.parse_args()
OUT = HERE / args.variant
OUT.mkdir(exist_ok=True)
BINARY_ROOT = ROOT / '.build-svg-preview-gesture-diagnostic' / args.variant
BINARY_ROOT.mkdir(parents=True, exist_ok=True)
source = ROOT / 'Sources/BalloonSpace/CustomShapeImportPreviewView.swift'
view = source.read_text()
canvas = 'Canvas { context, _ in var drawingContext = context; drawPreview(context: &drawingContext, layout: layout) }'
assert view.count(canvas) == 1
if args.variant == 'rectangle':
    view = view.replace(canvas, 'Rectangle().fill(Color.blue.opacity(0.15))')
elif args.variant == 'interaction-layer':
    view = view.replace(canvas, 'ZStack {\n                        ' + canvas + '.allowsHitTesting(false)\n                        Rectangle().fill(Color.clear)')
    end = '.onEnded { value in finishGesture(value, layout: layout) })'
    assert view.count(end) == 1
    view = view.replace(end, end + '\n                    }')
needle = 'guard session.mode == .nozzle else { return }'
view = view.replace(needle, 'record(["kind": "component_changed", "mode": session.mode.rawValue, "start": [value.startLocation.x, value.startLocation.y], "end": [value.location.x, value.location.y]])\n                            ' + needle)
needle = 'dragStart = nil; dragEnd = nil'
view = view.replace(needle, 'record(["kind": "component_ended", "mode": session.mode.rawValue, "start": [value.startLocation.x, value.startLocation.y], "end": [value.location.x, value.location.y]])\n        ' + needle)
# Frame preference sits outside gesture target and does not add an event consumer.
needle = '\n                }\n            }.frame(minHeight:'
assert view.count(needle) == 1
view = view.replace(needle, '\n                    .background(GeometryReader { g in Color.clear.preference(key: ProbeFrameKey.self, value: ["component": g.frame(in: .named("probeHost"))]) })\n                    .onAppear { record(["kind": "canvas_layout", "size": [geometry.size.width, geometry.size.height], "drawing_rect": [layout.drawingRect.minX, layout.drawingRect.minY, layout.drawingRect.width, layout.drawingRect.height]]) }' + needle)
(OUT / 'CustomShapeImportPreviewView.swift').write_text(view)
main = (NATIVE / 'main.swift').read_text()
support = '''
struct ProbeFrameKey: PreferenceKey {
    static var defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) { value.merge(nextValue(), uniquingKeysWith: { _, b in b }) }
}
struct PlainDragControl: View {
    @State private var count = 0
    var body: some View {
        Rectangle().fill(Color.blue.opacity(0.2))
            .overlay(Text("Plain Rectangle Drag Control: \\(count)").allowsHitTesting(false))
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { v in count += 1; record(["kind": "control_changed", "start": [v.startLocation.x, v.startLocation.y], "end": [v.location.x, v.location.y]]) }
                .onEnded { v in record(["kind": "control_ended", "start": [v.startLocation.x, v.startLocation.y], "end": [v.location.x, v.location.y]]) })
            .frame(height: 48)
            .background(GeometryReader { g in Color.clear.preference(key: ProbeFrameKey.self, value: ["control": g.frame(in: .named("probeHost"))]) })
    }
}
func hitRecord(_ event: NSEvent) -> [String: Any] {
    // NSView.hitTest expects the point in its superview coordinate system.
    let point = host.superview?.convert(event.locationInWindow, from: nil) ?? event.locationInWindow
    var view = host.hitTest(point)
    var chain: [[String: Any]] = []
    while let v = view {
        chain.append(["class": String(describing: type(of: v)), "frame": [v.frame.minX, v.frame.minY, v.frame.width, v.frame.height], "bounds": [v.bounds.minX, v.bounds.minY, v.bounds.width, v.bounds.height], "hidden": v.isHidden, "recognizers": v.gestureRecognizers.map { ["class": String(describing: type(of: $0)), "enabled": $0.isEnabled, "state": $0.state.rawValue] }])
        view = v.superview
    }
    return ["kind": "hit_test", "chain": chain, "window_key": window.isKeyWindow, "app_active": app.isActive, "first_responder": String(describing: window.firstResponder)]
}
'''
main = main.replace('struct ProbeView: View {', support + '\nstruct ProbeView: View {')
main = main.replace('VStack(spacing: 0) {\n            try!', 'VStack(spacing: 0) {\n            PlainDragControl()\n            try!')
main = main.replace('AnyView(ProbeView().background(Color(nsColor: .windowBackgroundColor)))', '''AnyView(ProbeView().background(Color(nsColor: .windowBackgroundColor))
        .coordinateSpace(name: "probeHost")
        .onPreferenceChange(ProbeFrameKey.self) { frames in
            record(["kind": "frames", "frames": frames.mapValues { [ $0.minX, $0.minY, $0.width, $0.height ] }])
        })''')
main = main.replace('    return event\n}', '    if event.type == .leftMouseDown { record(hitRecord(event)) }\n    return event\n}')
# Keep original synthetic command for historic reproducibility; no synthetic input is acceptance evidence.
(OUT / 'main.swift').write_text(main)
manifest = {'variant': args.variant, 'prepared_only': not args.compile, 'production_source': str(source.relative_to(ROOT)), 'source_sha256': hashlib.sha256(source.read_bytes()).hexdigest(), 'main_sha256': hashlib.sha256((NATIVE / 'main.swift').read_bytes()).hexdigest(), 'production_source_changed': False, 'verified_native_behavior': False}
(OUT / 'preparation.json').write_text(json.dumps(manifest, indent=2) + '\n')
if not args.compile:
    print(json.dumps({'prepared': str(OUT), 'compiled': False, 'native_behavior_verified': False}))
    raise SystemExit(0)
# No Package build. Reuse exactly the prior helper's support and existing production module objects.
release = ROOT / '.build/arm64-apple-macosx/release'
objects = sorted(p for t in ['BalloonCore', 'BalloonMeshKit'] for p in (release / (t + '.build')).glob('*.o'))
assert objects and (NATIVE / 'ExtractedDeclarations.swift').exists()
response = OUT / 'objects.txt'
response.write_text('\n'.join(str(p) for p in objects) + '\n')
files = [ROOT / 'Sources/BalloonSpace' / s for s in ['CustomShapeModel.swift', 'CustomShapeStore.swift', 'CustomShapeImportPreviewModel.swift', 'Localization.swift']]
command = ['swiftc', '-O', '-I', str(release / 'Modules'), '-module-cache-path', str(BINARY_ROOT / 'module-cache'), *map(str, files), str(OUT / 'CustomShapeImportPreviewView.swift'), str(NATIVE / 'ExtractedDeclarations.swift'), str(OUT / 'main.swift'), '@' + str(response), '-o', str(BINARY_ROOT / 'GestureProbe')]
result = subprocess.run(command, cwd=ROOT, capture_output=True)
(OUT / 'build.log').write_bytes(result.stdout + result.stderr)
manifest.update({'command': command, 'exit_code': result.returncode, 'objects': [{'path': str(p.relative_to(ROOT)), 'sha256': hashlib.sha256(p.read_bytes()).hexdigest()} for p in objects], 'sources': [{'path': str(p.relative_to(ROOT)), 'sha256': hashlib.sha256(p.read_bytes()).hexdigest()} for p in files]})
(OUT / 'build-execution.json').write_text(json.dumps(manifest, indent=2) + '\n')
if result.returncode:
    print(result.stderr.decode()[-5000:])
    raise SystemExit(result.returncode)
app = BINARY_ROOT / 'GestureProbe.app/Contents'
(app / 'MacOS').mkdir(parents=True, exist_ok=True)
shutil.copy2(BINARY_ROOT / 'GestureProbe', app / 'MacOS/GestureProbe')
with (app / 'Info.plist').open('wb') as f:
    plistlib.dump({'CFBundleIdentifier': 'dev.kion.balloonspace.svg-preview-ui-test', 'CFBundleExecutable': 'GestureProbe', 'CFBundleName': 'GestureProbe', 'CFBundlePackageType': 'APPL', 'CFBundleVersion': '1', 'LSMinimumSystemVersion': '14.0', 'NSHighResolutionCapable': True}, f)
print(json.dumps({'binary': str(app / 'MacOS/GestureProbe'), 'exit_code': 0, 'window_started': False}))
