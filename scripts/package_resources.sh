#!/bin/bash
set -euo pipefail

if [[ "$#" -lt 3 || "$#" -gt 6 ]]; then
  echo "Usage: package_resources.sh SOURCE_ROOT DESTINATION_RESOURCES ICON_FILENAME" >&2
  exit 2
fi

SOURCE_ROOT="$(cd "$1" && pwd)"
DESTINATION="$2"
ICON_FILENAME="$3"
if [[ "$ICON_FILENAME" != *.icns ]]; then
  ICON_FILENAME="$ICON_FILENAME.icns"
fi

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
# Clean any stale legacy directories if reusing a previous bundle directory.
rm -rf "$DESTINATION/meshes" "$DESTINATION/NC7" "$DESTINATION/R141Owned" \
  "$DESTINATION/CustomShapeAuthoringProvider.json" \
  "$DESTINATION/CustomShapeAuthoringRuntime" \
  "$DESTINATION/CustomShapePythonRuntime"
mkdir -p "$DESTINATION/meshes-v2"
for mesh in "${MESH_V2_FILES[@]}"; do
  cp "$mesh" "$DESTINATION/meshes-v2/"
done
cp "$SOURCE_ROOT/Resources/$ICON_FILENAME" "$DESTINATION/$ICON_FILENAME"
cp "$SOURCE_ROOT/Resources/MenuBar/MenuBarIcon.png" "$DESTINATION/MenuBarIcon.png"
cp "$SOURCE_ROOT/Resources/MenuBar/MenuBarIcon@2x.png" "$DESTINATION/MenuBarIcon@2x.png"

# Refuse to sign a reused bundle directory that contains stale mesh files.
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

echo "Packaged ${#MESH_V2_FILES[@]} v2 mesh assets and required icons."
