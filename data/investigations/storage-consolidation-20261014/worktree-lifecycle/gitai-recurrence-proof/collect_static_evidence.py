#!/usr/bin/env python3
"""Collect bounded installed-program evidence; never execute git-ai or read its state."""
from pathlib import Path
import datetime
import hashlib
import json
import struct
import subprocess

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[4]
PROGRAM = Path('~/.git-ai/bin/git-ai')
EXPECTED_SHA = 'e404a2b5152cf42d32d63e30722ed612ebf3efb37c64851ff7a63f468e86775a'
SYMBOLS = {
    'loader_repository': '__ZN6git_ai10authorship6ignore27load_git_ai_ignore_patterns17h70d1290b4db64d4dE',
    'loader_path': '__ZN6git_ai10authorship6ignore37load_git_ai_ignore_patterns_from_path17he19431367ba27cc6E',
    'effective_patterns': '__ZN6git_ai10authorship6ignore25effective_ignore_patterns17h613ab7e3ec18fbf5E',
    'matcher': '__ZN6git_ai10authorship6ignore13IgnoreMatcher10is_ignored17h400dee465e1496a4E',
    'glob_compile': '__ZN4glob7Pattern3new17h38b389789662cd21E',
    'glob_match': '__ZN4glob7Pattern7matches17h7a070315d7352099E',
    'glob_recursive': '__ZN4glob7Pattern12matches_from17hbb55eca21da40862E',
    'direct_checkpoint_filter': '__ZN6git_ai6daemon28apply_checkpoint_side_effect17hb36770820098fa0bE',
    'bash_pattern_builder': '__ZN6git_ai8commands16checkpoint_agent9bash_tool15build_gitignore17hcb25512c479d89e8E',
    'bash_entry_filter': '__ZN6git_ai8commands16checkpoint_agent9bash_tool8snapshot28_$u7b$$u7b$closure$u7d$$u7d$17hebc9c02e0e63f7aaE',
    'bash_snapshot': '__ZN6git_ai8commands16checkpoint_agent9bash_tool8snapshot17hac84427d0bb2f7d3E',
}
PRODUCERS = {
    'scripts/dev/freeze_nc7_source.py': [(38, 49)],
    'scripts/dev/test_fast.sh': [(99, 120), (181, 206)],
    'scripts/dev/profile_world2_startup.py': [(23, 37), (59, 60)],
    'scripts/dev/sample_world2_startup.py': [(8, 18)],
    'Tests/BalloonSpaceTests/StartupRecoveryTests.swift': [(194, 199), (219, 224)],
    'scripts/dev/liquid_main.swift': [(571, 577), (627, 631), (659, 663), (731, 735)],
}

def sha(data):
    return hashlib.sha256(data).hexdigest()

def program_literal(program, address, length):
    """Translate one authorized code-data address without dumping unrelated strings."""
    magic, _, _, _, commands, _, _, _ = struct.unpack_from('<8I', program)
    assert magic == 0xfeedfacf, 'expected thin little-endian Mach-O64'
    offset = 32
    for _ in range(commands):
        command, size = struct.unpack_from('<II', program, offset)
        if command == 0x19:
            _, _, _, vmaddr, vmsize, fileoff, filesize, *_ = struct.unpack_from('<II16sQQQQIIII', program, offset)
            if vmaddr <= address and address + length <= vmaddr + filesize:
                start = fileoff + address - vmaddr
                return program[start:start + length].decode('ascii')
        offset += size
    raise ValueError('code-data address not file-backed')

def main():
    program = PROGRAM.read_bytes()
    assert sha(program) == EXPECTED_SHA, 'installed binary changed; do not reuse addresses'
    patterns_bytes = (ROOT / '.git-ai-ignore').read_bytes()
    patterns = [line.strip() for line in patterns_bytes.decode().splitlines()
                if line.strip() and not line.strip().startswith('#')]
    evidence = {
        'observed_at_utc': datetime.datetime.now(datetime.timezone.utc).isoformat(),
        'installed_program': str(PROGRAM),
        'installed_program_bytes': len(program),
        'installed_program_sha256': sha(program),
        'version_receipt': '../next-gitai-liveness/installed-version-attempt.json',
        'help_receipt': '../next-gitai-liveness/installed-help-attempt.json',
        'version': '1.4.49-trip (prior executable receipt; unchanged code hash)',
        'program_source_exact_identity_proven': False,
        'git_ai_executed': False,
        'global_state_or_configuration_read': False,
        'payload_read': False,
        'runtime_capture_test': False,
        'fixture_created': False,
        'git_ai_ignore_sha256': sha(patterns_bytes),
        'git_ai_ignore_patterns': patterns,
        'git_ai_ignore_has_leading_slash': any(line.startswith('/') for line in patterns),
        'loader_filename_literal': {
            'address': '0x100b1ec87', 'bytes': 14,
            'text': program_literal(program, 0x100b1ec87, 14),
        },
        'selected_installed_functions': {},
        'producer_source_evidence': {},
    }
    for name, symbol in SYMBOLS.items():
        argv = ['xcrun', 'llvm-objdump', '--macho', '--disassemble', '--dis-symname', symbol, str(PROGRAM)]
        result = subprocess.run(argv, capture_output=True, text=True, timeout=15, check=True)
        assert symbol + ':' in result.stdout, 'selected function missing: ' + name
        evidence['selected_installed_functions'][name] = {
            'symbol': symbol, 'argv': argv, 'exit_code': result.returncode,
            'disassembly': result.stdout.splitlines(), 'stderr': result.stderr,
        }
    for relative, ranges in PRODUCERS.items():
        data = (ROOT / relative).read_bytes()
        lines = data.decode().splitlines()
        evidence['producer_source_evidence'][relative] = {
            'sha256': sha(data),
            'excerpts': [{'first_line': first, 'last_line': last,
                          'lines': [{'line': i + 1, 'text': lines[i]}
                                    for i in range(first - 1, min(last, len(lines)))]}
                         for first, last in ranges],
        }
    output = HERE / 'installed-static-evidence.json'
    output.write_text(json.dumps(evidence, ensure_ascii=False, indent=2) + '\n')
    print(json.dumps({'output': str(output), 'functions': len(SYMBOLS),
                      'installed_sha256': sha(program), 'pattern_sha256': sha(patterns_bytes),
                      'leading_slash': evidence['git_ai_ignore_has_leading_slash'],
                      'runtime_capture_test': False}, indent=2))

if __name__ == '__main__':
    main()
