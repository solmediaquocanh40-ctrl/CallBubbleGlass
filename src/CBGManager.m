// CallBubble Glass 1.3.9 — CBGManager.
// Co che: CXCallObserver (CallKit) nghe moi cuoc goi; nguon + kha nang doc bang cach do
// TUCall o runtime (co du phong + ghi log day du) vi CallKit cong khai khong cho 2 thong tin nay.
#import "CBGManager.h"
#import "CBGCommon.h"
#import "CBGViews.h"
#import "CBGData.h"
#import <CallKit/CallKit.h>
#import <Contacts/Contacts.h>
#import <UserNotifications/UserNotifications.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import <dlfcn.h>

static void CBGPrefsChangedCallback(CFNotificationCenterRef center, void *observer, CFStringRef name, const void *object, CFDictionaryRef userInfo);

typedef NS_ENUM(NSInteger, CBGMode) { CBGModeNone, CBGModeIncoming, CBGModeActive };
typedef NS_ENUM(NSInteger, CBGLvl) {
    CBGLvlHidden = 0, CBGLvlEdge = 1, CBGLvlMinimized = 2, CBGLvlSlim = 3, CBGLvlExpanded = 4, CBGLvlKeypad = 5
};

@interface CBGManager () <CXCallObserverDelegate, CBGBubbleDelegate, UIGestureRecognizerDelegate>
@property (nonatomic, strong) CXCallObserver *observer;
@property (nonatomic, strong) CXCallController *callController;
@property (nonatomic, strong) CBGWindow *window;
@property (nonatomic, strong) UIViewController *hostVC;
@property (nonatomic, strong) CBGIncomingView *incomingView;
@property (nonatomic, strong) CBGIncomingMiniView *miniView;
@property (nonatomic, strong) CBGExpandedView *expandedView;
@property (nonatomic, strong) CBGKeypadView *keypadView;
@property (nonatomic, strong) CBGSlimView *slimView;
@property (nonatomic, strong) CBGMinimizedView *minimizedView;
@property (nonatomic, strong) CBGHeadView *headView;
@property (nonatomic, strong) CBGEdgeHeadView *edgeHeadView;
@property (nonatomic, strong) CBGEdgeTabView *edgeTabView;
@property (nonatomic, strong) CBGFanView *fanView;
@property (nonatomic, strong) CBGLauncherView *launcherView;
@property (nonatomic, strong) CBGPanelView *panelView;
@property (nonatomic, strong) UIView *scrimView; // 1.3.9: lop toan man hinh duoi bang — cham ngoai bang la thu gon
@property (nonatomic, strong) CBGAppCallView *appCallView;
@property (nonatomic, strong) UIView *statusZoneView;
@property (nonatomic, strong) UIView *dismissZoneView;
@property (nonatomic, strong) UILabel *dismissLabel;
@property (nonatomic, assign) BOOL dismissHot;
@property (nonatomic, strong) NSMutableString *dialNumber;
@property (nonatomic, assign) BOOL dialerOpen;
@property (nonatomic, strong) NSDate *panelDataStamp;
@property (nonatomic, strong) NSMutableDictionary<NSNumber *, NSNumber *> *panelLoadedTabs;
@property (nonatomic, assign) BOOL appPanelOpen;
@property (nonatomic, copy) NSString *chatBundleID;
@property (nonatomic, strong) NSDictionary *chatInfo;
@property (nonatomic, assign) BOOL partnerMode;
@property (nonatomic, copy) NSString *partnerID;
@property (nonatomic, copy) NSString *partnerName;
@property (nonatomic, strong) UIPanGestureRecognizer *pan;
@property (nonatomic, assign) CBGMode mode;
@property (nonatomic, assign) CBGLvl level;
@property (nonatomic, strong) CBGDisplayState *display;
@property (nonatomic, copy) NSString *primaryUUID;
@property (nonatomic, copy) NSString *secondUUID;
@property (nonatomic, copy) NSString *sourceBundleID;
@property (nonatomic, copy) NSString *gatedLoggedUUID;
@property (nonatomic, copy) NSString *currentHandle;
@property (nonatomic, strong) NSDate *connectedDate;
@property (nonatomic, assign) BOOL mutedLocal;
@property (nonatomic, assign) BOOL speakerLocal;
@property (nonatomic, assign) BOOL lastHold;
@property (nonatomic, strong) NSTimer *uiTimer;
@property (nonatomic, strong) NSTimer *idleTimer;
@property (nonatomic, strong) NSTimer *fadeTimer;
@property (nonatomic, assign) BOOL proximityHidden;
@property (nonatomic, assign) BOOL started;
@property (nonatomic, strong) NSMutableSet *loggedProbeUUIDs;
@property (nonatomic, strong) NSMutableDictionary *contactCache;
@end

@implementation CBGManager

+ (instancetype)shared {
    static CBGManager *m;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ m = [[CBGManager alloc] init]; });
    return m;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _display = [[CBGDisplayState alloc] init];
        _loggedProbeUUIDs = [NSMutableSet set];
        _contactCache = [NSMutableDictionary dictionary];
        _dialNumber = [NSMutableString string];
    }
    return self;
}

#pragma mark - Khoi dong

static NSTimeInterval gCBGLastMainPing = 0;
static NSString *gCBGLastAction = @"(chua co)";
static BOOL gCBGWedgeReported = NO;

- (void)start {
    if (self.started) return;
    self.started = YES;
    CBGPrefsInvalidateCache();
    // Canh gac main thread: timer tren main cap nhat moc ping; 1 timer nen kiem tra —
    // main dung >20s thi ghi log kem hanh dong cuoi (phuc vu chan doan watchdog nhu vu 18:29)
    gCBGLastMainPing = [NSDate date].timeIntervalSince1970;
    [NSTimer scheduledTimerWithTimeInterval:5.0 repeats:YES block:^(NSTimer *t) {
        gCBGLastMainPing = [NSDate date].timeIntervalSince1970;
        if (gCBGWedgeReported) { gCBGWedgeReported = NO; CBGLog(@"[CANH GAC] main thread da phan hoi lai"); }
    }];
    static dispatch_once_t hbOnce;
    dispatch_once(&hbOnce, ^{
        dispatch_source_t src = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_global_queue(QOS_CLASS_UTILITY, 0));
        dispatch_source_set_timer(src, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(5.0 * NSEC_PER_SEC)), (uint64_t)(5.0 * NSEC_PER_SEC), (uint64_t)(1.0 * NSEC_PER_SEC));
        dispatch_source_set_event_handler(src, ^{
            NSTimeInterval gap = [NSDate date].timeIntervalSince1970 - gCBGLastMainPing;
            if (gap > 20.0 && !gCBGWedgeReported) {
                gCBGWedgeReported = YES;
                CBGLog(@"[CANH GAC] MAIN THREAD KHONG PHAN HOI da %.0fs — hanh dong cuoi cua manager: %@", gap, gCBGLastAction);
            }
        });
        dispatch_resume(src);
    });
    CBGLogSessionHeader();
    CBGLog(@"Khoi dong: trong suot=%ld, kieu thu nho=%ld, tu thu the=%@, o mo rong=%@, cach mo=%ld",
           (long)CBGPrefTransparency(), (long)CBGPrefMinimizeStyle(),
           CBGPrefAutoCollapse() ? @"BAT" : @"TAT", CBGPrefIntegrationSlot() ? @"BAT" : @"TAT",
           (long)CBGPrefOpenMethod());
    CBGLog(@"Backdrop: blur + bao hoa (duong du phong v1.2) — khuc xa displacement CHUA kich hoat o v1, cho kiem chung tren may");

    self.observer = [[CXCallObserver alloc] init];
    [self.observer setDelegate:self queue:dispatch_get_main_queue()];
    self.callController = [[CXCallController alloc] initWithQueue:dispatch_get_main_queue()];

    UIScreen *screen = [UIScreen mainScreen];
    self.window = [[CBGWindow alloc] initWithFrame:screen.bounds];
    // iOS 16 SpringBoard chay theo scene: cua so khong gan scene co the khong duoc ket xuat
    // (ban 1.3.0: log bao da hien nhung man hinh khong thay gi). Gan scene dang active.
    UIWindowScene *activeScene = nil;
    for (UIScene *s in [UIApplication sharedApplication].connectedScenes) {
        if (![s isKindOfClass:[UIWindowScene class]]) continue;
        if (s.activationState == UISceneActivationStateForegroundActive) { activeScene = (UIWindowScene *)s; break; }
        if (!activeScene) activeScene = (UIWindowScene *)s;
    }
    if (activeScene) self.window.windowScene = activeScene;
    self.window.windowLevel = 5000; // tren app + tren man hinh goi goc (1.3.0 de 1200 — nghi bi nam duoi be mat he thong)
    self.window.backgroundColor = [UIColor clearColor];
    self.hostVC = [[UIViewController alloc] init];
    self.hostVC.view.backgroundColor = [UIColor clearColor];
    self.window.rootViewController = self.hostVC;
    self.window.hidden = NO;
    CBGLog(@"Cua so noi: frame=%@, scene=%@, level=%.0f", NSStringFromCGRect(self.window.frame),
           activeScene ? NSStringFromClass([activeScene class]) : @"(KHONG TIM THAY — cua so co the khong ket xuat)",
           (double)self.window.windowLevel);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        CBGLog(@"Kiem tra cua so sau 1.5s: hidden=%@, host bounds=%@, nut khoi dong frame=%@",
               self.window.hidden ? @"CO" : @"KHONG", NSStringFromCGRect(self.hostVC.view.bounds),
               NSStringFromCGRect(self.launcherView.frame));
    });

    [self buildViews];
    self.pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(onPan:)];
    self.pan.delegate = self;

    [UIDevice currentDevice].proximityMonitoringEnabled = YES;
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onProximity:)
                                                 name:UIDeviceProximityStateDidChangeNotification object:nil];
    CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), (__bridge void *)self,
                                    CBGPrefsChangedCallback, (__bridge CFStringRef)CBGPrefsChangedNotification,
                                    NULL, CFNotificationSuspensionBehaviorDeliverImmediately);

    self.uiTimer = [NSTimer scheduledTimerWithTimeInterval:0.5 target:self selector:@selector(onTick) userInfo:nil repeats:YES];
    [self refreshCalls];
    CBGLog(@"Da san sang (CXCallObserver dang nghe)");
    [self writeUIState];
    // Nhịp ghi lai trang thai UI moi 2s (agent InCallService chi an man hinh mac dinh khi co nay con tuoi)
    [NSTimer scheduledTimerWithTimeInterval:2.0 repeats:YES block:^(NSTimer *t) { [self writeUIState]; }];
    [self dumpUSSDClassesOnce];
}

// Trang thai UI cho agent InCallService doc: dang co cuoc goi hay khong + moc thoi gian
- (void)writeUIState {
    NSDictionary *d = @{@"callActive": @(self.mode != CBGModeNone),
                        @"ts": @([[NSDate date] timeIntervalSince1970])};
    [d writeToFile:CBGUIStateFilePath() atomically:YES];
}

// Do tim class USSD trong SpringBoard 1 lan/phien (vong do cho tinh nang tat bang den USSD —
// ten class phai lay tu ban iOS that cua may, khong doan)
- (void)dumpUSSDClassesOnce {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        unsigned int count = 0;
        Class *classes = objc_copyClassList(&count);
        NSMutableArray<NSString *> *hits = [NSMutableArray array];
        for (unsigned int i = 0; i < count; i++) {
            NSString *n = NSStringFromClass(classes[i]);
            NSString *low = n.lowercaseString;
            if ([low containsString:@"ussd"] || ([low containsString:@"telephony"] && [low containsString:@"alert"])) {
                [hits addObject:n];
            }
        }
        if (classes) free(classes);
        [hits sortUsingSelector:@selector(localizedCaseInsensitiveCompare:)];
        CBGLog(@"[USSD-DUMP] tim thay %lu class lien quan USSD/alert dien thoai trong SpringBoard:", (unsigned long)hits.count);
        for (NSString *n in hits) CBGLog(@"[USSD-DUMP] class: %@", n);
        if (!hits.count) CBGLog(@"[USSD-DUMP] khong co class nao chua 'ussd' — bang den USSD co the nam o tien trinh khac (se do tiep o vong sau)");
    });
}

