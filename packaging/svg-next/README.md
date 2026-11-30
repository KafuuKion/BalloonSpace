# Embedded SVG authoring resources

This restores the pinned generator, provider and third-party notices from
commit `31122849937964685df362b80a8ea0d3a5c389ba`. Stage the runtime from the
matching existing macOS installation, then run the standard build. Both steps use a
new private staging directory. The runtime recipe copies files and licenses.
It does not install dependencies or update the pins.

```bash
python3 scripts/package_svg_python_runtime.py \
  --output "$SVG_RUNTIME_STAGING" \
  --provider-manifest packaging/liquid/Resources/CustomShapeAuthoringProvider.json
BALLOON_SVG_AUTHORING_RUNTIME="$SVG_RUNTIME_STAGING/CustomShapePythonRuntime" \
  BALLOON_ENABLE_MODULE_TESTABILITY=1 bash scripts/build_app.sh release
```

The installed application uses the relative paths in
`packaging/svg-next/CustomShapeAuthoringProvider.json` and the packaged runtime.
Keep the provider, its generator closure and the pinned runtime together.
