// Included by overlay.m. Stand in for a signed-in CLI, never use real call
// data, the network, or a model subscription in the normal test suite.
static void pumpReplyEvents(void) {
    [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.15]];
}

static void (^finishTranslation)(NSString *);
void translateSpeech(NSString *text, NSString *source, NSString *target, BOOL final, void (^done)(NSString *)) {
    finishTranslation = done;
}

// Exercise the actual hit target, including clicks directly over the label.
static void clickReplyRow(ReplyRow *row) {
    NSPoint point = [row convertPoint:NSMakePoint(65,NSMidY(row.bounds)) toView:nil];
    NSCAssert([surface hitTest:point] == row && !panel.ignoresMouseEvents,@"Row receives clicks");
    NSEvent *(^mouse)(NSEventType) = ^NSEvent *(NSEventType type) {
        return [NSEvent mouseEventWithType:type location:point modifierFlags:0 timestamp:NSProcessInfo.processInfo.systemUptime
            windowNumber:panel.windowNumber context:nil eventNumber:1 clickCount:1 pressure:type == NSEventTypeLeftMouseDown ? 1 : 0];
    };
    NSEvent *down = mouse(NSEventTypeLeftMouseDown);
    [NSApp postEvent:mouse(NSEventTypeLeftMouseUp) atStart:YES];
    [panel sendEvent:down];
    // Some AppKit versions track the release inside mouseDown:.
    NSEvent *up = [NSApp nextEventMatchingMask:NSEventMaskLeftMouseUp untilDate:NSDate.distantPast
                                        inMode:NSDefaultRunLoopMode dequeue:YES];
    if (up) [panel sendEvent:up];
}

// Cache entries may come from several CLIs with the same model ID.
static void testReplyCatalog(void) {
    NSMutableArray<ReplyChoice *> *items = NSMutableArray.array;
    addReplyModels(items,@"Codex",@[
        @{@"slug":@"ignored",@"visibility":@"hide"},@{@"slug":@"-flag"},@{@"slug":NSNull.null},
        @{@"slug":@"example",@"display_name":@"Example",@"supported_reasoning_levels":@[@{@"effort":@"low"}]}]);
    addReplyModels(items,@"Codex",@[@{@"slug":@"example",@"name":@"Friendly name",@"capabilities":@{
        @"optionDescriptors":@[
            @{@"id":@"reasoningEffort",@"options":@[@{@"id":@"low"},@{@"id":@"medium"}]},
            @{@"id":@"serviceTier",@"options":@[@{@"id":@"priority"}]}]}}]);
    ReplyChoice *item = items.firstObject;
    NSCAssert(items.count == 1 && item.supportsFast && [item.name isEqual:@"Friendly name"] &&
              [item.efforts isEqual:(@[@"low",@"medium"])],@"Merge provider capabilities without duplicates");
    NSCAssert(validReplyID(@"OpenCode",@"provider/my-model") && !validReplyID(@"OpenCode",@"missing-provider") &&
              !validReplyID(@"Other",@"default") && !validReplyID(@"Claude Code",@"--dangerous") &&
              validReplyID(@"Ollama",@"qwen:1.5b"),@"Only supported providers and model identifiers");
}