static void CBGPrefsChangedCallback(CFNotificationCenterRef center, void *observer, CFStringRef name, const void *object, CFDictionaryRef userInfo) {
    CBGManager *m = (__bridge CBGManager *)observer;
    dispatch_async(dispatch_get_main_queue(), ^{ [m reloadPrefs]; });
}

- (void)buildViews {
    UIView *host = self.hostVC.view;
    // Lop cham-ngoai (1.3.9): tao truoc tien de nam duoi moi view trang thai; chi hien khi
    // bang goi/panel app dang mo — cham ra ngoai bang la thu gon ve icon (yeu cau cua anh).
    self.scrimView = [[UIView alloc] initWithFrame:host.bounds];
    self.scrimView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.scrimView.backgroundColor = [UIColor clearColor];
    self.scrimView.hidden = YES;
    [self.scrimView addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(onScrimTap)]];
    [host addSubview:self.scrimView];
    self.incomingView = [[CBGIncomingView alloc] initWithFrame:CGRectMake(0, 0, 358, 176)];
    self.miniView = [[CBGIncomingMiniView alloc] initWithFrame:CGRectMake(0, 0, 358, 64)];
    self.expandedView = [[CBGExpandedView alloc] initWithFrame:CGRectMake(0, 0, 342, 520)];
    self.keypadView = [[CBGKeypadView alloc] initWithFrame:CGRectMake(0, 0, 342, 612)];
    self.slimView = [[CBGSlimView alloc] initWithFrame:CGRectMake(0, 0, 358, 88)];
    self.minimizedView = [[CBGMinimizedView alloc] initWithFrame:CGRectMake(0, 0, 220, 64)];
    self.headView = [[CBGHeadView alloc] initWithFrame:CGRectMake(0, 0, 64, 64)];
    self.edgeHeadView = [[CBGEdgeHeadView alloc] initWithFrame:CGRectMake(0, 0, 48, 48)];
    self.edgeTabView = [[CBGEdgeTabView alloc] initWithFrame:CGRectMake(0, 0, 24, 72)];
    self.fanView = [[CBGFanView alloc] initWithFrame:CGRectZero];
    self.launcherView = [[CBGLauncherView alloc] initWithFrame:CGRectMake(0, 0, 64, 64)]; // 1.3.9: ve 64x64 nhu 1.2.2
    self.panelView = [[CBGPanelView alloc] initWithFrame:CGRectMake(0, 0, 342, 664)];
    self.appCallView = [[CBGAppCallView alloc] initWithFrame:CGRectMake(0, 0, 342, 520)];
    NSArray *views = @[self.incomingView, self.miniView, self.expandedView, self.keypadView, self.slimView,
                       self.minimizedView, self.headView, self.edgeHeadView, self.edgeTabView,
                       self.launcherView, self.panelView, self.appCallView];
    for (CBGStateView *v in views) {
        v.delegate = self;
        v.hidden = YES;
        [host addSubview:v];
    }
    self.fanView.delegate = self;
    self.expandedView.showIntegrationSlot = CBGPrefIntegrationSlot();
    // Vung cham mo bang goi o goc trai thanh trang thai (trong suot, chi bat cham)
    self.statusZoneView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 150, 47)];
    self.statusZoneView.backgroundColor = [UIColor clearColor];
    self.statusZoneView.hidden = YES;
    [self.statusZoneView addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(onStatusZoneTap)]];
    [host addSubview:self.statusZoneView];
    // Dau X o day man hinh (duoi thanh dock): hien khi keo nut khoi dong — tha vao la an nut
    self.dismissZoneView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 64, 64)];
    self.dismissZoneView.backgroundColor = [UIColor colorWithWhite:0.08 alpha:0.62];
    self.dismissZoneView.layer.cornerRadius = 32;
    self.dismissZoneView.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.35].CGColor;
    self.dismissZoneView.layer.borderWidth = 1;
    UIImageView *xGlyph = [[UIImageView alloc] initWithImage:CBGGlyph(@"xmark", 22, [UIColor whiteColor])];
    xGlyph.contentMode = UIViewContentModeCenter;
    xGlyph.frame = self.dismissZoneView.bounds;
    xGlyph.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.dismissZoneView addSubview:xGlyph];
    self.dismissZoneView.hidden = YES;
    self.dismissZoneView.alpha = 0;
    [host addSubview:self.dismissZoneView];
    self.dismissLabel = [[UILabel alloc] init];
    self.dismissLabel.text = @"  Thả để ẩn nút  ";
    self.dismissLabel.font = [UIFont systemFontOfSize:12.5 weight:UIFontWeightSemibold];
    self.dismissLabel.textColor = [UIColor whiteColor];
    self.dismissLabel.backgroundColor = [UIColor colorWithWhite:0.08 alpha:0.55];
    self.dismissLabel.layer.cornerRadius = 11;
    self.dismissLabel.clipsToBounds = YES;
    self.dismissLabel.textAlignment = NSTextAlignmentCenter;
    self.dismissLabel.hidden = YES;
    self.dismissLabel.alpha = 0;
    [host addSubview:self.dismissLabel];
    [self applyTransparencyToViews];
}

- (void)applyTransparencyToViews {
    NSInteger t = CBGPrefTransparency();
    for (CBGStateView *v in @[self.incomingView, self.miniView, self.expandedView, self.keypadView, self.slimView, self.minimizedView, self.panelView, self.appCallView]) {
        [v applyTransparency:t];
    }
}

- (void)reloadPrefs {
    CBGPrefsInvalidateCache();
    gCBGLastAction = @"nap lai prefs";
    CBGLogD(@"Prefs thay doi -> nap lai (trong suot=%ld, kieu thu nho=%ld, bat=%@)",
            (long)CBGPrefTransparency(), (long)CBGPrefMinimizeStyle(), CBGPrefEnabled() ? @"CO" : @"KHONG");
    [self applyTransparencyToViews];
    self.expandedView.showIntegrationSlot = CBGPrefIntegrationSlot();
    if (!CBGPrefEnabled()) {
        [self hideAllViews];
        self.launcherView.hidden = YES;
        self.mode = CBGModeNone;
        return;
    }
    [self refreshCalls];
    [self updateLauncherVisibility];
}

#pragma mark - Do nguon + kha nang qua TUCall (runtime probe, co log)

static id CBGSafeKVC(id obj, NSString *key) {
    if (!obj || !key) return nil;
    @try {
        return [obj valueForKey:key];
    } @catch (NSException *e) {
        return nil;
    }
}

// Tra ve dict: providerID, displayName, supportsDTMF/Holding/Grouping (NSNumber hoac nil neu khong do duoc)
- (NSDictionary *)probeTUCallForUUID:(NSUUID *)uuid {
    NSMutableDictionary *out = [NSMutableDictionary dictionary];
    Class tuCls = NSClassFromString(@"TUCallCenter");
    if (!tuCls) return out;
    id center = nil;
    @try {
        center = ((id (*)(id, SEL))objc_msgSend)((id)tuCls, @selector(sharedInstance));
    } @catch (NSException *e) { return out; }
    NSArray *tuCalls = [self tuCurrentCalls:center];
    if (!tuCalls) return out;
    NSString *uuidStr = uuid.UUIDString;
    for (id tuCall in tuCalls) {
        NSString *cand = nil;
        for (NSString *k in @[@"uniqueProxyIdentifier", @"UUID", @"uuid", @"callUUID"]) {
            id v = CBGSafeKVC(tuCall, k);
            if ([v isKindOfClass:[NSUUID class]]) cand = [(NSUUID *)v UUIDString];
            else if ([v isKindOfClass:[NSString class]]) cand = v;
            if (cand) break;
        }
        if (!cand) continue;
        if ([cand caseInsensitiveCompare:uuidStr] != NSOrderedSame) continue;
        id provider = CBGSafeKVC(tuCall, @"provider");
        id pidRaw = CBGSafeKVC(provider, @"identifier") ?: CBGSafeKVC(provider, @"bundleIdentifier") ?: CBGSafeKVC(tuCall, @"providerIdentifier");
        if ([pidRaw isKindOfClass:[NSString class]]) out[@"providerID"] = pidRaw;
        id dnRaw = CBGSafeKVC(tuCall, @"displayName") ?: CBGSafeKVC(tuCall, @"callerNameFromNetwork");
        if ([dnRaw isKindOfClass:[NSString class]]) out[@"displayName"] = dnRaw;
        for (NSString *k in @[@"supportsDTMF", @"supportsHolding", @"supportsGrouping", @"isVideo"]) {
            id v = CBGSafeKVC(tuCall, k);
            if ([v isKindOfClass:[NSNumber class]]) out[k] = v;
        }
        id dest = CBGSafeKVC(tuCall, @"destinationID");
        if (dest) out[@"destinationID"] = [dest description];
        break;
    }
    return out;
}

- (NSString *)displayNameForProviderID:(NSString *)pid isVoIP:(BOOL *)isVoIP {
    static NSDictionary *known;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        known = @{@"com.facebook.Messenger": @"Messenger",
                  @"vn.com.vng.zingalo": @"Zalo",
                  @"net.whatsapp.WhatsApp": @"WhatsApp",
                  @"ph.telegra.Telegraph": @"Telegram",
                  @"com.skype.skype": @"Skype",
                  @"jp.naver.line": @"LINE"};
    });
    if (!pid.length) { *isVoIP = NO; return @"Điện thoại"; }
    NSString *lower = pid.lowercaseString;
    if ([lower containsString:@"telephony"] || [lower containsString:@"telephonyutilities"] || [lower isEqualToString:@"com.apple.facetime"]) {
        *isVoIP = NO;
        return @"Điện thoại";
    }
    *isVoIP = YES;
    NSString *name = known[pid];
    if (name) return name;
    NSString *last = pid.pathExtension; // phan cuoi sau dau cham cuoi
    if (last.length) return [last capitalizedString];
    return @"Ứng dụng gọi";
}

#pragma mark - Trang thai cuoc goi

- (void)callObserver:(CXCallObserver *)callObserver callChanged:(CXCall *)call {
    gCBGLastAction = @"CallKit: cuoc goi thay doi";
    CBGLogD(@"CallKit: cuoc goi thay doi (uuid=%@, di=%@, ket noi=%@, giu=%@, ket thuc=%@)",
            call.UUID.UUIDString, call.isOutgoing ? @"CO" : @"KHONG",
            call.hasConnected ? @"CO" : @"CHUA", call.isOnHold ? @"CO" : @"KHONG", call.hasEnded ? @"ROI" : @"CHUA");
    [self refreshCalls];
}

- (CXCall *)callWithUUID:(NSUUID *)uuid {
    for (CXCall *c in self.observer.calls) {
        if ([c.UUID isEqual:uuid]) return c;
    }
    return nil;
}

// Danh sach chon app (1.3.8): nguon cuoc goi dang bi TAT trong Cai dat thi bong bong
// khong tiep quan — de nguyen man hinh goi goc cua nguon do, log 1 lan moi cuoc goi.
- (BOOL)gateCurrentCallIfDisabled {
    NSString *src = self.sourceBundleID;
    if (!src.length || CBGAppEnabled(src)) return NO;
    if (![self.gatedLoggedUUID isEqualToString:self.primaryUUID]) {
        self.gatedLoggedUUID = [self.primaryUUID copy];
        CBGLog(@"[APP] Bo qua cuoc goi tu %@ — ung dung nay dang TAT trong Cai dat > Ung dung ap dung", src);
    }
    [self hideAllViews];
    self.mode = CBGModeNone;
    self.primaryUUID = nil;
    return YES;
}

