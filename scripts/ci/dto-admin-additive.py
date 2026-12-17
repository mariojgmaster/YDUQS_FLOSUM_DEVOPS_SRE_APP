#!/usr/bin/env python3
"""Add only reviewed DTO read grants to current org metadata, never publish it."""
import argparse
import collections
import importlib.util
import pathlib
import sys
import xml.etree.ElementTree as ET

HERE=pathlib.Path(__file__).resolve().parent
spec=importlib.util.spec_from_file_location("policy", HERE/"sf-kit-v2-policy.py")
policy=importlib.util.module_from_spec(spec)
spec.loader.exec_module(policy)
NS=policy.NS
ET.register_namespace("",NS[1:-1])
PACKAGE="dto-alpha31-admin"
NAME="DTO_Test_Admin"
FIELDS={f"DTO_TestExecution__c.{x}" for x in ("TestLevel__c","ExecutionPhase__c","CollectCoverage__c")}
MEMBERS={"PermissionSet":[NAME]}

def require(ok):
    if not ok:
        raise ValueError("unsafe or unexpected permission delta")

def parse(raw):
    root=ET.fromstring(raw)
    require(root.tag==NS+"PermissionSet" and not root.attrib)
    return root

def selected(root):
    found={}
    for node in root.findall(NS+"fieldPermissions"):
        key=node.findtext(NS+"field")
        if key in FIELDS:
            require(key not in found)
            found[key]=node
    return found

def canonical(node):
    # Ignore whitespace and collection order, never ignore permission values.
    return (node.tag,tuple(sorted(node.attrib.items())),(node.text or "").strip(),
            tuple(sorted(canonical(child) for child in node)))

def other(root):
    return collections.Counter(canonical(node) for node in root
        if not (node.tag==NS+"fieldPermissions" and node.findtext(NS+"field") in FIELDS))

def check_grant(node):
    require(len(node)==3 and node.findtext(NS+"readable")=="true"
            and node.findtext(NS+"editable")=="false"
            and {child.tag for child in node}=={NS+"field",NS+"readable",NS+"editable"})

def merge(remote,candidate):
    old=parse(remote)
    reviewed=parse(candidate)
    desired=selected(reviewed)
    require(set(desired)==FIELDS)
    for node in desired.values():
        check_grant(node)
    previous=selected(old)
    # Don't silently revoke edit rights or overwrite an unexpected grant.
    for node in previous.values():
        check_grant(node)
    before=other(old)
    # Ensure the execution object already has read access; no CRUD escalation.
    objects=[node for node in old.findall(NS+"objectPermissions")
             if node.findtext(NS+"object")=="DTO_TestExecution__c"]
    require(len(objects)==1 and objects[0].findtext(NS+"allowRead")=="true")
    missing=sorted(FIELDS-set(previous))
    for field in missing:
        entries=list(old)
        positions=[i for i,node in enumerate(entries) if node.tag==NS+"fieldPermissions"]
        require(bool(positions))
        old.insert(positions[-1]+1,ET.fromstring(ET.tostring(desired[field])))
    require(other(old)==before and set(selected(old))==FIELDS)
    return ET.tostring(old,encoding="utf-8",xml_declaration=True),len(missing)

def ps_file(files):
    policy.verify_payload(files,MEMBERS)
    paths=[p for p in files if p!="package.xml"]
    require(len(paths)==1)
    return paths[0],files[paths[0]]

def main():
    p=argparse.ArgumentParser()
    p.add_argument("action",choices=("prepare","unchanged","verify"))
    p.add_argument("--remote",required=True)
    p.add_argument("--candidate",required=True)
    p.add_argument("--baseline",required=True)
    a=p.parse_args()
    _,members=policy.verify_config(PACKAGE)
    require(members==MEMBERS)
    cpath=pathlib.Path(a.candidate)
    candidate_name,candidate=ps_file(policy.from_dir(cpath))
    _,remote=ps_file(policy.from_zip(pathlib.Path(a.remote)))
    baseline=pathlib.Path(a.baseline)
    if a.action=="prepare":
        result,missing=merge(remote,candidate)
        baseline.write_bytes(remote)
        (cpath/candidate_name).write_bytes(result)
        print(f"DTO_ADMIN_ADDITIVE_PREPARED: missing_read_grants={missing}; other_entries_preserved=true")
    elif a.action=="unchanged":
        require(canonical(parse(remote))==canonical(parse(baseline.read_bytes())))
        print("DTO_ADMIN_NO_CONCURRENT_DRIFT")
    else:
        require(other(parse(remote))==other(parse(baseline.read_bytes())))
        grants=selected(parse(remote))
        require(set(grants)==FIELDS)
        for node in grants.values():
            check_grant(node)
        print("DTO_ADMIN_POSTCHECK_OK: all_three_read_grants=true; other_entries_preserved=true")

if __name__=="__main__":
    try:
        main()
    except Exception:
        # Remote XML and raw errors may contain organization-specific access metadata.
        print("::error title=DTO_ADMIN_PRESERVATION_BLOCKED::Cannot prove safe additive permission change; inspect privately.")
        sys.exit(1)
