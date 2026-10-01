#!/usr/bin/env python3
import hashlib,json,subprocess,plistlib,difflib,argparse
from pathlib import Path
parser=argparse.ArgumentParser()
parser.add_argument('--confirmed-menu-change',action='store_true')
args=parser.parse_args()
assert args.confirmed_menu_change, 'Root must confirm the single production Picker style change before build'
ROOT=Path(__file__).resolve().parents[4]
HERE=Path(__file__).resolve().parent
CACHE=ROOT/'.build-pattern-ui-fixture-v8'
RELEASE=ROOT/'.build/arm64-apple-macosx/release'
CACHE.mkdir(exist_ok=True)
PRIVATE=HERE/'runtime'
sha=lambda p:hashlib.sha256(p.read_bytes()).hexdigest()
records=[]
selection_source=(ROOT/'Sources/BalloonSpace/SettingsTabs.swift').read_text()
selection_a=selection_source.index('    private func selectionPicker(config: Binding<ShapeOverlayConfig>)')
selection_b=selection_source.index('    private func addSlot(config:',selection_a)
selection_fragment=selection_source[selection_a:selection_b]
assert '.pickerStyle(.menu)' in selection_fragment and '.pickerStyle(.segmented)' not in selection_fragment, 'Expected menu style change is not present'
preparation=json.loads((HERE/'preparation.json').read_text())
restored=selection_source[:selection_a]+selection_fragment.replace('.pickerStyle(.menu)', '.pickerStyle(.segmented)', 1)+selection_source[selection_b:]
assert hashlib.sha256(restored.encode('utf-8')).hexdigest()==preparation['v7_settings_tabs_sha256'], 'SettingsTabs changed beyond the authorized single Picker line'
assert not (HERE/'build-execution.json').exists(), 'Preserve existing v8 build record; archive separately before rebuilding'
def extract(name,start,end):
 p=ROOT/'Sources/BalloonSpace'/name;t=p.read_text();a=t.index(start);b=t.index(end,a);s=t[a:b]
 records.append({'path':str(p.relative_to(ROOT)),'sha256':sha(p),'category':'unchanged_declaration_fragment','start_character':a,'end_character_exclusive':b,'start_byte_utf8':len(t[:a].encode('utf-8')),'end_byte_utf8_exclusive':len(t[:b].encode('utf-8')),'start_line':t[:a].count('\n')+1,'end_line':t[:b].count('\n')+1,'extracted_sha256':hashlib.sha256(s.encode()).hexdigest()})
 return s
support='import SwiftUI\nimport AppKit\nimport Combine\nimport BalloonCore\n'
support+=extract('SettingsView.swift','enum SettingsTabID:','/// 设置窗口（')
support+=extract('SettingsView.swift','struct ValidatedIntField:','struct GeneralSettingsTab:')
support+=extract('SettingsTabs.swift','enum PatternSettingsLayout {','/// 一行修饰键组合')
support+=extract('ColorValue.swift','enum ColorNaming {','final class ColorPickerBridge:')
support+=extract('PowerGovernor.swift','enum PowerLevel:', 'enum PowerGovernor {')
support+=extract('PowerGovernor.swift','struct PowerPolicy:', 'struct ThermalPressureMonitor {')
support+=extract('ColorValue.swift','final class ColorPickerBridge:','extension HotkeyAction {')
support+=extract('ApplicationEnergySourceMonitor.swift','enum ApplicationEnergyTargets {','///') if False else ''
# ApplicationEnergyTargets is the first complete top-level declaration.
p=ROOT/'Sources/BalloonSpace/ApplicationEnergySourceMonitor.swift';t=p.read_text();end=t.index('\n}\n')+3
support+=extract('ApplicationEnergySourceMonitor.swift','enum ApplicationEnergyTargets {',t[end:end+50])
support+='enum World2BackendCandidate {\n'+extract('World2BackendCandidate.swift','    static let legacyWorld1LaunchArgument =','\n',)+'\n}\n'
(HERE/'ExtractedDeclarations.swift').write_text(support)
sources=[ROOT/'Sources/BalloonSpace'/n for n in ['AppSettings.swift','OverlayConfig.swift','OverlayResolver.swift','OverlayCanvasView.swift','BalloonRenderer.swift','PatternRenderPreview.swift','Localization.swift','DeflatedRenderSmoothing.swift','FrameCadenceDiagnostics.swift']]
for name in ['PatternImageLibrary.swift','SettingsStore.swift']:
 p=ROOT/'Sources/BalloonSpace'/name;t=p.read_text()
 if name=='PatternImageLibrary.swift':
  a=t.index('        let base = FileManager.default.urls(for: .applicationSupportDirectory');b=t.index('\n    }',a)
  new=t[:a]+f'        return URL(fileURLWithPath: {json.dumps(str(PRIVATE/"patterns"))}, isDirectory: true)'+t[b:]
 else:
  a=t.index('        let base = directory ??');b=t.index('\n        try?',a)
  new=t[:a]+f'        let base = directory ?? URL(fileURLWithPath: {json.dumps(str(PRIVATE))}, isDirectory: true)'+t[b:]
 (HERE/name).write_text(new)
 (HERE/(name+'.diff')).write_text(''.join(difflib.unified_diff(t.splitlines(True),new.splitlines(True),fromfile=str(p.relative_to(ROOT)),tofile='diagnostic/'+name)))
 records.append({'path':str(p.relative_to(ROOT)),'sha256':sha(p),'diagnostic_sha256':sha(HERE/name),'category':'storage_path_only_diagnostic_copy','change':'storage directory only'})
 sources.append(HERE/name)
