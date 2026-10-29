import Foundation

/// Historical isotropic visual approximation, not measured 3D areal strain.
/// Body: current/rest regional perimeter ratio (selected bulk excludes local-neck
/// edges). Throat: sqrt(targetArea/deflatedArea), falling back to regional ratio.
/// The original three-vertex chamber/throat blend and lambdaMax cap are retained.
/// Axial local-edge mechanical strain is deliberately a separate readout.
public enum OpticalMembraneStretchPolicy {
    public static let identity = "regional-optical-membrane-stretch/perimeter-throat-area/v1"
}
