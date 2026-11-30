#!/usr/bin/env python3
"""Semantic checks (OWL 2 RL + SHACL) of one semantic set of an epi-pipeline run.

    python3 framework/semantic/check.py <set> <spec.yaml> <run_dir> [--out=<dir>] [--assets=<dir>] [--root=<dir>]

<set> is 'protocol' (00_protocol/: question + data dictionary, before any data are processed) or
'package' (06_package/crate/: the published RO-Crate). Steps:
  1. knowledge graph (framework/semantic/kg.py), built from upstream sources, never by a stage;
  2. OWL 2 RL closure (owlrl) with the ontology (assets/ontology/epi.ttl);
  3. 'graph_consistent': the closure has no owl:Nothing member and no node in two disjoint
     classes (the counterpart of Z3's 'facts_consistent': an inconsistent graph proves nothing);
  4. SHACL (pySHACL) with the set's shapes, on the closed graph (no further inference);
  5. per targeted node shape: focus nodes, violations, passed. A shape with no focus nodes fails
     (vacuity guard), unless it carries epi:vacuousAllowed.
Writes to <out> (default <run_dir>/semantic):
  <set>.kg.nt        the asserted knowledge graph, sorted N-Triples (deterministic)
  <set>.report.ttl   the SHACL validation report
  <set>.json         per check: id, focus nodes, violations, passed; engine versions, hashes, nonce
Exit 0 only if every check passed. EPI_SEMANTIC_NONCE (set by the harness) is written to the
result so that a stale result is rejected. Exit 127 if rdflib/pySHACL/owlrl are not installed.
"""
import hashlib
import json
import os
import sys
import time

# never write bytecode into framework/: the harness hashes that folder (code digest)
sys.dont_write_bytecode = True

try:
    import owlrl
    import pyshacl
    import rdflib
    import yaml
    from rdflib import Graph, Namespace, URIRef
    from rdflib.namespace import OWL, RDF, RDFS
except ImportError as e:  # pragma: no cover
    print(f"semantic check needs python packages rdflib, pyshacl, owlrl, pyyaml: {e}")
    sys.exit(127)

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import kg  # noqa: E402

SH = Namespace("http://www.w3.org/ns/shacl#")
EPI = kg.EPI
SETS = {
    "protocol": {"shapes": ["protocol.ttl"]},
    "package": {"shapes": ["protocol.ttl", "package.ttl"]},
}


def md5(path):
    with open(path, "rb") as f:
        return hashlib.md5(f.read()).hexdigest()


def arg(args, name, default):
    for a in args:
        if a.startswith(f"--{name}="):
            return a.split("=", 1)[1]
    return default


def build(set_name, spec, run_dir, root, assets, sources):
    if set_name == "protocol":
        pdir = os.path.join(run_dir, "00_protocol")
        sources += ["00_protocol/question.json", "00_protocol/data_dictionary.json"]
        return kg.protocol_graph(pdir)
    crate = os.path.join(run_dir, "06_package", "crate")
    sources += ["06_package/crate/ro-crate-metadata.json", "06_package/crate/00_protocol/question.json",
                "06_package/crate/00_protocol/data_dictionary.json", "contracts.yaml", "input/spec.yaml", "manifest.json"]
    g = kg.crate_graph(crate, os.path.join(assets, "context", "ro-crate-1.2-subset.jsonld"))
    g += kg.protocol_graph(os.path.join(crate, "00_protocol"), kg.crate_table_iri(crate))
    with open(os.path.join(root, "contracts.yaml"), encoding="utf-8") as f:
        contracts = yaml.safe_load(f)
    manifest_path = os.path.join(run_dir, "manifest.json")
    manifest = json.load(open(manifest_path, encoding="utf-8")) if os.path.exists(manifest_path) else {}
    g += kg.contract_graph(contracts, spec, manifest)
    return g


def rdf_list(g, head):
    out = []
    while head and head != RDF.nil:
        out.append(g.value(head, RDF.first))
        head = g.value(head, RDF.rest)
    return out


