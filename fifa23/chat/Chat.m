// The players' chat of the owner's PES 2018 app, in this one: the same room on the same server, so players of both games read each other.
// The page is that app's own (pes2018-ios, runtime/ios/chat.mm), in this launcher's colours and without its notifications outside the app.
//   GET  /chat?after=<id>[&from=<oldest id shown>&device=<id>] -> messages, online, reactions, mine, hidden
//   POST /chat { device, name, text, image?, file?, file_name?, reply_to?, admin? } -> { ok, reason? }
//     with from and device also own (ids this phone may change) and edits (id, text, edited of changed messages)
//   POST /chat/edit { device, id, text } -> { ok, reason? }
//   GET  /chat/img?id=   GET /chat/file?id=   POST /chat/react   POST /chat/admin   POST /ping { id } (who is online)
// Opened from the launcher and from the button that floats over the running game (dm_chat_bubble). A long press on the title asks for the owner's password, which stays on the phone.
#import <UIKit/UIKit.h>
#include <stdlib.h>

static NSString *const kNameKey = @"chat_name", *const kAdminKey = @"chat_admin_key", *const kSeen = @"chat_last_seen", *const kQuiet = @"chat_notify_off";
static const NSUInteger kMaxFile = 1024 * 1024;
static UIColor *Mint(void) { return [UIColor colorWithRed:0.239 green:0.969 blue:0.706 alpha:1]; }
static UIColor *Navy(void) { return [UIColor colorWithRed:0.043 green:0.039 blue:0.29 alpha:1]; }
static UIColor *Card(CGFloat a) { return [UIColor colorWithRed:0.075 green:0.067 blue:0.36 alpha:a]; }
static UIColor *Block(void) { return [UIColor colorWithRed:0.16 green:0.15 blue:0.5 alpha:1]; }
static UIColor *DevRed(void) { return [UIColor colorWithRed:1.0 green:0.35 blue:0.38 alpha:1]; }
static NSArray<NSString *> *Emoji(void) { return @[ @"👍", @"❤️", @"😂", @"😮", @"😢", @"😡" ]; }
static bool banner_on(void) { return ![NSUserDefaults.standardUserDefaults boolForKey:kQuiet]; }
static void symbol(UIButton *b, NSString *name, UIColor *colour) { [b setImage:[UIImage systemImageNamed:name] forState:UIControlStateNormal]; b.tintColor = colour; }
static void symbol_size(UIButton *b, CGFloat points) {
    [b setPreferredSymbolConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:points weight:UIImageSymbolWeightSemibold] forImageInState:UIControlStateNormal];
}
static NSString *chat_server(void) {
    const char *other = getenv("PREVIEW_CHAT_SERVER");   // the preview's made-up chat
    return other ? @(other) : @"https://pes18-stats.nanthawatcharoenpon-nc.workers.dev";
}
/// This phone's number in the chat: the one its bug reports carry (ReportBody.swift).
static NSString *chat_device(void) {
    NSUserDefaults *ud = NSUserDefaults.standardUserDefaults; NSString *id = [ud stringForKey:@"report.device"];
    if (id.length != 32) { id = [NSUUID.UUID.UUIDString stringByReplacingOccurrencesOfString:@"-" withString:@""].lowercaseString; [ud setObject:id forKey:@"report.device"]; }
    return id;
}

@interface FFChatViewController : UIViewController <UITableViewDataSource, UITableViewDelegate, UITextFieldDelegate, UIImagePickerControllerDelegate, UINavigationControllerDelegate,
                                                    UIDocumentPickerDelegate, UIGestureRecognizerDelegate>
- (instancetype)initWithServer:(NSString *)server device:(NSString *)device;
@property (nonatomic) BOOL overGame;   // a panel on the right that leaves the picture in view
@end

void dm_chat_show(int playing);
void dm_chat_translate(void *page, const char *text, double x, double y, double width, double height);   // Translate.swift

static NSData* ff_jpeg(UIImage* image, CGFloat maxSide, NSUInteger maxBytes)
{
    for (CGFloat side = maxSide; side >= 320; side *= 0.75) {
        const CGSize in = image.size;
        const CGFloat k = MIN(1.0, side / MAX(in.width, in.height));
        const CGSize out = CGSizeMake(floor(in.width * k), floor(in.height * k));
        UIGraphicsImageRendererFormat* fmt = [UIGraphicsImageRendererFormat preferredFormat];
        fmt.scale = 1;
        fmt.opaque = YES;
        UIImage* small = [[[UIGraphicsImageRenderer alloc] initWithSize:out format:fmt]
            imageWithActions:^(UIGraphicsImageRendererContext* context) { [image drawInRect:CGRectMake(0, 0, out.width, out.height)]; }];
        for (CGFloat q = 0.65; q >= 0.3; q -= 0.12) {
            NSData* jpg = UIImageJPEGRepresentation(small, q);
            if (jpg.length && jpg.length <= maxBytes) return jpg;
        }
    }
    return nil;
}

// Full-screen view of one chat photo; a tap anywhere closes it.
@interface FFChatPhotoViewController : UIViewController
@property(nonatomic, strong) UIImage* image;
@end

@implementation FFChatPhotoViewController
- (void)viewDidLoad
{
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithWhite:0 alpha:0.92];
    UIImageView* iv = [[UIImageView alloc] initWithImage:self.image];
    iv.contentMode = UIViewContentModeScaleAspectFit;
    iv.frame = self.view.bounds;
    iv.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:iv];
    [self.view addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(close)]];
}
- (void)close { [self dismissViewControllerAnimated:YES completion:nil]; }
@end

@implementation FFChatViewController
{
    NSString* _server;
    NSString* _device;
    NSMutableArray<NSDictionary*>* _messages;
    long long _lastId;
    UITableView* _table;
    UITextField* _field;
    UIButton* _send;
    UIButton* _photo;
    UIButton* _attach;
    // Reactions of the messages shown: message id -> { emoji -> count }, and this device's own.
    NSDictionary<NSNumber*, NSDictionary<NSString*, NSNumber*>*>* _reactions;
    NSDictionary<NSNumber*, NSString*>* _mine;
    UIView* _menu;          // the long-press emoji bar and its dimmed backdrop
    UIButton* _bell;        // chat notifications on/off
    NSDictionary* _replyTo; // the message being answered (long press > ตอบกลับ)
    NSDictionary* _editing; // the own message being changed (long press > แก้ไขข้อความ)
    NSString* _draft;       // what was in the text field before that
    NSSet<NSNumber*>* _own; // the messages this phone may change; nil from a server that does not say
    UIButton* _replyBar;    // "↩️ ตอบกลับ name: text  ✕" above the text field
    NSCache<NSNumber*, UIImage*>* _images;
    NSMutableSet<NSNumber*>* _imageLoading;
    UILabel* _note;
    UILabel* _online;
    NSTimer* _timer;
    bool _loading;
    bool _jumping;          // older messages are being fetched to show the one answered
    NSUInteger _keep;       // how many messages stay loaded
    long long _flash;       // the message lit up after a jump to it
    CGPoint _touchAt;       // where the list was last touched, in its own coordinates
    bool _toEnd;            // this phone just posted: show the end after the next load
    NSLayoutConstraint* _bottom;
    UIView* _card;
    NSLayoutConstraint *_x, *_y;   // where the box over the game is
    BOOL _placed;
}

- (instancetype)initWithServer:(NSString*)server device:(NSString*)device
{
    if ((self = [super initWithNibName:nil bundle:nil])) {
        _server = server;
        _device = device;
        _messages = [NSMutableArray array];
        _keep = 200;
        _images = [NSCache new];
        _images.countLimit = 15;   // the running game needs the memory
        _imageLoading = [NSMutableSet set];
        self.modalPresentationStyle = UIModalPresentationOverFullScreen;
    }
    return self;
}

