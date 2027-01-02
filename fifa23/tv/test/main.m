// The TV part of the front end (pes_tv.h) alone in a simulator with an external display: a red picture view stands in for the game
#import <UIKit/UIKit.h>
#import <Metal/Metal.h>
#import <QuartzCore/QuartzCore.h>
#define LOG(...) NSLog(@__VA_ARGS__)
#define PIC_STATE
#include "pes_picture.h"
static int g_way = -1;
void mtl_present_tv(int mode) { if (mode != g_way) NSLog(@"way %d", mode); g_way = mode; }
@interface GameView : UIView @end
@implementation GameView
+ (Class)layerClass { return CAMetalLayer.class; }
- (void)layoutSubviews { [super layoutSubviews]; CAMetalLayer *l = (CAMetalLayer *)self.layer; l.drawableSize = CGSizeMake(self.bounds.size.width * l.contentsScale, self.bounds.size.height * l.contentsScale); }
@end
@interface DmRootVC : UIViewController
@property (nonatomic, strong) UIView *game;
@end
static DmRootVC *g_root;
#include "pes_tv.h"
static id<MTLCommandQueue> g_queue; static int g_ticks;
@implementation DmRootVC
- (void)viewDidLoad {
    [super viewDidLoad]; self.view.backgroundColor = UIColor.blackColor; g_root = self;
    self.game = [[GameView alloc] initWithFrame:self.view.bounds]; [self.view addSubview:self.game];
    CAMetalLayer *l = (CAMetalLayer *)self.game.layer; l.device = MTLCreateSystemDefaultDevice(); g_queue = [l.device newCommandQueue];
    tv_start(self);
    [[CADisplayLink displayLinkWithTarget:self selector:@selector(tick)] addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
}
- (void)viewDidLayoutSubviews { [super viewDidLayoutSubviews]; if (self.game.superview == self.view) self.game.frame = self.view.bounds; }
- (void)tick {
    CAMetalLayer *l = (CAMetalLayer *)self.game.layer; id<CAMetalDrawable> d = l.nextDrawable; if (!d) return;
    MTLRenderPassDescriptor *p = [MTLRenderPassDescriptor renderPassDescriptor]; p.colorAttachments[0].texture = d.texture;
    p.colorAttachments[0].loadAction = MTLLoadActionClear; p.colorAttachments[0].storeAction = MTLStoreActionStore; p.colorAttachments[0].clearColor = MTLClearColorMake(1, 0, 0, 1);
    id<MTLCommandBuffer> cb = [g_queue commandBuffer]; [[cb renderCommandEncoderWithDescriptor:p] endEncoding]; [cb presentDrawable:d]; [cb commit];
    if (!(++g_ticks % 120)) { NSMutableString *s = [NSMutableString string]; for (UIScene *c in UIApplication.sharedApplication.connectedScenes) [s appendFormat:@" %@", c.session.role];
        NSLog(@"tick %d, on the TV %d, key window on the phone %d, scenes%@", g_ticks, tv_on(), self.view.window.isKeyWindow, s); }
    static double on; if (tv_on() && !on) on = CACurrentMediaTime();
    if (getenv("TV_BACK") && on > 0 && CACurrentMediaTime() - on > 28 && g_tv_mode) tv_set(0);
}
@end
@interface SceneDelegate : UIResponder <UIWindowSceneDelegate>
@property (strong, nonatomic) UIWindow *window;
@end
@implementation SceneDelegate
- (void)scene:(UIScene *)scene willConnectToSession:(UISceneSession *)session options:(UISceneConnectionOptions *)o {
    self.window = [[UIWindow alloc] initWithWindowScene:(UIWindowScene *)scene]; self.window.rootViewController = [DmRootVC new]; [self.window makeKeyAndVisible]; }
@end
@interface App : UIResponder <UIApplicationDelegate> @end
@implementation App
- (UISceneConfiguration *)application:(UIApplication *)a configurationForConnectingSceneSession:(UISceneSession *)s options:(UISceneConnectionOptions *)o {   // as main.m
    NSLog(@"scene asked for: %@", s.role);
    if ([s.role isEqualToString:UIWindowSceneSessionRoleExternalDisplayNonInteractive]) { UISceneConfiguration *c = [[UISceneConfiguration alloc] initWithName:nil sessionRole:s.role]; c.delegateClass = NSClassFromString(@"DmTVScene"); return c; }
    return [[UISceneConfiguration alloc] initWithName:@"Default" sessionRole:s.role];
}
@end
int main(int argc, char **argv) { @autoreleasepool { return UIApplicationMain(argc, argv, nil, @"App"); } }
