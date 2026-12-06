matgap notes 2026-12-05 (read-only). Key evidence:
- No curve tests in Tests/ (removed in 463d01c1 with other agent tests). Nothing was run.
- Real long curve: data/physics/pressure-curve.csv (958 rows, lambda,dP_Pa,T_N_per_m) -> no in-app CSV import; no tracked helper tool.
- Editor: MaterialCurveLibraryView.swift:543-690; form: MaterialCurveEditorForm.swift; adapter: MaterialCurveSettingsEditor.swift.
- Selection (selectedID) has no runtime consumer; MaterialCurveCandidatePolicy.enabled=false is unused.
