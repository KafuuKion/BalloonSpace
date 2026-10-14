#!/usr/bin/env python3
"""Restore reviewed namespaced attrs on an extracted copy and verify exact values."""
import base64, ctypes, hashlib, json, os, sys
from pathlib import Path
root = Path(sys.argv[1]).resolve()
metadata = json.loads((root / '__CONSOLIDATION_XATTRS__.json').read_text())
lib = ctypes.CDLL(None, use_errno=True)
lib.getxattr.argtypes = [ctypes.c_char_p, ctypes.c_char_p, ctypes.c_void_p, ctypes.c_size_t, ctypes.c_uint32, ctypes.c_int]
lib.getxattr.restype = ctypes.c_ssize_t
lib.setxattr.argtypes = [ctypes.c_char_p, ctypes.c_char_p, ctypes.c_void_p, ctypes.c_size_t, ctypes.c_uint32, ctypes.c_int]
lib.setxattr.restype = ctypes.c_int
def check(n):
    if n < 0:
        raise OSError(ctypes.get_errno(), os.strerror(ctypes.get_errno()))
    return n
def get(path, name):
    size = check(lib.getxattr(os.fsencode(path), name.encode(), None, 0, 0, 1))
    buf = ctypes.create_string_buffer(size)
    got = check(lib.getxattr(os.fsencode(path), name.encode(), buf, size, 0, 1))
    return buf.raw[:got]
for item in metadata['items']:
    base = (root / item['member_root']).resolve()
    assert base.is_relative_to(root)
    for entry in item['extended_attributes']:
        path = base if entry['path'] == '.' else (base / entry['path']).resolve()
        assert path.is_relative_to(root)
        for attr in entry['attributes']:
            assert attr['name'] == 'com.apple.macl'
            value = base64.b64decode(attr['value_base64'], validate=True)
            assert len(value) == attr['bytes']
            assert hashlib.sha256(value).hexdigest() == attr['sha256']
            check(lib.setxattr(os.fsencode(path), attr['name'].encode(), value, len(value), 0, 1))
            restored = get(path, attr['name'])
            assert restored == value
print('Reviewed opaque metadata restored and verified by exact length and SHA-256.')
