#if BALLOON_DONUT_PRODUCT_PREPARATION
import Foundation

// Internal extraction of the reviewed donor normalization; no public rational API.
enum OwnedPacketRowNormalization {
 typealias Q=BoundedRational
 enum Failure:Error {case input,capability,dimensions,coefficientWidth,denominator,nonfinite,limit}
 struct Row {let x:Q,y:Q,c:Q}
 static func normalized(_ r:Row)throws->[Q] {
  func integer(_ words:[UInt32])throws->Q {try Q(sign:1,numeratorWords:words,denominatorWords:[1])}
  func lcm(_ a:Q,_ b:Q)throws->Q {try a.multiplied(by:integer(a.divided(by:b).canonicalWords.denominatorWords))}
  let dx=try integer(r.x.canonicalWords.denominatorWords),dy=try integer(r.y.canonicalWords.denominatorWords),dc=try integer(r.c.canonicalWords.denominatorWords)
  let d=try lcm(lcm(dx,dy),dc)
  let out=try [r.x.multiplied(by:d),r.y.multiplied(by:d),r.c.multiplied(by:d),d]
  guard out.allSatisfy({$0.canonicalWords.denominatorWords == [1]}),d.sign>0 else{throw Failure.denominator}
  return out
 }
 static func row(_ r:DirectDrawableMaterial.AffineRow)throws->Row {guard r.denominator.sign>0 else{throw Failure.denominator};return try Row(x:r.ax.divided(by:r.denominator),y:r.ay.divided(by:r.denominator),c:r.constant.divided(by:r.denominator))}
}
#endif