- (void)refreshCalls {
    if (!CBGPrefEnabled()) return;
    NSArray<CXCall *> *calls = self.observer.calls;
    CXCall *ringing = nil, *active = nil;
    for (CXCall *c in calls) {
        if (c.hasEnded) continue;
        if (!c.isOutgoing && !c.hasConnected && !c.isOnHold) {
            if (!ringing) ringing = c;
        } else {
            if (!active) active = c;
            else if (!ringing && c != active) ringing = c; // cuoc thu 2 dang do chuong khi 1 cuoc dang noi
        }
    }
    // Co cuoc goi -> tat nut khoi dong + ban phim quay so + panel app ngay
    if (active || ringing) {
        self.launcherView.hidden = YES;
        self.panelView.hidden = YES;
        self.dialerOpen = NO;
        self.appCallView.hidden = YES;
        self.appPanelOpen = NO;
    }
    // Cuoc goi di chua ket noi cung hien bong bong dang goi
    if (!active && !ringing) {
        [self hideAllViews];
        if (self.mode != CBGModeNone) CBGLog(@"Khong con cuoc goi nao -> an bong bong cuoc goi");
        self.mode = CBGModeNone;
        self.primaryUUID = nil;
        self.secondUUID = nil;
        self.connectedDate = nil;
        [self updateLauncherVisibility];
        return;
    }
    if (active) {
        BOOL isNew = ![self.primaryUUID isEqualToString:active.UUID.UUIDString];
        self.primaryUUID = active.UUID.UUIDString;
        [self configureDisplayForCall:active isNew:isNew];
        if ([self gateCurrentCallIfDisabled]) return;
        if (active.hasConnected && !self.connectedDate) self.connectedDate = [NSDate date];
        if (active.isOnHold != self.lastHold) {
            self.lastHold = active.isOnHold;
            CBGLog(@"Trang thai giu may: %@", active.isOnHold ? @"DANG GIU" : @"DANG NOI");
        }
        if (isNew || self.mode != CBGModeActive) {
            self.mode = CBGModeActive;
            [self showLevel:CBGLvlExpanded animated:YES];
        } else {
            [self updateVisibleViews];
        }
        if (ringing) {
            self.secondUUID = ringing.UUID.UUIDString;
            [self.miniView updateSecondCallName:[self quickNameForCall:ringing] source:self.display.sourceName];
            if (self.miniView.hidden) [self showMiniBar];
        } else {
            self.secondUUID = nil;
            self.miniView.hidden = YES;
        }
    } else if (ringing) {
        BOOL isNew = ![self.primaryUUID isEqualToString:ringing.UUID.UUIDString];
        BOOL wasShowing = (self.mode == CBGModeIncoming && !self.incomingView.hidden);
        self.primaryUUID = ringing.UUID.UUIDString;
        [self configureDisplayForCall:ringing isNew:isNew];
        if ([self gateCurrentCallIfDisabled]) return;
        self.mode = CBGModeIncoming;
        if (!wasShowing) [self showIncoming];
        else [self.incomingView updateWithState:self.display];
    }
}

// CXCall cua CXCallObserver KHONG co remoteHandle/isVideo trong header cong khai
// (Apple chi cho ben nghe xem UUID + trang thai) — so/video phai do qua TUCall hoac KVC runtime.
- (NSString *)quickNameForCall:(CXCall *)call {
    NSDictionary *p = [self probeTUCallForUUID:call.UUID];
    if ([p[@"displayName"] length]) return p[@"displayName"];
    if ([p[@"destinationID"] length]) return p[@"destinationID"];
    id rh = CBGSafeKVC(call, @"remoteHandle");
    id v = CBGSafeKVC(rh, @"value");
    if ([v isKindOfClass:[NSString class]] && [(NSString *)v length]) return v;
    return @"Không tên";
}

- (void)configureDisplayForCall:(CXCall *)call isNew:(BOOL)isNew {
    NSDictionary *probe = [self probeTUCallForUUID:call.UUID];
    // So nguoi goi: uu tien destinationID cua TUCall, du phong KVC remoteHandle tren CXCall (runtime co the co)
    NSString *handle = probe[@"destinationID"] ?: @"";
    if (!handle.length) {
        id rh = CBGSafeKVC(call, @"remoteHandle");
        id v = CBGSafeKVC(rh, @"value");
        if ([v isKindOfClass:[NSString class]]) handle = v;
    }
    self.currentHandle = handle;
    // Co video: do qua TUCall, du phong KVC isVideo/video tren CXCall
    BOOL isVideo = NO;
    if ([probe[@"isVideo"] isKindOfClass:[NSNumber class]]) isVideo = [probe[@"isVideo"] boolValue];
    if (!isVideo) {
        id kv = CBGSafeKVC(call, @"isVideo") ?: CBGSafeKVC(call, @"video");
        if ([kv isKindOfClass:[NSNumber class]]) isVideo = [kv boolValue];
    }
    BOOL isVoIP = NO;
    NSString *sourceName = [self displayNameForProviderID:probe[@"providerID"] isVoIP:&isVoIP];
    self.sourceBundleID = probe[@"providerID"];
    if (isNew && ![self.loggedProbeUUIDs containsObject:call.UUID.UUIDString]) {
        [self.loggedProbeUUIDs addObject:call.UUID.UUIDString];
        [self dumpTUInterfaceOnce];
        [self reprobeCallLater:call.UUID];
        CBGLog(@"Cuoc goi moi: nguon='%@' (provider=%@), handle=%@, video=%@",
               sourceName, probe[@"providerID"] ?: @"(khong do duoc)", CBGMaskedHandle(handle), isVideo ? @"CO" : @"KHONG");
        CBGLog(@"Kha nang do duoc: DTMF=%@, GiuMay=%@, GopNhom=%@",
               probe[@"supportsDTMF"] ?: @"?", probe[@"supportsHolding"] ?: @"?", probe[@"supportsGrouping"] ?: @"?");
    }
    CBGDisplayState *d = self.display;
    d.sourceName = sourceName;
    d.hasSourceApp = isVoIP;
    d.isVideoCall = isVideo;
    // Kha nang: uu tien gia tri do duoc; khong co thi theo loai nguon
    d.canDTMF = probe[@"supportsDTMF"] ? [probe[@"supportsDTMF"] boolValue] : !isVoIP;
    d.canHold = probe[@"supportsHolding"] ? [probe[@"supportsHolding"] boolValue] : YES;
    d.canAdd = probe[@"supportsGrouping"] ? [probe[@"supportsGrouping"] boolValue] : !isVoIP;
    if (isNew) {
        CBGLog(@"Nut se an/hien: BanPhim=%@, GiuMay=%@, Them=%@ (theo kha nang tren)",
               d.canDTMF ? @"HIEN" : @"AN", d.canHold ? @"HIEN" : @"AN", d.canAdd ? @"HIEN" : @"AN");
        self.mutedLocal = NO;
        self.speakerLocal = NO;
    }
    d.muted = self.mutedLocal;
    d.speakerOn = self.speakerLocal;
    d.onHold = call.isOnHold;
    // Ten: uu tien ten CallKit/TUCall do duoc, roi Danh ba, cuoi cung la so
    NSString *name = probe[@"displayName"];
    NSDictionary *cached = self.contactCache[handle];
    if (cached) {
        if (!name.length) name = cached[@"name"];
        d.avatar = cached[@"avatar"];
    } else if (handle.length && !isVoIP) {
        [self lookupContactForHandle:handle];
    }
    d.name = name.length ? name : (handle.length ? handle : @"Không tên");
    NSString *first = d.name.length ? [d.name substringToIndex:1] : @"?";
    d.initials = first.uppercaseString;
    if (call.hasConnected) {
        d.timerText = [self timerString];
    } else {
        d.timerText = call.isOutgoing ? @"Đang gọi đi…" : @"Đang kết nối…";
    }
}

