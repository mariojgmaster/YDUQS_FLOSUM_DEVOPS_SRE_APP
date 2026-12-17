import importlib.util
import pathlib
import unittest
import xml.etree.ElementTree as ET

path=pathlib.Path(__file__).resolve().parents[1]/"scripts/ci/dto-admin-additive.py"
spec=importlib.util.spec_from_file_location("additive",path)
mod=importlib.util.module_from_spec(spec)
spec.loader.exec_module(mod)

def grant(field,edit="false"):
    return f"<fieldPermissions><editable>{edit}</editable><field>{field}</field><readable>true</readable></fieldPermissions>"

def xml(body):
    return ('<PermissionSet xmlns="http://soap.sforce.com/2006/04/metadata">'+body+'</PermissionSet>').encode()

def reviewed():
    return xml("".join(grant(field) for field in sorted(mod.FIELDS)))

BASE=grant("DTO_TestTarget__c.Enabled__c","true")+'<externalCredentialPrincipalAccesses><enabled>true</enabled><externalCredentialPrincipal>LOCAL-PRINCIPAL</externalCredentialPrincipal></externalCredentialPrincipalAccesses><label>DTO Test Admin</label><objectPermissions><allowRead>true</allowRead><object>DTO_TestExecution__c</object></objectPermissions>'

class TestDTOAdminAdditive(unittest.TestCase):
    def test_preserves_local_principal_and_adds_only_three(self):
        before=xml(BASE)
        result,count=mod.merge(before,reviewed())
        self.assertEqual(3,count)
        self.assertEqual(mod.other(mod.parse(before)),mod.other(mod.parse(result)))
        self.assertEqual(mod.FIELDS,set(mod.selected(mod.parse(result))))
        self.assertIn(b"LOCAL-PRINCIPAL",result)
    def test_idempotent(self):
        before=xml(BASE+"".join(grant(f) for f in sorted(mod.FIELDS)))
        result,count=mod.merge(before,reviewed())
        self.assertEqual(0,count)
        self.assertEqual(mod.canonical(mod.parse(before)),mod.canonical(mod.parse(result)))
    def test_does_not_downgrade_existing_edit(self):
        with self.assertRaises(ValueError):
            mod.merge(xml(BASE+grant(sorted(mod.FIELDS)[0],"true")),reviewed())
    def test_rejects_missing_object_access(self):
        with self.assertRaises(ValueError):
            mod.merge(xml(grant("DTO_TestTarget__c.Enabled__c")),reviewed())
    def test_rejects_unreviewed_scope(self):
        with self.assertRaises(ValueError):
            mod.merge(xml(BASE),xml(""))
