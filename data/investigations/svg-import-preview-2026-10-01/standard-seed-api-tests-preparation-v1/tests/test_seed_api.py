"""Prepared tests for scripts.ssf_standard.seed_api; intentionally not executed here.

The positive seed is an API-equivalence fixture assembled from frozen round-v3
standard geometry and compiled rest values. Its material/source wrapper is an
explicit engineering fixture, not a fresh SVG or makeBalloon calibration result.
"""
from __future__ import annotations

import copy
import hashlib
import json
import math
import sys
import unittest
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[5]
sys.path.insert(0, str(REPO_ROOT))

from scripts.ssf_standard import ssf_generator_rn3 as old_kernel
from scripts.ssf_standard.api import InputRejected, ResourceLimits, GeneratedUncertified
from scripts.ssf_standard.recipe import CANONICAL_PARAMS, RECIPE_ID
from scripts.ssf_standard.seed_api import SEED_SCHEMA, _region_walk, generate_standard_seed

ROUND_ASSET = REPO_ROOT / "data/investigations/svg-import-preview-2026-10-01/static-reference-port-v1/frozen/references/round-v3/round.balloonmesh"
ROUND_SVG = REPO_ROOT / "data/investigations/svg-import-preview-2026-10-01/standard-ssf-reference-freeze-v1/payload/data/investigations/rehaul-2026-09/behavior-prototype/round-neck-v3-2026-09-25/inputs/round-v3/round-ice-front.svg"
REFERENCE_SHA256 = "719c32043bfbc8c777c28e6caf27145a50c3c11e05dc4f760e5e48ed895c9eb3"
FIXTURE_SOURCE_ID = "engineering-fixture:frozen-round-v3:seed-api-equivalence-only"


def _read_fixture() -> tuple[dict, bytes, str]:
    """Strip historical generated fields; retain only real standard inputs/rest."""
    old = json.loads(ROUND_ASSET.read_bytes())
    source_sha = hashlib.sha256(ROUND_SVG.read_bytes()).hexdigest()
    names = [r["name"] for r in old["chambers"] + old["throats"]]
    owner = _boundary_owners(old)
    nozzle_ids = old["nozzle"]["vertices"]
    rest = old["unstretchedEdgeLength"]

    # Engineering wrapper values exist only to exercise this API contract.
    # They are not claimed to be output from a new Swift makeBalloon call.
    material = {
        "law": {"c1": 180000.0, "c2": 18000.0,
                "t0": 0.0002705885757943114,
                "lambdaMax": old["lambdaMax"], "hardenExponent": 4.0},
        "lambdaMax": old["lambdaMax"],
        "chamberLambdaStd": old["chambers"][0]["lambdaStd"],
        "historicalLSTD": old["chambers"][0]["lambdaStd"],
        "historicalLMAX": old["lambdaMax"],
        "initializationContext": {"ringSectorMaxLambdaFraction": 0.9,
                                   "knotWidthRatio": 0.9, "knotTipRatio": 0.0},
        "calibratedRegions": [
            {"name": r["name"], "vertexIDs": r["vertexIDs"],
             "lambdaStd": r["lambdaStd"], "thicknessScale": 1.0}
            for r in old["chambers"] + old["throats"]
        ],
        "nozzle": {"regionIndex": len(old["chambers"]), "chamberIndex": 0,
                   "roots": [nozzle_ids[0], nozzle_ids[-1]],
                   "knot": old["nozzle"]["knot"], "lips": old["nozzle"]["lips"],
                   "transitionLength": 0.0, "knotWidthRatio": 0.9,
                   "tipWidthRatio": 0.0,
                   "referenceRootWidth": _distance(old["keyframes"]["standard"], nozzle_ids[0], nozzle_ids[-1])},
        "boundaryEdgeOwner": owner,
        "retainedNozzleEdges": [
            {"startID": a, "endID": b, "compiledMeters": rest[a]}
            for a, b in zip(nozzle_ids, nozzle_ids[1:])
        ],
        "nozzleTransitionApplied": False,
    }
    # Fingerprint is a fixture label digest, not the Swift prepared fingerprint.
    prepared_sha = hashlib.sha256(("engineering-fixture-v1:" + source_sha).encode()).hexdigest()
    seed = {
        "schema": SEED_SCHEMA,
        "stage": "standardMeshPrepared",
        "vertexCount": old["vertexCount"],
        "standard": old["keyframes"]["standard"],
        "loops": old["loops"],
        "nozzle": old["nozzle"],
        "chambers": old["chambers"],
        "throats": old["throats"],
        "interior": old["interior"],
        "compiledRestEdgeLength": rest,
        "regionOrder": names,
        "material": material,
        "source": {"sourceID": FIXTURE_SOURCE_ID, "shapeID": "round",
                   "sourceSHA256": source_sha, "preparedSHA256": prepared_sha,
                   "referenceSHA256": REFERENCE_SHA256},
    }
    return seed, json.dumps(seed, separators=(",", ":"), allow_nan=False).encode(), source_sha


