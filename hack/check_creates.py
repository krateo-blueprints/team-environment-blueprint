#!/usr/bin/env python3
"""Checks Chart.yaml's krateo.io/creates against a rendered manifest (PUBLISHING.md rule 20).

usage: check_creates.py CHART_YAML RENDER_YAML     |     check_creates.py --self-test

The declared set (one `<group>/<Kind>: <description>` per line, the core group written `core`) must equal the
set of distinct group/Kind in the render, except documents carrying a helm.sh/hook annotation. Drift fails and
names each side. A malformed or duplicate line, and an empty render, fail too: a check that found nothing must not
read as a match. The chart's own render needs the two required repository values, so the caller supplies them.
"""
import sys

import yaml


def declared(chart_text):
    chart = yaml.safe_load(chart_text)
    raw = (chart.get("annotations") or {}).get("krateo.io/creates")
    errors, kinds = [], {}
    if not raw:
        return kinds, ["Chart.yaml declares no krateo.io/creates"]
    for line in raw.splitlines():
        if not line.strip():
            continue
        key, sep, desc = line.partition(": ")
        if not sep or "/" not in key or not desc.strip() or len(desc) > 80:
            errors.append(f"malformed line (want '<group>/<Kind>: <description of at most 80 characters>'): {line!r}")
            continue
        if key in kinds:
            errors.append(f"duplicate: {key}")
        kinds[key] = desc
    return kinds, errors


def rendered(render_text):
    kinds = set()
    for doc in yaml.safe_load_all(render_text):
        if not doc:
            continue
        if "helm.sh/hook" in ((doc.get("metadata") or {}).get("annotations") or {}):
            continue
        group = doc["apiVersion"].split("/")[0] if "/" in doc["apiVersion"] else "core"
        kinds.add(f"{group}/{doc['kind']}")
    return kinds


def check(chart_text, render_text):
    want, errors = declared(chart_text)
    got = rendered(render_text)
    if not got:
        errors.append("the render holds no documents")
    errors += [f"declared, not rendered: {k}" for k in sorted(set(want) - got)]
    errors += [f"rendered, not declared: {k}" for k in sorted(got - set(want))]
    return errors


def self_test():
    chart = "annotations:\n  krateo.io/creates: |-\n    apps/Deployment: A workload\n    core/Service: An address\n"
    render = "apiVersion: apps/v1\nkind: Deployment\n---\napiVersion: v1\nkind: Service\n"
    assert check(chart, render) == [], "a matching declaration must pass"
    assert check(chart, render + "---\napiVersion: v1\nkind: Secret\n") == ["rendered, not declared: core/Secret"]
    assert check(chart, "apiVersion: apps/v1\nkind: Deployment\n") == ["declared, not rendered: core/Service"]
    hooked = "---\napiVersion: v1\nkind: Secret\nmetadata:\n  annotations:\n    helm.sh/hook: pre-install\n"
    assert check(chart, render + hooked) == [], "a hook is not what an install leaves behind"
    assert check(chart, "") == ["the render holds no documents", "declared, not rendered: apps/Deployment",
                                "declared, not rendered: core/Service"]
    assert check(chart.replace("core/Service", "apps/Deployment"), render)[0].startswith("duplicate")
    assert check(chart.replace("core/Service: An address", "Service"), render)[0].startswith("malformed")
    assert check("annotations: {}\n", render)[0] == "Chart.yaml declares no krateo.io/creates"
    print("check_creates self-test ok")


if __name__ == "__main__":
    if sys.argv[1:] == ["--self-test"]:
        self_test()
        sys.exit(0)
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    errs = check(open(sys.argv[1]).read(), open(sys.argv[2]).read())
    for e in errs:
        print(f"::error::{e}")
    if errs:
        sys.exit(1)
    print("krateo.io/creates equals the render")