- (void)lookupContactForHandle:(NSString *)handle {
    CNContactStore *store = [[CNContactStore alloc] init];
    [store requestAccessForEntityType:CNEntityTypeContacts completionHandler:^(BOOL granted, NSError *error) {
        if (!granted) {
            CBGLog(@"Danh ba: khong co quyen truy cap (%@)", error.localizedDescription ?: @"bi tu choi");
            return;
        }
        CNPhoneNumber *pn = [CNPhoneNumber phoneNumberWithStringValue:handle];
        NSPredicate *pred = [CNContact predicateForContactsMatchingPhoneNumber:pn];
        NSArray *keys = @[CNContactGivenNameKey, CNContactFamilyNameKey, CNContactImageDataKey, CNContactThumbnailImageDataKey];
        NSError *err = nil;
        NSArray<CNContact *> *found = [store unifiedContactsMatchingPredicate:pred keysToFetch:keys error:&err];
        if (found.count) {
            CNContact *c = found.firstObject;
            NSString *nm = [[@[c.givenName ?: @"", c.familyName ?: @""] componentsJoinedByString:@" "] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
            NSData *imgData = c.imageData ?: c.thumbnailImageData;
            UIImage *img = imgData ? [UIImage imageWithData:imgData] : nil;
            NSMutableDictionary *entry = [NSMutableDictionary dictionary];
            if (nm.length) entry[@"name"] = nm;
            if (img) entry[@"avatar"] = img;
            CBGLogD(@"Danh ba: tim thay '%@' cho %@", nm, CBGMaskedHandle(handle));
            dispatch_async(dispatch_get_main_queue(), ^{
                self.contactCache[handle] = entry;
                [self refreshCalls];
            });
        } else {
            CBGLogD(@"Danh ba: khong co lien he cho %@ -> dung chu cai dau", CBGMaskedHandle(handle));
            dispatch_async(dispatch_get_main_queue(), ^{
                self.contactCache[handle] = @{};
            });
        }
    }];
}

- (NSString *)timerString {
    if (!self.connectedDate) return @"00:00";
    NSInteger secs = (NSInteger)[[NSDate date] timeIntervalSinceDate:self.connectedDate];
    if (secs < 0) secs = 0;
    if (secs >= 3600) return [NSString stringWithFormat:@"%ld:%02ld:%02ld", (long)(secs / 3600), (long)((secs / 60) % 60), (long)(secs % 60)];
    return [NSString stringWithFormat:@"%02ld:%02ld", (long)(secs / 60), (long)(secs % 60)];
}

- (void)onTick {
    if (self.mode == CBGModeActive) {
        if (self.connectedDate) self.display.timerText = [self timerString];
        [self updateVisibleViews];
        // Poll nhe: bat thay doi giu may/ket thuc ma callChanged bo sot
        CXCall *c = self.primaryUUID ? [self callWithUUID:[[NSUUID alloc] initWithUUIDString:self.primaryUUID]] : nil;
        if (!c || c.hasEnded || c.isOnHold != self.lastHold) [self refreshCalls];
    }
}

- (void)onProximity:(NSNotification *)note {
    BOOL near = [UIDevice currentDevice].proximityState;
    self.proximityHidden = near;
    // Chi an cua so khi DANG co cuoc goi (ap tai luc nghe) — ngoai cuoc goi thi giu cua so,
    // tranh 1 su kien tiem can bat ky lam nut khoi dong bien mat khoi moi app
    BOOL hide = near && self.mode != CBGModeNone;
    self.window.hidden = hide;
    CBGLogD(@"Tiem can: %@ -> %@ bong bong", near ? @"AP TAI" : @"XA TAI", hide ? @"AN" : @"HIEN");
}

#pragma mark - Hien / an cac muc

- (CBGStateView *)viewForLevel:(CBGLvl)level {
    switch (level) {
        case CBGLvlEdge: return CBGPrefMinimizeStyle() == 2 ? (CBGStateView *)self.edgeTabView : (CBGStateView *)self.edgeHeadView;
        case CBGLvlMinimized: return CBGPrefMinimizeStyle() == 1 ? (CBGStateView *)self.headView : (CBGStateView *)self.minimizedView;
        case CBGLvlSlim: return self.slimView;
        case CBGLvlExpanded: return self.expandedView;
        case CBGLvlKeypad: return self.keypadView;
        default: return nil;
    }
}

- (NSString *)stateKeyForLevel:(CBGLvl)level {
    switch (level) {
        case CBGLvlEdge: return @"edge";
        case CBGLvlMinimized: return @"minimized";
        case CBGLvlSlim: return @"slim";
        case CBGLvlExpanded: return @"expanded";
        case CBGLvlKeypad: return @"expanded";
        default: return @"expanded";
    }
}

- (void)hideAllViews {
    for (UIView *v in @[self.incomingView, self.miniView, self.expandedView, self.keypadView, self.slimView,
                        self.minimizedView, self.headView, self.edgeHeadView, self.edgeTabView, self.panelView, self.appCallView]) {
        v.hidden = YES;
    }
    self.statusZoneView.hidden = YES;
    self.scrimView.hidden = YES;
    self.dialerOpen = NO;
    self.appPanelOpen = NO;
    [self.fanView dismissFan];
    self.level = CBGLvlHidden;
}

- (void)positionView:(UIView *)view forLevel:(CBGLvl)level {
    CGRect bounds = self.hostVC.view.bounds;
    double fx, fy;
    if (CBGLoadPosition([self stateKeyForLevel:level], &fx, &fy)) {
        view.center = CGPointMake(fx * bounds.size.width, fy * bounds.size.height);
    } else {
        switch (level) {
            case CBGLvlEdge: {
                BOOL left = NO;
                view.center = CGPointMake(left ? view.bounds.size.width / 2.0 : bounds.size.width - view.bounds.size.width / 2.0,
                                          bounds.size.height * 0.45);
                break;
            }
            case CBGLvlMinimized:
                view.center = CGPointMake(bounds.size.width - view.bounds.size.width / 2.0 - 8, bounds.size.height * 0.45);
                break;
            case CBGLvlSlim:
                view.center = CGPointMake(bounds.size.width / 2.0, 47 + 8 + view.bounds.size.height / 2.0);
                break;
            default: // expanded / keypad: giua man hinh, hoi tren tam
                view.center = CGPointMake(bounds.size.width / 2.0, bounds.size.height * 0.46);
                break;
        }
    }
    [self clampViewToSafeArea:view];
}

- (void)clampViewToSafeArea:(UIView *)view {
    CGRect b = self.hostVC.view.bounds;
    CGFloat halfW = view.bounds.size.width / 2.0;
    CGFloat halfH = view.bounds.size.height / 2.0;
    CGPoint c = view.center;
    c.x = MIN(MAX(c.x, halfW - 24), b.size.width - halfW + 24); // cho phep dau/tab lo vao mep 24pt (nac 1)
    if (view.bounds.size.width > 100) c.x = MIN(MAX(c.x, halfW + 4), b.size.width - halfW - 4);
    c.y = MIN(MAX(c.y, 47 + halfH + 2), b.size.height - 34 - halfH - 2);
    view.center = c;
}

- (void)showLevel:(CBGLvl)level animated:(BOOL)animated {
    if (self.mode != CBGModeActive) return;
    CBGStateView *target = [self viewForLevel:level];
    if (!target) return;
    CBGLvl old = self.level;
    CBGStateView *oldView = (old != level) ? [self viewForLevel:old] : nil;
    if (oldView.hidden) oldView = nil;
    for (UIView *v in @[self.expandedView, self.keypadView, self.slimView, self.minimizedView,
                        self.headView, self.edgeHeadView, self.edgeTabView]) {
        if (v != target && v != oldView) v.hidden = YES;
    }
    self.incomingView.hidden = YES;
    target.hidden = NO;
    [target updateWithState:self.display];
    [self attachPanTo:target];
    if (target.superview != self.hostVC.view) [self.hostVC.view addSubview:target];
    [self.hostVC.view bringSubviewToFront:target];
    if (!self.miniView.hidden) [self.hostVC.view bringSubviewToFront:self.miniView];
    [self positionView:target forLevel:level];
    self.level = level;
    if (old != level) CBGLogD(@"Bong bong: nac %ld -> %ld", (long)old, (long)level);
    if (animated) {
        // Crossfade 2 chieu: nac cu mo dan + thu nhe trong luc nac moi no ra — chuyen dong lien mach,
        // khong con canh cat dut (nac cu bien mat tuc thi) nhu cac ban truoc
        // 1.3.9: bo blur-motion (anh bao nen bi CHOP 1 cai khi mo bang) — giu crossfade + blur tinh mac dinh
        target.transform = CGAffineTransformMakeScale(0.94, 0.94);
        target.alpha = 0.0;
        [UIView animateWithDuration:0.30 delay:0 usingSpringWithDamping:0.9 initialSpringVelocity:0
                            options:UIViewAnimationOptionCurveEaseOut
                         animations:^{
                             target.transform = CGAffineTransformIdentity;
                             target.alpha = 1.0;
                             if (oldView) { oldView.alpha = 0.0; oldView.transform = CGAffineTransformMakeScale(0.96, 0.96); }
                         } completion:^(BOOL f) {
                             if (oldView) {
                                 oldView.hidden = YES;
                                 oldView.alpha = 1.0;
                                 oldView.transform = CGAffineTransformIdentity;
                             }
                         }];
    } else if (oldView) {
        oldView.hidden = YES;
    }
    [self restartIdleTimersForLevel:level];
}

- (void)showIncoming {
    [self hideAllViews];
    self.incomingView.hidden = NO;
    [self.incomingView updateWithState:self.display];
    [self attachPanTo:self.incomingView];
    CGRect b = self.hostVC.view.bounds;
    double fx, fy;
    if (CBGLoadPosition(@"incoming", &fx, &fy)) {
        self.incomingView.center = CGPointMake(fx * b.size.width, fy * b.size.height);
    } else {
        self.incomingView.center = CGPointMake(b.size.width / 2.0, 47 + 12 + 88);
    }
    [self clampViewToSafeArea:self.incomingView];
    CBGLog(@"Cuoc goi den: hien bong bong goi den (%@)", self.display.name);
}

- (void)showMiniBar {
    self.miniView.hidden = NO;
    CGRect b = self.hostVC.view.bounds;
    self.miniView.center = CGPointMake(b.size.width / 2.0, 47 + 8 + 32);
    [self.hostVC.view bringSubviewToFront:self.miniView];
    CBGLogD(@"Cuoc goi thu 2: hien thanh mini phia tren");
}

- (void)updateVisibleViews {
    if (!self.incomingView.hidden) [self.incomingView updateWithState:self.display];
    CBGStateView *cur = [self viewForLevel:self.level];
    if (cur && !cur.hidden) [cur updateWithState:self.display];
}

- (void)attachPanTo:(UIView *)view {
    [self.pan.view removeGestureRecognizer:self.pan];
    [view addGestureRecognizer:self.pan];
    // Cham cua view phai cho keo that bai truoc (phan biet cham mo voi keo)
    for (UIGestureRecognizer *g in view.gestureRecognizers) {
        if (g != self.pan && [g isKindOfClass:[UITapGestureRecognizer class]]) {
            [g requireGestureRecognizerToFail:self.pan];
        }
    }
}

#pragma mark - Keo tha + hít mep + tu thu

- (CGPoint)dismissZoneCenter {
    CGRect b = self.hostVC.view.bounds;
    return CGPointMake(b.size.width / 2.0, b.size.height - 52);
}

- (void)showDismissZone:(BOOL)show {
    if (show) {
        CGPoint c = [self dismissZoneCenter];
        self.dismissZoneView.center = c;
        self.dismissLabel.frame = CGRectMake(c.x - 60, c.y - 78, 120, 22);
        self.dismissZoneView.hidden = NO;
        self.dismissLabel.hidden = NO;
        self.dismissZoneView.transform = CGAffineTransformMakeScale(0.6, 0.6);
        [self.hostVC.view bringSubviewToFront:self.dismissZoneView];
        [self.hostVC.view bringSubviewToFront:self.dismissLabel];
        [UIView animateWithDuration:0.25 delay:0 usingSpringWithDamping:0.75 initialSpringVelocity:0
                            options:UIViewAnimationOptionCurveEaseOut
                         animations:^{ self.dismissZoneView.alpha = 1; self.dismissLabel.alpha = 1;
                                        self.dismissZoneView.transform = CGAffineTransformIdentity; } completion:nil];
    } else {
        [UIView animateWithDuration:0.18 animations:^{ self.dismissZoneView.alpha = 0; self.dismissLabel.alpha = 0; }
                         completion:^(BOOL f) { self.dismissZoneView.hidden = YES; self.dismissLabel.hidden = YES; }];
        self.dismissHot = NO;
        self.dismissZoneView.backgroundColor = [UIColor colorWithWhite:0.08 alpha:0.62];
    }
}

- (void)dismissLauncherToZone {
    CBGSetPrefBool(CBGKeyLauncherHidden, YES);
    CBGLog(@"Nut khoi dong: anh da tha vao dau X -> AN nut (hien lai: tat/bat cong tac nut khoi dong trong Cai dat, hoac dung cham goc trai status bar de mo tam)");
    CGPoint c = [self dismissZoneCenter];
    [UIView animateWithDuration:0.22 animations:^{
        self.launcherView.center = c;
        self.launcherView.transform = CGAffineTransformMakeScale(0.1, 0.1);
        self.launcherView.alpha = 0;
    } completion:^(BOOL f) {
        self.launcherView.hidden = YES;
        self.launcherView.transform = CGAffineTransformIdentity;
        self.launcherView.alpha = 1;
        [self showDismissZone:NO];
        [self updateLauncherVisibility];
    }];
}

- (void)onPan:(UIPanGestureRecognizer *)pan {
    UIView *view = pan.view;
    if (!view) return;
    [self noteInteraction];
    static CGPoint startCenter;
    BOOL isLauncher = (view == self.launcherView);
    if (pan.state == UIGestureRecognizerStateBegan) {
        startCenter = view.center;
        view.alpha = 1.0;
        if (isLauncher) [self showDismissZone:YES];
    }
    CGPoint t = [pan translationInView:self.hostVC.view];
    if (pan.state == UIGestureRecognizerStateChanged) {
        view.center = CGPointMake(startCenter.x + t.x, startCenter.y + t.y);
        [self clampViewToSafeArea:view];
        if (isLauncher) {
            CGFloat d = hypot(view.center.x - [self dismissZoneCenter].x, view.center.y - [self dismissZoneCenter].y);
            BOOL hot = d < 72;
            if (hot != self.dismissHot) {
                self.dismissHot = hot;
                [UIView animateWithDuration:0.15 animations:^{
                    self.dismissZoneView.backgroundColor = hot ? [UIColor colorWithRed:1.0 green:0.27 blue:0.23 alpha:0.9]
                                                                 : [UIColor colorWithWhite:0.08 alpha:0.62];
                    self.dismissZoneView.transform = hot ? CGAffineTransformMakeScale(1.18, 1.18) : CGAffineTransformIdentity;
                }];
            }
        }
    } else if (pan.state == UIGestureRecognizerStateEnded || pan.state == UIGestureRecognizerStateCancelled) {
        if (isLauncher) {
            BOOL drop = (pan.state == UIGestureRecognizerStateEnded) && self.dismissHot;
            if (drop) { [self dismissLauncherToZone]; return; }
            [self showDismissZone:NO];
        }
        CGRect b = self.hostVC.view.bounds;
        // Vuot vao mep khi dang o nac nho (thu nho/thanh gon) -> sut ve nac 1 (nut mep)
        BOOL nearEdge = view.center.x < 44 || view.center.x > b.size.width - 44;
        if (nearEdge && (self.level == CBGLvlMinimized || self.level == CBGLvlSlim) && self.mode == CBGModeActive) {
            [self showLevel:CBGLvlEdge animated:YES];
            CBGStateView *edge = [self viewForLevel:CBGLvlEdge];
            edge.center = CGPointMake(view.center.x < b.size.width / 2.0 ? edge.bounds.size.width / 2.0 - 6 : b.size.width - edge.bounds.size.width / 2.0 + 6, view.center.y);
            [self savePositionOfView:edge forLevel:CBGLvlEdge];
            CBGLogD(@"Keo vao mep -> ve nut mep (nac 1)");
            return;
        }
        // Hit mep trai/phai cho cac nac nho
        if (self.level == CBGLvlMinimized || self.level == CBGLvlEdge) {
            BOOL left = view.center.x < b.size.width / 2.0;
            [UIView animateWithDuration:0.28 animations:^{
                view.center = CGPointMake(left ? view.bounds.size.width / 2.0 - (self.level == CBGLvlEdge ? 6 : -8) : b.size.width - view.bounds.size.width / 2.0 + (self.level == CBGLvlEdge ? 6 : -8), view.center.y);
            }];
        }
        if (view == self.launcherView) {
            [self savePositionOfView:view forKey:@"launcher"];
        } else if (view == self.panelView) {
            [self savePositionOfView:view forKey:@"dialer"];
        } else if (self.mode == CBGModeIncoming) {
            [self savePositionOfView:view forKey:@"incoming"];
        } else {
            [self savePositionOfView:view forLevel:self.level];
        }
        [self restartIdleTimersForLevel:self.level];
    }
}

- (void)savePositionOfView:(UIView *)view forLevel:(CBGLvl)level {
    [self savePositionOfView:view forKey:[self stateKeyForLevel:level]];
}
- (void)savePositionOfView:(UIView *)view forKey:(NSString *)key {
    CGRect b = self.hostVC.view.bounds;
    if (b.size.width <= 0 || b.size.height <= 0) return;
    CBGSavePosition(key, view.center.x / b.size.width, view.center.y / b.size.height);
}

- (void)noteInteraction {
    if (self.level == CBGLvlExpanded || self.level == CBGLvlKeypad) [self restartIdleTimersForLevel:self.level];
    CBGStateView *cur = [self viewForLevel:self.level];
    if (cur) cur.alpha = 1.0;
}

- (void)restartIdleTimersForLevel:(CBGLvl)level {
    [self.idleTimer invalidate];
    [self.fadeTimer invalidate];
    if ((level == CBGLvlExpanded) && CBGPrefAutoCollapse() && self.mode == CBGModeActive) {
        self.idleTimer = [NSTimer scheduledTimerWithTimeInterval:4.0 target:self selector:@selector(onIdleCollapse) userInfo:nil repeats:NO];
    }
    if (level == CBGLvlMinimized || level == CBGLvlEdge) {
        self.fadeTimer = [NSTimer scheduledTimerWithTimeInterval:3.0 target:self selector:@selector(onIdleFade) userInfo:nil repeats:NO];
    }
}

- (void)onIdleCollapse {
    if (self.level == CBGLvlExpanded && self.mode == CBGModeActive) {
        CBGLogD(@"The lon de yen 4s -> tu roi xuong thanh gon");
        [self showLevel:CBGLvlSlim animated:YES];
    }
}
- (void)onIdleFade {
    CBGStateView *cur = [self viewForLevel:self.level];
    if (cur && (self.level == CBGLvlMinimized || self.level == CBGLvlEdge)) {
        [UIView animateWithDuration:0.4 animations:^{ cur.alpha = 0.6; }];
    }
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)g shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)other {
    return NO;
}

