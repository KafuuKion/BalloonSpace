"""Independent pre-generation rejection cases for standard_ssf_port.api.

This module is a harness for the Root-owned runner. It does not load the port,
read files, run certification, or call the historical generator itself.
"""
from __future__ import annotations

from copy import deepcopy
from dataclasses import replace
import hashlib
import json


FROZEN_MESH_SHA256 = "336cf9f75f31e39bd405a6d590fc61d50b1ba56ee1db0fe0185df7539f77a219"


def _encoded(raw):
    return json.dumps(raw, separators=(",", ":"), allow_nan=True).encode("utf-8")


def _case(name, expected, *, mutate=None, raw_override=None, args=None, limit_changes=None):
    return {
        "name": name,
        "expected_code": expected,
        "mutate": mutate,
        "raw_override": raw_override,
        "args": args or {},
        "limit_changes": limit_changes or {},
    }


def _set(path, value):
    def apply(raw):
        target = raw
        for key in path[:-1]:
            target = target[key]
        target[path[-1]] = value
    return apply


def _drop(path):
    def apply(raw):
        target = raw
        for key in path[:-1]:
            target = target[key]
        del target[path[-1]]
    return apply


def _cases():
    return [
        _case("expected SHA drift", "input_drift", args={"expected_input_sha256": "0" * 64}),
        _case("wrong recipe ID", "unsupported_recipe", args={"recipe_id": "other"}),
        _case("missing parameter", "unsupported_recipe", args={"params_edit": ("drop", "rho_H")}),
        _case("unknown parameter", "unsupported_recipe", args={"params_edit": ("add", "extra", 1)}),
        _case("faulted parameter", "unsupported_recipe", args={"params_edit": ("set", "rho_H", 9.0)}),
        _case("wrong params container type", "unsupported_recipe", args={"params": []}),
        _case("mutable bytes input", "input_contract", args={"mesh_bytes": bytearray}),
        _case("invalid JSON", "input_contract", raw_override=b"{"),
        _case("duplicate JSON key", "input_contract", raw_override=b'{"vertexCount":3,"vertexCount":4}'),
        _case("nonfinite JSON constant", "input_contract", raw_override=b'{"x":NaN}'),
        _case("400 digit coordinate", "input_contract", mutate=_set(("keyframes", "standard", 0, "x"), 10 ** 400)),
        _case("non-finite coordinate", "input_contract", mutate=_set(("keyframes", "standard", 0, "x"), float("inf"))),
        _case("loop partition gap", "input_contract", mutate=_set(("loops", 0, "start"), 1)),
        _case("second outer loop", "input_contract", mutate=_set(("loops", 1, "kind"), "outer")),
        _case("negative region vertex ID", "input_contract", mutate=_set(("chambers", 0, "vertexIDs", 0), -1)),
        _case("out-of-range region vertex ID", "input_contract", mutate=_set(("chambers", 0, "vertexIDs", 0), 166)),
        _case("nozzle role membership", "input_contract", mutate=_set(("nozzle", "vertices"), [0, 1])),
        _case("duplicate MVC boundary ID", "input_contract", mutate=_set(("interior", "meanValueWeights", 0, "indices"), [0, 0, 2])),
        _case("nonfinite MVC weight", "input_contract", mutate=_set(("interior", "meanValueWeights", 0, "weights", 0), float("nan"))),
        _case("triangle duplicate ID", "input_contract", mutate=_set(("interior", "triangles", 0), [0, 0, 1])),
        _case("triangle cardinality", "input_contract", mutate=_set(("interior", "triangles", 0), [0, 1])),
        _case("area table region mismatch", "input_contract", mutate=_set(("areaTables", 0, "regionName"), "unknown-region")),
        _case("rest edge nonpositive", "input_contract", mutate=_set(("unstretchedEdgeLength", 0), 0)),
        _case("material constant mismatch", "material_constants_mismatch", mutate=_set(("lambdaMax",), 99.0)),
        _case("input byte limit", "resource_limit", limit_changes={"max_input_bytes": 1}),
        _case("boundary vertex limit", "resource_limit", limit_changes={"max_boundary_vertices": 165}),
        _case("interior vertex limit", "resource_limit", limit_changes={"max_interior_vertices": 352}),
        _case("triangle limit", "resource_limit", limit_changes={"max_triangles": 869}),
        _case("MVC weight-entry limit", "resource_limit", limit_changes={"max_weight_entries": 1}),
        _case("dense MVC cell limit", "resource_limit", limit_changes={"max_dense_weight_cells": 1}),
        _case("hole BEM panel limit", "resource_limit", limit_changes={"max_bem_panels": 1}),
        _case("region count limit", "resource_limit", limit_changes={"max_regions": 1}),
    ]