- (void)viewDidLoad
{
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithWhite:0 alpha:_overGame ? 0.0 : 0.4];
    if (_overGame) {   // a tap on the picture closes the panel
        UIButton* outside = [UIButton buttonWithType:UIButtonTypeCustom];
        outside.frame = self.view.bounds;
        outside.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [outside addTarget:self action:@selector(outsideTapped) forControlEvents:UIControlEventTouchUpInside];
        [self.view addSubview:outside];
    }

    UIView* card = [UIView new];
    card.translatesAutoresizingMaskIntoConstraints = NO;
    card.layer.cornerRadius = _overGame ? 22 : 28;
    if (_overGame) {   // a plain colour: live glass over the game would cost frames
        card.backgroundColor = Card(0.9);
        card.layer.borderWidth = 1;
        card.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.18].CGColor;
    } else card.backgroundColor = Card(0.97);
    [self.view addSubview:card];

    UILabel* title = [UILabel new];
    title.translatesAutoresizingMaskIntoConstraints = NO;
    title.text = _overGame ? @"แชทผู้เล่น" : @"แชทผู้เล่น FIFA 23 · PES 2018";
    title.textColor = UIColor.whiteColor;
    title.font = [UIFont systemFontOfSize:17 weight:UIFontWeightBold];
    title.userInteractionEnabled = YES;
    [title addGestureRecognizer:[[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(titlePressed:)]];
    [card addSubview:title];

    _online = [UILabel new];
    _online.translatesAutoresizingMaskIntoConstraints = NO;
    _online.textColor = [UIColor colorWithWhite:1 alpha:0.7];
    _online.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
    // On the narrow panel over the game this gives way before the buttons do.
    [_online setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
    [card addSubview:_online];

    UIButton* nameButton = [UIButton buttonWithType:UIButtonTypeSystem];
    nameButton.translatesAutoresizingMaskIntoConstraints = NO;
    [nameButton setTitle:@"เปลี่ยนชื่อ" forState:UIControlStateNormal];
    [nameButton setTitleColor:Mint() forState:UIControlStateNormal];
    [nameButton addTarget:self action:@selector(askName) forControlEvents:UIControlEventTouchUpInside];
    [card addSubview:nameButton];

    _bell = [UIButton buttonWithType:UIButtonTypeSystem];
    _bell.translatesAutoresizingMaskIntoConstraints = NO;
    _bell.titleLabel.font = [UIFont systemFontOfSize:18];
    [_bell addTarget:self action:@selector(bellTapped) forControlEvents:UIControlEventTouchUpInside];
    [card addSubview:_bell];
    [self showBell];

    UIButton* close = [UIButton buttonWithType:UIButtonTypeSystem];
    close.translatesAutoresizingMaskIntoConstraints = NO;
    [close setTitle:@"ปิด" forState:UIControlStateNormal];
    [close setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    [close addTarget:self action:@selector(closeTapped) forControlEvents:UIControlEventTouchUpInside];
    [card addSubview:close];

    _table = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    _table.translatesAutoresizingMaskIntoConstraints = NO;
    _table.backgroundColor = UIColor.clearColor;
    _table.separatorStyle = UITableViewCellSeparatorStyleNone;
    _table.dataSource = self;
    _table.rowHeight = UITableViewAutomaticDimension;
    _table.estimatedRowHeight = 44;
    _table.delegate = self;   // a tap on a photo opens it full screen
    [_table registerClass:UITableViewCell.class forCellReuseIdentifier:@"m"];
    UILongPressGestureRecognizer* press = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(longPressed:)];
    press.delegate = self;   // it sees every touch first, and notes where it was
    [_table addGestureRecognizer:press];
    [card addSubview:_table];

    _note = [UILabel new];
    _note.translatesAutoresizingMaskIntoConstraints = NO;
    _note.textColor = [UIColor colorWithWhite:1 alpha:0.6];
    _note.font = [UIFont systemFontOfSize:12];
    _note.textAlignment = NSTextAlignmentCenter;
    _note.text = @"กำลังโหลดข้อความ…";
    [card addSubview:_note];

    _replyBar = [UIButton buttonWithType:UIButtonTypeCustom];
    _replyBar.translatesAutoresizingMaskIntoConstraints = NO;
    _replyBar.backgroundColor = Block();
    _replyBar.layer.cornerRadius = 12;
    _replyBar.titleLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightSemibold];
    _replyBar.titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    [_replyBar setTitleColor:Mint() forState:UIControlStateNormal];
    _replyBar.hidden = YES;
    [_replyBar addTarget:self action:@selector(replyBarTapped:event:) forControlEvents:UIControlEventTouchUpInside];
    _replyBar.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    _replyBar.contentEdgeInsets = UIEdgeInsetsMake(0, 12, 0, 48);
#pragma clang diagnostic pop
    UILabel* drop = [UILabel new];   // its place in the bar decides (replyBarTapped)
    drop.translatesAutoresizingMaskIntoConstraints = NO;
    drop.text = @"✕";
    drop.textColor = Mint();
    drop.font = [UIFont systemFontOfSize:14 weight:UIFontWeightBold];
    [_replyBar addSubview:drop];
    [NSLayoutConstraint activateConstraints:@[
        [drop.centerYAnchor constraintEqualToAnchor:_replyBar.centerYAnchor],
        [drop.trailingAnchor constraintEqualToAnchor:_replyBar.trailingAnchor constant:-18],
    ]];
    [card addSubview:_replyBar];

    _field = [UITextField new];
    _field.translatesAutoresizingMaskIntoConstraints = NO;
    _field.placeholder = @"พิมพ์ข้อความ…";
    _field.textColor = UIColor.whiteColor;
    _field.backgroundColor = [UIColor colorWithWhite:1 alpha:0.08];
    _field.layer.cornerRadius = 19;
    _field.leftView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 14, 10)];
    _field.leftViewMode = UITextFieldViewModeAlways;
    _field.returnKeyType = UIReturnKeySend;
    _field.delegate = self;
    _field.attributedPlaceholder = [[NSAttributedString alloc] initWithString:@"พิมพ์ข้อความ…"
        attributes:@{NSForegroundColorAttributeName: [UIColor colorWithWhite:1 alpha:0.4]}];
    [card addSubview:_field];

    _photo = [UIButton buttonWithType:UIButtonTypeSystem];
    _photo.translatesAutoresizingMaskIntoConstraints = NO;
    symbol(_photo, @"photo", Mint());
    symbol_size(_photo, 16);
    _photo.backgroundColor = [UIColor colorWithWhite:1 alpha:0.08];
    _photo.layer.cornerRadius = 19;
    [_photo addTarget:self action:@selector(photoTapped) forControlEvents:UIControlEventTouchUpInside];
    [card addSubview:_photo];

    _attach = [UIButton buttonWithType:UIButtonTypeSystem];
    _attach.translatesAutoresizingMaskIntoConstraints = NO;
    symbol(_attach, @"paperclip", Mint());
    symbol_size(_attach, 16);
    _attach.backgroundColor = [UIColor colorWithWhite:1 alpha:0.08];
    _attach.layer.cornerRadius = 19;
    [_attach addTarget:self action:@selector(attachTapped) forControlEvents:UIControlEventTouchUpInside];
    [card addSubview:_attach];

    _send = [UIButton buttonWithType:UIButtonTypeSystem];
    _send.translatesAutoresizingMaskIntoConstraints = NO;
    [_send setTitle:@"ส่ง" forState:UIControlStateNormal];
    [_send setTitleColor:Navy() forState:UIControlStateNormal];
    _send.titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightBold];
    _send.backgroundColor = Mint();
    _send.layer.cornerRadius = 19;
    [_send addTarget:self action:@selector(sendTapped) forControlEvents:UIControlEventTouchUpInside];
    [card addSubview:_send];

    UILayoutGuide* safe = self.view.safeAreaLayoutGuide;
    // The card reaches the bottom of the screen unless the keyboard is in the way.
    // The system's own guide says where the keyboard is; the notifications below
    // alone were seen to leave the text field underneath it.
    _bottom = [card.bottomAnchor constraintLessThanOrEqualToAnchor:safe.bottomAnchor constant:-8];
    NSLayoutConstraint* fill = [card.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor constant:-8];
    fill.priority = UILayoutPriorityDefaultHigh;
    fill.active = !_overGame;
    if (@available(iOS 15.0, *))
        [card.bottomAnchor constraintLessThanOrEqualToAnchor:self.view.keyboardLayoutGuide.topAnchor constant:-8].active = YES;
    [NSLayoutConstraint activateConstraints:@[
        [card.topAnchor constraintGreaterThanOrEqualToAnchor:safe.topAnchor constant:4],
        _bottom,
        [card.widthAnchor constraintEqualToAnchor:safe.widthAnchor multiplier:_overGame ? 0.55 : 0.7],
        [title.topAnchor constraintEqualToAnchor:card.topAnchor constant:12],
        [title.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:16],
        [_online.leadingAnchor constraintEqualToAnchor:title.trailingAnchor constant:12],
        [_online.lastBaselineAnchor constraintEqualToAnchor:title.lastBaselineAnchor],
        [_online.trailingAnchor constraintLessThanOrEqualToAnchor:_bell.leadingAnchor constant:-8],
        [close.centerYAnchor constraintEqualToAnchor:title.centerYAnchor],
        [close.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-16],
        [nameButton.centerYAnchor constraintEqualToAnchor:title.centerYAnchor],
        [nameButton.trailingAnchor constraintEqualToAnchor:close.leadingAnchor constant:-16],
        [_bell.centerYAnchor constraintEqualToAnchor:title.centerYAnchor],
        [_bell.trailingAnchor constraintEqualToAnchor:nameButton.leadingAnchor constant:-12],
        [_table.topAnchor constraintEqualToAnchor:title.bottomAnchor constant:8],
        [_table.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:8],
        [_table.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-8],
        [_note.topAnchor constraintEqualToAnchor:_table.bottomAnchor constant:2],
        [_note.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:12],
        [_note.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-12],
        [_field.topAnchor constraintEqualToAnchor:_note.bottomAnchor constant:4],
        [_replyBar.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:12],
        [_replyBar.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-12],
        [_replyBar.centerYAnchor constraintEqualToAnchor:_note.centerYAnchor],
        [_replyBar.heightAnchor constraintEqualToConstant:24],
        [_attach.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:12],
        [_attach.centerYAnchor constraintEqualToAnchor:_field.centerYAnchor],
        [_attach.widthAnchor constraintEqualToConstant:44],
        [_attach.heightAnchor constraintEqualToConstant:38],
        [_photo.leadingAnchor constraintEqualToAnchor:_attach.trailingAnchor constant:8],
        [_photo.centerYAnchor constraintEqualToAnchor:_field.centerYAnchor],
        [_photo.widthAnchor constraintEqualToConstant:44],
        [_photo.heightAnchor constraintEqualToConstant:38],
        [_field.leadingAnchor constraintEqualToAnchor:_photo.trailingAnchor constant:8],
        [_field.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-12],
        [_field.heightAnchor constraintEqualToConstant:38],
        [_send.leadingAnchor constraintEqualToAnchor:_field.trailingAnchor constant:8],
        [_send.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-12],
        [_send.centerYAnchor constraintEqualToAnchor:_field.centerYAnchor],
        [_send.widthAnchor constraintEqualToConstant:64],
        [_send.heightAnchor constraintEqualToConstant:38],
    ]];

    _card = card;
    if (_overGame) {   // a box that the title bar drags anywhere; a keyboard only pushes it up and makes it shorter while it is there
        _x = [card.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor]; _x.priority = 999;
        _y = [card.topAnchor constraintEqualToAnchor:safe.topAnchor]; _y.priority = 750;
        NSLayoutConstraint *tall = [card.heightAnchor constraintEqualToAnchor:safe.heightAnchor multiplier:0.78], *least = [card.heightAnchor constraintGreaterThanOrEqualToConstant:150];
        tall.priority = 740; least.priority = 900;
        [NSLayoutConstraint activateConstraints:@[_x, _y, tall, least]];
        UIView *grip = [UIView new]; grip.translatesAutoresizingMaskIntoConstraints = NO; grip.backgroundColor = [UIColor colorWithWhite:1 alpha:0.35]; grip.layer.cornerRadius = 2; [card addSubview:grip];
        [NSLayoutConstraint activateConstraints:@[[grip.centerXAnchor constraintEqualToAnchor:card.centerXAnchor], [grip.topAnchor constraintEqualToAnchor:card.topAnchor constant:5],
                                                  [grip.widthAnchor constraintEqualToConstant:36], [grip.heightAnchor constraintEqualToConstant:4]]];
        UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(boxDragged:)]; pan.delegate = self; [card addGestureRecognizer:pan];
    } else [NSLayoutConstraint activateConstraints:@[[card.centerXAnchor constraintEqualToAnchor:safe.centerXAnchor], [card.topAnchor constraintEqualToAnchor:safe.topAnchor constant:8]]];

    for (NSNotificationName name in @[ UIKeyboardWillChangeFrameNotification, UIKeyboardDidShowNotification ])
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(keyboardChanged:) name:name object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(keyboardHides:)
                                               name:UIKeyboardWillHideNotification object:nil];
}

// ---- the box over the game: where the player left it, at first at the right ----
- (CGSize)room
{
    const CGSize s = self.view.safeAreaLayoutGuide.layoutFrame.size;
    return CGSizeMake(MAX(0, s.width * 0.45), MAX(0, s.height * 0.22 - 8));   // what the box (0.55 x 0.78) leaves
}

- (void)viewDidLayoutSubviews
{
    [super viewDidLayoutSubviews];
    if (!_overGame || _placed || self.room.width <= 0) return;
    _placed = YES;
    NSArray* at = [NSUserDefaults.standardUserDefaults arrayForKey:@"chat_box"];   // parts of that room
    _x.constant = self.room.width * (at.count == 2 ? MAX(0, MIN(1, [at[0] doubleValue])) : 1);
    _y.constant = self.room.height * (at.count == 2 ? MAX(0, MIN(1, [at[1] doubleValue])) : 0.5);
}

- (void)boxDragged:(UIPanGestureRecognizer*)pan
{
    const CGPoint t = [pan translationInView:self.view];
    const CGSize room = self.room;
    [pan setTranslation:CGPointZero inView:self.view];
    _x.constant = MAX(0, MIN(room.width, _x.constant + t.x));
    _y.constant = MAX(0, MIN(room.height, _y.constant + t.y));
    if (pan.state == UIGestureRecognizerStateEnded && room.width > 0 && room.height > 0)
        [NSUserDefaults.standardUserDefaults setObject:@[@(_x.constant / room.width), @(_y.constant / room.height)] forKey:@"chat_box"];
}

