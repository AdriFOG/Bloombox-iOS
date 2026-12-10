"""Execute the production C copy routine on benign fixtures; inspect Swift wiring.
Apple file protection/coordinator and UI lifecycle still need native validation.
"""
from pathlib import Path
import ctypes
import os
import subprocess
import tempfile
root = Path(__file__).resolve().parents[2]
with tempfile.TemporaryDirectory() as tmp:
    base = Path(tmp)
    wrapper = base / 'wrapper.c'
    wrapper.write_text('#include "ShareStagingCopy.h"\nint copy_fixture(const char *a,const char *b,long long n){return bb_share_copy(a,b,n);}\n')
    library = base / 'copy.so'
    subprocess.run(['cc', '-shared', '-fPIC', '-Wall', '-Wextra', '-Werror', '-I', str(root / 'ShareExtension'), str(wrapper), '-o', str(library)], check=True)
    copy = ctypes.CDLL(str(library)).copy_fixture
    copy.argtypes = [ctypes.c_char_p, ctypes.c_char_p, ctypes.c_longlong]
    copy.restype = ctypes.c_int
    source, target = base / 'source', base / 'target'
    data = bytes(range(256)) * 1024
    source.write_bytes(data)
    def attempt(path=source, limit=len(data)):
        target.write_bytes(b'')
        target.chmod(0o600)
        return copy(os.fsencode(path), os.fsencode(target), limit)
    assert attempt() == 0 and target.read_bytes() == data and source.read_bytes() == data
    assert (target.stat().st_mode & 0o777) == 0o600
    assert attempt(limit=len(data)-1) != 0 and target.read_bytes() == b''
    link = base / 'symlink'
    link.symlink_to(source)
    assert attempt(link) != 0
    hard = base / 'hardlink'
    os.link(source, hard)
    assert attempt(hard) != 0
    hard.unlink()
    assert attempt(base) != 0
    fifo = base / 'fifo'
    os.mkfifo(fifo)
    assert attempt(fifo) != 0
    target.unlink()
    target.symlink_to(source)
    assert copy(os.fsencode(source), os.fsencode(target), len(data)) != 0
    assert source.read_bytes() == data
    target.unlink()
    source.write_bytes(b'')
    assert attempt(limit=0) == 0 and target.read_bytes() == b''
print('PASS: production copy routine: contents, limits, permissions, empty files, symlinks, hardlinks, folders, FIFO, unchanged originals.')
models = (root / 'ShareExtension/ShareModels.swift').read_text()
vm = (root / 'ShareExtension/ShareExtensionViewModel.swift').read_text()
stage = (root / 'ShareExtension/ShareStaging.swift').read_text()
assert 'return .file(try ShareStaging.copy(url))' in models
assert 'return .url(url)' in models
assert 'ShareStaging.discard(file)' in vm and 'payloadTask?.cancel()' in vm
assert vm.count('payloadHandedOff = true') == 3
assert 'FileProtectionType.complete' in stage and 'isExcludedFromBackup = true' in stage
assert 'now.timeIntervalSince(created) >= lifetime' in stage and 'UUID(uuidString:' in stage
assert 'defer { if !retained' in stage and 'Task.checkCancellation()' in stage
print('PASS: static staging wiring, cancellation, retained handoffs and expiration contract (not native execution).')
