"""Knowledge graph of one epi-pipeline run (rung 3 of the ladder: taxonomy -> ontology -> knowledge graph -> guardrails).

Built by the framework, never by a stage, from upstream sources:
  - protocol_graph(): the research question (00_protocol/question.json) and the data dictionary
    (00_protocol/data_dictionary.json) as RDF in the epi ontology, with SKOS code lists for
    categorical variables;
  - crate_graph():    the RO-Crate metadata (ro-crate-metadata.json, JSON-LD) read with a local
    subset of the RO-Crate 1.2 context, so no network access is needed;
  - contract_graph(): which instruments are stage skills, validators, the prover and the shape
    checker (contracts.yaml), and which stage runs need a human approval (spec + manifest).

All crate-relative identifiers are resolved against one fixed base IRI (BASE), so the same file
gives the same graph in the run folder and in the published crate. The IRIs the knowledge graph
mints for PECO elements and variables are the ones the crate uses (#peco/..., #var/<file>/<col>),
so the crate's description and the protocol's definition of a thing land on one node.
"""
import json
import os
from urllib.parse import quote

from rdflib import Graph, Literal, Namespace, URIRef
from rdflib.namespace import RDF, SKOS, XSD

BASE = "https://crate.invalid/"   # reserved TLD: crate-local identifiers, never dereferenced
EPI = Namespace("https://albertjanvanhoek.github.io/hackathon/epi#")
SCHEMA = Namespace("http://schema.org/")

TOGGLES = ("contract_check", "validator", "z3", "semantic", "integrity")   # architecture.yaml: toggle

PECO = {  # question.json key -> (crate id suffix, class)
    "population": ("population", EPI.Population),
    "exposure": ("exposure", EPI.Exposure),
    "comparator": ("comparator", EPI.Comparator),
    "outcome": ("outcome", EPI.Outcome),
    "effect_measure": ("effect-measure", EPI.EffectMeasure),
    "time_frame": ("time-frame", EPI.TimeFrame),
}
# question.json variables[].role -> the PECO element the variable operationalises
ROLE_TO_ELEMENT = {"population": "population", "exposure": "exposure", "comparator": "comparator",
                   "outcome": "outcome", "outcome_timing": "outcome", "missing_outcome_timing": "outcome",
                   "time_frame": "time_frame", "effect_measure": "effect_measure"}


def iri(rel):
    """Crate-relative identifier -> IRI (file paths are percent-encoded per segment, as in RO-Crate)."""
    if rel.startswith(("http://", "https://")):
        return URIRef(rel)
    if rel.startswith("#"):
        return URIRef(BASE + "#" + quote(rel[1:], safe="/-_.~"))
    return URIRef(BASE + quote(rel, safe="/-_.~"))


def var_iri(path, col):
    return iri(f"#var/{path}/{col}")


def new_graph():
    g = Graph(base=BASE)
    g.bind("epi", EPI); g.bind("schema", SCHEMA); g.bind("skos", SKOS)
    g.bind("prov", Namespace("http://www.w3.org/ns/prov#"))
    return g


def _lit(x):
    return Literal(str(x))


