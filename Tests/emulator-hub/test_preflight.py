import hashlib, plistlib, tempfile, unittest, zipfile, sys
from pathlib import Path
from preflight import inspect, verify, Rejected
class PreflightTests(unittest.TestCase):
    def setUp(self):
        self.tmp=tempfile.TemporaryDirectory(); self.addCleanup(self.tmp.cleanup)
        self.p=Path(self.tmp.name)/'fixture.ipa'
    def archive(self, extras=(), bundle='org.example.fixture', exe='Engine'):
        with zipfile.ZipFile(self.p,'w') as z:
            z.writestr('Payload/Engine.app/Info.plist',plistlib.dumps({'CFBundleIdentifier':bundle,'CFBundleExecutable':exe}))
            z.writestr('Payload/Engine.app/Engine',b'non-executable synthetic fixture')
            for k,v in extras:z.writestr(k,v)
        return hashlib.sha256(self.p.read_bytes()).hexdigest()
    def test_container_only(self):
        self.assertEqual(inspect(self.p,self.archive(),'org.example.fixture'),'Payload/Engine.app')
    def test_mismatch(self):
        self.archive()
        with self.assertRaises(Rejected):inspect(self.p,'0'*64,'org.example.fixture')
    def test_no_digest(self):
        self.archive()
        with self.assertRaises(Rejected):inspect(self.p,'','org.example.fixture')
    def test_bundle(self):
        with self.assertRaises(Rejected):inspect(self.p,self.archive(),'org.other.app')
    def test_traversal(self):
        with self.assertRaises(Rejected):inspect(self.p,self.archive([('../outside',b'x')]),'org.example.fixture')
    def test_dylib(self):
        with self.assertRaises(Rejected):inspect(self.p,self.archive([('Payload/Engine.app/core.dylib',b'x')]),'org.example.fixture')
    def test_executable(self):
        with self.assertRaises(Rejected):inspect(self.p,self.archive(exe='../Engine'),'org.example.fixture')
    def test_duplicate_case(self):
        with self.assertRaises(Rejected):inspect(self.p,self.archive([('Payload/Engine.app/engine',b'x')]),'org.example.fixture')
    def test_multiple_apps(self):
        with self.assertRaises(Rejected):inspect(self.p,self.archive([('Payload/Other.app/Info.plist',b'x')]),'org.example.fixture')
    def test_symlink(self):
        i=zipfile.ZipInfo('Payload/Engine.app/link'); i.create_system=3; i.external_attr=(0o120777<<16)
        with self.assertRaises(Rejected):inspect(self.p,self.archive([(i,b'/tmp/outside')]),'org.example.fixture')
    @unittest.skipIf(sys.platform=='darwin','Linux only negative platform gate')
    def test_never_claims_signed_on_linux(self):
        with self.assertRaisesRegex(Rejected,'NOT verified'):verify(self.p,self.archive(),'org.example.fixture','ABCDEFGHIJ')
    def test_no_signing_identity(self):
        with self.assertRaisesRegex(Rejected,'Team ID'):verify(self.p,self.archive(),'org.example.fixture','')
if __name__=='__main__':unittest.main()
