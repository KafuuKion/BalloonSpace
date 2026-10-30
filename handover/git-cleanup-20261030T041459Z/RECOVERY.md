# Git cleanup identity recovery

Read ID-MAPPINGS.json for old-to-new commit/tree/ref identities. Native refs/replace entries allow ordinary Git old-commit navigation where supported; GIT_NO_REPLACE_OBJECTS=1 exposes real stored identities. Deleted test data is not restored. Old snapshot replay requiring deleted data is intentionally non-migratable. Current working-tree source remains unchanged. Update the project CURRENT-HANDOFF/CURRENT-RECOVERY navigation to this actual receipt; this local script does not claim it updated Drive.
