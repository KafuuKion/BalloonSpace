<!--
{
  "availability" : [
    "macOS: 10.10.0 -"
  ],
  "documentType" : "symbol",
  "framework" : "AppKit",
  "identifier" : "/documentation/AppKit/NSVisualEffectView",
  "metadataVersion" : "0.1.0",
  "role" : "Class",
  "symbol" : {
    "kind" : "Class",
    "modules" : [
      "AppKit"
    ],
    "preciseIdentifier" : "c:objc(cs)NSVisualEffectView"
  },
  "title" : "NSVisualEffectView"
}
-->

# NSVisualEffectView

A view that adds translucency and vibrancy effects to the views in your interface.

```
class NSVisualEffectView
```

## Overview

Use visual effect views primarily as background views for your app’s content. A visual effect view makes your foreground content more prominent by employing the following effects:

- **Translucency** and the blurring of background content adds depth to your interface.
- **Vibrancy** is a subtle blending of foreground and background colors to increase the contrast and make the foreground content stand out visually.

The material and blending mode you assign determines the exact appearance of the visual effect. Not all materials support transparency, and materials apply vibrancy in different ways. The appearance and behavior of materials can also change based on system settings, so always pick a material based on its intended use. For example, use the [`NSVisualEffectView.Material.sidebar`](/documentation/AppKit/NSVisualEffectView/Material-swift.enum/sidebar) material when your view serves as the background of your window’s sidebar.  Don’t select materials based on the apparent colors they impart on your interface.

AppKit creates visual effect views automatically for window titlebars, popovers, and source list table views. You don’t need to add visual effect views to those elements of your interface.

### Choosing a Translucency Effect for Your View

For visual effect views you create yourself, use the [`blendingMode`](/documentation/AppKit/NSVisualEffectView/blendingMode-swift.property) property to specify how and where you want the translucency applied.

- **Behind-window blending** uses the content behind the window as the background for your visual effect view. Behind-window blending makes your entire window stand out above other windows and apps on the desktop. Sheets and popovers use behind-window blending.
- **In-window blending** uses the window’s content as the background for your visual effect view. Typically, you use in-window blending with scrolling content, so that the scrolled content remains partially visible under other parts of your window chrome. Toolbars always use in-window blending.

![An illustration of a window whose title bar and side bar use visual effect views with different blending options. The title bar uses in-window blending which blends content from the window with the bar. The side bar uses behind-window blending, which allows part of the desktop to show through. ](images/com.apple.appkit/media-3198506@2x.png)

### Enabling Vibrancy for Foreground Content

The presence of a visual effect view in your view hierarchy does not automatically add vibrancy to your content. For custom views, you must explicitly enable vibrancy by overriding the [`allowsVibrancy`](/documentation/AppKit/NSView/allowsVibrancy) property and returning <doc://com.apple.documentation/documentation/Swift/true>.

> Note:
> AppKit views and controls automatically add vibrancy where appropriate. For example, ``doc://com.apple.appkit/documentation/AppKit/NSTextField`` enables vibrancy to increase the contrast between the text and background. Don’t change the vibrancy settings of standard AppKit views and controls.

It is recommended that you enable vibrancy only in the leaf views of your view hierarchy. Subviews inherit the vibrancy of their parent. Once enabled in a parent view, a subview cannot turn off vibrancy. As a result, enabling vibrancy in a parent view can lead to subviews that look incorrect if they are not designed to take advantage of the vibrancy effect.

Vibrancy works best when your custom views contain grayscale content. Combining a grayscale foreground with a color background works well, because AppKit improves the contrast while only subtly changing the foreground hue. The same isn’t always true when blending two different color values. Dramatically different foreground and background hues can cancel each other out or result in colors that don’t match your original designs.

Instead of defining custom grayscale color assets, consider using the built-in colors [`labelColor`](/documentation/AppKit/NSColor/labelColor), [`secondaryLabelColor`](/documentation/AppKit/NSColor/secondaryLabelColor), [`tertiaryLabelColor`](/documentation/AppKit/NSColor/tertiaryLabelColor), and [`quaternaryLabelColor`](/documentation/AppKit/NSColor/quaternaryLabelColor). While typically used with text, these colors are applicable with any app content. The built-in colors represent varying levels of contrast for your content, with [`labelColor`](/documentation/AppKit/NSColor/labelColor) offering the most contrast, and [`quaternaryLabelColor`](/documentation/AppKit/NSColor/quaternaryLabelColor) offering the least contrast.

