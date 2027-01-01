// The game on a television (cable or AirPlay): the picture view moves to a window of its own on the TV, 16:9 over the whole screen, and the phone keeps the buttons.
// Mirroring takes the phone's finished screen, scales it and sends it on; here the frames go straight to the TV's own screen, without that extra step.
// DM_TV: 0 the system mirrors the phone, 1 the TV through the display link (evener), 2 (default) the TV with the shortest queue (nvn_mtl.m mtl_present_tv)
// Included by front_ios.m after DmRootVC, whose view controller g_root holds the picture view
#pragma once
void mtl_present_tv(int mode);

@interface DmTVRoot : UIViewController
@end
static UIWindowScene *g_tv_scene; static UIWindow *g_tv_window; static UILabel *g_tv_note; static int g_tv_mode = 2; static id g_tv_offer;
static BOOL tv_on(void) { return g_tv_window != nil; }

@implementation DmTVRoot
- (void)viewDidLoad { [super viewDidLoad]; self.view.backgroundColor = UIColor.blackColor; }
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    UIView *game = g_root.game; CGRect b = self.view.bounds; if (game.superview != self.view || b.size.height <= 0) return;
    double r[4]; pic_rect(b.size.width, b.size.height, r); pic_screen(b.size.width, b.size.height);
    CGFloat s = self.view.window.windowScene.screen.scale; if (s <= 0) s = 1;
    game.layer.contentsScale = MIN(s, 1080 / r[3]);   // the game draws 1080 lines at most: a 4K layer would cost the GPU four times the pixels for the same picture
    game.frame = CGRectMake(r[0], r[1], r[2], r[3]); [game setNeedsLayout];
}
@end

static UIScreenMode *tv_screen_mode(UIScreen *s) {   // 1920x1080 on a 4K TV: some adapters carry 4K at 30 Hz only, and the TV scales up faster than the phone does
    if (s.currentMode.size.height <= 1080) return nil;
    for (UIScreenMode *m in s.availableModes) if (m.size.width == 1920 && m.size.height == 1080) return m;
    return nil;
}
static void tv_update(void) {   // on the main thread, whenever the TV, the setting or the game comes or goes
    UIView *game = g_root.game; BOOL want = game && g_tv_scene && g_tv_mode;
    if (want && !g_tv_window) {
        UIScreen *s = g_tv_scene.screen; UIScreenMode *m = tv_screen_mode(s); CGSize was = s.currentMode.size;
        if (m) s.currentMode = m;   // before a window is on it
        g_tv_window = [[UIWindow alloc] initWithWindowScene:g_tv_scene];
        DmTVRoot *root = [DmTVRoot new]; g_tv_window.rootViewController = root;
        [root loadViewIfNeeded]; [root.view addSubview:game];
        g_tv_window.hidden = NO;   // not the key window: alerts and the bug report look for that one on the phone
        [root.view setNeedsLayout]; [root.view layoutIfNeeded];
        UILabel *l = [[UILabel alloc] initWithFrame:g_root.view.bounds]; l.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        l.text = @"กำลังเล่นบนทีวี"; l.textAlignment = NSTextAlignmentCenter; l.textColor = [UIColor colorWithWhite:1 alpha:0.35]; l.font = [UIFont systemFontOfSize:17 weight:UIFontWeightMedium];
        [g_root.view insertSubview:l atIndex:0]; g_tv_note = l;
        CGSize d = ((CAMetalLayer *)game.layer).drawableSize;
        LOG("TV: the game is on it, %.0fx%.0f at %ld Hz (the TV asked for %.0fx%.0f), picture %.0fx%.0f, mode %d", s.currentMode.size.width, s.currentMode.size.height, (long)s.maximumFramesPerSecond, was.width, was.height, d.width, d.height, g_tv_mode);
    } else if (!want && g_tv_window) {
        [g_tv_note removeFromSuperview]; g_tv_note = nil;
        [g_root.view insertSubview:game atIndex:0]; game.layer.contentsScale = UIScreen.mainScreen.nativeScale;
        [g_root.view setNeedsLayout]; [g_root.view layoutIfNeeded]; [game setNeedsLayout];
        g_tv_window.hidden = YES; g_tv_window.windowScene = nil; g_tv_window = nil;
        LOG("TV: the game is back on the phone");
    }
    mtl_present_tv(tv_on() ? g_tv_mode : 0);
}
static void tv_set(int mode) { g_tv_mode = mode < 0 || mode > 2 ? 2 : mode; tv_update(); }

@interface DmTVScene : UIResponder <UIWindowSceneDelegate>
@end
@implementation DmTVScene
- (void)scene:(UIScene *)scene willConnectToSession:(UISceneSession *)session options:(UISceneConnectionOptions *)o {
    (void)session; (void)o; LOG("TV: a screen is connected");
    if (![scene isKindOfClass:UIWindowScene.class]) return;
    if (g_tv_scene && g_tv_scene != scene) { g_tv_scene = nil; tv_update(); }
    g_tv_scene = (UIWindowScene *)scene; tv_update();
}
- (void)sceneDidDisconnect:(UIScene *)scene { if (scene == g_tv_scene) { LOG("TV: the screen is gone"); g_tv_scene = nil; tv_update(); } }
@end

// Called once the game's view exists. From the iOS 27 SDK on, the system offers a TV's scene only to a view controller that asks for it; before, it asks the app delegate (main.m)
static void tv_start(DmRootVC *root) {
    const char *e = getenv("DM_TV"); g_tv_mode = e && *e ? atoi(e) : 2;
#ifdef __IPHONE_27_0
    if (@available(iOS 27.0, *)) {
        UISceneConfiguration *c = [[UISceneConfiguration alloc] initWithName:nil sessionRole:UIWindowSceneSessionRoleExternalDisplayNonInteractive]; c.delegateClass = DmTVScene.class;
        g_tv_offer = [root registerSceneAccessory:[UISceneAccessory externalNonInteractiveSceneAccessoryWithConfiguration:c]];
    }
#endif
    (void)root; tv_set(g_tv_mode);
}
