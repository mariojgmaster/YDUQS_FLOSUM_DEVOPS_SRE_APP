"""Safe DTO synthetic test diagnostics; no raw Salesforce content."""
import importlib.util
import json
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location("safe", ROOT / "scripts/ci/sf-deploy-safe-diagnostic.py")
safe = importlib.util.module_from_spec(spec)
spec.loader.exec_module(safe)

class SnapshotDiagnostics(unittest.TestCase):
    def test_known_error_and_reviewed_lines_without_raw_data(self):
        item = {"name":"DTO_SnapshotPageStoreTest","methodName":"roundTripPrivateCrossUserMultipleChunks",
                "message":"DTO_PAGE_UNAVAILABLE sensitive-value-00D000000000001",
                "stackTrace":"Class.DTO_SnapshotPageStore.decode: line 10, column 1\nClass.DTO_SnapshotPageStoreTest.roundTripPrivateCrossUserMultipleChunks: line 20, column 1\nClass.PrivateOrgClass.secret: line 5, column 1"}
        p = {"result":{"status":"Failed","details":{"runTestResult":{"failures":[item]}}}}
        r = safe.detailed_report(json.dumps(p),1,"DRY_RUN",{"DTO_SnapshotPageStoreTest","DTO_SnapshotPageStore"},ROOT)
        f = r["failures"][0]
        self.assertEqual("PAGE_UNAVAILABLE",f["synthetic_failure_code"])
        self.assertEqual(10,f["synthetic_store_line"])
        self.assertEqual(20,f["synthetic_test_line"])
        self.assertNotIn("sensitive-value",json.dumps(r))
        self.assertNotIn("PrivateOrgClass",json.dumps(r))
        self.assertNotIn("stackTrace",json.dumps(r))
        denied=safe.detailed_report(json.dumps(p),1,"DRY_RUN",{"DTO_SnapshotPageStoreTest"},ROOT)
        self.assertNotIn("synthetic_failure_code",denied["failures"][0])


    def test_shared_history_safe_lines_only_for_reviewed_package(self):
        item = {"name":"DTO_ExecutionControllerTest","methodName":"branchLauncherProjectsOnlyOwnScopedRuns",
                "message":"System.SObjectException: Private_Data_001XYZ",
                "stackTrace":"Class.DTO_SharedHistory.summary: line 55, column 1\nClass.DTO_ExecutionControllerTest.branchLauncherProjectsOnlyOwnScopedRuns: line 20, column 1\nClass.HiddenOrgClass.Secret: line 7, column 1"}
        p = {"result":{"status":"Failed","details":{"runTestResult":{"failures":[item]}}}}
        allowed={"DTO_ExecutionControllerTest","DTO_ExecutionController","DTO_SharedHistory"}
        r=safe.detailed_report(json.dumps(p),1,"DRY_RUN",allowed,ROOT)
        f=r["failures"][0]
        self.assertEqual("SOBJECT",f["synthetic_failure_code"])
        self.assertEqual(55,f["shared_history_line"])
        self.assertEqual(20,f["synthetic_test_line"])
        self.assertNotIn("Private_Data",json.dumps(r))
        self.assertNotIn("HiddenOrgClass",json.dumps(r))

if __name__=="__main__": unittest.main()
