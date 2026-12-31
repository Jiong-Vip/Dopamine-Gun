#import <UIKit/UIKit.h>
#import <CoreFoundation/CoreFoundation.h>

@interface CCUIToggleModule : NSObject
@property(nonatomic, assign, getter=isSelected) BOOL selected;
- (UIImage *)iconGlyph;
- (UIColor *)selectedColor;
- (void)refreshState;
@end

@interface GunCCModule : CCUIToggleModule {
    BOOL _selected;
}
@end

@implementation GunCCModule

- (UIImage *)iconGlyph {
    NSBundle *bundle = [NSBundle bundleForClass:[self class]];
    UIImage *image = [UIImage imageNamed:@"glyph" inBundle:bundle
               compatibleWithTraitCollection:nil];
    if (image) {
        return [image imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
    }
    return [UIImage systemImageNamed:@"wind"];
}

- (UIColor *)selectedColor {
    return [UIColor systemTealColor];
}

- (BOOL)isSelected {
    return _selected;
}

- (void)setSelected:(BOOL)selected {
    _selected = selected;
    [super refreshState];
    if (selected) {
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                             CFSTR("com.jiong.gun.clean"),
                                             NULL, NULL, true);
        dispatch_async(dispatch_get_main_queue(), ^{
            self->_selected = NO;
            [super refreshState];
        });
    }
}

@end
