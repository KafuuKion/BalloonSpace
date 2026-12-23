#!/bin/bash
set -euo pipefail

if [[ "$#" -lt 3 || "$#" -gt 6 ]]; then
  echo "Usage: package_resources.sh SOURCE_ROOT DESTINATION_RESOURCES ICON_FILENAME [INCLUDE_NC7=0|1] [INCLUDE_R141_OWNED=0|1] [SVG_AUTHORING_RUNTIME]" >&2
  exit 2
fi

SOURCE_ROOT="$(cd "$1" && pwd)"
DESTINATION="$2"
ICON_FILENAME="$3"
INCLUDE_NC7="${4:-0}"
INCLUDE_R141_OWNED="${5:-0}"
SVG_AUTHORING_RUNTIME="${6:-}"
case "$INCLUDE_NC7" in
  0|1) ;;
  *) echo "INCLUDE_NC7 must be 0 or 1" >&2; exit 2 ;;
esac
case "$INCLUDE_R141_OWNED" in
  0|1) ;;
  *) echo "INCLUDE_R141_OWNED must be 0 or 1" >&2; exit 2 ;;
esac
if [[ "$ICON_FILENAME" != *.icns ]]; then
  ICON_FILENAME="$ICON_FILENAME.icns"
fi

SOURCE_MESHES="$SOURCE_ROOT/Resources/meshes"
MESH_FILES=("$SOURCE_MESHES"/*.balloonmesh)
if [[ ! -d "$SOURCE_MESHES" || ! -f "${MESH_FILES[0]:-}" ]]; then
  echo "Required balloon mesh assets are missing from $SOURCE_MESHES" >&2
  exit 1
fi
for mesh in "${MESH_FILES[@]}"; do
  if [[ ! -s "$mesh" ]]; then
    echo "Required balloon mesh asset is missing or empty: $mesh" >&2
    exit 1
  fi
done

REQUIRED_FILES=(
  "$SOURCE_ROOT/Resources/$ICON_FILENAME"
  "$SOURCE_ROOT/Resources/MenuBar/MenuBarIcon.png"
  "$SOURCE_ROOT/Resources/MenuBar/MenuBarIcon@2x.png"
)
for asset in "${REQUIRED_FILES[@]}"; do
  if [[ ! -s "$asset" ]]; then
    echo "Required release asset is missing or empty: $asset" >&2
    exit 1
  fi
done

NC7_FILES=(
  "$SOURCE_ROOT/Resources/NC7/accepted-index.json"
  "$SOURCE_ROOT/Resources/NC7/assets/bunny.nc7geometry.json"
  "$SOURCE_ROOT/Resources/NC7/assets/heart.nc7geometry.json"
  "$SOURCE_ROOT/Resources/NC7/assets/notes.nc7geometry.json"
  "$SOURCE_ROOT/Resources/NC7/assets/rabbit-cookie.nc7geometry.json"
  "$SOURCE_ROOT/Resources/NC7/assets/round.nc7geometry.json"
)
if [[ "$INCLUDE_NC7" == "1" ]]; then
  if [[ ! -d "$SOURCE_ROOT/Resources/NC7" || -L "$SOURCE_ROOT/Resources/NC7" ]]; then
    echo "Required NC7 resource directory is missing or aliased." >&2
    exit 1
  fi
  for asset in "${NC7_FILES[@]}"; do
    if [[ ! -f "$asset" || -L "$asset" || ! -s "$asset" ]]; then
      echo "Required NC7 resource is missing, aliased or empty: $asset" >&2
      exit 1
    fi
  done
fi

R141_OWNED_FILES=(
  "$SOURCE_ROOT/Resources/R141Owned/settings.json"
  "$SOURCE_ROOT/Resources/R141Owned/accepted-index.json"
  "$SOURCE_ROOT/Resources/R141Owned/donut.nc7geometry.json"
  "$SOURCE_ROOT/Resources/R141Owned/treble.nc7geometry.json"
)
if [[ "$INCLUDE_R141_OWNED" == "1" ]]; then
  if [[ ! -d "$SOURCE_ROOT/Resources/R141Owned" || -L "$SOURCE_ROOT/Resources/R141Owned" ]]; then
    echo "Required R141-owned resource directory is missing or aliased." >&2
    exit 1
  fi
  for asset in "${R141_OWNED_FILES[@]}"; do
    if [[ ! -f "$asset" || -L "$asset" || ! -s "$asset" ]]; then
      echo "Required R141-owned resource is missing, aliased or empty: $asset" >&2
      exit 1
    fi
  done
fi

if [[ -n "$SVG_AUTHORING_RUNTIME" ]]; then
  AUTHORING_MANIFEST="$SOURCE_ROOT/packaging/svg-next/CustomShapeAuthoringProvider.json"
  AUTHORING_CLOSURE="$SOURCE_ROOT/packaging/liquid/Resources/CustomShapeAuthoringRuntime"
  if [[ ! -s "$AUTHORING_MANIFEST" || ! -d "$AUTHORING_CLOSURE" || ! -d "$SVG_AUTHORING_RUNTIME" ]]; then
    echo "Missing SVG authoring manifest, generator or pinned Python runtime." >&2
    exit 1
  fi
  python3 - "$AUTHORING_MANIFEST" "$AUTHORING_CLOSURE" "$SVG_AUTHORING_RUNTIME" <<'PY_CHECK'
import hashlib
import json
import sys
from pathlib import Path

provider = json.loads(Path(sys.argv[1]).read_text())
closure = Path(sys.argv[2])
runtime = Path(sys.argv[3])
spec = provider["bundledRuntime"]
catalog = runtime / spec["manifestPath"]
if hashlib.sha256(catalog.read_bytes()).hexdigest() != spec["manifestSHA256"]:
    raise SystemExit("SVG authoring runtime catalog does not match the bundled provider")

pins = provider["closurePins"].copy()
del pins["python"]  # The Python runtime is described by the separate catalog.
driver = Path(provider["bundledDriverPath"]).relative_to(provider["bundledRepositoryPath"])
pins[str(driver)] = pins.pop("driver")
for relative, digest in pins.items():
    source = closure / relative
    if not source.is_file() or hashlib.sha256(source.read_bytes()).hexdigest() != digest:
        raise SystemExit(f"Missing or changed pinned SVG authoring file: {relative}")
PY_CHECK
fi

SOURCE_MESHES_V2="$SOURCE_ROOT/Resources/meshes-v2"
MESH_V2_FILES=("$SOURCE_MESHES_V2"/*.balloonmesh2)
if [[ ! -d "$SOURCE_MESHES_V2" || ! -f "${MESH_V2_FILES[0]:-}" ]]; then
  echo "Required v2 balloon mesh assets are missing from $SOURCE_MESHES_V2" >&2
  exit 1
fi
for mesh in "${MESH_V2_FILES[@]}"; do
  if [[ ! -s "$mesh" ]]; then
    echo "Required v2 balloon mesh asset is missing or empty: $mesh" >&2
    exit 1
  fi
done

# Preflight every required input before writing any resource into the bundle.
mkdir -p "$DESTINATION/meshes" "$DESTINATION/meshes-v2"
for mesh in "${MESH_FILES[@]}"; do
  cp "$mesh" "$DESTINATION/meshes/"
done
for mesh in "${MESH_V2_FILES[@]}"; do
  cp "$mesh" "$DESTINATION/meshes-v2/"
done
cp "$SOURCE_ROOT/Resources/$ICON_FILENAME" "$DESTINATION/$ICON_FILENAME"
cp "$SOURCE_ROOT/Resources/MenuBar/MenuBarIcon.png" "$DESTINATION/MenuBarIcon.png"
cp "$SOURCE_ROOT/Resources/MenuBar/MenuBarIcon@2x.png" "$DESTINATION/MenuBarIcon@2x.png"
if [[ "$INCLUDE_NC7" == "1" ]]; then
  if [[ -e "$DESTINATION/NC7" ]]; then
    if ! diff -qr "$SOURCE_ROOT/Resources/NC7" "$DESTINATION/NC7" >/dev/null; then
      echo "Packaged NC7 inventory/content differs from source: $DESTINATION/NC7" >&2
      exit 1
    fi
  else
    cp -R "$SOURCE_ROOT/Resources/NC7" "$DESTINATION/NC7"
  fi
fi
if [[ "$INCLUDE_R141_OWNED" == "1" ]]; then
  if [[ -e "$DESTINATION/R141Owned" ]]; then
    if ! diff -qr "$SOURCE_ROOT/Resources/R141Owned" "$DESTINATION/R141Owned" >/dev/null; then
      echo "Packaged R141-owned inventory/content differs from source: $DESTINATION/R141Owned" >&2
      exit 1
    fi
  else
    cp -R "$SOURCE_ROOT/Resources/R141Owned" "$DESTINATION/R141Owned"
  fi
fi

if [[ -n "$SVG_AUTHORING_RUNTIME" ]]; then
  cp "$AUTHORING_MANIFEST" "$DESTINATION/CustomShapeAuthoringProvider.json"
  for source in "$AUTHORING_CLOSURE" "$SVG_AUTHORING_RUNTIME"; do
    target="$DESTINATION/$(basename "$source")"
    if [[ "$source" == "$SVG_AUTHORING_RUNTIME" ]]; then
      target="$DESTINATION/CustomShapePythonRuntime"
    fi
    if [[ -e "$target" ]]; then
      diff -qr "$source" "$target" >/dev/null
    else
      cp -R "$source" "$target"
    fi
  done
fi

# Refuse to sign a reused bundle directory that contains stale mesh files.
for bundled_mesh in "$DESTINATION/meshes/"*.balloonmesh; do
  [[ -f "$bundled_mesh" ]] || continue
  bundled_name="$(basename "$bundled_mesh")"
  expected_source=""
  for mesh in "${MESH_FILES[@]}"; do
    if [[ "$(basename "$mesh")" == "$bundled_name" ]]; then
      expected_source="$mesh"
      break
    fi
  done
  if [[ -z "$expected_source" ]] || ! cmp -s "$expected_source" "$bundled_mesh"; then
    echo "Packaged mesh inventory/content differs from source: $bundled_mesh" >&2
    exit 1
  fi
done

for bundled_mesh in "$DESTINATION/meshes-v2/"*.balloonmesh2; do
  [[ -f "$bundled_mesh" ]] || continue
  bundled_name="$(basename "$bundled_mesh")"
  expected_source=""
  for mesh in "${MESH_V2_FILES[@]}"; do
    if [[ "$(basename "$mesh")" == "$bundled_name" ]]; then
      expected_source="$mesh"
      break
    fi
  done
  if [[ -z "$expected_source" ]] || ! cmp -s "$expected_source" "$bundled_mesh"; then
    echo "Packaged v2 mesh inventory/content differs from source: $bundled_mesh" >&2
    exit 1
  fi
done

echo "Packaged ${#MESH_FILES[@]} v1 + ${#MESH_V2_FILES[@]} v2 mesh assets and required icons; NC7 resources: $INCLUDE_NC7; R141-owned resources: $INCLUDE_R141_OWNED."