def consistency(closed):
    """Problems in the OWL 2 RL closure: members of owl:Nothing, nodes in two disjoint classes."""
    problems = [f"{s} is a member of owl:Nothing" for s in closed.subjects(RDF.type, OWL.Nothing)]
    for adc in closed.subjects(RDF.type, OWL.AllDisjointClasses):
        members = rdf_list(closed, closed.value(adc, OWL.members))
        for i, a in enumerate(members):
            for b in members[i + 1:]:
                for x in set(closed.subjects(RDF.type, a)) & set(closed.subjects(RDF.type, b)):
                    problems.append(f"{x} is both {a} and {b} (declared disjoint)")
    for a, b in closed.subject_objects(OWL.disjointWith):
        for x in set(closed.subjects(RDF.type, a)) & set(closed.subjects(RDF.type, b)):
            problems.append(f"{x} is both {a} and {b} (declared disjoint)")
    return problems


def prefixes_of(shapes, decl_holder):
    pre = {}
    for d in shapes.objects(decl_holder, SH.declare):
        pre[str(shapes.value(d, SH.prefix))] = str(shapes.value(d, SH.namespace))
    return pre


def focus_nodes(shapes, ns, data):
    """Focus nodes of a node shape in the (closed) data graph; None if the shape has no target."""
    nodes, targeted = set(), False
    for c in shapes.objects(ns, SH.targetClass):
        targeted = True; nodes |= set(data.subjects(RDF.type, c))
    for n in shapes.objects(ns, SH.targetNode):
        targeted = True
        if (n, None, None) in data or (None, None, n) in data:
            nodes.add(n)
    for p in shapes.objects(ns, SH.targetSubjectsOf):
        targeted = True; nodes |= set(data.subjects(p, None))
    for p in shapes.objects(ns, SH.targetObjectsOf):
        targeted = True; nodes |= {o for o in data.objects(None, p) if not isinstance(o, rdflib.Literal)}
    for t in shapes.objects(ns, SH.target):
        targeted = True
        select = str(shapes.value(t, SH.select))
        pre = {}
        for holder in shapes.objects(t, SH.prefixes):
            pre.update(prefixes_of(shapes, holder))
        nodes |= {row[0] for row in data.query(select, initNs=pre)}
    return nodes if targeted else None


def shape_of_result(shapes, src):
    """The node shape a validation result belongs to (results of property shapes map to their parent)."""
    if (src, RDF.type, SH.NodeShape) in shapes:
        return src
    parent = shapes.value(predicate=SH.property, object=src)
    return parent if parent is not None else src


def local(n):
    s = str(n)
    return s.split("#")[-1] if "#" in s else s


