import importlib.util
import json
import pathlib
import unittest

path=pathlib.Path(__file__).resolve().parents[1]/"scripts/ci/sf-deploy-safe-diagnostic.py"
spec=importlib.util.spec_from_file_location("safe_diag",path)
mod=importlib.util.module_from_spec(spec)
spec.loader.exec_module(mod)

class TestCoverageDiagnostic(unittest.TestCase):
    def test_names_limited_to_reviewed_members(self):
        payload={"result":{"status":"Failed","details":{"runTestResult":{"codeCoverageWarnings":[
            {"name":"DTO_CoverageArchive","message":"PRIVATE_DETAIL"},
            {"name":"PRIVATE_CLASS","message":"PRIVATE_DETAIL"}
        ]}}}}
        report=mod.detailed_report(json.dumps(payload),1,"DRY_RUN",{"DTO_CoverageArchive"})
        self.assertEqual([{"reviewed_component":"DTO_CoverageArchive"},{"reviewed_component":"<unlisted>"}],report["coverage_warnings"])
        self.assertNotIn("PRIVATE",json.dumps(report))