- (void)viewDidAppear:(BOOL)animated
{
    [super viewDidAppear:animated];
    [self load];
    _timer = [NSTimer scheduledTimerWithTimeInterval:4.0 target:self selector:@selector(load) userInfo:nil repeats:YES];
    if (![NSUserDefaults.standardUserDefaults stringForKey:kNameKey].length) [self askName];
}

- (void)viewWillDisappear:(BOOL)animated
{
    [super viewWillDisappear:animated];
    [_timer invalidate];
    _timer = nil;
}

// The first tap puts the keyboard away, the next one closes the chat.
- (void)outsideTapped
{
    if (_field.isFirstResponder) [_field resignFirstResponder];
    else [self closeTapped];
}

- (void)closeTapped
{
    [_field resignFirstResponder];
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)keyboardChanged:(NSNotification*)n
{
    const CGRect end = [n.userInfo[UIKeyboardFrameEndUserInfoKey] CGRectValue];
    if (CGRectIsEmpty(end)) return;   // says nothing about where the keyboard is
    const CGFloat overlap = MAX(0.0, CGRectGetMaxY(self.view.bounds) - [self.view convertRect:end fromView:nil].origin.y
                                     - self.view.safeAreaInsets.bottom);
    [self liftCard:overlap];
}

- (void)keyboardHides:(NSNotification*)n { [self liftCard:0]; }

// Someone reading the newest messages keeps seeing them as the list gets shorter.
- (void)liftCard:(CGFloat)overlap
{
    UITableView* t = _table;
    const bool atEnd = t.contentOffset.y + t.bounds.size.height - t.adjustedContentInset.bottom >= t.contentSize.height - 80;
    _bottom.constant = -8 - overlap;
    [UIView animateWithDuration:0.25 animations:^{
        [self.view layoutIfNeeded];
        const NSInteger rows = [t numberOfRowsInSection:0];
        if (atEnd && rows > 0)
            [t scrollToRowAtIndexPath:[NSIndexPath indexPathForRow:rows - 1 inSection:0]
                     atScrollPosition:UITableViewScrollPositionBottom animated:NO];
    }];
}

- (void)askName
{
    UIAlertController* alert = [UIAlertController alertControllerWithTitle:@"ชื่อในแชท"
        message:@"ตั้งชื่อที่จะให้คนอื่นเห็น (2–20 ตัวอักษร)" preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField* f) {
        f.text = [NSUserDefaults.standardUserDefaults stringForKey:kNameKey];
        f.placeholder = @"ชื่อเล่น";
    }];
    __weak UIAlertController* weak = alert;
    [alert addAction:[UIAlertAction actionWithTitle:@"ตกลง" style:UIAlertActionStyleDefault handler:^(UIAlertAction* action) {
        NSString* name = [weak.textFields.firstObject.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (name.length >= 2) [NSUserDefaults.standardUserDefaults setObject:[name substringToIndex:MIN(name.length, (NSUInteger)20)] forKey:kNameKey];
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"ยกเลิก" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)load
{
    if (_loading) return;
    _loading = true;
    const long long from = _messages.count ? [_messages.firstObject[@"id"] longLongValue] : 0;
    NSURL* url = [NSURL URLWithString:from
        ? [NSString stringWithFormat:@"%@/chat?after=%lld&from=%lld&device=%@", _server, _lastId, from, _device ?: @""]
        : [NSString stringWithFormat:@"%@/chat?after=%lld", _server, _lastId]];
    NSURLSessionConfiguration* cfg = [NSURLSessionConfiguration ephemeralSessionConfiguration];
    cfg.timeoutIntervalForRequest = 8;
    __weak FFChatViewController* weakSelf = self;
    [[[NSURLSession sessionWithConfiguration:cfg] dataTaskWithURL:url
        completionHandler:^(NSData* data, NSURLResponse* response, NSError* error) {
        id obj = (data && !error) ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            FFChatViewController* s = weakSelf;
            if (!s) return;
            s->_loading = false;
            NSArray* list = [obj isKindOfClass:NSDictionary.class] ? obj[@"messages"] : nil;
            if (![list isKindOfClass:NSArray.class]) {
                if (!s->_messages.count) s->_note.text = @"เชื่อมต่อแชทไม่ได้ ลองใหม่ภายหลัง";
                return;
            }
            id on = obj[@"online"];
            if ([on isKindOfClass:NSNumber.class])
                s->_online.text = [NSString stringWithFormat:@"🟢 ออนไลน์ %ld คน", MAX(1L, (long)[on longValue])];
            // Where to be afterwards. Opening: at the first message not read yet, or
            // at the newest. Later: follow new messages only from the end, so
            // someone reading older ones stays where they are.
            const bool opening = s->_lastId == 0;
            const long long seen = (long long)[NSUserDefaults.standardUserDefaults doubleForKey:@"chat_last_seen"];
            UITableView* t = s->_table;
            const bool atEnd = t.contentOffset.y + t.bounds.size.height - t.adjustedContentInset.bottom >= t.contentSize.height - 80;
            for (NSDictionary* m in list) {
                if (![m isKindOfClass:NSDictionary.class]) continue;
                const long long mid = [m[@"id"] longLongValue];
                if (mid <= s->_lastId) continue;
                s->_lastId = mid;
                [s->_messages addObject:m];
            }
            while (s->_messages.count > s->_keep) [s->_messages removeObjectAtIndex:0];
            // Read up to here: the launcher's 💬 badge counts from this id.
            if (s->_lastId > [NSUserDefaults.standardUserDefaults doubleForKey:@"chat_last_seen"])
                [NSUserDefaults.standardUserDefaults setDouble:(double)s->_lastId forKey:@"chat_last_seen"];
            s->_note.text = s->_messages.count ? @"สุภาพกันนะครับ · กดค้างที่ข้อความเพื่อรีแอ็ก แปล หรือแก้ไข" : @"ยังไม่มีข้อความ เริ่มทักทายได้เลย";
            BOOL reactionsChanged = NO;
            if ([obj[@"reactions"] isKindOfClass:NSArray.class]) {
                NSMutableDictionary* all = [NSMutableDictionary dictionary];
                for (NSDictionary* r in obj[@"reactions"]) {
                    if (![r isKindOfClass:NSDictionary.class] || ![r[@"emoji"] isKindOfClass:NSString.class]) continue;
                    NSNumber* mid = @([r[@"message"] longLongValue]);
                    NSMutableDictionary* one = all[mid] ?: [NSMutableDictionary dictionary];
                    one[r[@"emoji"]] = @([r[@"n"] longValue]);
                    all[mid] = one;
                }
                NSMutableDictionary* mine = [NSMutableDictionary dictionary];
                for (NSDictionary* r in [obj[@"mine"] isKindOfClass:NSArray.class] ? obj[@"mine"] : @[]) {
                    if ([r isKindOfClass:NSDictionary.class] && [r[@"emoji"] isKindOfClass:NSString.class])
                        mine[@([r[@"message"] longLongValue])] = r[@"emoji"];
                }
                reactionsChanged = ![all isEqualToDictionary:s->_reactions ?: @{}] || ![mine isEqualToDictionary:s->_mine ?: @{}];
                s->_reactions = all;
                s->_mine = mine;
            }
            if ([obj[@"own"] isKindOfClass:NSArray.class]) s->_own = [NSSet setWithArray:[obj[@"own"] valueForKey:@"longLongValue"]];
            for (NSDictionary* e in [obj[@"edits"] isKindOfClass:NSArray.class] ? obj[@"edits"] : @[])
                if ([e isKindOfClass:NSDictionary.class] && [s takeEdit:e]) reactionsChanged = YES;
            if ([obj[@"hidden"] isKindOfClass:NSArray.class] && [obj[@"hidden"] count]) {
                NSSet* gone = [NSSet setWithArray:[obj[@"hidden"] valueForKey:@"longLongValue"]];
                NSIndexSet* drop = [s->_messages indexesOfObjectsPassingTest:^BOOL(NSDictionary* m, NSUInteger i, BOOL* stop) {
                    return [gone containsObject:@([m[@"id"] longLongValue])];
                }];
                if (drop.count) {
                    [s->_messages removeObjectsAtIndexes:drop];
                    reactionsChanged = YES;
                }
            }
            if (reactionsChanged && !list.count) [s->_table reloadData];
            if (list.count) {
                [t reloadData];
                const NSUInteger count = s->_messages.count;
                NSUInteger row = count;   // the first unread one, when opening
                if (opening && seen > 0)
                    row = [s->_messages indexOfObjectPassingTest:^BOOL(NSDictionary* m, NSUInteger i, BOOL* stop) {
                        return [m[@"id"] longLongValue] > seen;
                    }];
                const bool unread = row < count;   // NSNotFound is past the end
                if (count && (opening || atEnd || s->_toEnd)) {
                    NSIndexPath* path = [NSIndexPath indexPathForRow:unread ? row : count - 1 inSection:0];
                    const UITableViewScrollPosition where = unread ? UITableViewScrollPositionTop : UITableViewScrollPositionBottom;
                    // Rows measure themselves as they appear, so the first jump
                    // lands by estimate; the second one lands exactly.
                    for (int i = 0; i < 2; i++) {
                        [t scrollToRowAtIndexPath:path atScrollPosition:where animated:NO];
                        [t layoutIfNeeded];
                    }
                }
                s->_toEnd = false;
            }
        });
    }] resume];
}

// A message its sender changed: its new text here, and in the answers to it. YES when that is news.
- (BOOL)takeEdit:(NSDictionary*)e
{
    if (![e[@"text"] isKindOfClass:NSString.class]) return NO;
    const long long wanted = [e[@"id"] longLongValue];
    BOOL news = NO;
    for (NSUInteger i = 0; i < _messages.count; i++) {
        NSDictionary* m = _messages[i];
        NSMutableDictionary* now = [m mutableCopy];
        if ([m[@"id"] longLongValue] == wanted) { now[@"text"] = e[@"text"]; now[@"edited"] = e[@"edited"] ?: @1; }
        else if ([m[@"reply_to"] isKindOfClass:NSNumber.class] && [m[@"reply_to"] longLongValue] == wanted) {
            NSString* text = e[@"text"];
            now[@"reply_text"] = text.length > 80 ? [text substringToIndex:80] : text;
        } else continue;
        if ([now isEqualToDictionary:m]) continue;
        _messages[i] = now;
        news = YES;
    }
    return news;
}

- (BOOL)textFieldShouldReturn:(UITextField*)textField
{
    [self sendTapped];
    return NO;
}

- (void)sendTapped
{
    NSString* name = [NSUserDefaults.standardUserDefaults stringForKey:kNameKey];
    if (name.length < 2) { [self askName]; return; }
    NSString* text = [_field.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!text.length) return;
    if (text.length > 200) text = [text substringToIndex:200];
    if (_editing) { [self sendEdit:text]; return; }
    [self post:@{@"device": _device ?: @"", @"name": name, @"text": text}];
}

- (void)sendEdit:(NSString*)text
{
    NSNumber* mid = @([_editing[@"id"] longLongValue]);
    if ([text isEqual:_editing[@"text"]]) { [self cancelReply]; return; }
    _send.enabled = NO;
    NSMutableURLRequest* req = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:[_server stringByAppendingString:@"/chat/edit"]]];
    req.HTTPMethod = @"POST";
    req.timeoutInterval = 8;
    [req setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    req.HTTPBody = [NSJSONSerialization dataWithJSONObject:@{@"device": _device ?: @"", @"id": mid, @"text": text} options:0 error:nil];
    __weak FFChatViewController* weakSelf = self;
    [[NSURLSession.sharedSession dataTaskWithRequest:req completionHandler:^(NSData* data, NSURLResponse* response, NSError* error) {
        id obj = (data && !error) ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            FFChatViewController* s = weakSelf;
            if (!s) return;
            s->_send.enabled = YES;
            if ([obj isKindOfClass:NSDictionary.class] && [obj[@"ok"] boolValue]) {
                if ([s->_editing[@"id"] longLongValue] == mid.longLongValue) [s cancelReply];
                [s takeEdit:@{@"id": mid, @"text": text, @"edited": @1}];
                [s->_table reloadData];
                s->_note.text = @"แก้ไขข้อความแล้ว";
                return;
            }
            // The bar about the message covers the note, so this is an alert
            NSString* reason = [obj isKindOfClass:NSDictionary.class] ? obj[@"reason"] : nil;
            UIAlertController* a = [UIAlertController alertControllerWithTitle:@"แก้ไขไม่สำเร็จ"
                message:[reason isEqual:@"slow"] ? @"แก้ไขถี่เกินไป รอสักครู่แล้วลองใหม่" : [reason isEqual:@"banned"] ? @"เครื่องนี้ถูกปิดการส่งข้อความ"
                      : [reason isEqual:@"gone"] ? @"ข้อความนี้ถูกลบไปแล้ว" : @"ลองใหม่อีกครั้ง" preferredStyle:UIAlertControllerStyleAlert];
            [a addAction:[UIAlertAction actionWithTitle:@"ตกลง" style:UIAlertActionStyleDefault handler:nil]];
            [s presentViewController:a animated:YES completion:nil];
        });
    }] resume];
}

