// Exercise the platform's actual accessibility bridge with synthetic audio.
static void press(UIView *screen, NSString *prefix) {
    for (UIView *view in screen.subviews) {
        for (UIAccessibilityElement *e in view.accessibilityElements) {
            if ([e.accessibilityLabel hasPrefix:prefix] && [e accessibilityActivate]) {
                NSLog(@"Glance smoke pressed %@", prefix);
                return;
            }
        }
    }
    NSLog(@"Glance smoke missing %@", prefix);
}

static void smoke(UIView *screen) {
    NSString *mode = NSProcessInfo.processInfo.environment[@"GLANCE_SMOKE"];
    if (mode.length == 0) return;
    NSArray *actions = [mode componentsSeparatedByString:@","];
    for (NSString *item in actions) {
        NSArray *parts = [item componentsSeparatedByString:@"="];
        if (parts.count != 2) continue;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, [parts[0] doubleValue] * NSEC_PER_SEC),
                       dispatch_get_main_queue(), ^{ press(screen, parts[1]); });
    }
}
