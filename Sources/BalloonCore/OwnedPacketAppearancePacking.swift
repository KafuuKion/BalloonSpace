#if BALLOON_DONUT_PRODUCT_PREPARATION
import Foundation

// Appearance only; exact ownership packet remains authoritative and unchanged.
enum OwnedPacketAppearancePacking {
 typealias Q=BoundedRational
 struct Integer {let sign:Int,words:[UInt32]}
 struct Input {let coefficients:[Integer]}
 struct Area {let numerator:[UInt32],denominator:[UInt32],sign:Int}
 struct Result {let row:OwnedPacketCoefficientIntervals.PackedFloatRow?,scaleExponent:Int?,reason:String?}
 static func extract(_ row:[Q])throws->Input {
  guard row.count==4,row.allSatisfy({$0.canonicalWords.denominatorWords==[1]}),row[3].sign>0 else {throw NSError(domain:"direct-input-not-admitted",code:1)}
  return Input(coefficients:row.map{Integer(sign:$0.sign,words:$0.canonicalWords.numeratorWords)})
 }
 static func extractArea(_ area:Q)->Area {let w=area.canonicalWords;return Area(numerator:w.numeratorWords,denominator:w.denominatorWords,sign:w.sign)}
 static func width(_ words:[UInt32])->Int {guard let last=words.last else{return 0};return (words.count-1)*32+32-last.leadingZeroBitCount}
 static func magnitude(_ words:[UInt32])->Double? {
  guard words.count<=4,words.isEmpty || words.last! != 0 else{return nil}
  var value=0.0;for word in words.reversed(){value=value*4294967296.0+Double(word)}
  return value.isFinite ? value:nil
 }
 static func area(_ a:Area)->Double? {
  guard a.sign==1,let n=magnitude(a.numerator),let d=magnitude(a.denominator),n>0,d>0 else{return nil}
  let value=n/d;return value.isFinite && value>0 ? value:nil
 }
 static func convert(_ input:Input,area:Double=1)->Result {
  func refuse(_ reason:String)->Result {Result(row:nil,scaleExponent:nil,reason:reason)}
  guard input.coefficients.count==4,area.isFinite,area>0 else{return refuse("shape-or-area")}
  var values=[Double]()
  for c in input.coefficients {
   guard [-1,0,1].contains(c.sign),let m=magnitude(c.words),(m==0)==(c.sign==0) else{return refuse("coefficient-width-or-sign")}
   values.append(Double(c.sign)*m)
  }
  guard values[3]>0 else{return refuse("nonpositive-denominator")}
  values[3] *= area
  guard values.allSatisfy({$0.isFinite}),values[3]>0 else{return refuse("nonfinite-or-underflow-denominator")}
  let maximum=values.map(abs).max()!,exponent=maximum.exponent+1
  let scale=Double(sign:.plus,exponent:-exponent,significand:1)
  guard scale.isFinite,scale>0 else{return refuse("power-two-scale")}
  let scaled=values.map{$0*scale},hi=scaled.map{Float($0)}
  guard hi.allSatisfy({$0.isFinite}),hi[3]>=Float.leastNormalMagnitude else{return refuse("float-denominator-or-high")}
  let lo=zip(scaled,hi).map{Float($0.0-Double($0.1))}
  guard lo.allSatisfy({$0.isFinite}) else{return refuse("nonfinite-low")}
  return Result(row:.init(hi:hi,lo:lo),scaleExponent:exponent,reason:nil)
 }
}
#endif
