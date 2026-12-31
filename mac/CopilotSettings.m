#import "Copilot.h"

@interface CopilotSettings : NSWindowController <NSComboBoxDelegate>
@property NSPopUpButton *provider;
@property NSComboBox *models;
@property NSSwitch *toggle;
@property NSTextField *instructions, *note, *privacy;
@property NSButton *save;
@property NSUInteger generation;
@property BOOL available;
@end

@implementation CopilotSettings
- (NSTextField *)label:(NSString *)text frame:(NSRect)frame {
    NSTextField *label = [NSTextField wrappingLabelWithString:text];
    label.font = [NSFont systemFontOfSize:13 weight:NSFontWeightMedium];
    label.frame = frame;
    [self.window.contentView addSubview:label];
    return label;
}

- (instancetype)init {
    NSPanel *panel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0,0,436,356)
        styleMask:NSWindowStyleMaskTitled|NSWindowStyleMaskClosable backing:NSBackingStoreBuffered defer:NO];
    if (!(self = [super initWithWindow:panel])) return nil;
    panel.title = @"Glance Copilot";
    panel.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
    panel.hidesOnDeactivate = NO;
    panel.contentView.wantsLayer = YES;
    panel.contentView.layer.backgroundColor = [NSColor colorWithWhite:.11 alpha:1].CGColor;
    panel.becomesKeyOnlyIfNeeded = NO;
    panel.releasedWhenClosed = NO;
    [panel center];
    NSTextField *title = [self label:@"Suggest replies" frame:NSMakeRect(20,315,250,23)];
    title.font = [NSFont systemFontOfSize:16 weight:NSFontWeightSemibold];
    [self label:@"Click the reply arrow in the notch or press ⌥⌘A." frame:NSMakeRect(20,291,402,20)];
    _toggle = NSSwitch.new;
    _toggle.frame = NSMakeRect(370,314,46,26);
    _toggle.target = self;
    _toggle.action = @selector(validate);
    [_toggle setAccessibilityLabel:@"Suggest replies"];
    [panel.contentView addSubview:_toggle];

    [self label:@"Provider" frame:NSMakeRect(20,251,88,20)];
    _provider = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(122,247,296,28)];
    [_provider addItemsWithTitles:@[@"Ollama",@"Codex",@"Claude Code"]];
    _provider.target = self;
    _provider.action = @selector(refresh);
    [_provider setAccessibilityLabel:@"Model provider"];
    [panel.contentView addSubview:_provider];
    [self label:@"Model" frame:NSMakeRect(20,214,86,20)];
    _models = [[NSComboBox alloc] initWithFrame:NSMakeRect(125,211,253,26)];
    _models.completes = YES;
    _models.delegate = self;
    _models.numberOfVisibleItems = 9;
    [_models setAccessibilityLabel:@"Reply model"];
    [panel.contentView addSubview:_models];
    NSButton *scan = [NSButton buttonWithImage:[NSImage imageWithSystemSymbolName:@"arrow.clockwise"
        accessibilityDescription:@"Refresh models"] target:self action:@selector(refresh)];
    scan.frame = NSMakeRect(382,210,35,28);
    scan.toolTip = @"Check again for models";
    [panel.contentView addSubview:scan];
    _note = [self label:@"" frame:NSMakeRect(123,183,296,26)];
    _note.font = [NSFont systemFontOfSize:11];
    [self label:@"Instructions" frame:NSMakeRect(20,155,104,20)];
    _instructions = [NSTextField textFieldWithString:@""];
    _instructions.placeholderString = @"Optional, e.g. “Keep it casual”";
    _instructions.frame = NSMakeRect(125,152,289,26);
    [_instructions setAccessibilityLabel:@"Optional instructions until quit"];
    [panel.contentView addSubview:_instructions];
    NSTextField *hint = [self label:@"Cleared when you quit Glance." frame:NSMakeRect(123,130,288,17)];
    hint.font = [NSFont systemFontOfSize:11];
    hint.textColor = NSColor.secondaryLabelColor;
    _privacy = [self label:@"" frame:NSMakeRect(20,57,396,60)];
    _privacy.font = [NSFont systemFontOfSize:12];
    _privacy.textColor = NSColor.secondaryLabelColor;
    NSButton *cancel = [NSButton buttonWithTitle:@"Cancel" target:self action:@selector(close)];
    cancel.keyEquivalent = @"\e";
    cancel.frame = NSMakeRect(230,13,90,32);
    [panel.contentView addSubview:cancel];
    _save = [NSButton buttonWithTitle:@"Save" target:self action:@selector(apply)];
    _save.keyEquivalent = @"\r";
    _save.frame = NSMakeRect(325,13,94,32);
    [panel.contentView addSubview:_save];
    return self;
}