#pragma mark - Gui hanh dong CallKit

- (void)sendAction:(CXAction *)action label:(NSString *)label {
    if (!action) return;
    CXTransaction *tx = [[CXTransaction alloc] initWithAction:action];
    [self.callController requestTransaction:tx completion:^(NSError *error) {
        if (error) CBGLog(@"Hanh dong %@ -> LOI: %@", label, error.localizedDescription);
        else CBGLogD(@"Hanh dong %@ -> da gui OK", label);
    }];
}

- (NSUUID *)primaryCallUUID {
    return self.primaryUUID ? [[NSUUID alloc] initWithUUIDString:self.primaryUUID] : nil;
}

#pragma mark - Dong co TUCallCenter (duong chinh cho hanh dong cuoc goi)
// Log 1.3.0 tren may anh: MOI giao dich CXCallController deu bi loi requesttransaction 1
// (SpringBoard khong phai chu cuoc goi nen CallKit tu choi). TUCallCenter la lop ma giao dien
// goi mac dinh cua SpringBoard tu dung — chuyen hanh dong sang day, CallKit chi con la du phong.

- (id)tuCallCenter {
    Class tuCls = NSClassFromString(@"TUCallCenter");
    if (!tuCls) return nil;
    @try { return ((id (*)(id, SEL))objc_msgSend)((id)tuCls, @selector(sharedInstance)); }
    @catch (NSException *e) { return nil; }
}

// 1.3.9: danh sach cuoc goi TU doc bang khoa DUNG. Ban <=1.3.8 doc khoa "calls" — khoa nay
// khong ton tai tren TUCallCenter (log may anh: [TU-DUMP] center.calls = nil) nen moi lan do
// deu trong: khong ten, khong so, khong nguon, khong kha nang, hanh dong TU khong tim thay
// cuoc goi. Dump 243 muc cho thay khoa that: currentCalls (du phong displayedCalls/_allCalls).
- (NSArray *)tuCurrentCalls:(id)center {
    static NSString *hitKey;
    if (!center) return nil;
    for (NSString *k in @[@"currentCalls", @"displayedCalls", @"_allCalls"]) {
        id v = CBGSafeKVC(center, k);
        if ([v isKindOfClass:[NSArray class]]) {
            if (![hitKey isEqualToString:k]) {
                hitKey = k;
                CBGLog(@"[TU] danh sach cuoc goi doc bang khoa '%@': %lu cuoc", k, (unsigned long)[(NSArray *)v count]);
            }
            return (NSArray *)v;
        }
    }
    return nil;
}

- (id)tuCallForUUID:(NSUUID *)uuid {
    id center = [self tuCallCenter];
    if (!center || !uuid) return nil;
    NSArray *tuCalls = [self tuCurrentCalls:center];
    if (!tuCalls) return nil;
    NSString *uuidStr = uuid.UUIDString;
    for (id tuCall in tuCalls) {
        for (NSString *k in @[@"uniqueProxyIdentifier", @"UUID", @"uuid", @"callUUID"]) {
            id v = CBGSafeKVC(tuCall, k);
            NSString *cand = nil;
            if ([v isKindOfClass:[NSUUID class]]) cand = [(NSUUID *)v UUIDString];
            else if ([v isKindOfClass:[NSString class]]) cand = v;
            if (cand) {
                if ([cand caseInsensitiveCompare:uuidStr] == NSOrderedSame) return tuCall;
                break;
            }
        }
    }
    return nil;
}

// Goi 1 selector ung vien (0 tham so / 1 object / 1 BOOL); tra YES neu selector ton tai va chay khong vang
- (BOOL)tuTry:(id)target selector:(NSString *)selName arg:(id)arg boolArg:(BOOL)boolArg kind:(NSInteger)kind {
    if (!target) return NO;
    SEL sel = NSSelectorFromString(selName);
    if (![target respondsToSelector:sel]) return NO;
    @try {
        if (kind == 1) ((void (*)(id, SEL, id))objc_msgSend)(target, sel, arg);
        else if (kind == 2) ((void (*)(id, SEL, BOOL))objc_msgSend)(target, sel, boolArg);
        else ((void (*)(id, SEL))objc_msgSend)(target, sel);
        CBGLog(@"TU: %@ OK", selName);
        return YES;
    } @catch (NSException *e) {
        CBGLog(@"TU: %@ -> vang: %@", selName, e.reason ?: @"");
        return NO;
    }
}

- (BOOL)tuEndCallUUID:(NSUUID *)uuid {
    id center = [self tuCallCenter];
    id call = [self tuCallForUUID:uuid];
    if ([self tuTry:center selector:@"disconnectCall:" arg:call boolArg:NO kind:1]) return YES;
    if ([self tuTry:call selector:@"disconnect" arg:nil boolArg:NO kind:0]) return YES;
    if ([self tuTry:center selector:@"disconnectAllCalls" arg:nil boolArg:NO kind:0]) return YES;
    return NO;
}

- (BOOL)tuAnswerCallUUID:(NSUUID *)uuid {
    id center = [self tuCallCenter];
    id call = [self tuCallForUUID:uuid];
    if ([self tuTry:center selector:@"answerCall:" arg:call boolArg:NO kind:1]) return YES;
    if ([self tuTry:call selector:@"answer" arg:nil boolArg:NO kind:0]) return YES;
    return NO;
}

- (BOOL)tuSetHeldUUID:(NSUUID *)uuid held:(BOOL)held {
    id call = [self tuCallForUUID:uuid];
    if ([self tuTry:call selector:@"setHeld:" arg:nil boolArg:held kind:2]) return YES;
    if ([self tuTry:call selector:(held ? @"hold" : @"unhold") arg:nil boolArg:NO kind:0]) return YES;
    return NO;
}

- (BOOL)tuSetMuted:(BOOL)muted uuid:(NSUUID *)uuid {
    id center = [self tuCallCenter];
    id call = [self tuCallForUUID:uuid];
    if ([self tuTry:center selector:@"setMuted:" arg:nil boolArg:muted kind:2]) return YES;
    if ([self tuTry:call selector:@"setMuted:" arg:nil boolArg:muted kind:2]) return YES;
    return NO;
}

- (BOOL)tuPlayDTMF:(NSString *)digit uuid:(NSUUID *)uuid {
    id call = [self tuCallForUUID:uuid];
    if ([self tuTry:call selector:@"playDTMF:" arg:digit boolArg:NO kind:1]) return YES;
    if ([self tuTry:call selector:@"sendDTMF:" arg:digit boolArg:NO kind:1]) return YES;
    return NO;
}

// Dump giao dien TUCallCenter + TUCall 1 lan/phien (tren hang doi nen) — bang chung de doc dung
// khoa lay ten/so/anh va xac nhan selector hanh dong o vong sau
- (void)dumpTUInterfaceOnce {
    static BOOL done = NO;
    if (done) return;
    done = YES;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        CBGLog(@"[TU-DUMP] bat dau dump giao dien TUCallCenter/TUCall");
        for (NSString *clsName in @[@"TUCallCenter", @"TUCall", @"TUDialRequest", @"TUHandle"]) {
            Class cls = NSClassFromString(clsName);
            if (!cls) { CBGLog(@"[TU-DUMP] khong co class %@", clsName); continue; }
            unsigned int mc = 0;
            Method *methods = class_copyMethodList(cls, &mc);
            NSMutableArray<NSString *> *names = [NSMutableArray array];
            for (unsigned int i = 0; i < mc; i++) [names addObject:NSStringFromSelector(method_getName(methods[i]))];
            if (methods) free(methods);
            unsigned int pm = 0;
            objc_property_t *props = class_copyPropertyList(cls, &pm);
            for (unsigned int i = 0; i < pm; i++) [names addObject:[NSString stringWithFormat:@"@property %s", property_getName(props[i])]];
            if (props) free(props);
            [names sortUsingSelector:@selector(localizedCaseInsensitiveCompare:)];
            CBGLog(@"[TU-DUMP] %@ co %lu muc (method + property):", clsName, (unsigned long)names.count);
            for (NSString *n in names) CBGLog(@"[TU-DUMP] %@ :: %@", clsName, n);
        }
        id center = nil;
        @try { center = ((id (*)(id, SEL))objc_msgSend)((id)NSClassFromString(@"TUCallCenter"), @selector(sharedInstance)); } @catch (NSException *e) {}
        id calls = center ? CBGSafeKVC(center, @"currentCalls") : nil;
        if ([calls isKindOfClass:[NSArray class]]) {
            CBGLog(@"[TU-DUMP] center.currentCalls co %lu phan tu; phan tu dau co class: %@",
                   (unsigned long)[(NSArray *)calls count],
                   [(NSArray *)calls count] ? NSStringFromClass([[(NSArray *)calls firstObject] class]) : @"(rong)");
        } else {
            CBGLog(@"[TU-DUMP] center.currentCalls khong phai NSArray (gia tri: %@)", calls ? NSStringFromClass([calls class]) : @"nil");
        }
        CBGLog(@"[TU-DUMP] xong");
    });
}

// Do lai TUCall sau 1.2s (luc cuoc goi moi xuat hien, danh sach TU co the chua kip cap nhat) —
// neu lan nay co ten/so thi cap nhat bong bong + tra Danh ba lay anh
- (void)reprobeCallLater:(NSUUID *)uuid {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (!self.primaryUUID || ![self.primaryUUID isEqualToString:uuid.UUIDString]) return;
        NSDictionary *p = [self probeTUCallForUUID:uuid];
        CBGLog(@"Do lai TU sau 1.2s: provider=%@, ten='%@', so=%@",
               p[@"providerID"] ?: @"(trong)", p[@"displayName"] ?: @"", CBGMaskedHandle(p[@"destinationID"] ?: @""));
        if ([p[@"displayName"] length] || [p[@"destinationID"] length]) [self refreshCalls];
    });
}

#pragma mark - CBGBubbleDelegate

