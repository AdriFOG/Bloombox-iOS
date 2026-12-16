"""Offline preflight for a future, separately signed engine IPA. Never installs.
Expected digest, bundle and Team ID must come from a separately trusted release
record, not metadata inside the IPA. Passing is not proof of runtime compatibility.
"""
import hashlib, os, plistlib, re, stat, subprocess, sys, tempfile, zipfile
from pathlib import Path, PurePosixPath

MAX_IPA_BYTES = 750 * 1024 * 1024
MAX_EXPANDED_BYTES = 1536 * 1024 * 1024

class Rejected(ValueError): pass

def inspect(ipa, expected_sha, bundle_id):
    if not re.fullmatch(r'[0-9a-f]{64}', expected_sha):
        raise Rejected('Missing trusted SHA-256')
    if not re.fullmatch(r'[A-Za-z0-9.-]{1,200}', bundle_id):
        raise Rejected('Invalid expected bundle ID')
    with open(ipa, 'rb') as f:
        if not stat.S_ISREG(os.fstat(f.fileno()).st_mode) or os.fstat(f.fileno()).st_size > MAX_IPA_BYTES:
            raise Rejected('Unsupported file or IPA limit exceeded')
        if hashlib.file_digest(f, 'sha256').hexdigest() != expected_sha:
            raise Rejected('SHA-256 mismatch')
    with zipfile.ZipFile(ipa) as z:
        entries = z.infolist()
        if len(entries) > 20000 or sum(i.file_size for i in entries) > MAX_EXPANDED_BYTES:
            raise Rejected('Archive limit exceeded')
        names = set()
        for item in entries:
            parts = item.filename.rstrip('/').split('/')
            if item.filename.startswith('/') or '\\' in item.filename or any(p in ('', '.', '..') for p in parts) or any(ord(c)<32 for c in item.filename):
                raise Rejected('Unsafe archive path')
            normal = item.filename.rstrip('/').casefold()
            if normal in names: raise Rejected('Duplicate archive path')
            names.add(normal)
            if stat.S_ISLNK(item.external_attr >> 16): raise Rejected('Symlink rejected')
            if item.flag_bits & 1: raise Rejected('Encrypted archive')
        infos = [n for n in z.namelist() if re.fullmatch(r'Payload/[^/]+\.app/Info\.plist', n)]
        if len(infos) != 1: raise Rejected('Expected exactly one application')
        if z.getinfo(infos[0]).file_size > 1024*1024: raise Rejected('Info.plist too large')
        info = plistlib.loads(z.read(infos[0]))
        if info.get('CFBundleIdentifier') != bundle_id: raise Rejected('Bundle identity mismatch')
        executable = info.get('CFBundleExecutable', '')
        if not re.fullmatch(r'[A-Za-z0-9_.-]+', executable) or executable in ('.','..'):
            raise Rejected('Unsafe executable')
        root = str(PurePosixPath(infos[0]).parent)
        if root+'/'+executable not in z.namelist(): raise Rejected('Missing executable')
        if any(n.endswith(('.dylib','.so')) for n in z.namelist()):
            raise Rejected('Loose dynamic libraries are not accepted by this prototype')
        return root

def verify(ipa, expected_sha, bundle_id, team):
    root = inspect(ipa, expected_sha, bundle_id)
    if not re.fullmatch(r'[A-Z0-9]{10}', team): raise Rejected('Missing trusted Team ID')
    if sys.platform != 'darwin': raise Rejected('Signature NOT verified: macOS codesign required')
    with tempfile.TemporaryDirectory(prefix='bb-engine-check-') as tmp:
        with zipfile.ZipFile(ipa) as z: z.extractall(tmp)
        app = str(Path(tmp)/root)
        requirement = 'anchor apple generic and certificate leaf[subject.OU] = "'+team+'"'
        # Strict Apple-anchored identity check: never accepts an ad-hoc signature.
        subprocess.run(['/usr/bin/codesign','--verify','--deep','--strict','-R',requirement,app],check=True)
    return 'Integrity and expected signer verified; runtime/iPhone compatibility NOT tested'

if __name__ == '__main__':
    import argparse
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('ipa'); p.add_argument('--sha256',required=True)
    p.add_argument('--bundle-id',required=True); p.add_argument('--team-id',required=True)
    a=p.parse_args()
    try: print(verify(a.ipa,a.sha256,a.bundle_id,a.team_id))
    except (Rejected, OSError, ValueError, zipfile.BadZipFile, subprocess.CalledProcessError) as e:
        print('BLOCKED: '+str(e),file=sys.stderr); sys.exit(2)