def protocol_graph(protocol_dir, table_iri=iri):
    """The PECO question and the data dictionary of a run (00_protocol/)."""
    g = new_graph()
    with open(os.path.join(protocol_dir, "question.json"), encoding="utf-8") as f:
        q = json.load(f)
    with open(os.path.join(protocol_dir, "data_dictionary.json"), encoding="utf-8") as f:
        dd = json.load(f)

    rq = iri("#research-question")
    g.add((rq, RDF.type, EPI.ResearchQuestion))
    if q.get("text"):
        g.add((rq, SCHEMA.text, _lit(q["text"])))
    for key, (suffix, cls) in PECO.items():
        el = q.get(key)
        if el is None:
            continue
        node = iri(f"#peco/{suffix}")
        g.add((node, RDF.type, cls))
        g.add((rq, SCHEMA.hasPart, node))
        desc = el.get("description") or el.get("definition")
        if key == "time_frame" and el.get("start_rule") and el.get("end_rule"):
            desc = f"{el['start_rule']} to {el['end_rule']}"   # the time frame is stated as two rules
        if desc:
            g.add((node, SCHEMA.description, _lit(desc)))
        op = el.get("operational") or {}
        opdef = op.get("definition") or op.get("unit") or el.get("model")
        if key == "time_frame" and el.get("end"):
            opdef = f"{el.get('start') or 'first onset date'} to {el['end']}"
        if opdef:
            g.add((node, SCHEMA.value, _lit(opdef)))
        if key in ("exposure", "comparator") and op.get("onset_day_offset") is not None:
            g.add((node, EPI.onsetDayOffset, Literal(int(op["onset_day_offset"]))))
        if key == "effect_measure" and el.get("confidence_level") is not None:
            g.add((node, EPI.confidenceLevel, Literal(str(el["confidence_level"]), datatype=XSD.decimal)))
    hyp = q.get("hypothesis") or {}
    if hyp.get("present"):                      # v0.8: the hypothesis stated before the data
        h = iri("#hypothesis")
        g.add((h, RDF.type, EPI.Hypothesis))
        g.add((rq, EPI.hasHypothesis, h))
        if hyp.get("statement"):
            g.add((h, SCHEMA.text, _lit(hyp["statement"])))
        if hyp.get("rationale"):
            g.add((h, EPI.rationale, _lit(hyp["rationale"])))
        if hyp.get("region_text"):
            g.add((h, EPI.regionText, _lit(hyp["region_text"])))
        if hyp.get("id") is not None and hyp.get("version") is not None:
            g.add((h, SCHEMA.identifier, _lit(f"{hyp['id']}@{hyp['version']}")))
        if hyp.get("parameter") == "growth_rate" and hyp.get("estimand") == (q.get("effect_measure") or {}).get("id"):
            g.add((h, EPI.about, iri("#peco/effect-measure")))
    for v in q.get("variables") or []:
        element = ROLE_TO_ELEMENT.get(v.get("role"))
        if element is None:          # an unknown role binds nothing: the shapes then miss a binding
            continue
        g.add((iri(f"#peco/{PECO[element][0]}"), EPI.boundTo, var_iri(v["file"], v["variable"])))

    for res in dd.get("resources") or []:
        path = res["path"]
        table = table_iri(path)
        g.add((table, RDF.type, EPI.DataTable))
        if res.get("description"):
            g.add((table, SCHEMA.description, _lit(res["description"])))
        for fld in (res.get("schema") or {}).get("fields") or []:
            v = var_iri(path, fld["name"])
            g.add((v, RDF.type, EPI.Variable))
            g.add((v, EPI.inTable, table))
            g.add((v, SCHEMA.name, _lit(fld["name"])))
            if fld.get("title"):
                g.add((v, SCHEMA.alternateName, _lit(fld["title"])))
            if fld.get("description"):
                g.add((v, SCHEMA.description, _lit(fld["description"])))
            vtype = "categorical" if fld.get("x-categorical") else fld.get("type")
            if vtype:
                g.add((v, EPI.valueType, _lit(vtype)))
            if fld.get("x-unit"):
                g.add((v, SCHEMA.unitText, _lit(fld["x-unit"])))
            if fld.get("x-missing"):
                g.add((v, EPI.missingCoding, _lit(fld["x-missing"])))
            if fld.get("x-peco-role"):
                g.add((v, EPI.role, EPI[fld["x-peco-role"]]))
            enum = (fld.get("constraints") or {}).get("enum")
            if vtype == "categorical" and enum:
                scheme = iri(f"#codes/{path}/{fld['name']}")
                g.add((v, EPI.codeList, scheme))
                g.add((scheme, RDF.type, SKOS.ConceptScheme))
                g.add((scheme, SKOS.prefLabel, _lit(f"Allowed values of {path}:{fld['name']}")))
                for code in enum:
                    c = iri(f"#codes/{path}/{fld['name']}/{code}")
                    g.add((c, RDF.type, SKOS.Concept))
                    g.add((c, SKOS.inScheme, scheme))
                    g.add((c, SKOS.topConceptOf, scheme))
                    g.add((c, SKOS.notation, _lit(code)))
    return g


