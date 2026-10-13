#!/bin/bash
set -euo pipefail

if [[ "$#" -ne 3 ]]; then
  echo "Usage: package_resources.sh SOURCE_ROOT DESTINATION_RESOURCES ICON_FILENAME" >&2
  exit 2
fi

SOURCE_ROOT="$(cd "$1" && pwd)"
DESTINATION="$2"
ICON_FILENAME="$3"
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

# Preflight every required input before writing any resource into the bundle.
mkdir -p "$DESTINATION/meshes"
for mesh in "${MESH_FILES[@]}"; do
  cp "$mesh" "$DESTINATION/meshes/"
done
cp "$SOURCE_ROOT/Resources/$ICON_FILENAME" "$DESTINATION/$ICON_FILENAME"
cp "$SOURCE_ROOT/Resources/MenuBar/MenuBarIcon.png" "$DESTINATION/MenuBarIcon.png"
cp "$SOURCE_ROOT/Resources/MenuBar/MenuBarIcon@2x.png" "$DESTINATION/MenuBarIcon@2x.png"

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

echo "Packaged ${#MESH_FILES[@]} mesh assets and required icons."