// Off must be obvious before any model choice, and must not start a provider.
static void testReplySwitch(void) {
    ReplyModel.current.enabled = NO;
    CopilotSettings *settings = CopilotSettings.new;
    [settings showWindow:nil];
    NSView *root = settings.window.contentView;
    CGFloat top = NSMaxY(settings.window.frame), compact = NSHeight(root.frame);
    NSCAssert([settings.status.stringValue isEqual:@"Off"] && settings.setup.hidden && !settings.catalog && compact < 150,
              @"Only the switch shows while replies are off");
    NSCAssert(settings.save.hidden && [settings.cancel.title isEqual:@"Close"],@"Nothing to save while off");
    NSCAssert(NSContainsRect(root.bounds,settings.toggle.frame) && !NSIntersectsRect(settings.toggle.frame,settings.cancel.frame) &&
              !NSIntersectsRect(settings.summary.frame,settings.cancel.frame),@"Compact layout fits");
    snap(root,@"build/copilot-off.png");
    [settings.toggle performClick:nil];
    for (int i=0;!settings.visible.count && i<30;i++) pumpReplyEvents();
    NSCAssert([settings.status.stringValue isEqual:@"On"] && !settings.setup.hidden && settings.visible.count &&
              !settings.save.hidden && NSHeight(root.frame) == 510 && NSMaxY(settings.window.frame) == top,
              @"Turning on reveals the models below the switch");
    NSCAssert(NSMaxX(settings.list.subviews.lastObject.frame) <= NSWidth(settings.scroll.contentView.bounds),
              @"The scroll bar leaves room for the stars");
    settleMotion();
    snap(root,@"build/copilot-on.png");
    [settings.toggle performClick:nil];
    NSCAssert(settings.setup.hidden && settings.save.hidden && NSHeight(root.frame) == compact &&
              NSMaxY(settings.window.frame) == top,@"Turning back off folds the models away");
    [settings close];
    NSCAssert(!ReplyModel.current.enabled,@"Closing without saving leaves replies off");
    ReplyModel.current.enabled = YES;
    [settings showWindow:nil];
    [settings.toggle performClick:nil];
    NSCAssert(settings.setup.hidden && !settings.save.hidden && settings.save.enabled,@"Turning off a saved setup needs Save");
    settleMotion();
    snap(root,@"build/copilot-turning-off.png");
    [settings close];
    NSCAssert(ReplyModel.current.enabled,@"Cancel keeps replies on");
}

static void testModelPicker(void) {
    CopilotSettings *settings = CopilotSettings.new;
    [settings showWindow:nil];
    for (int i=0;!settings.visible.count && i<30;i++) pumpReplyEvents();
    NSCAssert(settings.save.enabled && [settings.selection.model isEqual:@"test-model"] &&
              [[settings.visible valueForKey:@"model"] containsObject:@"default"],@"Preserve custom selection");
    settings.search.stringValue = @"new-model-7";
    [settings reloadList:YES];
    NSCAssert(settings.visible.count == 1 && [settings.visible.firstObject.model isEqual:@"new-model-7"],@"Custom model ID");
    [settings pick:settings.visible.firstObject];
    NSButton *star = settings.list.subviews.lastObject;
    [star performClick:nil];
    NSCAssert([settings.favorites containsObject:@"Codex|new-model-7"],@"Favorite by provider and ID");
    [settings switchTab:settings.rail.subviews[2]];
    for (int i=0;!settings.visible.count && i<30;i++) pumpReplyEvents();
    settings.search.stringValue = @"HAIKU";
    [settings reloadList:YES];
    NSCAssert([[settings.visible valueForKey:@"model"] containsObject:@"haiku"],@"Search names and IDs without case");
    [settings pick:settings.visible.firstObject];
    NSCAssert([settings.selection.provider isEqual:@"Claude Code"],@"Provider follows the selected model");
    [settings.list.subviews[1] performClick:nil];
    NSCAssert([settings pickFavorite:0] && [settings.selection.model isEqual:@"new-model-7"] &&
              settings.visible.count == 2 && ![settings pickFavorite:8],@"Quick switch across providers");
    [settings refresh];
    [settings switchTab:settings.rail.subviews[2]];
    for (int i=0;!settings.visible.count && i<30;i++) pumpReplyEvents();
    NSCAssert([settings.visible.firstObject.provider isEqual:@"Claude Code"],@"Late loads preserve the active tab");
    [settings switchTab:settings.rail.subviews[1]];
    pumpReplyEvents();
    snap(settings.window.contentView,@"build/copilot-settings.png");
    [settings close];
    NSCAssert([ReplyModel.current.model isEqual:@"test-model"] && !ReplyModel.current.favorites.count,
              @"Cancel leaves active model and favorites untouched");
}

