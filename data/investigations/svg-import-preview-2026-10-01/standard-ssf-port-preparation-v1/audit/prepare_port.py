from pathlib import Path
import hashlib, json, difflib, ast
BASE = Path('data/investigations/svg-import-preview-2026-10-01/standard-ssf-port-preparation-v1')
PROTO = Path('data/investigations/rehaul-2026-09/behavior-prototype')
SOURCES = {
 'ssf_generator_rn3.py': (PROTO/'round-neck-v3-2026-09-25/scripts/ssf_generator_rn3.py', '7e043bcfbc704b02d55d7181d1ab4ed75ae84911e13f0fa97101cc5f6062dc50'),
 'areatable_replica.py': (PROTO/'candidate-tri-state-reference-ssf-2026-09-23/scripts/areatable_replica.py', 'd4c9de84c3216124f929a3ada66903e2095f42b9639f14ebb0b88c26b6765515'),
 'hole_bem.py': (PROTO/'candidate-tri-state-reference-ssf-2026-09-23/scripts/hole_bem.py', '135eea420bd439486fbd5099ca3bae863388a084c2f184c3b64ec58d125607bb'),
}
manifest = []
for name, (src, expected) in SOURCES.items():
 raw = src.read_bytes()
 actual = hashlib.sha256(raw).hexdigest()
 if actual != expected: raise RuntimeError(f'source drift: {src}')
 text = raw.decode()
 if name == 'ssf_generator_rn3.py':
  text = text[:text.index('\ndef passive_report(')]
  text = text.replace('import json\n', '')
  text = text.replace('from areatable_replica import', 'from .areatable_replica import').replace('from hole_bem import', 'from .hole_bem import')
  text = text.replace('    def __init__(self, path):\n        self.path = path\n        with open(path) as f:\n            self.raw = json.load(f)\n', '    def __init__(self, raw, source_id):\n        self.source_id = source_id\n        self.raw = raw\n')
  text = text.replace('def generate(normal_path, params=None, cache=None):', 'def generate(raw, source_id, params):')
  start = text.index('    """Returns (asset_dict, sidecar_dict, context). Raises GenerationFailure.')
  end = text.index('    # RHO_A stays', start)
  text = text[:start] + '    """Internal historical calculation; caller supplies parsed standard mesh and frozen recipe."""\n    p = dict(params)\n    nm = NormalInput(raw, source_id)\n' + text[end:]
  start = text.index('    key = (normal_path,')
  end = text.index('\n    M_ssf = M', start)
  text = text[:start] + "    M0, _, _ = flow.integrate(s0, p['rk4_steps'])\n    s_m = s0 + math.log(rhoA * An / nm.net_area(M0))\n    M, kfin, _ = flow.integrate(s_m, p['rk4_steps'])\n" + text[end:]
  text = text.replace('normalSource=normal_path', 'normalSource=source_id')
 dst = BASE/'package/standard_ssf_port'/name
 dst.write_text(text)
 ast.parse(text)
 patch = ''.join(difflib.unified_diff(raw.decode().splitlines(True), text.splitlines(True), fromfile=str(src), tofile=str(dst)))
 (BASE/'audit'/f'{name}.patch').write_text(patch)
 manifest.append(dict(source=str(src), sourceSHA256=actual, expectedSHA256=expected, candidate=str(dst), candidateSHA256=hashlib.sha256(dst.read_bytes()).hexdigest()))
(BASE/'audit/source-sha256.json').write_text(json.dumps(manifest, indent=2)+'\n')
# Evaluate only the documented constant declaration expressions, not historical module code.
def eval_expr(n, env):
 if isinstance(n, ast.Constant): return n.value
 if isinstance(n, ast.Name): return env[n.id]
 if isinstance(n, ast.Tuple): return tuple(eval_expr(x, env) for x in n.elts)
 if isinstance(n, ast.UnaryOp) and isinstance(n.op, ast.USub): return -eval_expr(n.operand, env)
 if isinstance(n, ast.BinOp):
  a,b=eval_expr(n.left,env),eval_expr(n.right,env)
  if isinstance(n.op, ast.Add): return a+b
  if isinstance(n.op, ast.Div): return a/b
  if isinstance(n.op, ast.Mult): return a*b
  if isinstance(n.op, ast.Pow): return a**b
 if isinstance(n, ast.Call) and isinstance(n.func, ast.Name) and n.func.id=='dict':
  d = dict(eval_expr(n.args[0],env)) if n.args else {}
  for k in n.keywords:
   if k.arg is None: d.update(eval_expr(k.value,env))
   else: d[k.arg]=eval_expr(k.value,env)
  return d
 raise RuntimeError(ast.dump(n))
env={}
source = SOURCES['ssf_generator_rn3.py'][0].read_text()
for n in ast.parse(source).body:
 if isinstance(n,ast.Assign):
  env[n.targets[0].id] = eval_expr(n.value,env)
ref = PROTO/'round-neck-v3-2026-09-25/assets/round-v3/round.ssf.json'
ref_bytes=ref.read_bytes()
assert hashlib.sha256(ref_bytes).hexdigest() == '0a6897e1642301d555d7e8b5f61b6e458a63a01d37373cdd8a30a3f96aa0ebcd'
golden=json.loads(ref_bytes)
assert env['DEFAULTS']==golden['params']
recipe=dict(recipeID='historical-rn3-canonical-2026-09-25', params=golden['params'])
(BASE/'package/standard_ssf_port/recipe.json').write_text(json.dumps(recipe,indent=2)+'\n')
(BASE/'audit/recipe-check.json').write_text(json.dumps(dict(status='AST-derived DEFAULTS equals retained generated sidecar params', sourceSHA256=SOURCES['ssf_generator_rn3.py'][1], sidecarSource=str(ref), sidecarSHA256=hashlib.sha256(ref_bytes).hexdigest(), recipe=recipe, executedHistoricalModule=False),indent=2)+'\n')
