#if BALLOON_DONUT_PRODUCT_PREPARATION
import Foundation
#if canImport(OrientationEnvironment)
import OrientationEnvironment
#endif

/// The direct path's conservative sign/conversion implementation. It does not
/// change HoleV2Dyadic's existing default/profile. Exact arithmetic is the
/// fallback for every ambiguous, unsupported or extreme filtered sign.
/// Compiler/LTO review remains a release gate for the optional floating filter.
enum DirectDrawableNumerics {
 typealias Q=BoundedRational
 typealias I=SoftBalloon.RestorationInterval
 enum Failure:Error {case arithmetic,conversionBound}
 struct Converted {
  let points:[Vector2],errors:[Double],physicalBound:Double,logicalBound:Double
 }
 static func requireArithmetic()throws {
  #if canImport(OrientationEnvironment)
  guard balloon_orientation_environment_supported()==1 else {throw Failure.arithmetic}
  #endif
  guard SoftBalloon.restorationFloatingPointSupported() else {throw Failure.arithmetic}
 }
 private static func filteredEnvironment()->Bool {
  #if canImport(OrientationEnvironment)
  return balloon_orientation_environment_supported()==1 && SoftBalloon.restorationFloatingPointSupported()
  #else
  return false
  #endif
 }
 private static func normalOrZero(_ x:Double)->Bool {
  let bits=x.bitPattern & 0x7fff_ffff_ffff_ffff
  return bits==0 || (bits>0x0010_0000_0000_0000 && bits<0x7ff0_0000_0000_0000)
 }
 private static func supported(_ x:I)->Bool {
  x.isExactZero || (x.lo != 0 && x.hi != 0 && normalOrZero(x.lo) && normalOrZero(x.hi))
 }
 private static func checked(_ x:I)throws->I {
  guard supported(x) else {throw Failure.arithmetic};return x
 }
 private static func product(_ a:I,_ b:I)throws->I {
  if !a.isExactZero && !b.isExactZero {
   func exponent(_ x:Double)->Int {Int((x.bitPattern>>52)&2047)-1023}
   let exponents=[exponent(a.lo)+exponent(b.lo),exponent(a.lo)+exponent(b.hi),
                  exponent(a.hi)+exponent(b.lo),exponent(a.hi)+exponent(b.hi)]
   guard exponents.allSatisfy({$0>=(-1021) && $0<=1021}) else {throw Failure.arithmetic}
  }
  return try checked(a*b)
 }
 static func filteredSign(_ a:Vector2,_ b:Vector2,_ c:Vector2,minus:Double=0)->Int? {
  guard HoleV2Dyadic.cap>=133,filteredEnvironment(),
        [a.x,a.y,b.x,b.y,c.x,c.y,minus].allSatisfy(normalOrZero) else {return nil}
  do {
   let dx=try checked(I(b.x)-I(a.x)),ey=try checked(I(c.y)-I(a.y))
   let dy=try checked(I(b.y)-I(a.y)),ex=try checked(I(c.x)-I(a.x))
   let determinant=try checked(product(dx,ey)-product(dy,ex))
   let result=try checked(determinant-I(minus))
   if result.lo>0 {return 1};if result.hi<0 {return -1};return nil
  } catch {return nil}
 }
 static func sign(_ a:Vector2,_ b:Vector2,_ c:Vector2,minus:Double=0)throws->Int {
  if let sign=filteredSign(a,b,c,minus:minus) {return sign}
  return try HoleV2Dyadic.orientation(a,b,c).subtracting(HoleV2Dyadic(minus)).sign
 }
 private static func exactError(_ local:Double,_ origin:Double,_ source:Double,allowed:Double)throws->Double {
  let difference=try Q(exactly:local).adding(Q(exactly:origin)).subtracting(Q(exactly:source))
  let absolute=difference.sign<0 ? difference.negated():difference
  guard try absolute.compared(to:Q(exactly:allowed))<=0 else {throw Failure.conversionBound}
  let nearest=try absolute.toDouble()
  let bound=try Q(exactly:nearest).compared(to:absolute)<0 ? nearest.nextUp:nearest
  guard bound.isFinite,bound>=0,bound<=allowed else {throw Failure.conversionBound}
  return bound
 }
 /// One batch-local conversion policy, checked before any hardware subtraction.
 /// The exact compatibility path is the existing drawable fallback. Callers keep
 /// their own finite-output/error gates and (for drawable) reconstruction bounds.
 struct CoordinateConverter {
  let usesHardwareArithmetic:Bool
  init() { usesHardwareArithmetic=DirectDrawableNumerics.filteredEnvironment() }
  func difference(_ source:Double,_ center:Double)throws->Double {
   let raw:Double
   if usesHardwareArithmetic {
    raw=SoftBalloon.restorationRoundedAdd(source,-center)
    // Hardware signed zero matches Q's canonical exact zero on this path.
    return raw == 0 ? 0 : raw
   }
   // Q already canonicalizes exact zero. Do not compare a subnormal with zero:
   // an unsupported DAZ environment could change its sign/representation.
   return try Q(exactly:source).subtracting(Q(exactly:center)).toDouble()
  }
 }
 static func localCoordinates(_ points:[Vector2],origin:Vector2,physicalCount:Int)throws->Converted {
  try requireArithmetic()
  guard physicalCount>=0,physicalCount<=points.count,HoleGeometryKernel.finite(origin),
        points.allSatisfy(HoleGeometryKernel.finite) else {throw Failure.arithmetic}
  let converter=CoordinateConverter()
  let intervalMode=converter.usesHardwareArithmetic
  func coordinate(_ source:Double,_ center:Double)throws->(Double,Double) {
   let rawDifference=try converter.difference(source,center)
   let difference = rawDifference == 0 ? 0 : rawDifference
   let float=Float(difference),local=Double(float)
   guard difference.isFinite,float.isFinite else {throw Failure.arithmetic}
   // The one RNE Double subtraction plus the actual Float conversion may lose
   // at most half an ULP at each stage. Outward-rounded sum is a real gate.
   let allowed=(Double(float.ulp)*0.5+difference.ulp*0.5).nextUp
   guard allowed.isFinite,allowed>0 else {throw Failure.conversionBound}
   if intervalMode {
    do {
     let residual=try I(local)+I(center)-I(source)
     let bound=max(abs(residual.lo),abs(residual.hi))
     if bound.isFinite && bound<=allowed {return(local,bound)}
    } catch { /* Exact fallback below handles an inconclusive enclosure. */ }
   }
   return (local,try exactError(local,center,source,allowed:allowed))
  }
  var local=[Vector2](),errors=[Double](),physical=0.0,logical=0.0
  local.reserveCapacity(points.count);errors.reserveCapacity(points.count)
  for (i,p) in points.enumerated() {
   let x=try coordinate(p.x,origin.x),y=try coordinate(p.y,origin.y),bound=max(x.1,y.1)
   local.append(Vector2(x:x.0,y:y.0));errors.append(bound);logical=max(logical,bound)
   if i<physicalCount {physical=max(physical,bound)}
  }
  return Converted(points:local,errors:errors,physicalBound:physical,logicalBound:logical)
 }
}
#endif
