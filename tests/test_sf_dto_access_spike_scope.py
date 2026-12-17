"""Keep the DTO private-storage architecture probe test-only and isolated."""
import json
import re
import unittest
import xml.etree.ElementTree as ET
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
NS = "{http://soap.sforce.com/2006/04/metadata}"

class TestDtoAccessSpikeScope(unittest.TestCase):
    def test_manifest_only_includes_the_probe(self):
        cat = json.loads((ROOT / "config/salesforce-devops/catalog.json").read_text())
        pkg = cat["packages"]["dto-040-i1-spike"]
        self.assertEqual(pkg["allowed_types"], ["ApexClass"])
        self.assertEqual(pkg["test_level"], "RunSpecifiedTests")
        self.assertEqual(pkg["tests"], ["DTO_AccessSpikeTest"])
        manifest = ET.parse(ROOT / pkg["manifest"]).getroot()
        self.assertEqual(manifest.findtext(NS + "version"), "67.0")
        types = manifest.findall(NS + "types")
        self.assertEqual(len(types), 1)
        self.assertEqual(types[0].findtext(NS + "name"), "ApexClass")
        self.assertEqual([m.text for m in types[0].findall(NS + "members")],
                         ["DTO_AccessSpikeTest"])

    def test_probe_is_not_an_application_endpoint(self):
        apex = (ROOT / "force-app/main/default/classes/DTO_AccessSpikeTest.cls").read_text()
        self.assertRegex(apex, r"^@IsTest\s+private with sharing class DTO_AccessSpikeTest")
        self.assertNotRegex(apex, r"@AuraEnabled|@RestResource|SeeAllData\s*=\s*true|System\.enqueueJob\s*\(|new Http\s*\(")
        stages = re.findall(r"@IsTest static void stage(\d{2})", apex)
        self.assertEqual(stages, [f"{i:02}" for i in range(1,10)])
        self.assertIn("WITH USER_MODE", apex)
        self.assertIn("WITH SYSTEM_MODE", apex)
        self.assertIn("private without sharing class MediatedProbe", apex)
        self.assertIn("new MediatedProbe().readExecution", apex)
        self.assertIn("new MediatedProbe().readVersion", apex)

if __name__ == "__main__":
    unittest.main()