- (void)bubbleAnswer {
    NSUUID *u = [self primaryCallUUID];
    if (!u) return;
    CBGLog(@"Nut Nghe (bong bong goi den)");
    if ([self tuAnswerCallUUID:u]) return;
    CBGLog(@"TU: khong thay duong nghe may — thu CallKit du phong");
    [self sendAction:[[CXAnswerCallAction alloc] initWithCallUUID:u] label:@"Nghe"];
}
- (void)bubbleEnd {
    NSUUID *u = [self primaryCallUUID];
    if (!u) return;
    CBGLog(@"Nut Cup/Tu choi");
    if ([self tuEndCallUUID:u]) return;
    CBGLog(@"TU: khong thay duong cup may — thu CallKit du phong");
    [self sendAction:[[CXEndCallAction alloc] initWithCallUUID:u] label:@"Ket thuc/Tu choi"];
}
- (void)bubbleAnswerSecond {
    if (!self.secondUUID) return;
    NSUUID *u = [[NSUUID alloc] initWithUUIDString:self.secondUUID];
    CBGLog(@"Cuoc thu 2: Nghe");
    if (![self tuAnswerCallUUID:u]) {
        [self sendAction:[[CXAnswerCallAction alloc] initWithCallUUID:u] label:@"Nghe cuoc thu 2"];
    }
    self.miniView.hidden = YES;
}
- (void)bubbleEndSecond {
    if (!self.secondUUID) return;
    NSUUID *u = [[NSUUID alloc] initWithUUIDString:self.secondUUID];
    CBGLog(@"Cuoc thu 2: Tu choi");
    if (![self tuEndCallUUID:u]) {
        [self sendAction:[[CXEndCallAction alloc] initWithCallUUID:u] label:@"Tu choi cuoc thu 2"];
    }
    self.miniView.hidden = YES;
    self.secondUUID = nil;
}
- (void)bubbleToggleMute {
    NSUUID *u = [self primaryCallUUID];
    if (!u) return;
    self.mutedLocal = !self.mutedLocal;
    if (![self tuSetMuted:self.mutedLocal uuid:u]) {
        CBGLog(@"TU: khong thay duong tat tieng — thu CallKit du phong");
        [self sendAction:[[CXSetMutedCallAction alloc] initWithCallUUID:u muted:self.mutedLocal] label:self.mutedLocal ? @"Tat tieng" : @"Bat tieng"];
    }
    self.display.muted = self.mutedLocal;
    [self updateVisibleViews];
    [self noteInteraction];
}
// 1.3.8: ban cu chi thu MOT selector doan (setSpeakerEnabled:) — khong co la loa chet han.
// Ban nay: duong chinh = routeList -> pickRoute: (dung co che danh sach duong tieng cua may),
// du phong = setSpeakerEnabled:; doc lai pickedRoute sau 0.6s de trang thai theo dung thuc te.
- (id)tuCallCenterShared {
    Class tuCls = NSClassFromString(@"TUCallCenter");
    if (!tuCls) return nil;
    @try {
        if ([(id)tuCls respondsToSelector:@selector(sharedInstance)])
            return ((id (*)(id, SEL))objc_msgSend)((id)tuCls, @selector(sharedInstance));
    } @catch (NSException *e) {}
    return nil;
}
- (BOOL)tuRouteFlag:(id)route selector:(NSString *)selName {
    SEL sel = NSSelectorFromString(selName);
    if (!route || ![route respondsToSelector:sel]) return NO;
    @try { return ((BOOL (*)(id, SEL))objc_msgSend)(route, sel); } @catch (NSException *e) { return NO; }
}
- (BOOL)tuPickRouteForSpeaker:(BOOL)wantSpeaker center:(id)center {
    // 1.3.9: routeList/pickRoute KHONG nam tren TUCallCenter (log 1.3.8: doc tren center ra
    // rong + center khong co pickRoute:). Dump cho thay center co property routeController —
    // danh sach duong tieng nam o do (du phong audioDeviceController, cuoi cung moi la center).
    id rc = CBGSafeKVC(center, @"routeController") ?: CBGSafeKVC(center, @"audioDeviceController") ?: center;
    id rl = CBGSafeKVC(rc, @"routeList");
    if (![rl isKindOfClass:[NSArray class]] || [(NSArray *)rl count] == 0) {
        CBGLog(@"[LOA] routeList rong/khong doc duoc tren %@ — bo qua duong pickRoute:", NSStringFromClass([rc class]));
        return NO;
    }
    CBGLog(@"[LOA] routeList lay tu %@ (%lu duong)", NSStringFromClass([rc class]), (unsigned long)[(NSArray *)rl count]);
    id chosen = nil; id fallback = nil;
    for (id route in (NSArray *)rl) {
        BOOL sp = [self tuRouteFlag:route selector:@"isSpeaker"];
        BOOL rc = [self tuRouteFlag:route selector:@"isReceiver"];
        BOOL df = [self tuRouteFlag:route selector:@"isDefaultRoute"];
        NSString *nm = CBGSafeKVC(route, @"name") ?: CBGSafeKVC(route, @"localizedName") ?: @"?";
        CBGLog(@"[LOA] duong tieng: %@ | loa=%@ nghe-tai=%@ mac-dinh=%@", nm, sp ? @"CO" : @"-", rc ? @"CO" : @"-", df ? @"CO" : @"-");
        if (wantSpeaker) {
            if (sp && !chosen) chosen = route;
        } else {
            if (rc && !chosen) chosen = route;
            if (df && !fallback) fallback = route;
            if (!sp && !fallback) fallback = route;
        }
    }
    if (!chosen) chosen = fallback;
    if (!chosen) { CBGLog(@"[LOA] khong thay duong tieng phu hop trong routeList"); return NO; }
    SEL sel = NSSelectorFromString(@"pickRoute:");
    if (![rc respondsToSelector:sel]) { CBGLog(@"[LOA] %@ khong co pickRoute:", NSStringFromClass([rc class])); return NO; }
    @try {
        ((void (*)(id, SEL, id))objc_msgSend)(rc, sel, chosen);
        CBGLog(@"[LOA] pickRoute: -> %@ (muon loa: %@)", CBGSafeKVC(chosen, @"name") ?: @"?", wantSpeaker ? @"BAT" : @"TAT");
        return YES;
    } @catch (NSException *e) {
        CBGLog(@"[LOA] pickRoute: LOI %@", e.reason ?: @"");
        return NO;
    }
}
- (void)bubbleToggleSpeaker {
    BOOL target = !self.speakerLocal;
    CBGLog(@"Nut Loa ngoai -> %@", target ? @"BAT" : @"TAT");
    id center = [self tuCallCenterShared];
    BOOL done = NO;
    if (center) {
        done = [self tuPickRouteForSpeaker:target center:center];
        if (!done) {
            SEL sel = NSSelectorFromString(@"setSpeakerEnabled:");
            if ([center respondsToSelector:sel]) {
                @try {
                    ((void (*)(id, SEL, BOOL))objc_msgSend)(center, sel, target);
                    done = YES;
                    CBGLog(@"[LOA] setSpeakerEnabled: -> %@ (duong du phong)", target ? @"BAT" : @"TAT");
                } @catch (NSException *e) { CBGLog(@"[LOA] setSpeakerEnabled: LOI %@", e.reason ?: @""); }
            } else {
                CBGLog(@"[LOA] TUCallCenter khong co setSpeakerEnabled: — ca 2 duong deu truot");
            }
        }
    } else {
        CBGLog(@"[LOA] khong lay duoc TUCallCenter sharedInstance");
    }
    self.speakerLocal = target;
    self.display.speakerOn = target;
    [self updateVisibleViews];
    [self noteInteraction];
    if (done) {
        // Doc lai duong tieng thuc te sau 0.6s: neu may khong nghe theo thi sua trang thai + log
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            id c2 = [self tuCallCenterShared];
            id rc2 = c2 ? (CBGSafeKVC(c2, @"routeController") ?: CBGSafeKVC(c2, @"audioDeviceController") ?: c2) : nil;
            id pr = rc2 ? (CBGSafeKVC(rc2, @"pickedRoute") ?: CBGSafeKVC(rc2, @"currentRoute") ?: CBGSafeKVC(c2, @"pickedRoute")) : nil;
            if (pr) {
                BOOL realSpeaker = [self tuRouteFlag:pr selector:@"isSpeaker"];
                CBGLog(@"[LOA] doc lai sau 0.6s: duong hien tai = %@ (loa=%@)", CBGSafeKVC(pr, @"name") ?: @"?", realSpeaker ? @"CO" : @"KHONG");
                if (realSpeaker != self.speakerLocal) {
                    self.speakerLocal = realSpeaker;
                    self.display.speakerOn = realSpeaker;
                    [self updateVisibleViews];
                }
            }
        });
    }
}
- (void)bubbleSpeakerLongPress:(UIView *)sender {
    [self presentRoutePickerFrom:sender];
}
- (void)presentRoutePickerFrom:(UIView *)sender {
    // Danh sach duong tieng: do qua TUCallCenter routeList; khong co thi bao log
    CBGLog(@"An giu Loa: mo danh sach duong tieng");
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"Đường tiếng" message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    NSArray *routes = nil;
    Class tuCls = NSClassFromString(@"TUCallCenter");
    if (tuCls) {
        @try {
            id center = ((id (*)(id, SEL))objc_msgSend)((id)tuCls, @selector(sharedInstance));
            id rl = CBGSafeKVC(center, @"routeList");
            if ([rl isKindOfClass:[NSArray class]]) routes = rl;
        } @catch (NSException *e) { routes = nil; }
    }
    if (routes.count) {
        for (id route in routes) {
            NSString *nm = CBGSafeKVC(route, @"name") ?: CBGSafeKVC(route, @"localizedName") ?: [route description];
            [sheet addAction:[UIAlertAction actionWithTitle:nm style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
                CBGLog(@"Chon duong tieng: %@", nm);
                @try {
                    id center = ((id (*)(id, SEL))objc_msgSend)((id)NSClassFromString(@"TUCallCenter"), @selector(sharedInstance));
                    SEL sel = NSSelectorFromString(@"pickRoute:");
                    if ([center respondsToSelector:sel]) ((void (*)(id, SEL, id))objc_msgSend)(center, sel, route);
                } @catch (NSException *e) {
                    CBGLog(@"pickRoute: -> LOI %@", e.reason ?: @"");
                }
            }]];
        }
    } else {
        CBGLog(@"Duong tieng: khong do duoc routeList tren may nay (se kiem chung o vong test)");
        [sheet addAction:[UIAlertAction actionWithTitle:@"Không đọc được danh sách đường tiếng" style:UIAlertActionStyleDefault handler:nil]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:@"Huỷ" style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.sourceView = sender;
    sheet.popoverPresentationController.sourceRect = sender.bounds;
    [self.hostVC presentViewController:sheet animated:YES completion:nil];
}
- (void)bubbleToggleHold {
    NSUUID *u = [self primaryCallUUID];
    if (!u) return;
    CXCall *c = [self callWithUUID:u];
    BOOL target = !(c.isOnHold);
    CBGLog(@"Nut Giu may -> %@", target ? @"GIU" : @"BO GIU");
    if (![self tuSetHeldUUID:u held:target]) {
        CBGLog(@"TU: khong thay duong giu may — thu CallKit du phong");
        [self sendAction:[[CXSetHeldCallAction alloc] initWithCallUUID:u onHold:target] label:target ? @"Giu may" : @"Bo giu may"];
    }
    [self noteInteraction];
}
- (void)bubbleKeypadOpen {
    [self.keypadView resetDigits];
    [self showLevel:CBGLvlKeypad animated:YES];
    CBGLogD(@"Mo ban phim DTMF trong bong bong");
    [self noteInteraction];
}
- (void)bubbleKeypadBack {
    [self showLevel:CBGLvlExpanded animated:YES];
}
- (void)bubbleDigit:(NSString *)digit {
    NSUUID *u = [self primaryCallUUID];
    if (!u) return;
    if (![self tuPlayDTMF:digit uuid:u]) {
        CXPlayDTMFCallAction *a = [[CXPlayDTMFCallAction alloc] initWithCallUUID:u digits:digit type:CXPlayDTMFCallActionTypeSingleTone];
        [self sendAction:a label:[NSString stringWithFormat:@"DTMF %@", digit]];
    }
    [self.keypadView appendDigitDisplay:digit];
    [self noteInteraction];
}
- (void)bubbleVideo {
    CBGLog(@"Nut Video/FaceTime -> mo app so huu cuoc goi (mat video nam trong app)");
    [self openOwningApp];
}
- (void)bubbleAdd {
    CBGLog(@"Nut Them -> mo app goc (v1 chua tu goi CXStartCallAction vi can so dich cu the)");
    [self openOwningApp];
    [self noteInteraction];
}
- (void)bubbleOpenNativeUI {
    CBGLog(@"Cham avatar -> mo app so huu cuoc goi");
    [self openOwningApp];
}
- (void)openOwningApp {
    // 1.3.8: bao agent trong app (Messenger/Zalo) HIEN LAI giao dien goi cua app truoc khi mo —
    // agent dang che nen app vi bong bong da thay; nguoi dung bam Video/avatar la can thay app.
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
        CFSTR("com.anhdang.callbubbleglass/showappui"), NULL, NULL, true);
    NSString *bid = self.sourceBundleID.length ? self.sourceBundleID : @"com.apple.mobilephone";
    if ([bid.lowercaseString containsString:@"telephony"]) bid = @"com.apple.mobilephone";
    Class wsCls = NSClassFromString(@"LSApplicationWorkspace");
    BOOL ok = NO;
    if (wsCls) {
        @try {
            id ws = ((id (*)(id, SEL))objc_msgSend)((id)wsCls, @selector(defaultWorkspace));
            ok = ((BOOL (*)(id, SEL, id))objc_msgSend)(ws, @selector(openApplicationWithBundleIdentifier:), bid);
        } @catch (NSException *e) { ok = NO; }
    }
    CBGLog(@"Mo app %@ -> %@", bid, ok ? @"OK" : @"KHONG DUOC (kiem chung tren may)");
}
- (void)bubbleMessage {
    // Tu choi kem tin nhan: cup may roi mo soan tin SMS toi so do (chi SIM)
    NSString *handle = self.currentHandle;
    [self bubbleEnd];
    if (handle.length) {
        NSString *urlStr = [NSString stringWithFormat:@"sms:%@", handle];
        NSURL *url = [NSURL URLWithString:urlStr];
        [[UIApplication sharedApplication] openURL:url options:@{} completionHandler:^(BOOL success) {
            CBGLog(@"Tin nhan: mo soan SMS toi %@ -> %@", CBGMaskedHandle(handle), success ? @"OK" : @"LOI");
        }];
    }
}
- (void)bubbleRemind {
    NSString *name = self.display.name ?: @"cuộc gọi";
    [self bubbleEnd];
    UNUserNotificationCenter *center = [UNUserNotificationCenter currentNotificationCenter];
    [center requestAuthorizationWithOptions:UNAuthorizationOptionAlert completionHandler:^(BOOL granted, NSError *error) {
        if (!granted) {
            CBGLog(@"Nhac sau: khong co quyen thong bao (%@)", error.localizedDescription ?: @"bi tu choi");
            return;
        }
        UNMutableNotificationContent *content = [[UNMutableNotificationContent alloc] init];
        content.title = @"Nhắc gọi lại";
        content.body = [NSString stringWithFormat:@"Gọi lại cho %@", name];
        UNTimeIntervalNotificationTrigger *trigger = [UNTimeIntervalNotificationTrigger triggerWithTimeInterval:3600 repeats:NO];
        UNNotificationRequest *req = [UNNotificationRequest requestWithIdentifier:@"cbg.remind" content:content trigger:trigger];
        [center addNotificationRequest:req withCompletionHandler:^(NSError *e) {
            CBGLog(@"Nhac sau 1 gio cho %@ -> %@", name, e ? [NSString stringWithFormat:@"LOI %@", e.localizedDescription] : @"OK");
        }];
    }];
}
- (void)bubbleMinimize {
    [self showLevel:CBGLvlMinimized animated:YES];
    CBGLogD(@"Nut thu nho tren the lon -> ve trang thai thu nho");
}
- (void)bubbleBodyTap {
    switch (self.level) {
        case CBGLvlEdge: [self showLevel:CBGLvlMinimized animated:YES]; break;
        case CBGLvlMinimized: [self showLevel:CBGLvlSlim animated:YES]; break;
        case CBGLvlSlim: [self showLevel:CBGLvlExpanded animated:YES]; break;
        default: break;
    }
    [self noteInteraction];
}
- (void)bubbleHeadLongPress {
    CBGStateView *cur = [self viewForLevel:self.level];
    if (!cur) return;
    CGPoint center = cur.center;
    [self.fanView showAroundPoint:center inView:self.hostVC.view];
}