- (void)photoTapped
{
    if ([NSUserDefaults.standardUserDefaults stringForKey:kNameKey].length < 2) { [self askName]; return; }
    if (![UIImagePickerController isSourceTypeAvailable:UIImagePickerControllerSourceTypePhotoLibrary]) return;
    UIImagePickerController* picker = [UIImagePickerController new];
    picker.sourceType = UIImagePickerControllerSourceTypePhotoLibrary;
    picker.delegate = self;
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)imagePickerControllerDidCancel:(UIImagePickerController*)picker
{
    [picker dismissViewControllerAnimated:YES completion:nil];
}

- (void)imagePickerController:(UIImagePickerController*)picker didFinishPickingMediaWithInfo:(NSDictionary<UIImagePickerControllerInfoKey, id>*)info
{
    UIImage* image = info[UIImagePickerControllerOriginalImage];
    [picker dismissViewControllerAnimated:YES completion:nil];
    if (!image) return;
    NSString* name = [NSUserDefaults.standardUserDefaults stringForKey:kNameKey];
    NSString* text = [_field.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (text.length > 200) text = [text substringToIndex:200];
    _note.text = @"กำลังส่งรูป…";
    _send.enabled = NO;
    _photo.enabled = NO;
    NSString* device = _device ?: @"";
    __weak FFChatViewController* weakSelf = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSData* jpg = ff_jpeg(image, 800, 250 * 1024);
        dispatch_async(dispatch_get_main_queue(), ^{
            FFChatViewController* s = weakSelf;
            if (!s) return;
            if (!jpg) { s->_send.enabled = YES; s->_photo.enabled = YES; s->_note.text = @"รูปใหญ่เกินไป ลองรูปอื่น"; return; }
            [s post:@{@"device": device, @"name": name ?: @"", @"text": text ?: @"",
                      @"image": [jpg base64EncodedStringWithOptions:0]}];
        });
    });
}

- (void)post:(NSDictionary*)body
{
    _send.enabled = NO;
    _photo.enabled = NO;
    _attach.enabled = NO;
    NSMutableURLRequest* req = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:[_server stringByAppendingString:@"/chat"]]];
    req.HTTPMethod = @"POST";
    req.timeoutInterval = (body[@"image"] || body[@"file"]) ? 40 : 8;
    [req setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    NSString* adminKey = [NSUserDefaults.standardUserDefaults stringForKey:kAdminKey];
    if (adminKey.length || _replyTo) {
        NSMutableDictionary* more = [body mutableCopy];
        if (adminKey.length) more[@"admin"] = adminKey;
        if (_replyTo) more[@"reply_to"] = @([_replyTo[@"id"] longLongValue]);
        body = more;
    }
    req.HTTPBody = [NSJSONSerialization dataWithJSONObject:body options:0 error:nil];
    __weak FFChatViewController* weakSelf = self;
    [[NSURLSession.sharedSession dataTaskWithRequest:req completionHandler:^(NSData* data, NSURLResponse* response, NSError* error) {
        id obj = (data && !error) ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            FFChatViewController* s = weakSelf;
            if (!s) return;
            s->_send.enabled = YES;
            s->_photo.enabled = YES;
            s->_attach.enabled = YES;
            const BOOL ok = [obj isKindOfClass:NSDictionary.class] && [obj[@"ok"] boolValue];
            if (ok) { s->_field.text = @""; [s cancelReply]; s->_toEnd = true; [s load]; return; }
            NSString* reason = [obj isKindOfClass:NSDictionary.class] ? obj[@"reason"] : nil;
            if ([reason isEqual:@"slow"]) s->_note.text = @"ส่งถี่เกินไป รอสักครู่แล้วส่งใหม่";
            else if ([reason isEqual:@"slow_image"]) s->_note.text = @"ส่งรูปได้ทุก 30 วินาที รอสักครู่นะครับ";
            else if ([reason isEqual:@"big"]) s->_note.text = @"รูปใหญ่เกินไป ลองรูปอื่น";
            else if ([reason isEqual:@"big_file"]) s->_note.text = @"ไฟล์ต้องไม่เกิน 1 MB";
            else if ([reason isEqual:@"file_type"]) s->_note.text = @"ส่งไฟล์ชนิดนี้ไม่ได้ (ไฟล์เกม/ไฟล์บีบอัด)";
            else if ([reason isEqual:@"slow_file"]) s->_note.text = @"ส่งไฟล์ได้นาทีละ 1 ไฟล์ รอสักครู่นะครับ";
            else if ([reason isEqual:@"banned"]) s->_note.text = @"เครื่องนี้ถูกปิดการส่งข้อความ";
            else if ([reason isEqual:@"name_taken"]) s->_note.text = @"ชื่อนี้เป็นของผู้พัฒนา กด \"เปลี่ยนชื่อ\" แล้วใช้ชื่ออื่นนะครับ";
            else s->_note.text = @"ส่งไม่สำเร็จ ลองใหม่อีกครั้ง";
        });
    }] resume];
}

- (NSInteger)tableView:(UITableView*)tableView numberOfRowsInSection:(NSInteger)section { return _messages.count; }

- (UITableViewCell*)tableView:(UITableView*)tableView cellForRowAtIndexPath:(NSIndexPath*)indexPath
{
    UITableViewCell* cell = [tableView dequeueReusableCellWithIdentifier:@"m" forIndexPath:indexPath];
    NSDictionary* m = _messages[indexPath.row];
    cell.backgroundColor = _flash && [m[@"id"] longLongValue] == _flash ? [Mint() colorWithAlphaComponent:0.22] : UIColor.clearColor;
    NSString* name = [m[@"name"] isKindOfClass:NSString.class] ? m[@"name"] : @"?";
    NSString* text = [m[@"text"] isKindOfClass:NSString.class] ? m[@"text"] : @"";
    NSDateFormatter* f = [NSDateFormatter new];
    f.dateFormat = @"HH:mm";
    NSString* time = [f stringFromDate:[NSDate dateWithTimeIntervalSince1970:[m[@"at"] doubleValue] / 1000.0]];
    const BOOL dev = [m[@"dev"] isKindOfClass:NSNumber.class] && [m[@"dev"] boolValue];
    NSMutableAttributedString* s = [[NSMutableAttributedString alloc] initWithString:[NSString stringWithFormat:@"%@  ", name]
        attributes:@{NSForegroundColorAttributeName: dev ? DevRed() : Mint(), NSFontAttributeName: [UIFont systemFontOfSize:14 weight:UIFontWeightBold]}];
    if (dev)
        [s appendAttributedString:[[NSAttributedString alloc] initWithString:@" DEV " attributes:@{
            NSForegroundColorAttributeName: UIColor.whiteColor, NSBackgroundColorAttributeName: DevRed(),
            NSFontAttributeName: [UIFont systemFontOfSize:10 weight:UIFontWeightHeavy]}]];
    if (dev) [s appendAttributedString:[[NSAttributedString alloc] initWithString:@"  "]];
    [s appendAttributedString:[[NSAttributedString alloc] initWithString:[time stringByAppendingString:[m[@"edited"] isKindOfClass:NSNumber.class] ? @" · แก้ไขแล้ว\n" : @"\n"]
        attributes:@{NSForegroundColorAttributeName: [UIColor colorWithWhite:1 alpha:0.4], NSFontAttributeName: [UIFont systemFontOfSize:11]}]];
    NSDictionary* body = @{NSForegroundColorAttributeName: UIColor.whiteColor, NSFontAttributeName: [UIFont systemFontOfSize:15]};
    if ([m[@"reply_to"] isKindOfClass:NSNumber.class] && [m[@"reply_to"] longLongValue] > 0) {
        NSString* rn = [m[@"reply_name"] isKindOfClass:NSString.class] ? m[@"reply_name"] : @"";
        NSString* rt = [m[@"reply_text"] isKindOfClass:NSString.class] && [m[@"reply_text"] length] ? m[@"reply_text"] : @"(รูป/ไฟล์ หรือข้อความที่ถูกลบ)";
        if (rt.length > 50) rt = [[rt substringToIndex:50] stringByAppendingString:@"…"];
        [s appendAttributedString:[[NSAttributedString alloc] initWithString:[NSString stringWithFormat:@"↩️ %@: %@\n", rn, rt] attributes:@{
            NSForegroundColorAttributeName: [UIColor colorWithWhite:1 alpha:0.5],
            NSFontAttributeName: [UIFont italicSystemFontOfSize:12]}]];
    }
    NSNumber* imageId = [self imageIdOf:m];
    if (imageId) {
        UIImage* img = [_images objectForKey:imageId];
        if (img) {
            NSTextAttachment* a = [NSTextAttachment new];
            a.image = img;
            const CGFloat k = MIN(1.0, MIN(220.0 / MAX(1.0, img.size.width), 160.0 / MAX(1.0, img.size.height)));
            a.bounds = CGRectMake(0, 0, floor(img.size.width * k), floor(img.size.height * k));
            [s appendAttributedString:[NSAttributedString attributedStringWithAttachment:a]];
        } else {
            [s appendAttributedString:[[NSAttributedString alloc] initWithString:@"📷 กำลังโหลดรูป…" attributes:body]];
            [self loadImage:imageId];
        }
        if (text.length) [s appendAttributedString:[[NSAttributedString alloc] initWithString:@"\n" attributes:body]];
    }
    [s appendAttributedString:[[NSAttributedString alloc] initWithString:text attributes:body]];
    if ([m[@"file"] isKindOfClass:NSNumber.class] && [m[@"file"] longLongValue] > 0) {
        NSString* fileName = [m[@"file_name"] isKindOfClass:NSString.class] ? m[@"file_name"] : @"ไฟล์";
        const double kb = [m[@"file_size"] doubleValue] / 1024.0;
        NSString* line = [NSString stringWithFormat:@"%@📎 %@ (%@) · แตะเพื่อเปิด", text.length ? @"\n" : @"", fileName,
                          kb >= 1024 ? [NSString stringWithFormat:@"%.1f MB", kb / 1024.0] : [NSString stringWithFormat:@"%.0f KB", MAX(1.0, kb)]];
        [s appendAttributedString:[[NSAttributedString alloc] initWithString:line
            attributes:@{NSForegroundColorAttributeName: Mint(), NSFontAttributeName: [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold],
                         NSUnderlineStyleAttributeName: @(NSUnderlineStyleSingle)}]];
    }
    NSNumber* mid = @([m[@"id"] longLongValue]);
    NSDictionary<NSString*, NSNumber*>* counts = _reactions[mid];
    if (counts.count) {
        NSMutableString* line = [NSMutableString stringWithString:@"\n"];
        for (NSString* e in Emoji()) if (counts[e].longValue > 0) [line appendFormat:@"%@ %ld   ", e, counts[e].longValue];
        NSString* mine = _mine[mid];
        [s appendAttributedString:[[NSAttributedString alloc] initWithString:line attributes:@{
            NSForegroundColorAttributeName: mine ? Mint() : [UIColor colorWithWhite:1 alpha:0.75],
            NSFontAttributeName: [UIFont systemFontOfSize:13 weight:mine ? UIFontWeightBold : UIFontWeightRegular]}]];
    }
    cell.textLabel.attributedText = s;
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    cell.textLabel.numberOfLines = 0;
    return cell;
}

