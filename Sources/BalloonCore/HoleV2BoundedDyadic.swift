#if (BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT && BALLOON_SINGLE_INVENTORY_DOMAIN_EXPERIMENT && BALLOON_APPROVED_HOLE_GEOMETRY_PREPARATION_EXPERIMENT) || BALLOON_DONUT_PRODUCT_PREPARATION
import Foundation
#if HOLE_V2_LEAF
@testable import BalloonCore
#endif
// Finite binary64 exact predicate arithmetic only. Fixed 160 UInt32 limbs; overflow refuses.
struct HoleV2Dyadic {
 enum Failure:Error {case nonfinite,capacity}
 static let cap=160
 let sign:Int
 let words:[UInt32]
 let exponent:Int
 init(_ value:Double)throws {
  guard value.isFinite else {throw Failure.nonfinite}
  let b=value.bitPattern,e=Int((b>>52)&2047),m=(b&0x000f_ffff_ffff_ffff)|(e==0 ? 0:0x0010_0000_0000_0000)
  self.init(sign:m==0 ? 0:(b>>63==0 ? 1:-1),words:[UInt32(truncatingIfNeeded:m),UInt32(m>>32)],exponent:e==0 ? -1074:e-1023-52)
 }
 private init(sign:Int,words:[UInt32],exponent:Int) {
  var w=words;while w.last==0 {w.removeLast()}
  self.words=w;self.sign=w.isEmpty ? 0:sign;self.exponent=exponent
 }
 private func shifted(_ bits:Int)throws->[UInt32] {
  guard bits>=0 else {throw Failure.capacity}
  if sign==0{return []};let n=bits/32,k=bits%32
  guard words.count+n+1<=Self.cap else {throw Failure.capacity}
  var out=Array(repeating:UInt32(0),count:n),carry:UInt64=0
  for w in words {let x=(UInt64(w)<<k)|carry;out.append(UInt32(truncatingIfNeeded:x));carry=x>>32}
  if carry>0 {out.append(UInt32(carry))};return out
 }
 private static func compare(_ a:[UInt32],_ b:[UInt32])->Int {
  if a.count != b.count{return a.count<b.count ? -1:1}
  for i in a.indices.reversed() where a[i] != b[i] {return a[i]<b[i] ? -1:1};return 0
 }
 func negated()->Self {Self(sign:-sign,words:words,exponent:exponent)}
 func adding(_ b:Self)throws->Self {
  if sign==0{return b};if b.sign==0{return self}
  let e=min(exponent,b.exponent),a=try shifted(exponent-e),bb=try b.shifted(b.exponent-e)
  if sign==b.sign {
   let n=max(a.count,bb.count);guard n+1<=Self.cap else {throw Failure.capacity}
   var out=[UInt32](),carry:UInt64=0
   for i in 0..<n {let x=UInt64(i<a.count ? a[i]:0)+UInt64(i<bb.count ? bb[i]:0)+carry;out.append(UInt32(truncatingIfNeeded:x));carry=x>>32}
   if carry>0 {out.append(UInt32(carry))};return Self(sign:sign,words:out,exponent:e)
  }
  let cmp=Self.compare(a,bb);if cmp==0{return try Self(0)}
  let hi=cmp>0 ? a:bb,lo=cmp>0 ? bb:a;var out=[UInt32](),borrow:Int64=0
  for i in hi.indices {var x=Int64(hi[i])-Int64(i<lo.count ? lo[i]:0)-borrow;if x<0{x += 1<<32;borrow=1}else{borrow=0};out.append(UInt32(x))}
  return Self(sign:cmp>0 ? sign:b.sign,words:out,exponent:e)
 }
 func subtracting(_ b:Self)throws->Self {try adding(b.negated())}
 func multiplied(_ b:Self)throws->Self {
  if sign==0 || b.sign==0{return try Self(0)}
  guard words.count+b.words.count<=Self.cap else {throw Failure.capacity}
  var out=Array(repeating:UInt32(0),count:words.count+b.words.count)
  for i in words.indices {var carry:UInt64=0;for j in b.words.indices {let x=UInt64(words[i])*UInt64(b.words[j])+UInt64(out[i+j])+carry;out[i+j]=UInt32(truncatingIfNeeded:x);carry=x>>32};out[i+b.words.count]=UInt32(carry)}
  return Self(sign:sign*b.sign,words:out,exponent:exponent+b.exponent)
 }
 static func orientation(_ a:Vector2,_ b:Vector2,_ c:Vector2)throws->Self {
  let ax=try Self(a.x),ay=try Self(a.y),bx=try Self(b.x),by=try Self(b.y),cx=try Self(c.x),cy=try Self(c.y)
  return try bx.subtracting(ax).multiplied(cy.subtracting(ay)).subtracting(by.subtracting(ay).multiplied(cx.subtracting(ax)))
 }
 static func sign(_ a:Vector2,_ b:Vector2,_ c:Vector2,minus:Double=0)throws->Int {
  #if BALLOON_DONUT_PRODUCT_PREPARATION && BALLOON_ORIENTATION_SIGN_FILTER_EXPERIMENT
  var trace:HoleV2OrientationSignFilter.Trace? = nil
  if let certified=HoleV2OrientationSignFilter.certify(a,b,c,minus:minus,trace:&trace) {return certified}
  #endif
  return try orientation(a,b,c).subtracting(Self(minus)).sign
 }
}
#endif