### Subclassing Notes

If you subclass `NSVisualEffectView`:

- Always call `super` if you override [`viewDidMoveToWindow()`](/documentation/AppKit/NSView/viewDidMoveToWindow()) or [`viewWillMove(toWindow:)`](/documentation/AppKit/NSView/viewWillMove(toWindow:)).
- Do not override [`draw(_:)`](/documentation/AppKit/NSView/draw(_:)) or [`updateLayer()`](/documentation/AppKit/NSView/updateLayer()).

## Topics

### Specifying the Background Material

[`var material: NSVisualEffectView.Material`](/documentation/AppKit/NSVisualEffectView/material-swift.property)

The material shown by the visual effect view.

[`enum Material`](/documentation/AppKit/NSVisualEffectView/Material-swift.enum)

Constants to specify the material shown by the visual effect view.

### Specifying the Effect Appearance

[`var blendingMode: NSVisualEffectView.BlendingMode`](/documentation/AppKit/NSVisualEffectView/blendingMode-swift.property)

A value indicating how the view’s contents blend with the surrounding content.

[`enum BlendingMode`](/documentation/AppKit/NSVisualEffectView/BlendingMode-swift.enum)

Constants that specify whether the visual effect view blends with what’s either behind or within the window.

[`var isEmphasized: Bool`](/documentation/AppKit/NSVisualEffectView/isEmphasized)

A Boolean value indicating whether to emphasize the look of the material.

[`var interiorBackgroundStyle: NSView.BackgroundStyle`](/documentation/AppKit/NSVisualEffectView/interiorBackgroundStyle)

The view’s interior background style.

### Masking the Visual Effect

[`var maskImage: NSImage?`](/documentation/AppKit/NSVisualEffectView/maskImage)

An image whose alpha channel masks the visual effect view’s material.

### Enabling or Disabling the Effect

[`var state: NSVisualEffectView.State`](/documentation/AppKit/NSVisualEffectView/state-swift.property)

A value that indicates whether a view has a visual effect applied.

[`enum State`](/documentation/AppKit/NSVisualEffectView/State-swift.enum)

Constants to specify how the material appearance should reflect window activity state.

### Handling Moves to a Different Window

[`func viewDidMoveToWindow()`](/documentation/AppKit/NSVisualEffectView/viewDidMoveToWindow())

Notifies the view that it moved to a new window.

[`func viewWillMove(toWindow: NSWindow?)`](/documentation/AppKit/NSVisualEffectView/viewWillMove(toWindow:))

Notifies the view immediately before it moves to a new window (which may be `nil`).

## Relationships

### Conforms To

[`NSTouchBarProvider`](/documentation/AppKit/NSTouchBarProvider)

[`Sendable`](/documentation/Swift/Sendable)

[`NSCoding`](/documentation/Foundation/NSCoding)

[`NSAnimatablePropertyContainer`](/documentation/AppKit/NSAnimatablePropertyContainer)

[`NSDraggingDestination`](/documentation/AppKit/NSDraggingDestination)

[`NSAppearanceCustomization`](/documentation/AppKit/NSAppearanceCustomization)

[`Equatable`](/documentation/Swift/Equatable)

[`CustomDebugStringConvertible`](/documentation/Swift/CustomDebugStringConvertible)

[`Hashable`](/documentation/Swift/Hashable)

[`NSStandardKeyBindingResponding`](/documentation/AppKit/NSStandardKeyBindingResponding)

[`NSAccessibilityProtocol`](/documentation/AppKit/NSAccessibilityProtocol)

[`CVarArg`](/documentation/Swift/CVarArg)

[`NSUserActivityRestoring`](/documentation/AppKit/NSUserActivityRestoring)

[`NSObjectProtocol`](/documentation/ObjectiveC/NSObjectProtocol)

[`NSAccessibilityElementProtocol`](/documentation/AppKit/NSAccessibilityElementProtocol)

[`NSUserInterfaceItemIdentification`](/documentation/AppKit/NSUserInterfaceItemIdentification)

[`CustomStringConvertible`](/documentation/Swift/CustomStringConvertible)

[`SendableMetatype`](/documentation/Swift/SendableMetatype)

### Inherits From

[`NSView`](/documentation/AppKit/NSView)

---

Copyright &copy; 2026 Apple Inc. All rights reserved. | [Terms of Use](https://www.apple.com/legal/internet-services/terms/site.html) | [Privacy Policy](https://www.apple.com/privacy/privacy-policy)