static void testProviderTransports(NSString *fixture) {
    NSString *script = @"#!/bin/sh\n"
        "case \"$*\" in *private-question*) exit 8;; esac\n"
        "if [ \"$1\" = acp ]; then\n"
        "    case \"$OPENCODE_CONFIG_CONTENT\" in *deny*) ;; *) exit 9;; esac\n"
        "    while IFS= read -r line; do\n"
        "        case \"$line\" in\n"
        "            *initialize*) echo '{\"id\":1,\"result\":{}}';;\n"
        "            *session*/new*) echo '{\"id\":2,\"result\":{\"sessionId\":\"fresh\"}}';;\n"
        "            *set_model*demo*answer*|*demo*answer*set_model*) echo '{\"id\":3,\"result\":{}}';;\n"
        "            *private-question*)\n"
        "                echo '{\"method\":\"session/update\",\"params\":{\"sessionId\":\"fresh\",\"update\":{\"sessionUpdate\":\"agent_message_chunk\",\"content\":{\"type\":\"text\",\"text\":\"Answer\"}}}}'\n"
        "                echo '{\"id\":4,\"result\":{\"stopReason\":\"end_turn\"}}'\n"
        "                exit 0;;\n"
        "            *) exit 6;;\n"
        "        esac\n"
        "    done\n"
        "fi\n"
        "case \"$*\" in *\"--mode ask --sandbox enabled\"*\"--model label\"*) ;; *) exit 5;; esac\n"
        "case \"$(cat)\" in *private-question*) ;; *) exit 4;; esac\n"
        "echo '{\"type\":\"assistant\",\"timestamp_ms\":1,\"message\":{\"content\":[{\"type\":\"text\",\"text\":\"Answer\"}]}}'\n"
        "echo '{\"type\":\"assistant\",\"message\":{\"content\":[{\"type\":\"text\",\"text\":\"Answer\"}]}}'\n"
        "echo '{\"type\":\"result\",\"subtype\":null,\"result\":\"Answer\"}'\n";
    NSCAssert([script writeToFile:fixture atomically:NO encoding:NSUTF8StringEncoding error:nil],@"Provider fixture");
    for (NSString *provider in @[@"OpenCode",@"Cursor"]) {
        ReplyModel *model = ReplyModel.new;
        model.enabled = YES;
        model.provider = provider;
        model.model = [provider isEqual:@"OpenCode"] ? @"demo/answer" : @"label";
        __block NSString *partial, *answer, *failure;
        ReplyRequest *request = [ReplyRequest requestForModel:model];
        [request start:@"private-question" language:@"English" mayPass:NO progress:^(NSString *text) {
            partial = text;
        } completion:^(NSString *text, NSString *error) {
            answer = text;
            failure = error;
        }];
        for (int i=0;!answer && !failure && i<40;i++) pumpReplyEvents();
        NSCAssert(!failure && [partial isEqual:@"Answer"] && [answer isEqual:partial],
                  @"%@ streams the selected model without duplicate text",provider);
        [request cancel];
    }

    NSString *limited = @"#!/bin/sh\nread -r line\n"
        "echo '{\"type\":\"result\",\"is_error\":true,\"result\":\"You have hit your 5-hour limit. private-question\"}'\n";
    NSCAssert([limited writeToFile:fixture atomically:NO encoding:NSUTF8StringEncoding error:nil],@"Quota fixture");
    ReplyModel *claude = ReplyModel.new;
    claude.enabled = YES;
    claude.provider = @"Claude Code";
    claude.model = @"haiku";
    ReplyRequest *request = [ReplyRequest requestForModel:claude];
    __block NSString *failure;
    [request start:@"private-question" language:@"English" mayPass:NO progress:nil completion:^(NSString *text, NSString *error) {
        failure = error;
    }];
    for (int i=0;!failure && i<40;i++) pumpReplyEvents();
    NSCAssert([failure containsString:@"usage limit"] && ![failure containsString:@"private-question"],
              @"Report quota separately from sign-in without echoing provider output");
    [request cancel];
}

