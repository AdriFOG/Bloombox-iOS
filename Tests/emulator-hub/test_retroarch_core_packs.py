import hashlib
import importlib.util
from pathlib import Path
import struct
import tempfile
import unittest

spec = importlib.util.spec_from_file_location(
    "retroarch_core_packs", Path(__file__).resolve().parents[2] / "Scripts/retroarch_core_packs.py"
)
packs = importlib.util.module_from_spec(spec)
spec.loader.exec_module(packs)


def fixture(platform=2, cpu=0x0100000c, command_size=24):
    return (struct.pack("<8I", 0xfeedfacf, cpu, 0, 6, 1, 24, 0, 0) +
            struct.pack("<6I", 0x32, command_size, platform, 0, 0, 0))


class CorePacks(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.addCleanup(self.directory.cleanup)
        self.root = Path(self.directory.name) / "RetroArch"
        apple = self.root / "pkg/apple"
        project = apple / "RetroArch_iOS13.xcodeproj/project.pbxproj"
        project.parent.mkdir(parents=True)
        project.write_text("// test")
        self.modules = apple / "iOS/modules"
        self.modules.parent.mkdir()
        self.core = self.root.parent / "easyrpg_libretro.dylib"
        self.core.write_bytes(fixture())
        self.digest = hashlib.sha256(fixture()).hexdigest()

    def test_exact_selection_and_shared_game_boy_profile(self):
        self.assertEqual(set(packs.PACKS), {"easyrpg", "nds", "snes", "nes", "gba", "gb-gbc", "n64"})
        self.assertEqual(packs.PACKS["gb-gbc"][1], ("Game Boy", "Game Boy Color"))

    def test_stage_only_one_and_prevent_overwrite(self):
        result = packs.stage("easyrpg", self.core, self.digest, self.root)
        self.assertEqual(result["state"], "staged-not-signed-not-tested")
        self.assertEqual(list(self.modules.iterdir()), [self.modules / self.core.name])
        self.assertEqual((self.modules / self.core.name).read_bytes(), fixture())
        with self.assertRaises(ValueError):
            packs.stage("easyrpg", self.core, self.digest, self.root)

    def test_reject_wrong_core_name_or_digest_without_writes(self):
        for pack, digest in (("nds", self.digest), ("easyrpg", "0" * 64), ("psp", self.digest)):
            with self.assertRaises(ValueError):
                packs.stage(pack, self.core, digest, self.root)
        self.assertFalse(self.modules.exists())

    def test_reject_wrong_device_or_corrupt_commands(self):
        for payload in (fixture(7), fixture(1), fixture(cpu=0x01000007), fixture(command_size=8), fixture()[:31]):
            with self.assertRaises(ValueError):
                packs.verify_ios_dylib(payload)

    def test_reject_symlinked_destination(self):
        elsewhere = self.root.parent / "elsewhere"
        elsewhere.mkdir()
        self.modules.symlink_to(elsewhere, target_is_directory=True)
        with self.assertRaises(ValueError):
            packs.stage("easyrpg", self.core, self.digest, self.root)
        self.assertFalse(list(elsewhere.iterdir()))


if __name__ == "__main__":
    unittest.main()