- (void)showWindow:(id)sender {
    ReplyModel *model = ReplyModel.current;
    [_provider selectItemWithTitle:model.provider];
    _toggle.state = model.enabled;
    _instructions.stringValue = model.instructions ?: @"";
    [self refresh];
    [NSApp activate];
    [super showWindow:sender];
}

- (void)validate {
    NSString *name = _models.stringValue;
    NSCharacterSet *bad = [NSCharacterSet characterSetWithCharactersInString:
        @"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.-_:/+"].invertedSet;
    BOOL valid = name.length && name.length <= 128 && ![name hasPrefix:@"-"] &&
        [name rangeOfCharacterFromSet:bad].location == NSNotFound;
    if ([_provider.title isEqual:@"Ollama"]) valid = [_models.objectValues containsObject:name];
    _save.enabled = !_toggle.state || (_available && valid);
}
- (void)controlTextDidChange:(NSNotification *)notification { [self validate]; }
- (void)comboBoxSelectionDidChange:(NSNotification *)notification {
    dispatch_async(dispatch_get_main_queue(), ^{ [self validate]; });
}
- (void)refresh {
    NSString *provider = _provider.title;
    BOOL local = [provider isEqual:@"Ollama"];
    _privacy.stringValue = local ?
        @"Only when you ask, Glance sends up to five captions and your instructions to Ollama on this Mac. Choose a local chat model. No audio is sent." :
        [NSString stringWithFormat:@"Only when you ask, Glance sends up to five captions and your instructions to %@ using your existing sign-in. Text may leave your Mac and be retained by the provider. No audio is sent.",provider];
    NSUInteger request = ++_generation;
    _available = NO;
    _models.enabled = NO;
    [_models removeAllItems];
    _models.stringValue = @"";
    _note.stringValue = @"Looking for models…";
    _note.textColor = NSColor.secondaryLabelColor;
    [self validate];
    loadReplyModels(provider, ^(NSArray *models, NSString *error) {
        if (request != self.generation) return;
        self.available = !error;
        self.note.textColor = error ? NSColor.systemOrangeColor : NSColor.secondaryLabelColor;
        self.note.stringValue = error ?: (local ? @"Installed chat models" : @"Choose a model or enter its ID.");
        [self.models addItemsWithObjectValues:models];
        self.models.enabled = !error;
        self.models.editable = !local;
        ReplyModel *saved = ReplyModel.current;
        NSString *name = [saved.provider isEqual:provider] && saved.model.length ? saved.model : models.firstObject;
        if (!local || [models containsObject:name]) self.models.stringValue = name ?: @"";
        else if (models.count) self.note.stringValue = @"Saved model missing. Choose another.";
        [self validate];
    });
}
- (void)apply {
    [self validate];
    if (!_save.enabled) return;
    ReplyModel *model = ReplyModel.current;
    model.enabled = _toggle.state;
    if (_models.stringValue.length) {
        model.provider = _provider.title;
        model.model = _models.stringValue;
    }
    model.instructions = _instructions.stringValue;
    [model save];
    copilotSettingsChanged();
    [self close];
}
@end

void showCopilotSettings(void) {
    static CopilotSettings *settings;
    if (!settings) settings = CopilotSettings.new;
    [settings showWindow:nil];
}
