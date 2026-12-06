import re,glob,json,sys
root=sys.argv[1]
d=json.load(open('scan.json')); tab=set(d['en'])|set(d['ja'])
exec(open('scan3.py').read().split("for k,v in res.items()")[0].replace("root=sys.argv[1]",""))
keys=dict(res)
described=set(re.findall(r'"(\w+)"',re.search(r'describedCodes: Set<String> = \[(.*?)\]',open(root+'/Sources/BalloonSpace/CustomShapeAuthoringUI.swift').read(),re.S).group(1)))
for f in glob.glob(root+'/Sources/BalloonSpace/CustomShape*.swift'):
    t=open(f).read()
    for m in re.finditer(r'CustomShapeGenerationFailure\(code: "(\w+)",\s*reason: "((?:[^"\\\n]|\\.)*)"',t):
        if m.group(1) not in described and m.group(2) not in tab: keys[m.group(2)]=f
    for m in re.finditer(r'(?:invalidInput|integrity)\("((?:[^"\\]|\\.)*)"\)',t):
        pass
t=open(root+'/Sources/BalloonSpace/CustomShapeNativeGenerationTool.swift').read()
for m in re.finditer(r'case "neck_order"|default: return "([^"]*)"',t): pass
keys['现有生成工具无法处理此输入。原草稿已保留；诊断细节已记录在工具回执中。']='x'
for k in ['此候选当前使用既有 World1 后端；请在 SVG 开发构建中使用 --legacy-world1-backend。','此形状已有不同内容正在使用，不能静默替换。请用「另存为新形状」保存后重新生成，再添加。','已保留候选选择，但当前运行世界拒绝创建；没有替换原有气球。']: keys[k]='AppDelegate'
json.dump(sorted(k for k in keys if k not in tab),open('keys.json','w'),ensure_ascii=False,indent=0)
print(len([k for k in keys if k not in tab]))
