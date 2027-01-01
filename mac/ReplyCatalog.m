#import "Copilot.h"

NSArray<NSString *> *replyProviders(void) {
    return @[@"Codex",@"Claude Code",@"Cursor",@"OpenCode",@"Ollama"];
}

BOOL validReplyID(NSString *provider, NSString *model) {
    if (![replyProviders() containsObject:provider] || ![model isKindOfClass:NSString.class] ||
        !model.length || model.length > 192 || [model hasPrefix:@"-"]) return NO;
    NSCharacterSet *bad = [NSCharacterSet characterSetWithCharactersInString:
        @"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.-_:/+"].invertedSet;
    if ([model rangeOfCharacterFromSet:bad].location != NSNotFound) return NO;
    if ([provider isEqual:@"OpenCode"] && ![model isEqual:@"default"])
        return [model containsString:@"/"] && ![model hasPrefix:@"/"] && ![model hasSuffix:@"/"];
    return YES;
}

@implementation ReplyChoice
+ (instancetype)provider:(NSString *)provider model:(NSString *)model name:(NSString *)name {
    ReplyChoice *choice = ReplyChoice.new;
    choice.provider = provider;
    choice.model = model;
    choice.name = name.length ? name : model;
    choice.efforts = @[];
    return choice;
}
- (NSString *)key { return [NSString stringWithFormat:@"%@|%@",_provider,_model]; }
@end

// Allow a native cache and a T3 provider entry to describe the same model.
// Only consume model metadata. Authentication stays with the provider's CLI.
static NSArray *modelArray(id value) {
    return [value isKindOfClass:NSArray.class] ? value : @[];
}
static NSString *modelString(id value) {
    return [value isKindOfClass:NSString.class] ? value : nil;
}
static void addReplyModels(NSMutableArray<ReplyChoice *> *choices, NSString *provider, NSArray *rows) {
    for (NSDictionary *row in rows) {
        if (![row isKindOfClass:NSDictionary.class] || [row[@"visibility"] isEqual:@"hide"]) continue;
        NSString *slug = modelString(row[@"slug"]);
        if (!validReplyID(provider,slug)) continue;
        NSString *name = modelString(row[@"name"]) ?: modelString(row[@"display_name"]);
        ReplyChoice *choice = nil;
        for (ReplyChoice *item in choices) if ([item.model isEqual:slug]) { choice = item; break; }
        if (!choice) {
            choice = [ReplyChoice provider:provider model:slug name:name];
            [choices addObject:choice];
        } else if (name.length) choice.name = name;
        BOOL codex = [provider isEqual:@"Codex"];
        if (!codex && ![provider isEqual:@"Claude Code"]) continue;
        NSMutableOrderedSet *efforts = [NSMutableOrderedSet orderedSetWithArray:choice.efforts];
        NSArray *supported = codex ? @[@"none",@"minimal",@"low",@"medium",@"high",@"xhigh",@"max",@"ultra",@"persistent"] :
                                     @[@"low",@"medium",@"high",@"xhigh",@"max"];
        for (NSDictionary *level in modelArray(row[@"supported_reasoning_levels"])) {
            if ([level isKindOfClass:NSDictionary.class] && [supported containsObject:level[@"effort"]])
                [efforts addObject:level[@"effort"]];
        }
        if (codex && [modelArray(row[@"additional_speed_tiers"]) containsObject:@"fast"]) choice.supportsFast = YES;
        NSDictionary *caps = row[@"capabilities"];
        if ([caps isKindOfClass:NSDictionary.class]) for (NSDictionary *field in modelArray(caps[@"optionDescriptors"])) {
            if (![field isKindOfClass:NSDictionary.class]) continue;
            for (NSDictionary *option in modelArray(field[@"options"])) {
                if (![option isKindOfClass:NSDictionary.class]) continue;
                NSString *value = modelString(option[@"id"]);
                if (codex && [field[@"id"] isEqual:@"serviceTier"] && [value isEqual:@"priority"]) choice.supportsFast = YES;
                if (([field[@"id"] isEqual:@"effort"] || [field[@"id"] isEqual:@"reasoningEffort"]) &&
                    [supported containsObject:value]) [efforts addObject:value];
            }
        }
        choice.efforts = efforts.array;
    }
}