- (NSNumber*)imageIdOf:(NSDictionary*)m
{
    id v = m[@"image"];
    return ([v isKindOfClass:NSNumber.class] && [v longLongValue] > 0) ? v : nil;
}

- (void)loadImage:(NSNumber*)imageId
{
    if ([_imageLoading containsObject:imageId]) return;
    [_imageLoading addObject:imageId];
    NSURL* url = [NSURL URLWithString:[NSString stringWithFormat:@"%@/chat/img?id=%lld", _server, imageId.longLongValue]];
    __weak FFChatViewController* weakSelf = self;
    [[NSURLSession.sharedSession dataTaskWithURL:url completionHandler:^(NSData* data, NSURLResponse* resp, NSError* error) {
        UIImage* img = (data && !error && [(NSHTTPURLResponse*)resp statusCode] == 200) ? [UIImage imageWithData:data] : nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            FFChatViewController* s = weakSelf;
            if (!s || !img) return;   // left in _imageLoading on failure so it isn't fetched every redraw
            [s->_images setObject:img forKey:imageId];
            [s->_imageLoading removeObject:imageId];
            for (NSIndexPath* ip in s->_table.indexPathsForVisibleRows) {
                if (ip.row < (NSInteger)s->_messages.count && [[s imageIdOf:s->_messages[ip.row]] isEqual:imageId])
                    [s->_table reloadRowsAtIndexPaths:@[ip] withRowAnimation:UITableViewRowAnimationNone];
            }
        });
    }] resume];
}

- (void)tableView:(UITableView*)tableView didSelectRowAtIndexPath:(NSIndexPath*)indexPath
{
    [tableView deselectRowAtIndexPath:indexPath animated:NO];
    NSDictionary* m = _messages[indexPath.row];
    const BOOL hasFile = [m[@"file"] isKindOfClass:NSNumber.class] && [m[@"file"] longLongValue] > 0;
    if ([m[@"reply_to"] isKindOfClass:NSNumber.class] && [m[@"reply_to"] longLongValue] > 0) {
        // An answer leads to the message it answers. One with a photo or a file of its own
        // does so from its first two lines, the name and the ↩️ quote, and opens that below them.
        const CGFloat down = _touchAt.y - CGRectGetMinY([tableView rectForRowAtIndexPath:indexPath]);
        if ((!hasFile && ![self imageIdOf:m]) || down < 48) { [self showMessage:[m[@"reply_to"] longLongValue]]; return; }
    }
    if (hasFile) {
        [self openFile:m from:[tableView cellForRowAtIndexPath:indexPath]];
        return;
    }
    NSNumber* imageId = [self imageIdOf:m];
    UIImage* img = imageId ? [_images objectForKey:imageId] : nil;
    if (!img) return;
    FFChatPhotoViewController* vc = [FFChatPhotoViewController new];
    vc.image = img;
    vc.modalPresentationStyle = UIModalPresentationOverFullScreen;
    vc.modalTransitionStyle = UIModalTransitionStyleCrossDissolve;
    [self presentViewController:vc animated:YES completion:nil];
}

// ---- dev mode -------------------------------------------------------------------
- (void)titlePressed:(UILongPressGestureRecognizer*)g
{
    if (g.state != UIGestureRecognizerStateBegan || self.presentedViewController) return;
    NSUserDefaults* ud = NSUserDefaults.standardUserDefaults;
    if ([ud stringForKey:kAdminKey].length) {
        UIAlertController* a = [UIAlertController alertControllerWithTitle:@"โหมด dev" message:nil
                                                            preferredStyle:UIAlertControllerStyleAlert];
        [a addAction:[UIAlertAction actionWithTitle:@"🧹 ล้างแชททั้งหมด" style:UIAlertActionStyleDestructive handler:^(UIAlertAction* action) {
            UIAlertController* sure = [UIAlertController alertControllerWithTitle:@"ล้างแชททั้งหมด?"
                message:@"ข้อความทุกข้อความจะหายจากทุกเครื่อง" preferredStyle:UIAlertControllerStyleAlert];
            [sure addAction:[UIAlertAction actionWithTitle:@"ล้างเลย" style:UIAlertActionStyleDestructive handler:^(UIAlertAction* action) {
                [self admin:@{@"action": @"clear"} done:@"ล้างแชทแล้ว"];
            }]];
            [sure addAction:[UIAlertAction actionWithTitle:@"ยกเลิก" style:UIAlertActionStyleCancel handler:nil]];
            [self presentViewController:sure animated:YES completion:nil];
        }]];
        [a addAction:[UIAlertAction actionWithTitle:@"ยกเลิกแบนทุกคน" style:UIAlertActionStyleDefault handler:^(UIAlertAction* action) {
            [self admin:@{@"action": @"unban_all"} done:@"ยกเลิกแบนทุกคนแล้ว"];
        }]];
        [a addAction:[UIAlertAction actionWithTitle:@"ออกจากโหมด dev" style:UIAlertActionStyleDefault handler:^(UIAlertAction* action) {
            [ud removeObjectForKey:kAdminKey];
            self->_note.text = @"ออกจากโหมด dev แล้ว";
        }]];
        [a addAction:[UIAlertAction actionWithTitle:@"ปิด" style:UIAlertActionStyleCancel handler:nil]];
        [self presentViewController:a animated:YES completion:nil];
        return;
    }
    UIAlertController* a = [UIAlertController alertControllerWithTitle:@"โหมด dev" message:@"ใส่รหัส ADMIN_KEY"
                                                        preferredStyle:UIAlertControllerStyleAlert];
    [a addTextFieldWithConfigurationHandler:^(UITextField* f) { f.secureTextEntry = YES; }];
    [a addAction:[UIAlertAction actionWithTitle:@"ยกเลิก" style:UIAlertActionStyleCancel handler:nil]];
    __weak UIAlertController* weakAlert = a;
    [a addAction:[UIAlertAction actionWithTitle:@"เข้า" style:UIAlertActionStyleDefault handler:^(UIAlertAction* action) {
        NSString* key = weakAlert.textFields.firstObject.text ?: @"";
        [self admin:@{@"action": @"check", @"admin": key} done:nil];
    }]];
    [self presentViewController:a animated:YES completion:nil];
}

// Sends one dev action. "check" stores the key when the worker accepts it.
- (void)admin:(NSDictionary*)action done:(NSString*)doneText
{
    NSMutableDictionary* body = [action mutableCopy];
    if (!body[@"admin"]) body[@"admin"] = [NSUserDefaults.standardUserDefaults stringForKey:kAdminKey] ?: @"";
    NSMutableURLRequest* req = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:[_server stringByAppendingString:@"/chat/admin"]]];
    req.HTTPMethod = @"POST";
    req.timeoutInterval = 10;
    [req setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    req.HTTPBody = [NSJSONSerialization dataWithJSONObject:body options:0 error:nil];
    const BOOL check = [action[@"action"] isEqual:@"check"];
    __weak FFChatViewController* weakSelf = self;
    [[NSURLSession.sharedSession dataTaskWithRequest:req completionHandler:^(NSData* data, NSURLResponse* resp, NSError* error) {
        id obj = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        const BOOL ok = [obj isKindOfClass:NSDictionary.class] && [obj[@"ok"] boolValue];
        dispatch_async(dispatch_get_main_queue(), ^{
            FFChatViewController* s = weakSelf;
            if (!s) return;
            if (check) {
                if (ok) [NSUserDefaults.standardUserDefaults setObject:body[@"admin"] forKey:kAdminKey];
                s->_note.text = ok ? @"เข้าโหมด dev แล้ว · ข้อความใหม่ของคุณจะเป็นชื่อสีแดง"
                                   : (error ? @"เชื่อมต่อไม่ได้ ลองใหม่" : @"รหัสไม่ถูกต้อง");
                return;
            }
            if (!ok) { s->_note.text = error ? @"เชื่อมต่อไม่ได้ ลองใหม่" : @"ทำไม่สำเร็จ (รหัส dev อาจเปลี่ยน)"; return; }
            s->_note.text = doneText ?: @"เรียบร้อย";
            [s load];
        });
    }] resume];
}

- (void)adminHideTapped:(UIButton*)b
{
    NSDictionary* m = [self messageForTag:b.tag];
    [self closeMenu];
    if (m) [self admin:@{@"action": @"hide", @"id": m[@"id"] ?: @0} done:@"ลบข้อความแล้ว"];
}

