"""直接编译press_main的参数解析片段，验证maxstride的值不会成为力度。"""
from pathlib import Path
import subprocess
import tempfile

source = Path('scripts/dev/press_main.swift').read_text()
a = source.index('    let skip = Set(')
b = source.index('    let pull = CommandLine.arguments.contains("--pull")', a)
parser = 'import Foundation\nlet argv = Array(CommandLine.arguments)\n' + source[a:b] + '\nprint(forces)\n'
with tempfile.TemporaryDirectory(prefix='balloon-press-args-') as scratch:
    swift = Path(scratch) / 'main.swift'
    binary = Path(scratch) / 'parser'
    swift.write_text(parser)
    subprocess.run(['swiftc', '-module-cache-path', '/private/tmp/balloon-solver-module-cache', str(swift), '-o', str(binary)], check=True)
    output = subprocess.check_output([str(binary), '--implicit', '--maxstride', '4', '--quasi', '--grab', '5'], text=True).strip()
    print('forces=' + output, flush=True)
    assert output == '[5.0]', 'maxstride参数被误当作力度，预期只有5N'