#pragma mark - Khoi dong chu dong goi (nut khoi dong + ban phim quay so)

- (void)onStatusZoneTap {
    gCBGLastAction = @"cham goc trai thanh trang thai";
    // 1.3.9: bang dang mo -> cham goc la THU GON ve icon (ban <=1.3.8 chi biet mo: anh cham
    // 6 lan lien tiep, log ghi 6 lan mo — khong dong duoc bang)
    if (self.dialerOpen || self.appPanelOpen) {
        if (self.dialerOpen) [self closeDialer];
        if (self.appPanelOpen) [self closeAppCallPanel];
        CBGLog(@"Cham goc trai: bang dang mo -> THU GON ve icon");
        return;
    }
    // Icon da bi keo vao dau X an di -> cham goc trai la duong GOI ICON VE truoc (khong mo ban phim o lan nay)
    if (CBGPrefLauncherHidden()) {
        CBGSetPrefBool(CBGKeyLauncherHidden, NO);
        CBGLog(@"Cham goc trai: icon dang bi an boi dau X -> HIEN LAI icon truoc");
        [self updateLauncherVisibility];
        self.launcherView.transform = CGAffineTransformMakeScale(0.4, 0.4);
        [UIView animateWithDuration:0.38 delay:0 usingSpringWithDamping:0.62 initialSpringVelocity:0
                            options:UIViewAnimationOptionCurveEaseOut
                         animations:^{ self.launcherView.transform = CGAffineTransformIdentity; } completion:nil];
        return;
    }
    CBGLog(@"Mo bang goi: cham goc trai thanh trang thai");
    [self bubbleLauncherTap];
}

- (void)updateLauncherVisibility {
    NSInteger method = CBGPrefOpenMethod(); // 0 = chi nut noi, 1 = chi cham goc trai status bar, 2 = ca hai
    BOOL base = CBGPrefEnabled() && CBGPrefLauncher() && self.mode == CBGModeNone && !self.dialerOpen && !self.appPanelOpen;
    BOOL showZone = base && method != 0; // vung status bar van song ke ca khi nut noi da bi keo vao X an di
    BOOL show = base && !CBGPrefLauncherHidden() && method != 1;
    self.statusZoneView.hidden = !showZone;
    if (showZone) {
        CGFloat top = self.window.safeAreaInsets.top > 0 ? self.window.safeAreaInsets.top : 47;
        self.statusZoneView.frame = CGRectMake(0, 0, 150, top);
        [self.hostVC.view bringSubviewToFront:self.statusZoneView];
    }
    if (!show) {
        self.launcherView.hidden = YES;
        return;
    }
    if (self.launcherView.hidden) {
        if (self.window.hidden && !(self.proximityHidden && self.mode != CBGModeNone)) {
            self.window.hidden = NO;
            CBGLog(@"Cua so noi dang bi an — tu mo lai khi hien nut khoi dong");
        }
        self.launcherView.hidden = NO;
        CGRect b = self.hostVC.view.bounds;
        double fx, fy;
        if (CBGLoadPosition(@"launcher", &fx, &fy)) {
            self.launcherView.center = CGPointMake(fx * b.size.width, fy * b.size.height);
        } else {
            self.launcherView.center = CGPointMake(b.size.width - 16 - 8, b.size.height * 0.45);
        }
        [self clampViewToSafeArea:self.launcherView];
        [self attachPanTo:self.launcherView];
        [self.hostVC.view bringSubviewToFront:self.launcherView];
        CBGLogD(@"Nut khoi dong: hien (cham de quay so, keo de doi cho) — frame=%@, cua so hidden=%@, host bounds=%@",
                NSStringFromCGRect(self.launcherView.frame), self.window.hidden ? @"CO" : @"KHONG",
                NSStringFromCGRect(self.hostVC.view.bounds));
    }
}

- (void)setScrimVisible:(BOOL)visible {
    self.scrimView.hidden = !visible;
    if (visible) [self.hostVC.view bringSubviewToFront:self.scrimView]; // panel se duoc dua len tren scrim ngay sau
}

- (void)onScrimTap {
    if (self.dialerOpen) { [self closeDialer]; CBGLog(@"Cham ngoai bang goi -> thu gon ve icon"); }
    else if (self.appPanelOpen) { [self closeAppCallPanel]; CBGLog(@"Cham ngoai panel app -> thu gon ve icon"); }
}

- (void)openDialer {
    self.dialerOpen = YES;
    [self.dialNumber setString:@""];
    [self.panelView updateNumber:self.dialNumber];
    self.launcherView.hidden = YES;
    [self setScrimVisible:YES];
    self.panelView.hidden = NO;
    CGRect b = self.hostVC.view.bounds;
    double fx, fy;
    if (CBGLoadPosition(@"dialer", &fx, &fy)) {
        self.panelView.center = CGPointMake(fx * b.size.width, fy * b.size.height);
    } else {
        self.panelView.center = CGPointMake(b.size.width / 2.0, b.size.height * 0.46);
    }
    [self clampViewToSafeArea:self.panelView];
    [self attachPanTo:self.panelView];
    [self.hostVC.view bringSubviewToFront:self.panelView];
    self.panelView.transform = CGAffineTransformMakeScale(0.92, 0.92);
    self.panelView.alpha = 0.6;
    // 1.3.9: bo blur-motion — bang dung blur nen tinh mac dinh (do mo theo Cai dat > Do trong suot kinh)
    [UIView animateWithDuration:0.38 delay:0 usingSpringWithDamping:0.82 initialSpringVelocity:0
                        options:UIViewAnimationOptionCurveEaseOut
                     animations:^{ self.panelView.transform = CGAffineTransformIdentity; self.panelView.alpha = 1.0; } completion:nil];
    // Kich hoat tai du lieu cho tab dang chon (panel tu goi panelDidSwitchTab -> nap du lieu neu cu)
    [self.panelView selectTab:self.panelView.currentTab];
    CBGLogD(@"Bang goi 4 muc: mo (tab %ld)", (long)self.panelView.currentTab);
}

- (void)closeDialer {
    self.dialerOpen = NO;
    self.panelView.hidden = YES;
    [self setScrimVisible:NO];
    [self updateLauncherVisibility];
    CBGLogD(@"Ban phim quay so: dong");
}

// App dang o phia truoc (hoi noi bo SpringBoard cung tien trinh — khong do duoc thi tra nil)
static NSString *CBGFrontmostBundleID(void) {
    // Dang o TRONG SpringBoard: hoi thang SpringBoard bang method noi bo (cung tien trinh, tra loi ngay).
    // TUYET DOI khong dung SBSCopyFrontmostApplicationDisplayIdentifier nhu cac ban <= 1.2.4: do la API
    // client cua SpringBoardServices — no goi dong bo VAO SpringBoard, ma main thread cua SpringBoard
    // lai dang cho chinh no tra loi = tu khoa chet. Bang chung may anh 2026-12-02: cham icon -> dung
    // dung 60 giay -> watchdog giet SpringBoard (file .ips 18:29:51).
    @try {
        id sb = [UIApplication sharedApplication];
        SEL sel = NSSelectorFromString(@"_accessibilityFrontMostApplication");
        if ([sb respondsToSelector:sel]) {
            id app = ((id (*)(id, SEL))objc_msgSend)(sb, sel);
            id bid = CBGSafeKVC(app, @"bundleIdentifier");
            if ([bid isKindOfClass:[NSString class]]) return bid;
        }
    } @catch (NSException *e) {}
    return nil;
}

// Bang app chat ma nut khoi dong nhan dien theo ngu canh (primaryURL/chatURL co the khong co -> mo thang app)
- (NSDictionary *)chatAppInfoForBundleID:(NSString *)bid {
    if ([bid isEqualToString:@"com.facebook.Messenger"])
        return @{@"name": @"Messenger", @"primaryTitle": @"Mở tab Cuộc gọi", @"primaryURL": @"fb-messenger://calls", @"chatURL": @"fb-messenger://threads"};
    if ([bid isEqualToString:@"vn.com.vng.zingalo"])
        return @{@"name": @"Zalo", @"primaryTitle": @"Mở Zalo để gọi", @"primaryURL": @"zalo://", @"chatURL": @"zalo://"}; // 1.3.9: them primaryURL — ban cu khong co, roi vao duong mo thang app va fail
    if ([bid isEqualToString:@"net.whatsapp.WhatsApp"])
        return @{@"name": @"WhatsApp", @"primaryTitle": @"Mở WhatsApp để gọi", @"chatURL": @"whatsapp://"};
    if ([bid isEqualToString:@"ph.telegra.Telegraph"])
        return @{@"name": @"Telegram", @"primaryTitle": @"Mở Telegram để gọi", @"chatURL": @"tg://"};
    return nil;
}