- (void)adminBanTapped:(UIButton*)b
{
    NSDictionary* m = [self messageForTag:b.tag];
    [self closeMenu];
    if (!m) return;
    NSString* name = [m[@"name"] isKindOfClass:NSString.class] ? m[@"name"] : @"";
    UIAlertController* sure = [UIAlertController alertControllerWithTitle:[NSString stringWithFormat:@"แบน %@?", name]
        message:@"เครื่องนี้จะส่งข้อความไม่ได้อีก และข้อความทั้งหมดของเขาจะหายไป" preferredStyle:UIAlertControllerStyleAlert];
    [sure addAction:[UIAlertAction actionWithTitle:@"แบน" style:UIAlertActionStyleDestructive handler:^(UIAlertAction* action) {
        [self admin:@{@"action": @"ban", @"id": m[@"id"] ?: @0} done:[NSString stringWithFormat:@"แบน %@ แล้ว", name]];
    }]];
    [sure addAction:[UIAlertAction actionWithTitle:@"ยกเลิก" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:sure animated:YES completion:nil];
}

// ---- notifications ----------------------------------------------------------------
- (void)showBell
{
    symbol(_bell, banner_on() ? @"bell.fill" : @"bell.slash", Mint());
    symbol_size(_bell, 15);
}

- (void)bellTapped
{
    const bool on = !banner_on();
    [NSUserDefaults.standardUserDefaults setBool:!on forKey:@"chat_notify_off"];
    [self showBell];
    _note.text = on ? @"เปิดแจ้งเตือนข้อความใหม่ขณะเล่นแล้ว" : @"ปิดแจ้งเตือนข้อความใหม่ขณะเล่นแล้ว";
}

// ---- files ----------------------------------------------------------------------
- (void)attachTapped
{
    if ([NSUserDefaults.standardUserDefaults stringForKey:kNameKey].length < 2) { [self askName]; return; }
    UIDocumentPickerViewController* picker = [[UIDocumentPickerViewController alloc]
        initWithDocumentTypes:@[ @"public.item", @"public.data", @"public.content" ] inMode:UIDocumentPickerModeImport];
    picker.delegate = self;
    picker.allowsMultipleSelection = NO;
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)documentPicker:(UIDocumentPickerViewController*)controller didPickDocumentsAtURLs:(NSArray<NSURL*>*)urls
{
    NSURL* url = urls.firstObject;
    if (!url) return;
    const BOOL scoped = [url startAccessingSecurityScopedResource];
    NSNumber* size = nil;
    [url getResourceValue:&size forKey:NSURLFileSizeKey error:nil];
    NSData* data = (size && size.unsignedLongLongValue <= kMaxFile) ? [NSData dataWithContentsOfURL:url] : nil;
    if (scoped) [url stopAccessingSecurityScopedResource];
    if (!data || data.length > kMaxFile || data.length == 0) { _note.text = @"ไฟล์ต้องไม่เกิน 1 MB"; return; }
    NSString* name = [NSUserDefaults.standardUserDefaults stringForKey:kNameKey];
    NSString* text = [_field.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (text.length > 200) text = [text substringToIndex:200];
    _note.text = @"กำลังส่งไฟล์…";
    [self post:@{@"device": _device ?: @"", @"name": name ?: @"", @"text": text ?: @"",
                 @"file": [data base64EncodedStringWithOptions:0], @"file_name": url.lastPathComponent ?: @"file"}];
}

- (void)documentPickerWasCancelled:(UIDocumentPickerViewController*)controller {}

// Fetches a message's file into a temporary folder under its own name and offers the share sheet
// (Save to Files, AirDrop, open in another app).
- (void)openFile:(NSDictionary*)m from:(UIView*)source
{
    NSString* name = [m[@"file_name"] isKindOfClass:NSString.class] && [m[@"file_name"] length] ? m[@"file_name"] : @"file";
    name = [name stringByReplacingOccurrencesOfString:@"/" withString:@"_"];
    NSURL* url = [NSURL URLWithString:[NSString stringWithFormat:@"%@/chat/file?id=%lld", _server, [m[@"file"] longLongValue]]];
    _note.text = @"กำลังโหลดไฟล์…";
    __weak FFChatViewController* weakSelf = self;
    [[NSURLSession.sharedSession dataTaskWithURL:url completionHandler:^(NSData* data, NSURLResponse* resp, NSError* error) {
        NSURL* saved = nil;
        if (data && !error && [(NSHTTPURLResponse*)resp statusCode] == 200) {
            NSURL* dir = [NSFileManager.defaultManager.temporaryDirectory URLByAppendingPathComponent:NSUUID.UUID.UUIDString isDirectory:YES];
            [NSFileManager.defaultManager createDirectoryAtURL:dir withIntermediateDirectories:YES attributes:nil error:nil];
            saved = [dir URLByAppendingPathComponent:name];
            if (![data writeToURL:saved atomically:YES]) saved = nil;
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            FFChatViewController* s = weakSelf;
            if (!s) return;
            if (!saved) { s->_note.text = @"โหลดไฟล์ไม่สำเร็จ ลองใหม่อีกครั้ง"; return; }
            s->_note.text = @"สุภาพกันนะครับ · กดค้างที่ข้อความเพื่อรีแอ็ก แปล หรือแก้ไข";
            UIActivityViewController* share = [[UIActivityViewController alloc] initWithActivityItems:@[ saved ] applicationActivities:nil];
            share.popoverPresentationController.sourceView = source ?: s.view;
            share.popoverPresentationController.sourceRect = source ? source.bounds : CGRectMake(s.view.bounds.size.width / 2, s.view.bounds.size.height / 2, 1, 1);
            [s presentViewController:share animated:YES completion:nil];
        });
    }] resume];
}

// ---- long press: emoji bar, copy --------------------------------------------------
- (void)longPressed:(UILongPressGestureRecognizer*)g
{
    if (g.state != UIGestureRecognizerStateBegan || _menu) return;
    NSIndexPath* ip = [_table indexPathForRowAtPoint:[g locationInView:_table]];
    if (!ip || ip.row >= (NSInteger)_messages.count) return;
    NSDictionary* m = _messages[ip.row];
    UIImpactFeedbackGenerator* tick = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleMedium];
    [tick impactOccurred];

    UIButton* backdrop = [UIButton buttonWithType:UIButtonTypeCustom];
    backdrop.frame = self.view.bounds;
    backdrop.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    backdrop.backgroundColor = [UIColor colorWithWhite:0 alpha:0.25];
    [backdrop addTarget:self action:@selector(closeMenu) forControlEvents:UIControlEventTouchUpInside];

    // The emoji row, a pill like Facebook's.
    UIStackView* emojiRow = [UIStackView new];
    emojiRow.spacing = 4;
    NSString* mine = _mine[@([m[@"id"] longLongValue])];
    for (NSString* e in Emoji()) {
        UIButton* b = [UIButton buttonWithType:UIButtonTypeSystem];
        [b setTitle:e forState:UIControlStateNormal];
        b.titleLabel.font = [UIFont systemFontOfSize:30];
        b.layer.cornerRadius = 22;
        b.backgroundColor = [e isEqualToString:mine] ? [Mint() colorWithAlphaComponent:0.35] : UIColor.clearColor;
        [b.widthAnchor constraintEqualToConstant:46].active = YES;
        [b.heightAnchor constraintEqualToConstant:46].active = YES;
        b.tag = ip.row;
        [b addTarget:self action:@selector(emojiTapped:) forControlEvents:UIControlEventTouchUpInside];
        [emojiRow addArrangedSubview:b];
    }
    UIView* pill = [UIView new];
    pill.backgroundColor = Block();
    pill.layer.cornerRadius = 30;
    pill.layer.borderWidth = 1;
    pill.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.18].CGColor;
    emojiRow.translatesAutoresizingMaskIntoConstraints = NO;
    [pill addSubview:emojiRow];
    [NSLayoutConstraint activateConstraints:@[
        [emojiRow.leadingAnchor constraintEqualToAnchor:pill.leadingAnchor constant:8],
        [emojiRow.trailingAnchor constraintEqualToAnchor:pill.trailingAnchor constant:-8],
        [emojiRow.topAnchor constraintEqualToAnchor:pill.topAnchor constant:7],
        [emojiRow.bottomAnchor constraintEqualToAnchor:pill.bottomAnchor constant:-7],
    ]];

    // Copy, and save photo / open file where the message has one.
    NSMutableArray<UIButton*>* actions = [NSMutableArray array];
    [actions addObject:[self menuButton:@"↩️ ตอบกลับ" action:@selector(replyTapped:) row:ip.row]];
    NSString* text = [m[@"text"] isKindOfClass:NSString.class] ? m[@"text"] : @"";
    if (text.length) [actions addObject:[self menuButton:@"📋 คัดลอกข้อความ" action:@selector(copyTapped:) row:ip.row]];
    if (text.length) [actions addObject:[self menuButton:@"🌐 แปลภาษา" action:@selector(translateTapped:) row:ip.row]];
    if (text.length && [_own containsObject:@([m[@"id"] longLongValue])])
        [actions addObject:[self menuButton:@"✏️ แก้ไขข้อความ" action:@selector(editTapped:) row:ip.row]];
    if ([self imageIdOf:m] && [_images objectForKey:[self imageIdOf:m]])
        [actions addObject:[self menuButton:@"💾 บันทึกรูป" action:@selector(saveImageTapped:) row:ip.row]];
    if ([m[@"file"] isKindOfClass:NSNumber.class] && [m[@"file"] longLongValue] > 0)
        [actions addObject:[self menuButton:@"📎 เปิดไฟล์" action:@selector(openFileTapped:) row:ip.row]];
    if ([NSUserDefaults.standardUserDefaults stringForKey:kAdminKey].length) {
        UIButton* del = [self menuButton:@"🗑 ลบข้อความนี้" action:@selector(adminHideTapped:) row:ip.row];
        [del setTitleColor:DevRed() forState:UIControlStateNormal];
        [actions addObject:del];
        if (!([m[@"dev"] isKindOfClass:NSNumber.class] && [m[@"dev"] boolValue])) {
            UIButton* ban = [self menuButton:@"⛔ แบนคนนี้ + ลบข้อความทั้งหมดของเขา" action:@selector(adminBanTapped:) row:ip.row];
            [ban setTitleColor:DevRed() forState:UIControlStateNormal];
            [actions addObject:ban];
        }
    }
    // Two beside each other, so that the whole menu fits a phone on its side.
    NSMutableArray<UIView*>* lines = [NSMutableArray arrayWithObject:pill];
    for (NSUInteger i = 0; i < actions.count; i += 2) {
        UIStackView* line = [[UIStackView alloc] initWithArrangedSubviews:[actions subarrayWithRange:NSMakeRange(i, MIN((NSUInteger)2, actions.count - i))]];
        line.spacing = 8;
        [lines addObject:line];
    }
    UIStackView* menu = [[UIStackView alloc] initWithArrangedSubviews:lines];
    menu.axis = UILayoutConstraintAxisVertical;
    menu.alignment = UIStackViewAlignmentCenter;
    menu.spacing = 8;
    const CGSize size = [menu systemLayoutSizeFittingSize:UILayoutFittingCompressedSize];
    const CGRect cell = [_table convertRect:[_table rectForRowAtIndexPath:ip] toView:self.view];
    CGFloat y = CGRectGetMinY(cell) - size.height - 6;
    if (y < self.view.safeAreaInsets.top + 6) y = CGRectGetMaxY(cell) + 6;
    y = MAX(6, MIN(y, self.view.bounds.size.height - size.height - 10));
    menu.frame = CGRectMake((self.view.bounds.size.width - size.width) / 2, y, size.width, size.height);
    [backdrop addSubview:menu];
    menu.transform = CGAffineTransformMakeScale(0.6, 0.6);
    menu.alpha = 0;
    [self.view addSubview:backdrop];
    _menu = backdrop;
    [UIView animateWithDuration:0.22 delay:0 usingSpringWithDamping:0.7 initialSpringVelocity:0.5 options:0
                     animations:^{ menu.transform = CGAffineTransformIdentity; menu.alpha = 1; } completion:nil];
}

