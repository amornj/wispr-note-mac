import json
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "scripts"))
import signing

DEV = {"sha1": "A" * 40, "name": "Apple Development: Example (PERSONID)"}
DIST = {"sha1": "B" * 40, "name": "Developer ID Application: Example (TEAMID)"}

class SigningTests(unittest.TestCase):
    def setUp(self):
        self.directory = tempfile.TemporaryDirectory()
        self.addCleanup(self.directory.cleanup)
        self.pin = Path(self.directory.name) / "Local.signing.json"
        self.patch = patch.object(signing, "PIN", self.pin)
        self.patch.start(); self.addCleanup(self.patch.stop)

    def choose(self, identities, requested=None, distribution=False):
        with patch.object(signing, "identities", return_value=identities), \
             patch.object(signing, "output", return_value="public certificate"), \
             patch.object(signing.subprocess, "check_output", return_value="subject=CN=Example,OU=TEAMID,O=Example\n"):
            return signing.select_identity(requested, distribution)

    def test_missing_identity_fails_without_adhoc_fallback(self):
        with self.assertRaises(RuntimeError): self.choose([])
        self.assertFalse(self.pin.exists())

    def test_pinned_identity_missing_does_not_pick_another(self):
        self.pin.write_text(json.dumps(DEV))
        with self.assertRaisesRegex(RuntimeError, "pinned signing identity is unavailable"):
            self.choose([DIST])

    def test_new_developer_id_does_not_silently_change_pinned_development_identity(self):
        self.pin.write_text(json.dumps(DEV))
        identity, _ = self.choose([DEV, DIST])
        self.assertEqual(identity["sha1"], DEV["sha1"])

    def test_first_build_prefers_developer_id(self):
        identity, previous = self.choose([DEV, DIST])
        self.assertEqual(identity["sha1"], DIST["sha1"])
        self.assertEqual(identity["kind"], "developer-id")
        self.assertEqual(identity["team"], "TEAMID")
        self.assertIsNone(previous)

    def test_ambiguous_identities_require_explicit_choice(self):
        with self.assertRaises(RuntimeError):
            self.choose([DIST, {"sha1": "C" * 40, "name": "Developer ID Application: Other (OTHERID)"}])

    def test_distribution_rejects_development_identity(self):
        with self.assertRaisesRegex(RuntimeError, "Public distribution requires"):
            self.choose([DEV], distribution=True)

    def test_explicit_identity_migration_is_supported(self):
        self.pin.write_text(json.dumps(DEV))
        identity, previous = self.choose([DEV, DIST], requested=DIST["sha1"], distribution=True)
        self.assertEqual(identity["sha1"], DIST["sha1"])
        self.assertEqual(previous["sha1"], DEV["sha1"])

if __name__ == "__main__": unittest.main()
