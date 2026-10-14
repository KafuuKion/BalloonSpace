#!/usr/bin/env python3
"""Restore reviewed nonsecret extended attributes after extracting into an empty directory."""
import sys,json,base64,hashlib,os,ctypes
from pathlib import Path
libc=ctypes.CDLL(None,use_errno=True)
libc.getxattr.argtypes=[ctypes.c_char_p,ctypes.c_char_p,ctypes.c_void_p,ctypes.c_size_t,ctypes.c_uint32,ctypes.c_int];libc.getxattr.restype=ctypes.c_ssize_t
libc.setxattr.argtypes=[ctypes.c_char_p,ctypes.c_char_p,ctypes.c_void_p,ctypes.c_size_t,ctypes.c_uint32,ctypes.c_int];libc.setxattr.restype=ctypes.c_int
def check(n):
 if n<0:raise OSError(ctypes.get_errno(),os.strerror(ctypes.get_errno()))
 return n
def get(path,name):
 size=check(libc.getxattr(os.fsencode(path),name.encode(),None,0,0,1));buf=ctypes.create_string_buffer(size)
 got=check(libc.getxattr(os.fsencode(path),name.encode(),buf,size,0,1));return buf.raw[:got]
root=Path(sys.argv[1]).resolve()
data=json.loads((root/'__CONSOLIDATION_XATTRS__.json').read_text())
for item in data['items']:
 for entry in item['extended_attributes']:
  path=root/item['member_root'];path=path if entry['path']=='.' else path/entry['path']
  assert path.is_relative_to(root) and '..' not in path.parts
  for a in entry['attributes']:
    assert a['name'] in {'com.apple.FinderInfo','com.apple.TextEncoding','com.apple.macl','com.apple.provenance'}
    value=base64.b64decode(a['value_base64'],validate=True)
    assert hashlib.sha256(value).hexdigest()==a['sha256'] and len(value)==a['bytes']
    check(libc.setxattr(os.fsencode(path),a['name'].encode(),value,len(value),0,1))
    assert get(path,a['name'])==value
print('Extended attributes restored and verified.')
