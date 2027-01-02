// The performance HUD of the owner's PES 2018 app (runtime/ios/app.mm, PESThermalHUD), in place of touchline23's frame-rate counter: frame rate and frame time, how busy the processor and
// the graphics chip are (not in that app; asked for on 2 Jan 2027), the app's memory and what the
// phone has free, battery and clock, temperature. Included by front_ios.m and by the launcher preview.
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#include <mach/mach.h>
#include <math.h>
#include <sys/resource.h>
#define PES_HUD_W 220.0   // its design size; the text and the places below are in these units
#define PES_HUD_H 104.0
@interface PesHud : UIView
@property (nonatomic, copy) uint64_t (^presented)(void);   // frames put on screen so far
@property (nonatomic, copy) uint64_t (^gpuBusy)(void);     // nanoseconds the graphics chip has worked for the app so far; nil: not known
@property (nonatomic) uint64_t cpu0, gpu0;
@property (nonatomic, strong) UILabel *fps, *frameTime, *cpu, *gpu, *memory, *avail, *battery, *clock, *heat;
@property (nonatomic, strong) UIView *body, *nub, *fill, *dot;   // the battery's outline, tip and charge; the temperature's dot
@property (nonatomic, strong) UIImageView *bolt;
@property (nonatomic, strong) NSDateFormatter *hour;
@property (nonatomic) uint64_t n0;
@property (nonatomic) double t0;
@end
@implementation PesHud
static uint64_t pes_hud_cpu(void) {   // nanoseconds of processor time the app has used so far, on all cores together
    struct rusage u; if (getrusage(RUSAGE_SELF, &u)) return 0;
    return (uint64_t)(u.ru_utime.tv_sec + u.ru_stime.tv_sec) * 1000000000ull + (uint64_t)(u.ru_utime.tv_usec + u.ru_stime.tv_usec) * 1000ull;
}
- (UILabel *)label { UILabel *l = [UILabel new]; l.textColor = UIColor.whiteColor; l.adjustsFontSizeToFitWidth = YES; l.minimumScaleFactor = 0.7; [self addSubview:l]; return l; }
- (instancetype)initWithFrame:(CGRect)f {
    if (!(self = [super initWithFrame:f])) return nil;
    self.userInteractionEnabled = NO; self.alpha = 0.7; self.clipsToBounds = YES;   // the PES 2018 app's defaults
    self.backgroundColor = [UIColor colorWithWhite:0.02 alpha:0.42];
    self.layer.cornerRadius = 8; self.layer.borderWidth = 0.5; self.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.10].CGColor;
    self.fps = [self label]; self.fps.textAlignment = NSTextAlignmentRight;
    self.frameTime = [self label]; self.frameTime.textColor = [UIColor colorWithWhite:1 alpha:0.62];
    self.cpu = [self label]; self.gpu = [self label]; self.memory = [self label]; self.avail = [self label]; self.battery = [self label]; self.clock = [self label]; self.heat = [self label];
    self.dot = [UIView new]; [self addSubview:self.dot];
    UIDevice.currentDevice.batteryMonitoringEnabled = YES;   // the level is not reported without it
    self.body = [UIView new]; self.body.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.85].CGColor; [self addSubview:self.body];
    self.fill = [UIView new]; self.fill.layer.cornerRadius = 1; [self.body addSubview:self.fill];
    self.bolt = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"bolt.fill"]]; self.bolt.tintColor = UIColor.whiteColor; self.bolt.contentMode = UIViewContentModeScaleAspectFit;
    [self.body addSubview:self.bolt];
    self.nub = [UIView new]; self.nub.backgroundColor = [UIColor colorWithWhite:1 alpha:0.85]; [self addSubview:self.nub];
    self.hour = [NSDateFormatter new]; self.hour.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"]; self.hour.dateFormat = @"HH:mm";
    return self;
}
// Once a second while it is on screen
- (void)startCounting:(uint64_t (^)(void))presented {
    self.presented = presented; self.n0 = presented(); self.t0 = CACurrentMediaTime(); [self showRate:-1]; [self showLoad:-1];
    __weak PesHud *weak = self;
    [NSTimer scheduledTimerWithTimeInterval:1 repeats:YES block:^(NSTimer *t) { PesHud *s = weak; if (s) [s tick]; else [t invalidate]; }];
}
- (void)tick {
    uint64_t n = self.presented(); double now = CACurrentMediaTime(), dt = now - self.t0;
    if (dt > 0.2 && dt < 1.5) { [self showRate:(n - self.n0) / dt]; [self showLoad:dt]; } else [self showLoad:-1];   // a longer span is the time in the background: no reading
    self.n0 = n; self.t0 = now;
}
// CPU: the share of all the phone's cores together that the app uses. GPU: the share of the time in which the graphics chip works for the app. dt < 0: not known yet
- (void)showLoad:(double)dt {
    uint64_t c = pes_hud_cpu(), g = self.gpuBusy ? self.gpuBusy() : 0;
    self.cpu.text = dt > 0 ? [NSString stringWithFormat:@"CPU %.0f%%", MIN(100, (c - self.cpu0) / dt / 1e7 / NSProcessInfo.processInfo.processorCount)] : @"CPU —";
    self.gpu.text = dt > 0 && self.gpuBusy ? [NSString stringWithFormat:@"GPU %.0f%%", MIN(100, (g - self.gpu0) / dt / 1e7)] : @"GPU —";
    self.cpu0 = c; self.gpu0 = g;
}
- (void)showRate:(double)rate {   // < 0: not known yet
    const double G = 1073741824.0;
    self.fps.text = rate < 0 ? @"— FPS" : [NSString stringWithFormat:@"%.0f FPS", rate];
    self.frameTime.text = rate > 0 ? [NSString stringWithFormat:@"%.1f ms", 1000 / rate] : @"— ms";
    task_vm_info_data_t vi; mach_msg_type_number_t c = TASK_VM_INFO_COUNT;   // phys_footprint is the figure iOS ends apps by
    self.memory.text = task_info(mach_task_self(), TASK_VM_INFO, (task_info_t)&vi, &c) == KERN_SUCCESS ? [NSString stringWithFormat:@"แรมแอป %.2f GB", vi.phys_footprint / G] : @"แรมแอป —";
    static mach_port_t host; if (!host) host = mach_host_self();   // each call adds a reference, so it is asked once
    vm_statistics64_data_t vs; c = HOST_VM_INFO64_COUNT;
    self.avail.text = host_statistics64(host, HOST_VM_INFO64, (host_info64_t)&vs, &c) == KERN_SUCCESS
        ? [NSString stringWithFormat:@"ว่าง %.2f GB", ((double)vs.free_count + vs.inactive_count) * vm_kernel_page_size / G] : @"ว่าง —";   // free_count holds the speculative pages already
    UIColor *color = UIColor.systemGreenColor; NSString *heat = @"อุณหภูมิ: ปกติ";
    switch (NSProcessInfo.processInfo.thermalState) {
        case NSProcessInfoThermalStateFair: color = UIColor.systemYellowColor; heat = @"อุณหภูมิ: อุ่น"; break;
        case NSProcessInfoThermalStateSerious: color = UIColor.systemOrangeColor; heat = @"อุณหภูมิ: ร้อน"; break;
        case NSProcessInfoThermalStateCritical: color = UIColor.systemRedColor; heat = @"อุณหภูมิ: ร้อนมาก"; break;
        default: break;
    }
    self.dot.backgroundColor = color; self.heat.textColor = color; self.heat.text = heat;
    UIDevice *dev = UIDevice.currentDevice; float level = dev.batteryLevel;   // -1 when unknown
    BOOL charging = dev.batteryState == UIDeviceBatteryStateCharging || dev.batteryState == UIDeviceBatteryStateFull;
    self.battery.text = level < 0 ? @"แบต —" : [NSString stringWithFormat:@"แบต %ld%%", lround(level * 100)];
    self.bolt.hidden = level < 0 || !charging;
    self.fill.backgroundColor = charging || level > 0.20f ? UIColor.systemGreenColor : level > 0.10f ? UIColor.systemYellowColor : UIColor.systemRedColor;
    self.clock.text = [NSString stringWithFormat:@"เวลา %@", [self.hour stringFromDate:NSDate.date]];
    [self placeFill];
}
- (void)placeFill {
    float level = UIDevice.currentDevice.batteryLevel; CGRect b = self.body.bounds, in = CGRectInset(b, 1.5, 1.5); if (CGRectIsNull(in)) return;
    in.size.width *= level < 0 ? 0 : MIN(1, level); self.fill.frame = in;
    CGFloat h = b.size.height * 1.1; self.bolt.frame = CGRectMake(CGRectGetMidX(b) - h * 0.35, CGRectGetMidY(b) - h * 0.5, h * 0.7, h);
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width, k = MIN(w / PES_HUD_W, self.bounds.size.height / PES_HUD_H), x = 11 * k, half = w * 0.51;
    self.fps.font = [UIFont monospacedDigitSystemFontOfSize:20 * k weight:UIFontWeightBold];
    self.frameTime.font = [UIFont monospacedDigitSystemFontOfSize:15 * k weight:UIFontWeightMedium];
    for (UILabel *l in @[self.cpu, self.gpu, self.memory, self.avail, self.battery, self.clock, self.heat]) l.font = [UIFont monospacedDigitSystemFontOfSize:12 * k weight:UIFontWeightSemibold];
    self.fps.frame = CGRectMake(x, 3 * k, w * 0.57 - x, 23 * k); self.frameTime.frame = CGRectMake(w * 0.60, 3 * k, w * 0.36, 23 * k);
    self.cpu.frame = CGRectMake(x, 27 * k, half - x - 2 * k, 18 * k); self.gpu.frame = CGRectMake(half, 27 * k, w * 0.45, 18 * k);
    self.memory.frame = CGRectMake(x, 46 * k, half - x - 2 * k, 19 * k); self.avail.frame = CGRectMake(half, 46 * k, w * 0.45, 19 * k);
    self.body.frame = CGRectMake(x + 2 * k, 67 * k, 22 * k, 11 * k); self.body.layer.borderWidth = MAX(0.75, k); self.body.layer.cornerRadius = 2 * k;
    self.nub.frame = CGRectMake(CGRectGetMaxX(self.body.frame), 70.3 * k, 2 * k, 4.4 * k); self.nub.layer.cornerRadius = 0.5 * k;
    self.battery.frame = CGRectMake(x + 32 * k, 63.5 * k, half - x - 34 * k, 18 * k); self.clock.frame = CGRectMake(half, 63.5 * k, w * 0.45, 18 * k);
    self.dot.frame = CGRectMake(x + 2 * k, 85 * k, 11 * k, 11 * k); self.dot.layer.cornerRadius = 5.5 * k;
    self.heat.frame = CGRectMake(x + 23 * k, 81.5 * k, w - x - 34 * k, 18 * k);
    [self placeFill];
}
@end
// The top row's free stretch: from right of DmGamepad.m's L3 key (102 + 17 of its units from the safe edge) to left of its − key (77 units from the middle); u is its unit
static CGRect pes_hud_frame(CGRect bounds, UIEdgeInsets safe) {
    CGRect s = UIEdgeInsetsInsetRect(bounds, safe); CGFloat u = MIN(bounds.size.height / 430.0, 1.3);
    CGFloat x = CGRectGetMinX(s) + 126 * u, room = CGRectGetMidX(s) - 82 * u - x, w = MIN(PES_HUD_W * 0.75 * u, room);
    return CGRectMake(floor(x), floor(CGRectGetMinY(s) + 6 * u), floor(w), floor(w * PES_HUD_H / PES_HUD_W));
}
