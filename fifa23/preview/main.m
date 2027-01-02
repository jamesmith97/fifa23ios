// Shows the launcher or the touch buttons in a simulator, with stand-ins for the parts of the host they call.
#import <UIKit/UIKit.h>
#import <GameController/GameController.h>
#include "front.h"
#include "pes_hud.h"
#define PIC_STATE
#include "pes_picture.h"
UIView *dm_game_settings(void *view_controller);
void dm_show_report(void);
void dm_chat_show(int playing);
void dm_setting_live(const char *env, const char *value) { NSLog(@"live: %s = %s", env, value); pic_setting(env, value); }
bool dm_show_launcher(void *view_controller, void (*done)(void));
UIView *dm_gamepad_view(CGRect frame);
static uint64_t g_buttons; static int32_t g_lx;
void dm_input_set(uint64_t b, int32_t lx, int32_t ly, int32_t rx, int32_t ry) { g_buttons = b; g_lx = lx; }
void dm_pad_set_player(int p, uint64_t b, int32_t lx, int32_t ly, int32_t rx, int32_t ry) {}
void dm_pad_players(uint32_t mask) {}
void dm_touch_set(const dm_touch *t, int n) {}
void dm_haptics_apple_controller(int player, GCController *controller) {}
// The container reader: the preview has no game files, so none of these is reached
int nxrom_probe_container(void) { return -1; }
int nxrom_keys_usable(void) { return -1; }
int nxrom_verify(void) { return -1; }
int nxrom_content_meta(void) { return -1; }
int nxrom_open_aoc(void) { return -1; }
int nxrom_validate_aoc(void) { return -1; }
void nxrom_close(void) {}
uint64_t nxrom_title(void) { return 0; }
static void done(void) {}
// Plays with the key editor the way fingers would, and logs whether the keys answer where they were put
@interface UIView (Pad)
- (CGPoint)posOf:(int)item;
- (CGFloat)radiusOf:(int)item;
- (void)barDone;
- (void)barHide;
@end
@interface Finger : UITouch
@property CGPoint at;
@end
@implementation Finger
- (CGPoint)locationInView:(UIView *)v { return self.at; }
- (UIView *)view { return nil; }
@end
static Finger *down(UIView *pad, CGPoint p) { Finger *f = [Finger new]; f.at = p; [pad touchesBegan:[NSSet setWithObject:f] withEvent:nil]; return f; }
static void move(UIView *pad, Finger *f, CGPoint p) { f.at = p; [pad touchesMoved:[NSSet setWithObject:f] withEvent:nil]; [pad layoutIfNeeded]; }
static void up(UIView *pad, Finger *f) { [pad touchesEnded:[NSSet setWithObject:f] withEvent:nil]; [pad layoutIfNeeded]; }
static uint64_t press(UIView *pad, CGPoint p) { Finger *f = down(pad, p); uint64_t b = g_buttons; up(pad, f); return b; }
static void expect(BOOL ok, NSString *what) { NSLog(@"%@: %@", ok ? @"PASS" : @"FAIL", what); }
enum { A = 0, B, X, Y, L = 6, STICK = 16, EDIT = 18 };
static void drag(UIView *pad, int item, CGFloat dx, CGFloat dy) {
    CGPoint p = [pad posOf:item]; Finger *f = down(pad, p); move(pad, f, CGPointMake(p.x + dx, p.y + dy)); up(pad, f);
}
static void testEditor(UIView *pad) {
    CGPoint a = [pad posOf:A], y = [pad posOf:Y], l = [pad posOf:L], stick = [pad posOf:STICK];
    expect(press(pad, a) == 1 << A && press(pad, l) == 1 << L, @"A and L answer where they came");
    CGPoint between = CGPointMake((a.x + [pad posOf:B].x) / 2, (a.y + [pad posOf:B].y) / 2);
    expect(press(pad, between) == (1 << A | 1 << B), @"between A and B presses both");
    press(pad, [pad posOf:EDIT]);
    expect(press(pad, [pad posOf:B]) == 0, @"while editing, the game is sent nothing");
    drag(pad, A, -260, -20); drag(pad, L, 90, 40); drag(pad, STICK, 60, -20);
    Finger *one = down(pad, [pad posOf:B]), *two = down(pad, CGPointMake(one.at.x, one.at.y - 60));
    CGFloat before = [pad radiusOf:B]; move(pad, two, CGPointMake(one.at.x, one.at.y - 84)); up(pad, two); up(pad, one);
    expect(fabs([pad radiusOf:B] / before - 1.4) < 0.01, @"two fingers size B");
    press(pad, [pad posOf:Y]); press(pad, [pad posOf:Y]);   // a double tap hides it
    if (getenv("PREVIEW_STAY")) { down(pad, [pad posOf:A]); return; }
    [pad barDone]; [pad layoutIfNeeded];
    expect(press(pad, a) == 0 && press(pad, [pad posOf:A]) == 1 << A, @"A answers only where it was put");
    expect(press(pad, [pad posOf:L]) == 1 << L, @"L answers where it was put");
    expect(press(pad, y) == 0, @"hidden Y does not answer");
    CGPoint s = [pad posOf:STICK]; Finger *f = down(pad, s); move(pad, f, CGPointMake(s.x + 70, s.y));
    expect(fabs(s.x - stick.x - 60) < 1 && g_lx > 20000, @"the stick works where it was put"); up(pad, f);
    UIView *again = dm_gamepad_view(pad.bounds); [pad.superview insertSubview:again atIndex:0]; [again layoutIfNeeded];
    expect(hypot([again posOf:A].x - [pad posOf:A].x, [again posOf:A].y - [pad posOf:A].y) < 1, @"the arrangement is kept"); [again removeFromSuperview];
}
// The chat page against the made-up chat of chat_server.py: shows its messages, sends one, and opens the bar of a long press
static UIViewController *chatPage(void) { UIViewController *c = UIApplication.sharedApplication.delegate.window.rootViewController; while (c.presentedViewController) c = c.presentedViewController; return c; }
@interface Drag : UIPanGestureRecognizer   // a finger that went 120 to the left and far down (a recognizer without touches has no translation to set)
@end
@implementation Drag
- (CGPoint)translationInView:(UIView *)v { return CGPointMake(-120, 400); }
- (UIGestureRecognizerState)state { return UIGestureRecognizerStateEnded; }
@end
static NSString *textAt(UITableView *t, NSInteger row) { return [t.dataSource tableView:t cellForRowAtIndexPath:[NSIndexPath indexPathForRow:row inSection:0]].textLabel.attributedText.string; }
@interface Press : UILongPressGestureRecognizer   // a finger held on a message
@property CGPoint at;
@end
@implementation Press
- (UIGestureRecognizerState)state { return UIGestureRecognizerStateBegan; }
- (CGPoint)locationInView:(UIView *)v { return self.at; }
@end
static UIButton *menuButton(UIView *v, NSString *title) {
    if ([v isKindOfClass:UIButton.class] && [((UIButton *)v).currentTitle containsString:title]) return (UIButton *)v;
    for (UIView *s in v.subviews) { UIButton *b = menuButton(s, title); if (b) return b; }
    return nil;
}
static void hold(UIViewController *page, UITableView *t, NSInteger row) {
    NSIndexPath *ip = [NSIndexPath indexPathForRow:row inSection:0]; [t scrollToRowAtIndexPath:ip atScrollPosition:UITableViewScrollPositionMiddle animated:NO]; [t layoutIfNeeded];
    CGRect r = [t rectForRowAtIndexPath:ip]; Press *p = [Press new]; p.at = CGPointMake(CGRectGetMidX(r), CGRectGetMidY(r)); [page performSelector:NSSelectorFromString(@"longPressed:") withObject:p];
}
// Another's message can be translated but not changed; the own one can be changed, and the menu of it is left for the picture
static void testChatEdit(UIViewController *page, UITableView *t, NSInteger row) { @try {
    hold(page, t, 3); UIView *menu = [page valueForKey:@"_menu"];
    expect(menuButton(menu, @"แปลภาษา") && !menuButton(menu, @"แก้ไขข้อความ"), @"another's message can be translated, not changed");
    [page performSelector:NSSelectorFromString(@"closeMenu")];
    hold(page, t, row); menu = [page valueForKey:@"_menu"]; UIButton *edit = menuButton(menu, @"แก้ไขข้อความ"); UITextField *field = [page valueForKey:@"_field"];
    expect(edit != nil, @"the own message can be changed");
    field.text = @"ร่าง"; [edit sendActionsForControlEvents:UIControlEventTouchUpInside];
    expect([field.text isEqual:@"ทักจาก FIFA 23 ครับ"], @"its words come into the text field");
    field.text = @"ทักจาก FIFA 23 ครับ (แก้แล้ว)"; [page performSelector:NSSelectorFromString(@"sendTapped")];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        expect([t numberOfRowsInSection:0] == row + 1 && [textAt(t, row) containsString:@"(แก้แล้ว)"] && [textAt(t, row) containsString:@"· แก้ไขแล้ว"], @"the changed message is shown as changed");
        expect([field.text isEqual:@"ร่าง"], @"what was being written comes back"); field.text = @""; [field resignFirstResponder];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ hold(page, t, getenv("PREVIEW_TRANSLATE") ? 3 : row);
            if (getenv("PREVIEW_TRANSLATE")) [menuButton([page valueForKey:@"_menu"], @"แปลภาษา") sendActionsForControlEvents:UIControlEventTouchUpInside]; });
    });
} @catch (NSException *e) { NSLog(@"FAIL: %@", e); } }
static void testChat(int playing) {
    NSUserDefaults *ud = NSUserDefaults.standardUserDefaults; [ud setObject:@"ผู้เล่นใหม่" forKey:@"chat_name"]; [ud setDouble:0 forKey:@"chat_last_seen"];
    dm_chat_show(playing);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ @try {
        UIViewController *page = chatPage(); UITableView *t = [page valueForKey:@"_table"]; NSInteger had = [t numberOfRowsInSection:0];
        expect(had >= 6, [NSString stringWithFormat:@"the chat shows its messages (%ld)", (long)had]);
        if (playing) {   // the box goes where it is dragged, and stays on the screen
            NSLayoutConstraint *x = [page valueForKey:@"_x"]; UIView *card = [page valueForKey:@"_card"]; CGFloat was = card.frame.origin.x;
            Drag *pan = [Drag new];
            [page performSelector:NSSelectorFromString(@"boxDragged:") withObject:pan]; [page.view layoutIfNeeded];
            expect(x.constant > 0 && fabs(was - 120 - card.frame.origin.x) < 1 && CGRectGetMaxY(card.frame) <= page.view.bounds.size.height, @"the chat box moves with the finger and stays on the screen");
        }
        ((UITextField *)[page valueForKey:@"_field"]).text = @"ทักจาก FIFA 23 ครับ"; [page performSelector:NSSelectorFromString(@"sendTapped")];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
            expect([t numberOfRowsInSection:0] == had + 1, @"a message sent comes back in the chat");
            expect([ud doubleForKey:@"chat_last_seen"] >= had + 1, @"what was shown counts as read");
            if (playing) dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ testChatEdit(page, t, had); });
        });
    } @catch (NSException *e) { NSLog(@"FAIL: %@", e); } });
}
@interface Root : UIViewController
@end
@implementation Root { BOOL _shown; }
- (UIInterfaceOrientationMask)supportedInterfaceOrientations { return UIInterfaceOrientationMaskLandscape; }
- (BOOL)prefersStatusBarHidden { return YES; }
- (void)viewDidAppear:(BOOL)a {
    [super viewDidAppear:a];
    if (_shown) return;
    _shown = YES;
    if (getenv("PREVIEW_PAD")) {
        [NSUserDefaults.standardUserDefaults removeObjectForKey:@"DmPadPlaces"];
        self.view.backgroundColor = [UIColor colorWithRed:0.18 green:0.45 blue:0.22 alpha:1];
        UIView *pad = dm_gamepad_view(self.view.bounds); [self.view addSubview:pad];
        PesHud *hud = [[PesHud alloc] initWithFrame:pes_hud_frame(self.view.bounds, self.view.safeAreaInsets)]; [self.view addSubview:hud];
        double start = CACurrentMediaTime(); hud.gpuBusy = ^{ return (uint64_t)((CACurrentMediaTime() - start) * 0.55e9); }; [hud startCounting:^{ return (uint64_t)((CACurrentMediaTime() - start) * 60); }];
        UIView *gear = dm_game_settings((__bridge void *)self); expect(gear != nil, @"the gear is there"); [self.view addSubview:gear]; [gear layoutIfNeeded];
        if (getenv("PREVIEW_GEAR")) {
            UIButton *b = (UIButton *)gear.subviews.firstObject;
            expect([gear hitTest:b.center withEvent:nil] == b && ![gear hitTest:CGPointMake(200, 200) withEvent:nil], @"only the gear takes touches");
            UIView *chat = gear.subviews[1]; expect([gear hitTest:chat.center withEvent:nil] == chat, @"the chat button takes touches");
            [b sendActionsForControlEvents:UIControlEventTouchUpInside]; [gear layoutIfNeeded];
            expect(gear.subviews.count == 3 && [gear hitTest:CGPointMake(200, 200) withEvent:nil] && ![gear hitTest:CGPointMake(gear.bounds.size.width - 100, 200) withEvent:nil], @"the panel opens and leaves the other side to the game");
        }
        if (getenv("PREVIEW_CHAT")) testChat(1);
        if (getenv("PREVIEW_REPORT")) dispatch_async(dispatch_get_main_queue(), ^{ dm_show_report(); });
        NSLog(@"controllers: %lu, view: %@", (unsigned long)GCController.controllers.count, NSStringFromCGRect(pad.bounds));
        // The simulator may report a controller, which hides the touch buttons
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
            [pad layoutIfNeeded];
            for (CALayer *l in pad.layer.sublayers) { NSLog(@"layer hidden: %d, controllers: %lu", l.hidden, (unsigned long)GCController.controllers.count); l.hidden = NO; }
            if (getenv("PREVIEW_EDIT")) { @try { [pad setValue:@NO forKey:@"padOff"]; testEditor(pad); } @catch (NSException *e) { NSLog(@"FAIL: %@", e); } }
        });
        return;
    }
    if (getenv("PREVIEW_TYPING")) {   // the field for a key code: its keyboard comes once and stays (in build 34 it came and went without end)
        static int came, went; NSNotificationCenter *c = NSNotificationCenter.defaultCenter;
        [c addObserverForName:UIKeyboardDidShowNotification object:nil queue:nil usingBlock:^(NSNotification *n) { came++; NSLog(@"keyboard: %@", n.userInfo[UIKeyboardFrameEndUserInfoKey]); }];
        [c addObserverForName:UIKeyboardWillHideNotification object:nil queue:nil usingBlock:^(NSNotification *n) { went++; }];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 12 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
            expect(came >= 1 && went == 0, [NSString stringWithFormat:@"the keyboard for the key code stays (came %d times, went %d)", came, went]);
        });
    }
    if (!dm_show_launcher((__bridge void *)self, done)) NSLog(@"no launcher");
    if (getenv("PREVIEW_CHAT")) dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ testChat(0); });
}
@end
@interface Delegate : UIResponder <UIApplicationDelegate>
@property (strong, nonatomic) UIWindow *window;
@end
@implementation Delegate
- (BOOL)application:(UIApplication *)app didFinishLaunchingWithOptions:(NSDictionary *)o {
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.rootViewController = [Root new]; [self.window makeKeyAndVisible]; return YES;
}
@end
int main(int argc, char **argv) {
    if (!getenv("PREVIEW_MISSING")) {   // an app that holds its game files
        NSString *t = NSTemporaryDirectory(), *msl = [t stringByAppendingPathComponent:@"msl"];
        [NSFileManager.defaultManager createDirectoryAtPath:msl withIntermediateDirectories:YES attributes:nil error:nil];
        [NSData.data writeToFile:[msl stringByAppendingPathComponent:@"a.metallib"] atomically:YES];
        setenv("DM_ROMFS", t.fileSystemRepresentation, 1); setenv("DM_MSL_DIR", msl.fileSystemRepresentation, 1);
    } else setenv("DM_RESOURCE_BACKEND", "nsp", 1);
    @autoreleasepool { return UIApplicationMain(argc, argv, nil, @"Delegate"); }
}