def main(argv):
    if len(argv) < 3:
        print("usage: check.py <set> <spec.yaml> <run_dir> [--out=dir] [--assets=dir] [--root=dir]")
        return 4
    set_name, spec_path, run_dir = argv[0], argv[1], argv[2]
    root = arg(argv, "root", os.environ.get("EPI_ROOT", "."))
    assets = arg(argv, "assets", os.path.join(root, "framework", "semantic"))
    out = arg(argv, "out", os.path.join(run_dir, "semantic"))
    if set_name not in SETS:
        print(f"unknown semantic set: {set_name}")
        return 4
    os.makedirs(out, exist_ok=True)
    t0 = time.time()
    result = {"set": set_name, "nonce": os.environ.get("EPI_SEMANTIC_NONCE", ""),
              "created": time.strftime("%Y-%m-%dT%H:%M:%S%z"),
              "engine": {"rdflib": rdflib.__version__, "pyshacl": pyshacl.__version__,
                         "owlrl": getattr(owlrl, "__version__", "unknown"),
                         "inference": "OWL 2 RL (owlrl), then SHACL without further inference"},
              "passed": False, "errors": [], "checks": [], "sources": []}

    def finish(res):
        with open(os.path.join(out, f"{set_name}.json"), "w", encoding="utf-8") as f:
            json.dump(res, f, indent=2)
        n_bad = sum(not c["passed"] for c in res["checks"])
        print(f"semantic {set_name:<10} {'CONFORMS' if res['passed'] else 'FAILED'}  ({len(res['checks'])} checks, "
              f"{n_bad} failed{'; ' + '; '.join(res['errors']) if res['errors'] else ''})")
        return 0 if res["passed"] else 1

    spec = {}
    if os.path.exists(spec_path):
        with open(spec_path, encoding="utf-8") as f:
            spec = yaml.safe_load(f) or {}
    ont_path = os.path.join(assets, "ontology", "epi.ttl")
    shape_paths = [os.path.join(assets, "shapes", s) for s in SETS[set_name]["shapes"]]
    try:
        data = build(set_name, spec, run_dir, root, assets, result["sources"])
        ontology = Graph().parse(ont_path, format="turtle")
        shapes = Graph()
        for p in shape_paths:
            shapes.parse(p, format="turtle")
    except Exception as e:  # a graph that cannot be built is a failed check, never a pass
        result["errors"].append(f"knowledge graph: {type(e).__name__}: {e}")
        return finish(result)

    kg_file = os.path.join(out, f"{set_name}.kg.nt")
    kg.write_sorted_ntriples(data, kg_file)
    closed = Graph()
    for t in data:
        closed.add(t)
    for t in ontology:
        closed.add(t)
    n_asserted = len(closed)
    owlrl.DeductiveClosure(owlrl.OWLRL_Semantics, axiomatic_triples=False, datatype_axioms=False).expand(closed)
    result["triples"] = {"knowledge_graph": len(data), "with_ontology": n_asserted, "inferred": len(closed) - n_asserted}

    problems = consistency(closed)
    result["checks"].append({"id": "graph_consistent", "kind": "consistency",
                             "description": "The knowledge graph and the ontology are consistent under OWL 2 RL (vacuity guard).",
                             "focus_nodes": len(set(closed.subjects())), "violations": len(problems),
                             "passed": not problems, "messages": problems[:10]})

    conforms, report, _ = pyshacl.validate(closed, shacl_graph=shapes, inference="none", advanced=True,
                                           allow_warnings=True, abort_on_first=False)
    report.serialize(os.path.join(out, f"{set_name}.report.ttl"), format="turtle")
    per_shape, warnings = {}, {}
    for r in report.subjects(RDF.type, SH.ValidationResult):
        ns = shape_of_result(shapes, report.value(r, SH.sourceShape))
        msg = f"{report.value(r, SH.focusNode)}: {report.value(r, SH.resultMessage)}"
        bucket = warnings if report.value(r, SH.resultSeverity) != SH.Violation else per_shape
        bucket.setdefault(ns, []).append(msg)

    for ns in sorted(set(shapes.subjects(RDF.type, SH.NodeShape)), key=str):
        focus = focus_nodes(shapes, ns, closed)
        if focus is None:          # helper shape without a target: used by other shapes only
            continue
        viol = sorted(per_shape.get(ns, []))
        allowed = shapes.value(ns, EPI.vacuousAllowed)
        vacuous = len(focus) == 0 and allowed is None
        entry = {"id": local(ns), "kind": "shape", "description": str(shapes.value(ns, SH.description) or ""),
                 "focus_nodes": len(focus), "violations": len(viol), "warnings": len(warnings.get(ns, [])),
                 "passed": not viol and not vacuous, "messages": viol[:10] + sorted(warnings.get(ns, []))[:5]}
        if vacuous:
            entry["messages"].insert(0, "vacuous: the shape has no focus nodes in this graph")
        if len(focus) == 0 and allowed is not None:
            entry["vacuous_allowed"] = str(allowed)
        result["checks"].append(entry)

    result["shacl_conforms"] = bool(conforms)
    result["files"] = {"knowledge_graph": f"{set_name}.kg.nt", "report": f"{set_name}.report.ttl",
                       "ontology_md5": md5(ont_path), "shapes_md5": {os.path.basename(p): md5(p) for p in shape_paths},
                       "knowledge_graph_md5": md5(kg_file)}
    result["seconds"] = round(time.time() - t0, 2)
    result["passed"] = bool(conforms) and all(c["passed"] for c in result["checks"]) and not result["errors"]
    return finish(result)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