def run_cases(port_module, mesh_bytes, params, limits, source_id):
    """Call the public API once per case and return observed contract outcomes.

    The baseline must be the exact frozen post-generated round-v3 mesh bytes.
    A temporary generator sentinel proves every case rejects before historical
    generation; the original function is restored even if a case raises.
    """
    digest = hashlib.sha256(mesh_bytes).hexdigest()
    if digest != FROZEN_MESH_SHA256:
        raise ValueError(f"frozen fixture SHA mismatch: {digest}")
    api = port_module.api if hasattr(port_module, "api") else port_module
    gen = api._gen
    original_generate = gen.generate
    generation_attempts = []

    def generation_guard(*_args, **_kwargs):
        generation_attempts.append(True)
        raise RuntimeError("PRE_GENERATION_GUARD: historical generator was reached")

    gen.generate = generation_guard
    results = []
    unexpected_successes = []
    try:
        for spec in _cases():
            raw_bytes = spec["raw_override"]
            if raw_bytes is None:
                raw = json.loads(mesh_bytes)
                if spec["mutate"] is not None:
                    spec["mutate"](raw)
                raw_bytes = _encoded(raw)

            case_params = dict(params)
            edits = spec["args"].get("params_edit")
            if edits:
                operation, key, *value = edits
                if operation == "drop":
                    case_params.pop(key, None)
                elif operation == "add":
                    case_params[key] = value[0]
                else:
                    case_params[key] = value[0]
            call_params = {
                "expected_input_sha256": digest,
                "source_id": source_id,
                "recipe_id": api.RECIPE_ID,
                "params": case_params,
                "limits": limits,
            }
            overrides = spec["args"]
            if "expected_input_sha256" in overrides:
                call_params["expected_input_sha256"] = overrides["expected_input_sha256"]
            if "recipe_id" in overrides:
                call_params["recipe_id"] = overrides["recipe_id"]
            if "params" in overrides:
                call_params["params"] = overrides["params"]
            if "mesh_bytes" in overrides:
                raw_bytes = overrides["mesh_bytes"](raw_bytes)
            if spec["limit_changes"]:
                call_params["limits"] = replace(limits, **spec["limit_changes"])

            before_generations = len(generation_attempts)
            actual_type, actual_code, succeeded = None, None, False
            try:
                api.generate_standard_mesh(raw_bytes, **call_params)
                succeeded = True
                unexpected_successes.append(spec["name"])
            except BaseException as exc:  # preserve the precise observed exception class
                actual_type = type(exc).__name__
                actual_code = getattr(exc, "code", None)
                if actual_type == "RuntimeError" and str(exc).startswith("PRE_GENERATION_GUARD:"):
                    actual_code = "GENERATOR_REACHED"
            guard_hit = len(generation_attempts) != before_generations
            results.append({
                "case": spec["name"],
                "expected_code": spec["expected_code"],
                "actual_code": actual_code,
                "exception_type": actual_type,
                "matched": (not succeeded and actual_type == "InputRejected" and actual_code == spec["expected_code"] and not guard_hit),
                "generator_guard_hit": guard_hit,
            })
    finally:
        gen.generate = original_generate

    return {
        "fixture_sha256": digest,
        "attempted_calls": len(results),
        "generation_attempts": len(generation_attempts),
        "unexpected_successes": unexpected_successes,
        "results": results,
    }
