#import "Headers.h"

// "Ask AI" overlay button.
//
// YouTube's own Ask (Gemini) button only appears on videos YouTube's servers pick,
// and the answers come from those same servers, so it can't be forced onto every
// video. This button works on any video instead: it builds a question that includes
// the video link, copies it to the clipboard, and opens Gemini. Gemini reads YouTube
// links itself, so it can answer about any video it can see.
//
// Nothing runs until the button is tapped: no network calls and no per-video work,
// so it adds no lag to playback or scrolling.

static NSString *const YMAskAIButtonID = @"askai.video";

static void YMAskAINotify(NSString *message, BOOL success) {
    UIView *parent = sbGetNotificationParent();
    if (success) [SBSkipNotificationView showSuccessInView:parent message:message duration:4.0];
    else [SBSkipNotificationView showErrorInView:parent message:message duration:4.0];
}

static void YMAskAIOpenURLString(NSString *string, NSDictionary *options, void (^completion)(BOOL)) {
    NSURL *url = [NSURL URLWithString:string];
    if (!url) { if (completion) completion(NO); return; }
    [[UIApplication sharedApplication] openURL:url options:options completionHandler:^(BOOL success) {
        if (completion) completion(success);
    }];
}

// Copy the question, then hand it to Gemini:
//  1. gemini.google.com as a universal link, which opens the Gemini app when it's installed;
//  2. the Gemini app's own URL scheme;
//  3. gemini.google.com in Safari.
// The ?q= prefill is honoured on some versions only, so the clipboard copy is what
// makes this work everywhere: if the box is empty, paste.
static void YMAskAISend(NSString *prompt) {
    UIPasteboard.generalPasteboard.string = prompt;

    NSString *encoded = [prompt stringByAddingPercentEncodingWithAllowedCharacters:NSCharacterSet.URLQueryAllowedCharacterSet];
    encoded = [encoded stringByReplacingOccurrencesOfString:@"&" withString:@"%26"];
    encoded = [encoded stringByReplacingOccurrencesOfString:@"?" withString:@"%3F"];
    encoded = [encoded stringByReplacingOccurrencesOfString:@"=" withString:@"%3D"];
    NSString *webURL = [NSString stringWithFormat:@"https://gemini.google.com/app?q=%@", encoded ?: @""];

    YMAskAIOpenURLString(webURL, @{UIApplicationOpenURLOptionUniversalLinksOnly: @YES}, ^(BOOL openedApp) {
        if (openedApp) return;
        YMAskAIOpenURLString(@"googlegemini://", @{}, ^(BOOL openedScheme) {
            if (openedScheme) return;
            YMAskAIOpenURLString(webURL, @{}, nil);
        });
    });

    YMAskAINotify(LOC(@"ASK_AI_COPIED"), YES);
}

static UIImage *YMAskAIIcon(NSString *symbol) {
    UIImageSymbolConfiguration *config = [UIImageSymbolConfiguration configurationWithPointSize:18 weight:UIImageSymbolWeightMedium];
    return [[UIImage systemImageNamed:symbol withConfiguration:config] imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
}

static void YMAskAIShowMenu(YTPlayerViewController *player, UIView *sourceView) {
    NSString *videoID = player.currentVideoID;
    if (videoID.length == 0) {
        YMAskAINotify(LOC(@"ERROR_VIDEOID"), NO);
        return;
    }
    if (player.isPlayingAd) {
        YMAskAINotify(LOC(@"ERROR_ADS"), NO);
        return;
    }

    NSString *videoURL = [NSString stringWithFormat:@"https://www.youtube.com/watch?v=%@", videoID];

    UIViewController *presenter = (UIViewController *)[player activeVideoPlayerOverlay];
    // NSClassFromString rather than %c(): this file has no %hook/%init of its own.
    Class sheetClass = NSClassFromString(@"YTDefaultSheetController");
    Class actionClass = NSClassFromString(@"YTActionSheetAction");
    if (!sheetClass || !actionClass) return;
    YTDefaultSheetController *sheet = [sheetClass sheetControllerWithParentResponder:presenter];

    NSArray<NSArray<NSString *> *> *items = @[
        @[@"ASK_AI_SUMMARIZE", @"ASK_AI_PROMPT_SUMMARIZE", @"text.alignleft"],
        @[@"ASK_AI_KEY_POINTS", @"ASK_AI_PROMPT_KEY_POINTS", @"list.bullet"],
        @[@"ASK_AI_EXPLAIN", @"ASK_AI_PROMPT_EXPLAIN", @"lightbulb"],
        @[@"ASK_AI_OWN_QUESTION", @"ASK_AI_PROMPT_OWN_QUESTION", @"bubble.left.and.text.bubble.right"],
    ];

    for (NSArray<NSString *> *item in items) {
        NSString *title = LOC(item[0]);
        NSString *format = LOC(item[1]);
        UIImage *icon = YMAskAIIcon(item[2]);
        YTActionSheetAction *action = [actionClass actionWithTitle:title iconImage:icon style:0 handler:^(__unused YTActionSheetAction *a) {
            NSString *prompt = [format containsString:@"%@"] ? [format stringByReplacingOccurrencesOfString:@"%@" withString:videoURL] : [NSString stringWithFormat:@"%@ %@", format, videoURL];
            YMAskAISend(prompt);
        }];
        [sheet addAction:action];
    }

    [sheet presentFromView:sourceView animated:YES completion:nil];
}

%ctor {
    YMOverlayButtonSpec *button = [[YMOverlayButtonSpec alloc] init];
    button.identifier = YMAskAIButtonID;
    button.symbolName = @"sparkles";
    button.settingsSymbolName = @"sparkles";
    button.displayName = LOC(@"ASK_AI_BUTTON");
    button.tintColor = [UIColor whiteColor];
    button.sortOrder = 650;
    button.isVisible = ^BOOL(YTPlayerViewController *player) {
        return YMIsOverlayButtonEnabled(YMAskAIButtonID);
    };
    button.onTap = ^(YTPlayerViewController *player, YTQTMButton *sender) {
        YMAskAIShowMenu(player, sender);
    };
    YMRegisterOverlayButton(button);
}