static NSArray *cachedReplyModels(NSString *provider) {
    NSString *cache = @{@"Codex":@"codex",@"Claude Code":@"claudeAgent",@"Cursor":@"cursor",@"OpenCode":@"opencode"}[provider];
    NSMutableArray *paths = NSMutableArray.array;
    if ([provider isEqual:@"Codex"]) [paths addObject:@"~/.codex/models_cache.json"];
    if (cache) [paths addObject:[NSString stringWithFormat:@"~/.t3/caches/%@.json",cache]];
    NSMutableArray *choices = NSMutableArray.array;
    addReplyModels(choices,provider,@[@{@"slug":@"default",@"name":[provider stringByAppendingString:@" default"]}]);
    for (NSString *path in paths) {
        NSData *data = [NSData dataWithContentsOfFile:path.stringByExpandingTildeInPath];
        id json = data.length ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        if ([json isKindOfClass:NSDictionary.class]) addReplyModels(choices,provider,modelArray(json[@"models"]));
    }
    if ([provider isEqual:@"Claude Code"]) {
        for (NSString *alias in @[@"haiku",@"sonnet",@"opus"]) {
            if ([[choices valueForKey:@"model"] containsObject:alias]) continue;
            [choices addObject:[ReplyChoice provider:provider model:alias name:[@"Claude " stringByAppendingString:alias.capitalizedString]]];
        }
    }
    for (ReplyChoice *item in choices) {
        if ([provider isEqual:@"Codex"] && !item.efforts.count) item.efforts = @[@"low",@"medium",@"high",@"xhigh"];
        if ([provider isEqual:@"Claude Code"] && ([@[@"opus",@"sonnet"] containsObject:item.model]) &&
            !item.efforts.count) item.efforts = @[@"low",@"medium",@"high"];
    }
    return choices;
}

// The login used by Cursor's CLI can differ from the desktop session.
// Prefer an explicit login error over stale cached availability.
static NSString *discoverCLI(NSMutableArray *choices, NSString *provider, NSString *path) {
    BOOL cursor = [provider isEqual:@"Cursor"];
    NSTask *task = NSTask.new;
    task.executableURL = [NSURL fileURLWithPath:path];
    task.currentDirectoryURL = [NSURL fileURLWithPath:NSTemporaryDirectory()];
    task.arguments = cursor ? @[@"--list-models"] : @[@"models"];
    NSMutableDictionary *env = replyEnvironment(path);
    env[@"OPENCODE_DISABLE_AUTOUPDATE"] = @"true";
    env[@"OPENCODE_DISABLE_MODELS_FETCH"] = @"true";
    env[@"NO_COLOR"] = @"1";
    task.environment = env;
    NSPipe *out = NSPipe.pipe;
    task.standardOutput = out;
    task.standardInput = NSFileHandle.fileHandleWithNullDevice;
    task.standardError = out;
    if (![task launchAndReturnError:nil]) return @"Couldn’t launch the CLI. Check the installation.";
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,20*NSEC_PER_SEC),dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{
        if (task.running) [task terminate];
    });
    NSData *data = [out.fileHandleForReading readDataToEndOfFileAndReturnError:nil];
    [task waitUntilExit];
    if (data.length > 1024*1024) return nil;
    NSString *text = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    if (cursor && [text localizedCaseInsensitiveContainsString:@"authentication required"])
        return @"Run cursor-agent login in Terminal, then refresh models.";
    if (task.terminationStatus) return nil;
    for (NSString *row in [text componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet]) {
        NSString *line = [row stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        if (cursor) {
            NSRange separator = [line rangeOfString:@" - "];
            if (separator.location != NSNotFound) {
                NSString *model = [line substringToIndex:separator.location];
                if (![[choices valueForKey:@"model"] containsObject:model])
                    addReplyModels(choices,provider,@[@{@"slug":model,@"name":[line substringFromIndex:NSMaxRange(separator)]}]);
            }
            continue;
        }
        if (![line containsString:@"/"] || [line containsString:@"embedding"] || [line containsString:@"-image"] ||
            [line containsString:@"-tts"] || [line containsString:@"computer-use"]) continue;
        addReplyModels(choices,provider,@[@{@"slug":line}]);
    }
    return nil;
}

void loadReplyModels(NSString *provider, void (^done)(NSArray<ReplyChoice *> *, NSString *)) {
    if ([provider isEqual:@"Ollama"]) {
        loadOllamaModels(^(NSArray *models, NSString *error) {
            NSMutableArray *choices = NSMutableArray.array;
            for (NSString *name in models) if (validReplyID(provider,name))
                [choices addObject:[ReplyChoice provider:provider model:name name:name]];
            done(choices,error);
        });
        return;
    }
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0), ^{
        NSString *path = replyExecutable(provider);
        NSMutableArray *choices = [cachedReplyModels(provider) mutableCopy];
        NSString *error = path ? nil : [NSString stringWithFormat:@"Install %@ and sign in, then refresh.",provider];
        if (path && ([provider isEqual:@"OpenCode"] || [provider isEqual:@"Cursor"]))
            error = discoverCLI(choices,provider,path);
        dispatch_async(dispatch_get_main_queue(), ^{ done(choices,error); });
    });
}
