#import "CaptionFlow.h"

@implementation CaptionFlow {
    NSTextField *_field;
    NSFont *_font;
    NSColor *_ink;
    NSString *_text;
    CGFloat _width;
    BOOL _rtl;
}
- (instancetype)initWithField:(NSTextField *)field {
    if (!(self = [super init])) return nil;
    _field = field;
    _font = field.font;
    _ink = field.textColor;
    return self;
}
- (void)reset {
    _text = nil;
    _field.stringValue = @"";
}
- (BOOL)show:(NSString *)text width:(CGFloat)width rtl:(BOOL)rtl {
    if (_width == width && _rtl == rtl && [_text isEqualToString:text]) return NO;
    _width = width;
    _rtl = rtl;
    _text = [text copy];
    _field.baseWritingDirection = rtl ? NSWritingDirectionRightToLeft : NSWritingDirectionLeftToRight;
    _field.alignment = rtl ? NSTextAlignmentRight : NSTextAlignmentLeft;
    NSMutableParagraphStyle *style = NSMutableParagraphStyle.new;
    style.lineBreakStrategy = NSLineBreakStrategyNone;
    style.alignment = _field.alignment;
    style.baseWritingDirection = _field.baseWritingDirection;
    // OPUS can expand a short phrase. Fit an unusually long translation
    // locally without moving the other lane or cropping the first line.
    for (CGFloat size = _font.pointSize; size >= 13; --size) {
        NSFont *font = size == _font.pointSize ? _font : [NSFont systemFontOfSize:size weight:NSFontWeightMedium];
        _field.attributedStringValue = [[NSAttributedString alloc] initWithString:text attributes:@{
            NSFontAttributeName:font, NSParagraphStyleAttributeName:style, NSForegroundColorAttributeName:_ink
        }];
        if (ceil([_field.cell cellSizeForBounds:NSMakeRect(0,0,width,CGFLOAT_MAX)].height)
            <= NSHeight(_field.frame)) break;
    }
    return YES;
}
@end