static void testReplies(void) {
    // Split the first character across HTTP/pipe reads, then coalesce two events.
    ReplyStream *stream = ReplyStream.new;
    NSMutableString *decoded = NSMutableString.string;
    stream.event = ^(NSDictionary *event) { [decoded appendString:event[@"text"]]; };
    NSData *bytes = [@"{\"text\":\"¿\"}\n{\"text\":\"Qué?\"}\n" dataUsingEncoding:NSUTF8StringEncoding];
    [stream consume:[bytes subdataWithRange:NSMakeRange(0,10)]];
    NSCAssert(!decoded.length,@"Wait for a complete event");
    [stream consume:[bytes subdataWithRange:NSMakeRange(10,bytes.length-10)]];
    NSCAssert([decoded isEqual:@"¿Qué?"],@"Preserve UTF-8 and ordering");
    replyTestBoard = NSPasteboard.pasteboardWithUniqueName;
    [replyTestBoard setString:@"Existing clipboard" forType:NSPasteboardTypeString];
    ReplyModel *model = ReplyModel.current;
    model.provider = @"Codex";
    model.model = @"test-model";
    model.favorites = @[];
    model.effort = @"low";
    model.fast = NO;
    model.enabled = NO;
    LanguageChoice *choice = LanguageChoice.current;
    [choice chooseSource:@"es"];
    choice.target = @"en";
    live = YES;
    position = 0;
    bilingual = YES;
    reviewState = CanPause | CanRewind;
    [events removeAllObjects];
    NSString *q = @"¿Podemos pasar la reunión al jueves?";
    NSString *other = @"Can we move the meeting to Thursday?";
    gc_show(UTF8(q),UTF8(other),0,true,4,gc_now(),false,0,0);
    toggleReplies();
    NSCAssert(replyButton.hidden && !replying && !events.count, @"Off by default, no request");
    model.enabled = YES;
    redrawReplies();
    NSCAssert(!replyButton.hidden && !panel.ignoresMouseEvents && NSWidth(replyButton.frame)>=30,@"Hit target");
    revealMenuAt(NSMakePoint(NSMinX(panel.frame)+60,NSMidY(panel.frame)),NSEventModifierFlagOption);
    NSCAssert(panel.ignoresMouseEvents,@"Option still passes through");
    revealMenuAt(NSZeroPoint,0);
    snap(surface,@"build/reply-available.png");
    gc_converse(UTF8(q),0,true,true);
    NSCAssert(!replying && !reply && !turnTimer,@"Nothing is shared before you start");

    NSString *fixture = [NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
    NSString *script = @"#!/bin/sh\n"
        "case \"$*\" in *jueves*) exit 7;; esac\n"
        "while IFS= read -r line; do\n"
        "    case \"$line\" in\n"
        "        *initialize\\\"*) echo '{\"id\":1,\"result\":{}}';;\n"
        "        *config*/read*) echo '{\"id\":2,\"result\":{\"config\":{\"mcp_servers\":{\"dummy\":{}}}}}';;\n"
        "        *thread*start*dummy*|*dummy*thread*start*) case \"$line\" in *priority*) ;; *) exit 8;; esac; echo '{\"id\":3,\"result\":{\"thread\":{\"id\":\"t\"}}}';;\n"
        "        *jueves*) case \"$line\" in *medium*) ;; *) exit 9;; esac\n"
        "            echo '{\"method\":\"item/started\",\"params\":{\"threadId\":\"t\",\"item\":{\"type\":\"agentMessage\",\"id\":\"m\",\"phase\":\"final_answer\"}}}'\n"
        "            case \"$line\" in\n"
        "                *martes*) answer='-';;\n"
        "                *viernes*) case \"$line\" in *Suggested*hora*viernes*) ;; *) exit 9;; esac; answer='Déjame revisar mi calendario.';;\n"
        "                *) answer='';;\n"
        "            esac\n"
        "            if [ -n \"$answer\" ]; then\n"
        "                echo \"{\\\"method\\\":\\\"item/completed\\\",\\\"params\\\":{\\\"threadId\\\":\\\"t\\\",\\\"item\\\":{\\\"id\\\":\\\"m\\\",\\\"type\\\":\\\"agentMessage\\\",\\\"text\\\":\\\"$answer\\\"}}}\"\n"
        "                continue\n"
        "            fi\n"
        "            echo '{\"method\":\"item/agentMessage/delta\",\"params\":{\"threadId\":\"t\",\"itemId\":\"other\",\"delta\":\"hidden\"}}'\n"
        "            echo '{\"method\":\"item/agentMessage/delta\",\"params\":{\"threadId\":\"t\",\"itemId\":\"m\",\"delta\":\"¿A qué hora\"}}'\n"
        "            case \"$line\" in *hold*) read -r release;; esac\n"
        "            echo '{\"method\":\"item/completed\",\"params\":{\"threadId\":\"t\",\"item\":{\"id\":\"m\",\"type\":\"agentMessage\",\"text\":\"¿A qué hora te viene bien?\"}}}'\n"
        "            ;;\n"
        "    esac\n"
        "done\n";
    NSCAssert([script writeToFile:fixture atomically:YES encoding:NSUTF8StringEncoding error:nil],@"Write fixture");
    [NSFileManager.defaultManager setAttributes:@{NSFilePosixPermissions:@0700} ofItemAtPath:fixture error:nil];
    replyTestPath = fixture;
    model.fast = YES;
    model.effort = @"medium";
    [ReplyRequest prepare:model];
    ReplyRequest *prepared = standby;
    testReplyCatalog();
    testReplySwitch();
    testModelPicker();
    CGFloat top = NSMaxY(panel.frame);
    CGFloat y = NSMinY(panel.frame)+NSMaxY(original.superview.frame);
    model.instructions = @"hold";
    [replyButton performClick:nil];
    NSCAssert(replying && !reply && [events.lastObject[0] integerValue] == SuggestReply && [events.lastObject[1] integerValue] == 1,
              @"Arrow starts live replies");
    [events removeAllObjects];
    // The session redraws the same live caption, then shares the conversation.
    NSString *talk = [@"Them: " stringByAppendingString:q];
    gc_show(UTF8(q),UTF8(other),0,true,4,gc_now(),false,0,0);
    gc_converse(UTF8(talk),0,true,true);
    NSCAssert(reply == prepared && !standby && replyState == ReplyWaiting && !replyLine.hidden && timeout.valid && !reading && replyButton.hidden && !replyLine.stop.hidden,
              @"Ask at once while captions stay live");
    snap(surface,@"build/reply-pending.png");
    ReplyRow *answer = nil, *translated = nil;
    for (NSView *view in replyLine.subviews) if ([view isKindOfClass:ReplyRow.class]) {
        if (!answer) answer = (ReplyRow *)view;
        else translated = (ReplyRow *)view;
    }
    NSTimer *silence = timeout;
    for (int i=0;replyState == ReplyWaiting && i<12;i++) pumpReplyEvents();
    NSCAssert(replyState == ReplyStreaming && [suggestion isEqual:@"¿A qué hora"],@"Read the first words before the final answer %@",suggestion);
    [answer performClick:nil];
    NSCAssert(!answer.enabled && [[replyTestBoard stringForType:NSPasteboardTypeString] isEqual:@"Existing clipboard"],
              @"A partial reply cannot overwrite the clipboard");
    snap(surface,@"build/reply-streaming.png");
    [reply send:@{@"release":@YES}];
    model.instructions = nil;
    for (int i=0;replyState < ReplyReady && i<12;i++) pumpReplyEvents();
    NSCAssert(replyState == ReplyReady && finishTranslation && !meaning && answer.enabled,@"Reply ready before translation %@",suggestion);
    [answer mouseEntered:NSApp.currentEvent];
    snap(surface,@"build/reply-hover.png");
    clickReplyRow(answer);
    NSCAssert(replying && !events.count && answer.feedback && [[replyTestBoard stringForType:NSPasteboardTypeString]
        isEqual:@"¿A qué hora te viene bien?"],@"Click copies just the answer without stopping");
    finishTranslation(@"What time works for you?");
    NSCAssert(answer.feedback && translated.enabled,@"Late translation keeps confirmation visible");
    snap(surface,@"build/reply-copied.png");
    [answer mouseExited:NSApp.currentEvent];
    clickReplyRow(translated);
    NSCAssert(replying && !events.count && [[replyTestBoard stringForType:NSPasteboardTypeString] isEqual:meaning],
        @"The translation copies independently");
    NSCAssert(!answer.feedback && translated.feedback,@"Only the last copy is confirmed");
    [translated.feedback fire];
    NSCAssert(!answer.feedback && !translated.feedback,@"Confirmation is temporary");
    finishTranslation = nil;
    NSCAssert(NSMaxY(panel.frame)==top && NSMinY(panel.frame)+NSMaxY(original.superview.frame)==y,
        @"Growing beneath doesn't move captions");
    NSCAssert(liveButton.hidden && standby && timeout == silence,@"Reply updates do not extend the silence delay");
    snap(surface,@"build/reply-complete.png");

    // The caller changes the question. Old words immediately lose their copy targets.
    NSString *q2 = @"¿Y el viernes?", *other2 = @"And Friday?";
    CGFloat height = NSHeight(replyLine.frame);
    talk = [talk stringByAppendingFormat:@"\nThem: %@",@"¿Y el"];
    gc_converse(UTF8(talk),0,true,false);
    NSTimer *pause = turnTimer;
    NSCAssert(pause && !reply,@"Wait for a pause before asking again");
    talk = [talk stringByAppendingString:@" viernes"];
    gc_converse(UTF8(talk),0,true,false);
    NSCAssert(!pause.valid && turnTimer.valid,@"More words restart the pause");
    pause = turnTimer;
    talk = [talk stringByAppendingString:@"?"];
    gc_converse(UTF8(talk),0,true,false);
    NSCAssert(turnTimer == pause,@"Late punctuation doesn't");
    gc_show(UTF8(q2),UTF8(other2),0,true,5,gc_now(),false,0,0);
    NSCAssert(!silence.valid && timeout.valid,@"A new phrase gets a full silence delay");
    NSCAssert([original.stringValue isEqual:q2] && [suggestion isEqual:@"Updating…"] && !meaning &&
              !answer.enabled && !translated.enabled,@"A new question immediately retires both lines");
    snap(surface,@"build/reply-next-turn.png");
    [pause fire];
    NSCAssert(reply && replyState == ReplyWaiting && !answer.enabled,@"Wait for the current reply");
    for (int i=0;!finishTranslation && i<20;i++) pumpReplyEvents();
    NSCAssert(!reply && finishTranslation && !meaning && answer.enabled,@"Read the current answer immediately");
    void (^lateTranslation)(NSString *) = finishTranslation;
    finishTranslation(@"Let me check my calendar.");
    NSCAssert([suggestion isEqual:@"Déjame revisar mi calendario."] && [meaning isEqual:@"Let me check my calendar."],@"Current pair");
    NSCAssert(NSHeight(replyLine.frame) >= height && NSMaxY(panel.frame) == top,@"The panel never bounces between turns");
    finishTranslation = nil;
    snap(surface,@"build/reply-second.png");

    NSString *mine = [talk stringByAppendingString:@"\nMe: Déjame revisar mi calendario."];
    gc_converse(UTF8(mine),0,false,false);
    lateTranslation(@"Too late.");
    NSCAssert(!turnTimer && [conversation isEqual:mine] && !meaning && !answer.enabled &&
              [suggestion isEqual:@"Listening…"],@"My words dismiss the suggestion and any late translation");
    talk = [mine stringByAppendingString:@"\nThem: Genial, el martes te escribo."];
    gc_converse(UTF8(talk),0,true,false);
    NSCAssert([conversationWithOffers() containsString:@"jueves?\nSuggested: ¿A qué hora te viene bien?\nThem: ¿Y el viernes?\nSuggested: Déjame revisar mi calendario.\nMe:"],
              @"Suggestions keep their place %@",conversationWithOffers());
    [turnTimer fire];
    for (int i=0;reply && i<20;i++) pumpReplyEvents();
    NSCAssert(!finishTranslation && offers.count == 2 && replyState == ReplyWaiting && !answer.enabled,
              @"A pass does not resurrect the last suggestion");

    // The reply timer used to survive a quick answer and send a request ending with Me.
    NSString *more = [talk stringByAppendingString:@"\nThem: ¿También el jueves?"];
    gc_converse(UTF8(more),0,true,false);
    NSTimer *pending = turnTimer;
    NSCAssert(pending.valid,@"A pause is pending");
    NSString *quick = [more stringByAppendingString:@"\nMe: Sí."];
    gc_converse(UTF8(quick),0,false,false);
    [pending fire];
    NSCAssert(!pending.valid && !turnTimer && !reply && [conversation isEqual:quick] && !answer.enabled,
              @"Answering during the pause cancels the pending request");
    model.instructions = @"hold";
    gc_converse(UTF8(q),0,true,true);
    for (int i=0;replyState == ReplyWaiting && i<15;i++) pumpReplyEvents();
    NSCAssert(reply && replyState == ReplyStreaming,@"Hold the next answer mid-stream");
    gc_converse(UTF8(mine),0,false,false);
    NSCAssert(!reply && !turnTimer && !meaning && replyState == ReplyWaiting && !answer.enabled,
              @"My words cancel an in-flight request too");
    gc_converse(UTF8(q),0,true,true);
    NSCAssert(reply,@"A new question can start after cancellation");
    gc_converse(UTF8(more),0,true,false);
    NSCAssert(!reply && turnTimer.valid && !answer.enabled,@"A changed question supersedes a slow request");
    model.instructions = nil;
    [turnTimer fire];
    for (int i=0;reply && i<20;i++) pumpReplyEvents();
    NSCAssert(!reply && replyState == ReplyWaiting,@"Only the latest question is answered");

    gc_show(UTF8(q),UTF8(other),0,true,3,gc_now(),true,0,0);
    NSCAssert(replying && reading && !replyLine.hidden && !answer.enabled && !timeout,@"Pause conceals live answers");
    gc_show(UTF8(q),UTF8(other),0,true,4,gc_now(),false,0,0);
    gc_converse(UTF8(q),0,true,false);
    NSCAssert(timeout.valid && turnTimer.valid,@"The silence clock is independent of the reply pause");
    [timeout fire];
    NSCAssert([events.lastObject[0] integerValue] == Hide,@"Quiet while replying still requests collapse");
    [events removeAllObjects];
    NSRect beforeCollapse = panel.frame;
    gc_quiet(0,true);
    NSCAssert(NSEqualRects(beforeCollapse,panel.frame),@"The fading translation stays below the header");
    settleNotch();
    NSCAssert(replying && panel.visible && !original.stringValue.length && replyLine.hidden && !timeout &&
              !turnTimer && !replyButton.hidden && surface.notchState == NotchListening &&
              [replyButton.title containsString:@"Codex"],@"Silence leaves a provider and a stop control");
    NSCAssert(NSMaxX(captionBar.frame) <= NSMaxX(surface.housing)-shoulder &&
              NSMinX(captionBar.frame) >= NSMidX(surface.housing)+surface.cameraWidth/2,
              @"The provider fits between the camera and the right edge");
    snap(surface,@"build/reply-silence.png");
    revealMenuAt(NSMakePoint(NSMidX(onScreen(captionBar.frame)),NSMidY(onScreen(captionBar.frame))),0);
    NSCAssert(!panel.ignoresMouseEvents && !grabbable(),@"The quiet stop button works without making the notch draggable");
    for (NSUInteger layout=1;layout<=3;layout++) {
        gc_quiet(layout,true);
        NSRect stop = onScreen([replyLine.stop convertRect:replyLine.stop.bounds toView:surface]);
        revealMenuAt(NSMakePoint(NSMidX(stop),NSMidY(stop)),0);
        NSCAssert(!panel.ignoresMouseEvents && !replyLine.hidden && !timeout && !grabbable() && !answer.enabled &&
                  NSHeight(body.frame) <= 48,@"Stop remains accessible while quiet in layout %lu",layout);
        if (layout == 3) snap(surface,@"build/reply-quiet-floating.png");
    }
    gc_show(UTF8(q2),UTF8(other2),0,true,5,gc_now(),false,0,0);
    gc_converse(UTF8(talk),0,true,false);
    NSCAssert(replying && !replyLine.hidden && turnTimer.valid && replyButton.hidden,@"Speech after silence resumes live replies");
    [replyLine.stop performClick:nil];
    NSCAssert(live && !replying && !reply && !turnTimer && !suggestion && [events.lastObject[0] integerValue] == SuggestReply &&
              [events.lastObject[1] integerValue] == 0,@"Stop ends only live replies");
    [events removeAllObjects];
    gc_converse(UTF8(talk),0,true,true);
    NSCAssert(!reply,@"Nothing is shared after you stop");

    // A keyboard start between turns should be visible and easy to stop.
    toggleReplies();
    [events removeAllObjects];
    gc_quiet(0,true);
    gc_converse(UTF8(@""),0,false,true);
    settleNotch();
    NSCAssert(replying && !reply && !turnTimer && !replyButton.hidden,@"Armed before anyone speaks");
    [replyButton performClick:nil];
    NSCAssert(!replying && [events.lastObject[1] integerValue] == 0,@"Quiet provider button stops replies");
    [events removeAllObjects];

    // Changing provider must not forward an active conversation.
    toggleReplies();
    [events removeAllObjects];
    gc_show(UTF8(q),UTF8(other),0,true,6,gc_now(),false,0,0);
    gc_converse(UTF8(q),0,true,false);
    model.provider = @"Claude Code";
    copilotSettingsChanged();
    NSCAssert(!replying && !turnTimer && !conversation && live,@"Switching providers ends replies only");
    [events removeAllObjects];
    model.provider = @"Codex";

    // One failure keeps going. A second in a row stops asking.
    toggleReplies();
    gc_show(UTF8(q),UTF8(other),0,true,6,gc_now(),false,0,0);
    [events removeAllObjects];
    NSString *works = [NSString stringWithContentsOfFile:fixture encoding:NSUTF8StringEncoding error:nil];
    [ReplyRequest prepare:nil];
    [@"#!/bin/sh\nexit 1\n" writeToFile:fixture atomically:NO encoding:NSUTF8StringEncoding error:nil];
    gc_converse(UTF8(q),0,true,true);
    for (int i=0;reply && i<20;i++) pumpReplyEvents();
    NSCAssert(replying && !repliesHalted && replyState == ReplyFailed,@"Show a failure and keep listening");
    gc_converse(UTF8(more),0,true,true);
    for (int i=0;reply && i<20;i++) pumpReplyEvents();
    NSCAssert(repliesHalted && !standby && replyState == ReplyFailed && !answer.enabled,@"Don't keep asking a broken provider");
    gc_converse(UTF8(talk),0,true,true);
    NSCAssert(!reply,@"Halted until you start again");
    NSString *failure = suggestion;
    gc_quiet(0,true);
    gc_show(UTF8(q),UTF8(other),0,true,6,gc_now(),false,0,0);
    NSCAssert(repliesHalted && replyState == ReplyFailed && [suggestion isEqual:failure],
              @"Silence does not relabel a failed provider as listening");
    [works writeToFile:fixture atomically:NO encoding:NSUTF8StringEncoding error:nil];
    gc_hide();
    NSCAssert(!replying && !reply,@"Stopping captions stops the replies");
    settleNotch();
    NSCAssert(!suggestion && !panel.visible,@"No late reply after stop");
    live = NO;
    gc_preview(0,[speechCodes() indexOfObject:@"es"],YES,NO);
    NSCAssert(!replyButton.hidden && !panel.ignoresMouseEvents && !replying,@"Preview waits for a click");
    [replyButton performClick:nil];
    NSCAssert(replying && reply && !timeout,@"Preview uses the sample without audio");
    for (int i=0;replyState < ReplyReady && i<12;i++) pumpReplyEvents();
    NSCAssert([suggestion containsString:@"hora"] && finishTranslation,@"Sample answer");
    finishTranslation = nil;
    toggleReplies();
    NSCAssert(!replying && sampleReady,@"Preview goes back to the sample");
    model.provider = @"Claude Code";
    NSString *oneLine = @"#!/bin/sh\n"
        "read -r line\n"
        "echo '{\"type\":\"stream_event\",\"event\":{\"delta\":{\"type\":\"text_delta\",\"text\":\"¿A qué\"}}}'\n"
        "echo '{\"type\":\"result\",\"result\":\"¿A qué hora?\"}'\n";
    NSCAssert([oneLine writeToFile:fixture atomically:NO encoding:NSUTF8StringEncoding error:nil],@"Short response");
    [replyButton performClick:nil];
    for (int i=0;replyState < ReplyReady && i<12;i++) pumpReplyEvents();
    NSCAssert(finishTranslation && !meaning && [suggestion containsString:@"hora"], @"Translate locally after the reply");
    finishTranslation(@"At what time?");
    NSCAssert([meaning isEqual:@"At what time?"],@"Local translation appears");
    for (NSUInteger layout=1;layout<=2;layout++) {
        render(q,other,NO,layout,YES);
        NSRect line = onScreen([answer convertRect:answer.bounds toView:surface]);
        NSPoint point = NSMakePoint(NSMidX(line),NSMidY(line));
        revealMenuAt(point,0);
        NSCAssert(!panel.ignoresMouseEvents,@"Can copy outside the notch");
        revealMenuAt(point,NSEventModifierFlagOption);
        NSCAssert(panel.ignoresMouseEvents,@"Option passes through the answer");
        revealMenuAt(NSZeroPoint,0);
        NSCAssert(panel.ignoresMouseEvents,@"Rest of caption remains click-through");
    }
    render(q,other,NO,3,YES);
    snap(surface,@"build/reply-floating.png");
    gc_hide();
    finishTranslation(@"Late translation");
    finishTranslation = nil;
    NSCAssert(!meaning,@"Stale fallback is ignored");
    NSCAssert(!sampleReady && !suggestKey,@"Shortcuts released after preview");
    testProviderTransports(fixture);
    [NSFileManager.defaultManager removeItemAtPath:fixture error:nil];
    replyTestPath = nil;
    NSCAssert(!standby,@"No provider left running after preview");
    // Missing provider errors must never become copyable.
    gc_preview(0,[speechCodes() indexOfObject:@"es"],YES,NO);
    [replyButton performClick:nil];
    NSCAssert(replyState == ReplyFailed && !answer.enabled && !translated.enabled,@"Noninteractive failure");
    gc_hide();
    [replyTestBoard releaseGlobally];
    replyTestBoard = nil;
    model.enabled = NO;
    live = bilingual = NO;
    reviewState = 0;
}