- (UIButton*)menuButton:(NSString*)title action:(SEL)action row:(NSInteger)row
{
    UIButton* b = [UIButton buttonWithType:UIButtonTypeSystem];
    [b setTitle:title forState:UIControlStateNormal];
    [b setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    b.titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    b.backgroundColor = Block();
    b.layer.cornerRadius = 18;
    b.contentEdgeInsets = UIEdgeInsetsMake(9, 18, 9, 18);
    b.tag = row;
    [b addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return b;
}

- (void)closeMenu
{
    UIView* menu = _menu;
    _menu = nil;
    [UIView animateWithDuration:0.15 animations:^{ menu.alpha = 0; } completion:^(BOOL finished) { [menu removeFromSuperview]; }];
}

- (NSDictionary*)messageForTag:(NSInteger)row
{
    return (row >= 0 && row < (NSInteger)_messages.count) ? _messages[row] : nil;
}

- (void)replyTapped:(UIButton*)b
{
    NSDictionary* m = [self messageForTag:b.tag];
    [self closeMenu];
    if (!m) return;
    [self cancelReply];
    _replyTo = m;
    NSString* name = [m[@"name"] isKindOfClass:NSString.class] ? m[@"name"] : @"";
    NSString* text = [m[@"text"] isKindOfClass:NSString.class] && [m[@"text"] length] ? m[@"text"] : @"📷/📎";
    [_replyBar setTitle:[NSString stringWithFormat:@"↩️ ตอบกลับ %@: %@", name, text] forState:UIControlStateNormal];
    _replyBar.hidden = NO;
    [_field becomeFirstResponder];
}

- (void)translateTapped:(UIButton*)b
{
    NSDictionary* m = [self messageForTag:b.tag];
    [self closeMenu];
    if (![m[@"text"] isKindOfClass:NSString.class] || ![m[@"text"] length]) return;
    [_field resignFirstResponder];
    const CGRect row = [_table convertRect:[_table rectForRowAtIndexPath:[NSIndexPath indexPathForRow:b.tag inSection:0]] toView:self.view];
    const CGRect at = CGRectIntersection(row, [_table convertRect:_table.bounds toView:self.view]);
    const CGRect r = CGRectIsEmpty(at) ? _card.frame : at;
    dm_chat_translate((__bridge void*)self, [m[@"text"] UTF8String], r.origin.x, r.origin.y, r.size.width, r.size.height);
}

- (void)editTapped:(UIButton*)b
{
    NSDictionary* m = [self messageForTag:b.tag];
    [self closeMenu];
    if (!m) return;
    [self cancelReply];
    _editing = m;
    _draft = _field.text;
    _field.text = m[@"text"];
    _photo.enabled = _attach.enabled = NO;   // only the words change
    [_send setTitle:@"บันทึก" forState:UIControlStateNormal];
    [_replyBar setTitle:[NSString stringWithFormat:@"✏️ แก้ไข: %@", m[@"text"]] forState:UIControlStateNormal];
    _replyBar.hidden = NO;
    [_field becomeFirstResponder];
}

// The bar shows whom the answer goes to: its ✕ end drops the answer, the rest shows that message.
- (void)replyBarTapped:(UIButton*)bar event:(UIEvent*)event
{
    UITouch* touch = [event touchesForView:bar].anyObject;
    if (_editing && touch && [touch locationInView:bar].x <= bar.bounds.size.width - 56) { [self showMessage:[_editing[@"id"] longLongValue]]; return; }
    if (!_replyTo || !touch || [touch locationInView:bar].x > bar.bounds.size.width - 56) { [self cancelReply]; return; }
    [self showMessage:[_replyTo[@"id"] longLongValue]];
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer*)g shouldReceiveTouch:(UITouch*)touch
{
    if ([g isKindOfClass:UIPanGestureRecognizer.class]) return [touch locationInView:_card].y < 46;   // the title bar
    _touchAt = [touch locationInView:_table];
    return YES;
}

// ---- to the message an answer is about ---------------------------------------------
- (void)showMessage:(long long)wanted
{
    if ([self scrollToMessage:wanted] || _jumping) return;
    // Older than what is loaded: everything from it on is fetched, a hundred at a time.
    _jumping = true;
    _note.text = @"กำลังหาข้อความนั้น…";
    [self fetchFrom:wanted after:wanted - 1 found:[NSMutableArray array] pages:0];
}

- (void)fetchFrom:(long long)wanted after:(long long)after found:(NSMutableArray<NSDictionary*>*)found pages:(int)pages
{
    enum { kMostPages = 20 };
    NSMutableURLRequest* req = [NSMutableURLRequest requestWithURL:
        [NSURL URLWithString:[NSString stringWithFormat:@"%@/chat?after=%lld", _server, after]]];
    req.timeoutInterval = 8;
    __weak FFChatViewController* weakSelf = self;
    [[NSURLSession.sharedSession dataTaskWithRequest:req completionHandler:^(NSData* data, NSURLResponse* response, NSError* error) {
        id obj = (data && !error) ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            FFChatViewController* s = weakSelf;
            if (!s) return;
            NSArray* list = [obj isKindOfClass:NSDictionary.class] ? obj[@"messages"] : nil;
            const long long first = s->_messages.count ? [s->_messages.firstObject[@"id"] longLongValue] : 0;
            if (![list isKindOfClass:NSArray.class] || !first) {
                s->_jumping = false;
                s->_note.text = @"เชื่อมต่อไม่ได้ ลองใหม่";
                return;
            }
            long long last = after;
            for (NSDictionary* m in list) {
                if (![m isKindOfClass:NSDictionary.class]) continue;
                last = [m[@"id"] longLongValue];
                if (last < first) [found addObject:m];
            }
            // A deleted one is not in the answer; there is nothing to go to then.
            const BOOL there = found.count && [found.firstObject[@"id"] longLongValue] == wanted;
            if (!there || (last < first && last > after && pages + 1 >= kMostPages)) {
                s->_jumping = false;
                s->_note.text = there ? @"ข้อความนั้นเก่าเกินไป" : @"ข้อความนั้นถูกลบไปแล้ว";
                return;
            }
            if (last < first && last > after) {
                [s fetchFrom:wanted after:last found:found pages:pages + 1];
                return;
            }
            s->_jumping = false;
            [s->_messages insertObjects:found atIndexes:[NSIndexSet indexSetWithIndexesInRange:NSMakeRange(0, found.count)]];
            s->_keep = MAX(s->_keep, s->_messages.count + 200);
            [s->_table reloadData];
            [s scrollToMessage:wanted];
            s->_note.text = @"สุภาพกันนะครับ · กดค้างที่ข้อความเพื่อรีแอ็ก แปล หรือแก้ไข";
        });
    }] resume];
}

- (NSInteger)rowOfMessage:(long long)wanted
{
    for (NSUInteger i = 0; i < _messages.count; i++)
        if ([_messages[i][@"id"] longLongValue] == wanted) return (NSInteger)i;
    return -1;
}

// Puts a loaded message in the middle of the list and lights it up for a moment.
- (BOOL)scrollToMessage:(long long)wanted
{
    const NSInteger row = [self rowOfMessage:wanted];
    if (row < 0) return NO;
    NSIndexPath* path = [NSIndexPath indexPathForRow:row inSection:0];
    _flash = wanted;
    // Rows measure themselves as they appear: the second jump lands exactly.
    for (int i = 0; i < 2; i++) {
        [_table scrollToRowAtIndexPath:path atScrollPosition:UITableViewScrollPositionMiddle animated:NO];
        [_table layoutIfNeeded];
    }
    [_table cellForRowAtIndexPath:path].backgroundColor = [Mint() colorWithAlphaComponent:0.22];
    __weak FFChatViewController* weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        FFChatViewController* s = weakSelf;
        if (!s || s->_flash != wanted) return;
        s->_flash = 0;
        const NSInteger now = [s rowOfMessage:wanted];
        UITableViewCell* cell = now < 0 ? nil : [s->_table cellForRowAtIndexPath:[NSIndexPath indexPathForRow:now inSection:0]];
        [UIView animateWithDuration:0.4 animations:^{ cell.backgroundColor = UIColor.clearColor; }];
    });
    return YES;
}

- (void)cancelReply
{
    _replyTo = nil;
    _replyBar.hidden = YES;
    if (!_editing) return;
    _editing = nil;
    _field.text = _draft ?: @"";
    _draft = nil;
    _photo.enabled = _attach.enabled = YES;
    [_send setTitle:@"ส่ง" forState:UIControlStateNormal];
}

- (void)copyTapped:(UIButton*)b
{
    NSDictionary* m = [self messageForTag:b.tag];
    if ([m[@"text"] isKindOfClass:NSString.class]) UIPasteboard.generalPasteboard.string = m[@"text"];
    [self closeMenu];
    _note.text = @"คัดลอกข้อความแล้ว";
}

- (void)saveImageTapped:(UIButton*)b
{
    NSDictionary* m = [self messageForTag:b.tag];
    UIImage* img = m ? [_images objectForKey:[self imageIdOf:m] ?: @0] : nil;
    [self closeMenu];
    if (!img) return;
    UIActivityViewController* share = [[UIActivityViewController alloc] initWithActivityItems:@[ img ] applicationActivities:nil];
    share.popoverPresentationController.sourceView = self.view;
    share.popoverPresentationController.sourceRect = CGRectMake(self.view.bounds.size.width / 2, self.view.bounds.size.height / 2, 1, 1);
    [self presentViewController:share animated:YES completion:nil];
}

- (void)openFileTapped:(UIButton*)b
{
    NSDictionary* m = [self messageForTag:b.tag];
    [self closeMenu];
    if (m) [self openFile:m from:nil];
}

