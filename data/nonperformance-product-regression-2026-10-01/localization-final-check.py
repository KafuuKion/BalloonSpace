"""Compile the production lookup and exact language enum; verify three actual lookup results."""
from pathlib import Path
import subprocess,hashlib,json,re
ROOT=Path(__file__).resolve().parents[2];HERE=Path(__file__).resolve().parent/'localization-final'
assert not HERE.exists();HERE.mkdir()
private=HERE/'local-runtime';private.mkdir()
settings=ROOT/'Sources/BalloonSpace/AppSettings.swift';source=ROOT/'Sources/BalloonSpace/Localization.swift'
enum=re.search(r'enum AppLanguage: String, Codable, CaseIterable \{[^}]+\}',settings.read_text()).group(0)
(private/'main.swift').write_text('import Foundation\n'+enum+'\n'+'''let expected: [(AppLanguage, String)] = [(.zh, "重新连接到最上层窗口"), (.en, "Reconnect to the Frontmost Window"), (.ja, "最前面のウインドウに再接続")]
for (language, title) in expected {
    Localization.current = language
    precondition(L("重新连接到最上层窗口") == title)
    print(language.rawValue + ": " + L("重新连接到最上层窗口"))
}
''')
sha=lambda p:hashlib.sha256(p.read_bytes()).hexdigest()
report={'source_sha256':sha(source),'language_enum_source_sha256':sha(settings),'extracted_enum':enum,'new_product_tests':False,'performance_tasks':False,'commands':[]}
for name,command in [('compile',['swiftc','-module-cache-path',str(private/'module-cache'),str(source),str(private/'main.swift'),'-o',str(private/'lookup')]),('lookup',[str(private/'lookup')])]:
    r=subprocess.run(command,cwd=ROOT,capture_output=True,text=True,timeout=90)
    (HERE/(name+'.log')).write_text(r.stdout+r.stderr)
    report['commands'].append({'name':name,'command':command,'exit_code':r.returncode})
    assert r.returncode==0
assert sha(source)==report['source_sha256']
report['passed']=True
(HERE/'execution.json').write_text(json.dumps(report,ensure_ascii=False,indent=2)+'\n')
print(json.dumps(report,ensure_ascii=False))
