"""Bounded native adapter; numerical seed API and historical criteria are unchanged."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import sys

CAP = 8_000_000
SCRIPT_NAMES = ("__init__.py", "api.py", "seed_api.py", "recipe.py", "ssf_generator_rn3.py", "areatable_replica.py", "hole_bem.py", "closure_boundary.py", "authoring_boundary_report.py", "material_cycle_partition.py", "authoring_edge_ownership.py", "chart_render_mapping.py", "reference_render_continuity.py", "reference_topology_repair.py")

def read(path, cap=CAP):
    if path.is_symlink() or not path.is_file() or path.stat().st_size > cap:
        raise ValueError("unsafe or oversized file")
    with path.open("rb") as f:
        data = f.read(cap + 1)
    if len(data) > cap:
        raise ValueError("oversized file")
    return data

def digest(data):
    return hashlib.sha256(data).hexdigest()

def write(path, data, cap=CAP):
    if len(data) > cap or path.exists() or path.is_symlink():
        raise ValueError("output limit or existing output")
    with path.open("xb") as f:
        f.write(data)

def encode(value):
    return json.dumps(value, sort_keys=True, separators=(",", ":"), allow_nan=False).encode()

def attach_boundary_report(receipt, mesh_bytes, seed_bytes=None):
    # Diagnostic only: never promote a generated asset or change geometry/preview.
    from scripts.ssf_standard.authoring_boundary_report import generated_boundary_report
    try:
        receipt["boundarySemantics"] = generated_boundary_report(mesh_bytes, seed_bytes)
    except (ValueError, TypeError, KeyError, IndexError) as error:
        receipt["boundarySemantics"] = {"status": "unavailable", "meshSHA256": digest(mesh_bytes),
            "renderAdmitted": False, "reason": str(error)}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--repository", required=True)
    ap.add_argument("--job", required=True)
    args = ap.parse_args()
    root, job = Path(args.repository), Path(args.job)
    if not root.is_absolute() or root.resolve() != root or not job.is_absolute() or job.resolve() != job:
        raise ValueError("resolved absolute paths required")
    # -I isolates ambient Python paths. Add only the explicit trusted repository.
    sys.path.insert(0, str(root))
    from scripts.ssf_standard.seed_api import generate_standard_seed
    from scripts.ssf_standard.api import ResourceLimits, InputRejected, GenerationFailure
    from scripts.ssf_standard.recipe import RECIPE_ID, CANONICAL_PARAMS
    import numpy
    request = json.loads(read(job / "request.json", 65536))
    # Native callers supply the same existing four-attachment budget as the store.
    payload_cap = request.get("payloadByteLimit", CAP)
    if type(payload_cap) is not int or not 0 < payload_cap <= 4 * CAP:
        raise ValueError("invalid candidate payload budget")
    seed = read(job / "seed.json", payload_cap)
    closure = {"scripts/ssf_standard/" + n: digest(read(root / "scripts/ssf_standard" / n)) for n in SCRIPT_NAMES}
    closure["driver"] = digest(read(Path(__file__).resolve()))
    closure["python"] = digest(read(Path(sys.executable).resolve(), 64_000_000))
    # Record the actual imported numerical runtime, including loaded binary modules.
    runtime = {}
    for name, module in tuple(sys.modules.items()):
        filename = getattr(module, "__file__", None)
        if name == "numpy" or name.startswith("numpy."):
            if filename:
                p = Path(filename).resolve()
                runtime[str(p)] = digest(read(p, 64_000_000))
    receipt = {"status": "refused", "stage": "generatedUncertified", "futureReport": "pending",
               "semanticValidation": "unvalidated", "seedSHA256": digest(seed),
               "sourceID": request["sourceID"], "recipeID": RECIPE_ID,
               "params": dict(CANONICAL_PARAMS), "closure": closure,
               "pythonVersion": sys.version, "numpyVersion": numpy.__version__, "numericalRuntime": runtime}
    try:
        result = generate_standard_seed(seed, expected_input_sha256=request["seedSHA256"],
            source_id=request["sourceID"], recipe_id=RECIPE_ID, params=dict(CANONICAL_PARAMS),
            limits=ResourceLimits(max_input_bytes=payload_cap, max_boundary_vertices=4096,
                max_interior_vertices=12000, max_triangles=24000, max_weight_entries=10_000_000,
                max_dense_weight_cells=10_000_000, max_bem_panels=4096, max_regions=32))
        raw_mesh = result.mesh_bytes
        # Fixed generation-time render topology only; unsupported patches retain
        # the original uncertified asset and explicit diagnostic, never remesh.
        from scripts.ssf_standard.reference_topology_repair import repair_reference_topology
        try:
            original = json.loads(raw_mesh)
            repaired, repair = repair_reference_topology(original, json.loads(seed), digest(raw_mesh))
            if repair["changes"]:
                raw_mesh = json.dumps(repaired, indent=1, allow_nan=False).encode()
            repair["resultMeshSHA256"] = digest(raw_mesh)
            receipt["referenceTopologyRepair"] = repair
        except (ValueError, KeyError, TypeError, IndexError) as error:
            receipt["referenceTopologyRepair"] = {"status": "unsupported-original-retained",
                "sourceMeshSHA256": digest(raw_mesh), "reason": str(error), "runtimeAdmitted": False}
        write(job / "raw.balloonmesh", raw_mesh, payload_cap)
        write(job / "ssf.json", result.sidecar_bytes, payload_cap)
        receipt.update(status=result.status, meshSHA256=digest(raw_mesh),
                       sidecarSHA256=digest(result.sidecar_bytes))
        attach_boundary_report(receipt, raw_mesh, seed)
    except (InputRejected, GenerationFailure) as e:
        receipt.update(code=e.code, detail=e.detail, diagnostic=str(e))
    except Exception as e:
        receipt.update(code="numerical_exception", detail=type(e).__name__ + ": " + str(e))
    write(job / "receipt.json", encode(receipt))

if __name__ == "__main__":
    main()