- (void)emojiTapped:(UIButton*)b
{
    NSDictionary* m = [self messageForTag:b.tag];
    NSString* emoji = [b titleForState:UIControlStateNormal];
    [self closeMenu];
    if (!m || !emoji.length || _device.length == 0) return;
    // Shown at once; the next poll brings everyone's counts.
    NSNumber* mid = @([m[@"id"] longLongValue]);
    NSMutableDictionary* mine = [_mine mutableCopy] ?: [NSMutableDictionary dictionary];
    NSMutableDictionary* all = [_reactions mutableCopy] ?: [NSMutableDictionary dictionary];
    NSMutableDictionary<NSString*, NSNumber*>* counts = [all[mid] mutableCopy] ?: [NSMutableDictionary dictionary];
    NSString* had = mine[mid];
    if (had) counts[had] = @(MAX(0L, counts[had].longValue - 1));
    if ([had isEqualToString:emoji]) [mine removeObjectForKey:mid];
    else { mine[mid] = emoji; counts[emoji] = @(counts[emoji].longValue + 1); }
    all[mid] = counts;
    _mine = mine;
    _reactions = all;
    [_table reloadRowsAtIndexPaths:@[[NSIndexPath indexPathForRow:b.tag inSection:0]] withRowAnimation:UITableViewRowAnimationNone];
    NSMutableURLRequest* req = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:[_server stringByAppendingString:@"/chat/react"]]];
    req.HTTPMethod = @"POST";
    req.timeoutInterval = 8;
    [req setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    req.HTTPBody = [NSJSONSerialization dataWithJSONObject:@{@"device": _device, @"id": mid, @"emoji": emoji} options:0 error:nil];
    [[NSURLSession.sharedSession dataTaskWithRequest:req completionHandler:^(NSData* d, NSURLResponse* r, NSError* e) {}] resume];
}

- (void)dealloc
{
    [NSNotificationCenter.defaultCenter removeObserver:self];
}
@end

// ---- outside the page: who is online, unread messages, the button over the game ----
/// Lies over the game, where the player left it. Its place is kept as parts of the screen.
@interface FFChatBubble : UIButton
@end
@implementation FFChatBubble { UILabel *_badge; BOOL _dragging; }
- (instancetype)initWithFrame:(CGRect)f {
    if (!(self = [super initWithFrame:f])) return nil;
    symbol(self, @"message.fill", Mint()); symbol_size(self, 15);
    self.backgroundColor = [UIColor colorWithWhite:0 alpha:0.45]; self.alpha = 0.8; self.accessibilityLabel = @"แชท";
    _badge = [UILabel new]; _badge.backgroundColor = UIColor.systemRedColor; _badge.textColor = UIColor.whiteColor; _badge.textAlignment = NSTextAlignmentCenter;
    _badge.font = [UIFont systemFontOfSize:11 weight:UIFontWeightBold]; _badge.layer.cornerRadius = 9; _badge.clipsToBounds = YES; _badge.hidden = YES;
    [self addSubview:_badge];
    [self addTarget:self action:@selector(open) forControlEvents:UIControlEventTouchUpInside];
    [self addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(dragged:)]];
    return self;
}
- (void)open { dm_chat_show(1); }
- (void)unread:(NSInteger)n {
    _badge.hidden = n <= 0; _badge.text = n > 99 ? @"99+" : [NSString stringWithFormat:@"%ld", (long)n];
    CGFloat w = MAX(18, ceil([_badge sizeThatFits:CGSizeMake(60, 18)].width) + 9); _badge.frame = CGRectMake(self.bounds.size.width - w + 5, -5, w, 18);
}
- (CGPoint)inside:(CGPoint)c {
    UIView *v = self.superview; CGRect s = UIEdgeInsetsInsetRect(v.bounds, v.window.safeAreaInsets); CGFloat r = self.bounds.size.width / 2 + 4;
    return CGPointMake(MAX(CGRectGetMinX(s) + r, MIN(CGRectGetMaxX(s) - r, c.x)), MAX(r, MIN(v.bounds.size.height - r, c.y)));
}
/// Without a place of its own: the left edge between L and the stick, where no button is.
- (void)place {
    CGSize b = self.superview.bounds.size; if (_dragging || b.width <= 0) return;
    CGFloat d = 38 * MIN(b.height / 430, 1.3); self.bounds = CGRectMake(0, 0, d, d); self.layer.cornerRadius = d / 2;
    NSArray *at = [NSUserDefaults.standardUserDefaults arrayForKey:@"chat_bubble"];
    self.center = [self inside:at.count == 2 ? CGPointMake([at[0] doubleValue] * b.width, [at[1] doubleValue] * b.height) : CGPointMake(0, b.height * 0.47)];
}
- (void)dragged:(UIPanGestureRecognizer *)pan {
    UIView *v = self.superview; CGPoint t = [pan translationInView:v]; [pan setTranslation:CGPointZero inView:v];
    _dragging = pan.state == UIGestureRecognizerStateBegan || pan.state == UIGestureRecognizerStateChanged;
    self.center = [self inside:CGPointMake(self.center.x + t.x, self.center.y + t.y)];
    if (!_dragging && v.bounds.size.width > 0) [NSUserDefaults.standardUserDefaults setObject:@[@(self.center.x / v.bounds.size.width), @(self.center.y / v.bounds.size.height)] forKey:@"chat_bubble"];
}
@end

static FFChatBubble *g_bubble;
static UILabel *g_banner;
static BOOL g_asking;
static __weak FFChatViewController *g_page;

static void say_unread(NSInteger n) {
    [g_bubble unread:n];
    [NSNotificationCenter.defaultCenter postNotificationName:@"FFChatUnread" object:@(n)];
}

/// A line at the top of the game for a message that just came. It takes no touches.
static void show_banner(NSDictionary *m, NSUInteger count) {
    UIView *over = g_bubble.window; if (!over) return;
    if (!g_banner) {
        g_banner = [UILabel new]; g_banner.backgroundColor = Card(0.92); g_banner.textColor = UIColor.whiteColor; g_banner.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
        g_banner.layer.cornerRadius = 15; g_banner.clipsToBounds = YES; g_banner.lineBreakMode = NSLineBreakByTruncatingTail; g_banner.userInteractionEnabled = NO;
    }
    NSString *name = [m[@"name"] isKindOfClass:NSString.class] ? m[@"name"] : @"", *text = [m[@"text"] isKindOfClass:NSString.class] ? m[@"text"] : @"";
    if (!text.length) text = [m[@"image"] isKindOfClass:NSNumber.class] ? @"📷 ส่งรูป" : @"📎 ส่งไฟล์";
    g_banner.text = [NSString stringWithFormat:@"   💬 %@: %@%@   ", name, text, count > 1 ? [NSString stringWithFormat:@"  (+%lu)", (unsigned long)(count - 1)] : @""];
    CGRect b = over.bounds; CGFloat most = MIN(b.size.width * 0.6, 460), w = MIN(most, ceil([g_banner sizeThatFits:CGSizeMake(most, 30)].width));
    [g_banner.layer removeAllAnimations]; g_banner.alpha = 0;
    g_banner.frame = CGRectMake((b.size.width - w) / 2, over.safeAreaInsets.top + 6, w, 30); [over addSubview:g_banner];
    [UIView animateWithDuration:0.25 animations:^{ g_banner.alpha = 1; } completion:^(BOOL finished) {
        if (finished) [UIView animateWithDuration:0.4 delay:4.5 options:0 animations:^{ g_banner.alpha = 0; } completion:^(BOOL done) { if (done) [g_banner removeFromSuperview]; }];
    }];
}

/// Messages newer than the last one read in the page. The player's own do not count, and the first look on a phone only sets where to count from.
static void check_unread(void) {
    BOOL game = g_bubble.window != nil;
    if (g_asking || g_page || UIApplication.sharedApplication.applicationState != UIApplicationStateActive || (game && g_bubble.hidden)) return;
    NSUserDefaults *ud = NSUserDefaults.standardUserDefaults; long long seen = (long long)[ud doubleForKey:kSeen];
    NSMutableURLRequest *r = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:[NSString stringWithFormat:@"%@/chat?after=%lld", chat_server(), seen]]
                                                     cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:8];
    g_asking = YES;
    [[NSURLSession.sharedSession dataTaskWithRequest:r completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        id o = data && !error ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            g_asking = NO;
            NSArray *list = [o isKindOfClass:NSDictionary.class] ? o[@"messages"] : nil;
            if (g_page || ![list isKindOfClass:NSArray.class]) return;
            static long long told;   // the last message a banner spoke of
            long long newest = seen, before = MAX(told, seen); NSInteger unread = 0; NSUInteger fresh = 0; NSDictionary *last = nil; NSString *me = [ud stringForKey:kNameKey];
            for (NSDictionary *m in list) {
                if (![m isKindOfClass:NSDictionary.class]) continue;
                long long n = [m[@"id"] longLongValue]; newest = MAX(newest, n);
                if (me.length && [m[@"name"] isEqual:me]) continue;
                unread++; last = m; if (n > before) fresh++;
            }
            told = MAX(told, newest);
            if (!seen) { [ud setDouble:(double)newest forKey:kSeen]; return; }
            if (!unread && newest > seen) [ud setDouble:(double)newest forKey:kSeen];
            say_unread(unread);
            if (game && fresh && last && banner_on()) show_banner(last, fresh);
        });
    }] resume];
}

static void ping(void) {
    if (UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return;
    NSMutableURLRequest *r = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:[chat_server() stringByAppendingString:@"/ping"]]];
    r.HTTPMethod = @"POST"; r.timeoutInterval = 8; [r setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    r.HTTPBody = [NSJSONSerialization dataWithJSONObject:@{@"id": chat_device()} options:0 error:nil];
    [[NSURLSession.sharedSession dataTaskWithRequest:r completionHandler:^(NSData *d, NSURLResponse *response, NSError *e) {}] resume];
}

/// From the launcher on, until the app ends: unread messages every 20 s, and a sign of life every minute for the count of who is online.
void dm_chat_start(void) {
    static NSTimer *look, *live; if (look) return;
    look = [NSTimer timerWithTimeInterval:20 repeats:YES block:^(NSTimer *t) { check_unread(); }];
    live = [NSTimer timerWithTimeInterval:60 repeats:YES block:^(NSTimer *t) { ping(); }];
    for (NSTimer *t in @[look, live]) { t.tolerance = 3; [NSRunLoop.mainRunLoop addTimer:t forMode:NSRunLoopCommonModes]; }
    ping(); check_unread();
}

/// Opens the page over what is on screen. playing: beside the running game.
void dm_chat_show(int playing) {
    UIWindow *window = nil;
    for (UIScene *s in UIApplication.sharedApplication.connectedScenes)
        if ([s isKindOfClass:UIWindowScene.class]) for (UIWindow *w in ((UIWindowScene *)s).windows) if (w.isKeyWindow) window = w;
    UIViewController *top = window.rootViewController; if (!top || g_page) return;
    while (top.presentedViewController && !top.presentedViewController.isBeingDismissed) top = top.presentedViewController;
    FFChatViewController *page = [[FFChatViewController alloc] initWithServer:chat_server() device:chat_device()];
    page.overGame = playing != 0; page.modalTransitionStyle = UIModalTransitionStyleCrossDissolve; page.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    g_page = page; say_unread(0);
    [top presentViewController:page animated:YES completion:nil];
}

/// The button for over the game, for the view that holds the gear (Launcher.swift), which calls dm_chat_place when its size changes.
void *dm_chat_bubble(void) { if (!g_bubble) g_bubble = [FFChatBubble buttonWithType:UIButtonTypeCustom]; return (__bridge void *)g_bubble; }
void dm_chat_place(void) { [g_bubble place]; }