def load_crate_metadata(crate_dir):
    with open(os.path.join(crate_dir, "ro-crate-metadata.json"), encoding="utf-8") as f:
        return json.load(f)


def crate_graph(crate_dir, context_file):
    """ro-crate-metadata.json as RDF, read with the local context subset (no network)."""
    meta = load_crate_metadata(crate_dir)
    with open(context_file, encoding="utf-8") as f:
        ctx = json.load(f)["@context"]
    declared = meta.get("@context")
    if declared not in ("https://w3id.org/ro/crate/1.2/context", ["https://w3id.org/ro/crate/1.2/context"]):
        raise ValueError(f"unexpected @context {declared!r}: the local context subset covers RO-Crate 1.2 only")
    doc = {"@context": ctx, "@graph": meta["@graph"]}
    g = new_graph()
    g.parse(data=json.dumps(doc), format="json-ld", base=BASE)
    return g


def crate_table_iri(crate_dir):
    """Path -> the crate entity for that table: the file if published, '#withheld/<path>' if withheld."""
    ids = {e.get("@id") for e in load_crate_metadata(crate_dir)["@graph"]}

    def f(path):
        if path not in ids and f"#withheld/{path}" in ids:
            return iri(f"#withheld/{path}")
        return iri(path)
    return f


def contract_graph(contracts, spec, manifest):
    """Instrument typing and approval requirements, from contracts.yaml, the spec and the manifest."""
    g = new_graph()
    checkpoints = set(spec.get("checkpoints") or [])
    analysis = (manifest or {}).get("mode") == "analysis"
    recorded = (manifest or {}).get("components") or {}

    def on(t):  # a manifest without a configuration (v0.3 and earlier) had every component on
        return recorded.get(t, True) is not False

    for t in TOGGLES:
        comp = iri(f"#component/{t}")
        g.add((comp, RDF.type, EPI.Component))
        g.add((comp, EPI.enabled, Literal(on(t))))
    for st in contracts["stages"]:
        name, skill = st["name"], st["skill"]
        sk = iri(f"#skill/{os.path.basename(skill)}")
        g.add((sk, RDF.type, EPI.Skill))
        g.add((sk, EPI.forStage, _lit(name)))
        g.add((iri(f"materials/{skill}/scripts/validate.R"), RDF.type, EPI.Validator))
        action = iri(f"#action/{name}")
        if name in checkpoints and analysis:
            g.add((action, EPI.requiresApproval, Literal(True)))
        if st.get("semantic") and on("semantic"):
            g.add((action, EPI.requiresSemanticCheck, Literal(True)))
        if on("validator"):
            g.add((action, EPI.requiresValidation, Literal(True)))
        if on("z3"):
            g.add((action, EPI.requiresFormalVerification, Literal(True)))
    g.add((iri("#z3"), RDF.type, EPI.Prover))
    g.add((iri("#pyshacl"), RDF.type, EPI.ShapeChecker))
    return g


def write_sorted_ntriples(g, path):
    """Deterministic serialisation (no blank nodes are minted here), so a re-run can be compared byte for byte."""
    plain = Graph()
    for t in g:
        plain.add(t)
    lines = sorted(set(l for l in plain.serialize(format="nt").splitlines() if l.strip()))
    with open(path, "w", encoding="utf-8") as f:
        f.write("\n".join(lines) + "\n")