- (BOOL)openAppWithBundleID:(NSString *)bid {
    Class wsCls = NSClassFromString(@"LSApplicationWorkspace");
    BOOL ok = NO;
    if (wsCls && bid.length) {
        @try {
            id ws = ((id (*)(id, SEL))objc_msgSend)((id)wsCls, @selector(defaultWorkspace));
            ok = ((BOOL (*)(id, SEL, id))objc_msgSend)(ws, @selector(openApplicationWithBundleIdentifier:), bid);
        } @catch (NSException *e) { ok = NO; }
    }
    return ok;
}

// Thu mo 1 URL scheme cua app chat; khong mo duoc thi mo thang app (du phong chac chan)
- (void)openChatURL:(NSString *)urlStr orApp:(NSString *)bid appName:(NSString *)appName {
    NSURL *url = urlStr.length ? [NSURL URLWithString:urlStr] : nil;
    if (url && [[UIApplication sharedApplication] canOpenURL:url]) {
        [[UIApplication sharedApplication] openURL:url options:@{} completionHandler:^(BOOL success) {
            CBGLog(@"Panel app: mo %@ -> %@", urlStr, success ? @"OK" : @"LOI");
            if (!success) {
                BOOL ok = [self openAppWithBundleID:bid];
                CBGLog(@"Panel app: du phong mo thang %@ -> %@", appName, ok ? @"OK" : @"KHONG DUOC");
            }
        }];
    } else {
        BOOL ok = [self openAppWithBundleID:bid];
        CBGLog(@"Panel app: URL %@ khong mo duoc -> mo thang %@ -> %@", urlStr ?: @"(khong co)", appName, ok ? @"OK" : @"KHONG DUOC");
    }
}

- (void)openAppCallPanel {
    self.appPanelOpen = YES;
    // Zalo: agent trong app cong bo nguoi dang chat qua file trang thai — tuoi <=180s,
    // khong phai nhom -> panel vao che do GOI THANG cho dung nguoi do
    self.partnerMode = NO;
    self.partnerID = nil;
    self.partnerName = nil;
    if ([self.chatBundleID isEqualToString:@"vn.com.vng.zingalo"]) {
        NSDictionary *st = [NSDictionary dictionaryWithContentsOfFile:CBGStateFilePath()];
        double age = [[NSDate date] timeIntervalSince1970] - [st[@"ts"] doubleValue];
        if (st && [st[@"userId"] length] && ![st[@"isGroup"] boolValue] && age >= 0 && age <= 180.0) {
            self.partnerMode = YES;
            self.partnerID = st[@"userId"];
            self.partnerName = [st[@"name"] length] ? st[@"name"] : @"người này";
        } else {
            CBGLogD(@"Panel Zalo: khong co trang thai nguoi dang chat hop le (st=%@, tuoi=%.0fs) -> che do duong tat", st ? @"co" : @"khong", age);
        }
    }
    [self.appCallView configureWithAppName:self.chatInfo[@"name"] primaryTitle:self.chatInfo[@"primaryTitle"]
                               partnerName:self.partnerMode ? self.partnerName : nil];
    self.launcherView.hidden = YES;
    [self setScrimVisible:YES];
    self.appCallView.hidden = NO;
    CGRect b = self.hostVC.view.bounds;
    double fx, fy;
    if (CBGLoadPosition(@"apppanel", &fx, &fy)) {
        self.appCallView.center = CGPointMake(fx * b.size.width, fy * b.size.height);
    } else {
        self.appCallView.center = CGPointMake(b.size.width / 2.0, b.size.height * 0.46);
    }
    [self clampViewToSafeArea:self.appCallView];
    [self attachPanTo:self.appCallView];
    [self.hostVC.view bringSubviewToFront:self.appCallView];
    self.appCallView.transform = CGAffineTransformMakeScale(0.92, 0.92);
    self.appCallView.alpha = 0.6;
    // 1.3.9: bo blur-motion (nhu bang goi)
    [UIView animateWithDuration:0.38 delay:0 usingSpringWithDamping:0.82 initialSpringVelocity:0
                        options:UIViewAnimationOptionCurveEaseOut
                     animations:^{ self.appCallView.transform = CGAffineTransformIdentity; self.appCallView.alpha = 1.0; } completion:nil];
    CBGLog(@"Panel 'Goi qua %@': mo%@", self.chatInfo[@"name"],
           self.partnerMode ? [NSString stringWithFormat:@" (GOI THANG: dang chat voi %@)", self.partnerName] : @"");
}

- (void)closeAppCallPanel {
    self.appPanelOpen = NO;
    self.partnerMode = NO;
    self.appCallView.hidden = YES;
    [self setScrimVisible:NO];
    [self updateLauncherVisibility];
    CBGLogD(@"Panel app: dong");
}

- (void)bubbleAppCallClose {
    [self closeAppCallPanel];
}

- (void)bubbleAppCallRow:(NSInteger)row {
    NSString *bid = self.chatBundleID;
    NSString *appName = self.chatInfo[@"name"] ?: @"app";
    if (self.partnerMode) {
        if (row == 0 || row == 1) { // Goi thang thoai/video cho nguoi dang chat (qua agent trong Zalo)
            BOOL video = (row == 1);
            CBGLog(@"Panel app: chon GOI THANG %@ cho %@ qua Zalo", video ? @"VIDEO" : @"THOAI", self.partnerName);
            NSDictionary *req = @{@"userId": self.partnerID ?: @"", @"video": @(video),
                                  @"nonce": [[NSUUID UUID] UUIDString],
                                  @"ts": @([[NSDate date] timeIntervalSince1970])};
            [req writeToFile:CBGCallFilePath() atomically:YES];
            CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                                 (__bridge CFStringRef)CBGCallNotification, NULL, NULL, YES);
            [self closeAppCallPanel];
            return;
        }
        if (row == 3) { // Quay so SIM
            CBGLog(@"Panel app: nguoi dung chon quay so dien thoai (SIM)");
            self.appPanelOpen = NO;
            self.partnerMode = NO;
            self.appCallView.hidden = YES;
            [self openDialer];
            return;
        }
        // row == 2: mo Zalo de goi (duong tat nhu cu)
        [self openChatURL:self.chatInfo[@"chatURL"] orApp:bid appName:appName];
        [self closeAppCallPanel];
        return;
    }
    if (row == 2) {
        // Quay so SIM: dong panel (khong hien lai nut khoi dong) roi mo ban phim quay so
        CBGLog(@"Panel app: nguoi dung chon quay so dien thoai (SIM)");
        self.appPanelOpen = NO;
        self.appCallView.hidden = YES;
        [self openDialer];
        return;
    }
    NSString *urlStr = (row == 0) ? self.chatInfo[@"primaryURL"] : self.chatInfo[@"chatURL"];
    CBGLog(@"Panel app: chon dong %ld (%@)", (long)row, (row == 0) ? (self.chatInfo[@"primaryTitle"] ?: @"") : @"danh sach chat");
    [self openChatURL:urlStr orApp:bid appName:appName];
    [self closeAppCallPanel];
}

- (void)bubbleLauncherTap {
    // Theo ngu canh: dang o trong app chat thi mo panel "Goi qua <app>", con lai mo ban phim quay so SIM
    gCBGLastAction = @"cham nut khoi dong: dang do app phia truoc";
    NSString *front = CBGFrontmostBundleID();
    gCBGLastAction = @"cham nut khoi dong: da do xong app phia truoc";
    NSDictionary *info = front.length ? [self chatAppInfoForBundleID:front] : nil;
    CBGLog(@"Nut khoi dong: app phia truoc = %@ -> %@",
           front ?: @"(khong do duoc)",
           info ? [NSString stringWithFormat:@"mo panel 'Goi qua %@'", info[@"name"]] : @"mo ban phim quay so SIM");
    if (info && !CBGAppEnabled(front)) {
        CBGLog(@"[APP] %@ dang TAT trong Cai dat > Ung dung ap dung — mo ban phim SIM thay vi panel app", info[@"name"]);
        info = nil;
    }
    if (info) {
        self.chatBundleID = front;
        self.chatInfo = info;
        // Ban lenh cho agent trong app chat do/quyet (v2): dump ung vien + VC dang mo vao log
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                             (__bridge CFStringRef)CBGProbeNotification, NULL, NULL, YES);
        [self openAppCallPanel];
    } else {
        [self openDialer];
    }
}
- (void)bubbleDialDigit:(NSString *)digit {
    if (self.dialNumber.length >= 20) return;
    [self.dialNumber appendString:digit];
    [self.panelView updateNumber:self.dialNumber];
}
- (void)bubbleDialBackspace {
    if (self.dialNumber.length) [self.dialNumber deleteCharactersInRange:NSMakeRange(self.dialNumber.length - 1, 1)];
    [self.panelView updateNumber:self.dialNumber];
}
- (void)bubbleDialClose {
    [self closeDialer];
}
- (void)panelDidSwitchTab:(NSInteger)tab {
    if (tab == 3) return; // Ban phim khong can du lieu
    // Du lieu con moi (<60s) thi giu nguyen, cu thi tai lai
    if (self.panelDataStamp && [[NSDate date] timeIntervalSinceDate:self.panelDataStamp] < 60 && self.panelLoadedTabs[@(tab)]) return;
    [self loadPanelDataForTab:tab];
}

- (void)loadPanelDataForTab:(NSInteger)tab {
    __weak typeof(self) ws = self;
    CBGDataDone done = ^(NSArray<CBGListItem *> *items, NSString *note) {
        dispatch_async(dispatch_get_main_queue(), ^{
            typeof(self) ss = ws;
            if (!ss) return;
            ss.panelDataStamp = [NSDate date];
            if (!ss.panelLoadedTabs) ss.panelLoadedTabs = [NSMutableDictionary dictionary];
            ss.panelLoadedTabs[@(tab)] = @YES;
            [ss.panelView setItems:items forTab:tab];
            CBGLog(@"[DATA] Bang goi tab %@: %@", @[@"Ua thich", @"Gan day", @"Danh ba", @"Ban phim"][(NSUInteger)tab], note);
        });
    };
    if (tab == 0) CBGLoadFavoritesItems(done);
    else if (tab == 1) CBGLoadRecentsItems(done);
    else if (tab == 2) CBGLoadContactsItems(done);
}

- (void)panelCallNumber:(NSString *)number {
    if (!number.length) return;
    CBGLog(@"Bang goi: cham dong danh sach -> goi %@", CBGMaskedHandle(number));
    [self.dialNumber setString:number];
    [self placeCallVideo:NO];
}
- (void)bubbleDialCall {
    [self placeCallVideo:NO];
}
- (void)bubbleDialVideoCall {
    [self placeCallVideo:YES];
}

- (void)placeCallVideo:(BOOL)video {
    NSString *number = [self.dialNumber copy];
    if (!number.length) {
        CBGLog(@"Goi di tu bong bong: chua nhap so -> bo qua");
        return;
    }
    CBGLog(@"Goi di tu bong bong: %@ (%@)", CBGMaskedHandle(number), video ? @"video" : @"thoai");
    NSUUID *uuid = [NSUUID UUID];
    CXHandle *handle = [[CXHandle alloc] initWithType:CXHandleTypePhoneNumber value:number];
    CXStartCallAction *action = [[CXStartCallAction alloc] initWithCallUUID:uuid handle:handle];
    action.video = video;
    CXTransaction *tx = [[CXTransaction alloc] initWithAction:action];
    [self closeDialer];
    [self.callController requestTransaction:tx completion:^(NSError *error) {
        if (error) {
            CBGLog(@"Goi di qua CallKit -> LOI: %@ — du phong mo app Dien thoai voi so san", error.localizedDescription);
            dispatch_async(dispatch_get_main_queue(), ^{
                NSString *urlStr = [NSString stringWithFormat:@"tel:%@", [number stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet URLPathAllowedCharacterSet]]];
                [[UIApplication sharedApplication] openURL:[NSURL URLWithString:urlStr] options:@{} completionHandler:^(BOOL success) {
                    CBGLog(@"Du phong tel: -> %@", success ? @"OK (app Dien thoai se quay so)" : @"LOI");
                }];
            });
        } else {
            CBGLogD(@"Goi di qua CallKit -> da gui OK, cho cuoc goi xuat hien de bong bong tiep quan");
        }
    }];
}

@end