def _distance(points: list[dict], a: int, b: int) -> float:
    dx = points[a]["x"] - points[b]["x"]
    dy = points[a]["y"] - points[b]["y"]
    return (dx * dx + dy * dy) ** 0.5


def _boundary_owners(asset: dict) -> list[int]:
    """Derive an engineering fixture owner vector from frozen region walks."""
    regions = asset["chambers"] + asset["throats"]
    owners = []
    for loop in asset["loops"]:
        start, count = loop["start"], loop["count"]
        for offset in range(count):
            a = start + offset
            b = start + (offset + 1) % count
            found = []
            for ri, region in enumerate(regions):
                ids = region["vertexIDs"]
                if any(x == a and y == b for x, y in zip(ids, ids[1:] + ids[:1])):
                    found.append(ri)
            if len(found) != 1:
                raise AssertionError(f"frozen fixture boundary edge {a}->{b} has owners {found}")
            owners.append(found[0])
    return owners


LIMITS = ResourceLimits(
    max_input_bytes=2_000_000,
    max_boundary_vertices=2_000,
    max_interior_vertices=20_000,
    max_triangles=40_000,
    max_weight_entries=5_000_000,
    max_dense_weight_cells=20_000_000,
    max_bem_panels=5_000,
    max_regions=128,
)


def _encode(seed: dict) -> bytes:
    return json.dumps(seed, separators=(",", ":"), allow_nan=False).encode()


