<!--
{
  "availability" : [
    "macOS: 10.10.0 -"
  ],
  "documentType" : "symbol",
  "framework" : "AppKit",
  "identifier" : "/documentation/AppKit/NSVisualEffectView/maskImage",
  "metadataVersion" : "0.1.0",
  "role" : "Instance Property",
  "symbol" : {
    "kind" : "Instance Property",
    "modules" : [
      "AppKit"
    ],
    "preciseIdentifier" : "c:objc(cs)NSVisualEffectView(py)maskImage"
  },
  "title" : "maskImage"
}
-->

# maskImage

An image whose alpha channel masks the visual effect view’s material.

```
var maskImage: NSImage? { get set }
```

## Discussion

The default value of this property is `nil`, which is the equivalent of allowing all of the visual effect view’s content to show through. Assigning an image to this property masks the portions of the visual effect view using the image’s alpha channel.

If the visual effect view is the content view of a window, the mask is applied in an appropriate way to the window’s shadow.

---

Copyright &copy; 2026 Apple Inc. All rights reserved. | [Terms of Use](https://www.apple.com/legal/internet-services/terms/site.html) | [Privacy Policy](https://www.apple.com/privacy/privacy-policy)