#import "accessibility.h"

static id findButton(id node, NSString *label, NSUInteger depth, NSUInteger *remaining) {
    if (!node || depth > 40 || *remaining == 0) return nil;
    --*remaining;
    NSString *role = [node respondsToSelector:@selector(accessibilityRole)] ? [node accessibilityRole] : nil;
    NSString *title = [node respondsToSelector:@selector(accessibilityLabel)] ? [node accessibilityLabel] : nil;
    if ([role isEqualToString:NSAccessibilityButtonRole] && [title isEqualToString:label] && [node respondsToSelector:@selector(accessibilityPerformPress)]) return node;
    NSArray *children = [node respondsToSelector:@selector(accessibilityChildren)] ? [node accessibilityChildren] : nil;
    for (id child in children) {
        id found = findButton(child, label, depth + 1, remaining);
        if (found) return found;
    }
    return nil;
}

bool fixture_press_draft_button(NSView *view, NSString *label) {
    NSUInteger remaining = 2000;
    id button = findButton(view, label, 0, &remaining);
    return button && [button accessibilityPerformPress];
}