objects=sorted(p for target in ['BalloonCore','BalloonMeshKit'] for p in (RELEASE/(target+'.build')).glob('*.o'))
response=CACHE/'objects.txt';response.write_text('\n'.join(map(str,objects))+'\n')
cmd=['swiftc','-O','-num-threads','4','-I',str(RELEASE/'Modules'),'-module-cache-path',str(CACHE/'module-cache'),*[str(p) for p in sources],str(HERE/'ExtractedDeclarations.swift'),str(HERE/'main.swift'),'@'+str(response),'-o',str(CACHE/'PatternComponentFixture')]
r=subprocess.run(cmd,cwd=ROOT,capture_output=True,timeout=300)
(HERE/'build.log').write_bytes(r.stdout+r.stderr)
manifest={'command':cmd,'exit_code':r.returncode,'sources':[{'path':str(p.relative_to(ROOT)),'sha256':sha(p)} for p in sources],'extractions':records,'objects':[{'path':str(p.relative_to(ROOT)),'sha256':sha(p)} for p in objects],'fixture_main_sha256':sha(HERE/'main.swift'),'aggregate_support_sha256':sha(HERE/'ExtractedDeclarations.swift'),'build_script_sha256':sha(Path(__file__)), 'module_sha256':sha(RELEASE/'Modules/BalloonCore.swiftmodule'),'production_entrypoints_compiled':False,'gui_started':False}
if r.returncode==0:
 app=CACHE/'PatternComponentFixture.app/Contents';(app/'MacOS').mkdir(parents=True,exist_ok=True)
 import shutil
 shutil.copy2(CACHE/'PatternComponentFixture',app/'MacOS/PatternComponentFixture')
 with (app/'Info.plist').open('wb') as f:plistlib.dump({'CFBundleIdentifier':'dev.kion.balloonspace.pattern-component-fixture-v8','CFBundleExecutable':'PatternComponentFixture','CFBundleName':'PatternComponentFixture','CFBundlePackageType':'APPL','CFBundleVersion':'8','LSMinimumSystemVersion':'14.0','NSHighResolutionCapable':True},f)
 manifest['binary_sha256']=sha(CACHE/'PatternComponentFixture')
(HERE/'build-execution.json').write_text(json.dumps(manifest,indent=2)+'\n')
print(json.dumps({'exit_code':r.returncode,'binary':str(CACHE/'PatternComponentFixture'),'object_count':len(objects)}))
if r.returncode: print(r.stderr.decode()[-8000:])
raise SystemExit(r.returncode)