class StandardSeedAPITests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.seed, cls.seed_bytes, cls.source_sha = _read_fixture()
        cls.digest = hashlib.sha256(cls.seed_bytes).hexdigest()

    def call_api(self, seed=None, *, seed_bytes=None, expected_sha=None,
                 source_id=FIXTURE_SOURCE_ID, recipe_id=RECIPE_ID, params=None, limits=LIMITS):
        raw = seed_bytes if seed_bytes is not None else _encode(seed if seed is not None else self.seed)
        return generate_standard_seed(
            raw,
            expected_input_sha256=self.digest if expected_sha is None and seed is None and seed_bytes is None else
            (hashlib.sha256(raw).hexdigest() if expected_sha is None else expected_sha),
            source_id=source_id,
            recipe_id=recipe_id,
            params=CANONICAL_PARAMS if params is None else params,
            limits=limits,
        )

    def assert_rejected(self, *, seed=None, seed_bytes=None, expected_sha=None,
                        source_id=FIXTURE_SOURCE_ID, recipe_id=RECIPE_ID,
                        params=None, limits=LIMITS, code=None, message=None):
        with self.assertRaises(InputRejected) as caught:
            self.call_api(seed, seed_bytes=seed_bytes, expected_sha=expected_sha,
                          source_id=source_id, recipe_id=recipe_id, params=params, limits=limits)
        if code is not None:
            self.assertEqual(caught.exception.code, code)
        if message is not None:
            self.assertIn(message, str(caught.exception))

    def test_frozen_round_api_equivalence_fixture(self):
        """One positive generation; fixture material is explicitly not new calibration."""
        seed = self.seed
        result = self.call_api()
        raw = {k: copy.deepcopy(self.seed[k]) for k in
               ("vertexCount", "loops", "nozzle", "chambers", "throats", "interior")}
        raw["keyframes"] = {"standard": copy.deepcopy(self.seed["standard"])}
        raw["lambdaMax"] = self.seed["material"]["lambdaMax"]
        raw["unstretchedEdgeLength"] = copy.deepcopy(self.seed["compiledRestEdgeLength"])
        raw["schema"] = "balloonmesh/1.1"
        raw["shape"] = self.seed["source"]["shapeID"]
        raw["sourceSHA256"] = self.seed["source"]["sourceSHA256"]
        raw["units"] = "meters"
        raw["areaTables"] = [{"regionName": name} for name in self.seed["regionOrder"]]
        expected_asset, _, _ = old_kernel.generate(raw, FIXTURE_SOURCE_ID, dict(CANONICAL_PARAMS))
        expected_bytes = json.dumps(expected_asset, separators=(",", ":"), allow_nan=False).encode()
        self.assertEqual(result.mesh_bytes, expected_bytes)
        self.assertIsInstance(result, GeneratedUncertified)
        self.assertEqual(result.status, "generatedUncertified")
        asset = json.loads(result.mesh_bytes)
        self.assertEqual(asset["schema"], "balloonmesh/1.1")
        self.assertEqual(asset["shape"], "round")
        self.assertEqual(asset["sourceSHA256"], seed["source"]["sourceSHA256"])
        self.assertEqual(asset["units"], "meters")
        self.assertEqual(asset["vertexCount"], seed["vertexCount"])
        self.assertEqual(asset["keyframes"]["standard"], seed["standard"])
        self.assertEqual(len(asset["unstretchedEdgeLength"]), seed["vertexCount"])
        self.assertEqual(result.input_sha256, self.digest)
        sidecar = json.loads(result.sidecar_bytes)
        self.assertEqual(sidecar["standardSeed"]["inputSHA256"], self.digest)
        self.assertEqual(sidecar["standardSeed"]["source"]["sourceID"], FIXTURE_SOURCE_ID)

    def test_wrong_seed_sha_rejected(self):
        self.assert_rejected(expected_sha="0" * 64, code="input_drift")

    def test_source_label_mismatch_rejected(self):
        self.assert_rejected(source_id="different-source", code="input_drift")

    def test_recipe_mismatch_rejected(self):
        self.assert_rejected(recipe_id="unfrozen-recipe", code="unsupported_recipe")

    def test_invalid_limits_rejected(self):
        bad = ResourceLimits(0, 2_000, 20_000, 40_000, 5_000_000,
                             20_000_000, 5_000, 128)
        self.assert_rejected(limits=bad, code="input_contract")

    def test_input_byte_limit_rejected(self):
        short = ResourceLimits(len(self.seed_bytes) - 1, 2_000, 20_000, 40_000,
                               5_000_000, 20_000_000, 5_000, 128)
        self.assert_rejected(limits=short, code="resource_limit")

    def test_duplicate_json_key_rejected(self):
        raw = self.seed_bytes
        duplicate = b'{"schema":"standardmeshseed/1.0",' + raw[1:]
        self.assert_rejected(seed_bytes=duplicate, code="input_contract", message="duplicate JSON key")

    def test_old_or_placeholder_derived_fields_rejected(self):
        for key, value in (("keyframes", {"max": []}),
                           ("maxNeckDisplacement", []),
                           ("areaTables", []),
                           ("placeholderDelta", [])):
            with self.subTest(key=key):
                changed = copy.deepcopy(self.seed)
                changed[key] = value
                self.assert_rejected(seed=changed, code="input_contract")

    def test_complete_rest_array_required(self):
        changed = copy.deepcopy(self.seed)
        changed["compiledRestEdgeLength"].pop()
        self.assert_rejected(seed=changed, code="input_contract", message="compiled rest edges")

    def test_five_retained_nozzle_edges_required(self):
        changed = copy.deepcopy(self.seed)
        changed["material"]["retainedNozzleEdges"].pop()
        self.assert_rejected(seed=changed, code="input_contract", message="five retained compiled edges")

    def test_retained_nozzle_edge_must_bind_actual_rest_value(self):
        changed = copy.deepcopy(self.seed)
        changed["material"]["retainedNozzleEdges"][2]["compiledMeters"] *= 1.01
        self.assert_rejected(seed=changed, code="input_contract", message="retained compiled edge binding")

    def test_region_order_must_match_plan(self):
        changed = copy.deepcopy(self.seed)
        changed["regionOrder"].reverse()
        self.assert_rejected(seed=changed, code="input_contract", message="regionOrder")

    def test_calibrated_region_names_and_geometry_must_match_plan(self):
        changed = copy.deepcopy(self.seed)
        changed["material"]["calibratedRegions"][0]["name"] = "wrong-name"
        self.assert_rejected(seed=changed, code="input_contract", message="calibrated region order")

    def test_valid_multiple_hole_bridge_endpoint_reuse_is_accepted(self):
        # Two distinct reverse-cancelled bridges share outer endpoint 1:
        # 1<->2 and 1<->5. The repeated endpoint is legal bridge structure.
        _region_walk([0, 1, 2, 3, 4, 2, 1, 5, 6, 7, 5, 1, 8], 9, "fixture hole bridge")

    def test_repeated_region_vertex_without_reverse_bridge_is_rejected(self):
        with self.assertRaises(InputRejected) as caught:
            _region_walk([0, 1, 2, 3, 1, 4, 5], 6, "invalid bridge")
        self.assertEqual(caught.exception.code, "input_contract")

    def test_standard_vertex_count_and_loop_partition_are_checked(self):
        changed = copy.deepcopy(self.seed)
        changed["vertexCount"] += 1
        self.assert_rejected(seed=changed, code="input_contract")
        changed = copy.deepcopy(self.seed)
        changed["loops"][0]["count"] -= 1
        self.assert_rejected(seed=changed, code="input_contract", message="loops cover boundary")

    def test_mvc_and_triangle_indices_are_checked(self):
        changed = copy.deepcopy(self.seed)
        changed["interior"]["meanValueWeights"][0]["indices"][0] = changed["vertexCount"]
        self.assert_rejected(seed=changed, code="input_contract", message="MVC IDs")
        changed = copy.deepcopy(self.seed)
        changed["interior"]["triangles"][0] = changed["interior"]["triangles"][0][:2]
        self.assert_rejected(seed=changed, code="input_contract", message="triangle cardinality")

    def test_each_noncanonical_static_law_value_is_rejected(self):
        for field in ("c1", "c2", "t0", "hardenExponent"):
            with self.subTest(field=field):
                changed = copy.deepcopy(self.seed)
                changed["material"]["law"][field] = math.nextafter(
                    changed["material"]["law"][field], math.inf)
                self.assert_rejected(seed=changed, code="material_constants_mismatch")

    def test_material_constants_and_owner_vector_are_checked(self):
        changed = copy.deepcopy(self.seed)
        changed["material"]["lambdaMax"] *= 0.99
        changed["material"]["law"]["lambdaMax"] = changed["material"]["lambdaMax"]
        self.assert_rejected(seed=changed, code="material_constants_mismatch")
        changed = copy.deepcopy(self.seed)
        changed["material"]["boundaryEdgeOwner"].pop()
        self.assert_rejected(seed=changed, code="input_contract", message="complete compiled edge owners")

    def test_oversized_json_integer_is_rejected_before_numeric_generation(self):
        changed = copy.deepcopy(self.seed)
        changed["standard"][0]["x"] = 10 ** 400
        self.assert_rejected(seed=changed, code="input_contract", message="standard finite coordinates")


if __name__ == "__main__":
    unittest.main()
