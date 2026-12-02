// CBGStock.m — agent trong tien trinh InCallService (com.apple.InCallService)
// Nhiem vu: AN man hinh goi mac dinh khi bong bong CallBubble dang hien cuoc goi (yeu cau cua anh:
// "tat han cai do di" — bong bong la giao dien goi duy nhat).
//
// Co che an toan 3 lop, thieu 1 lop la HIEN LAI ngay:
//   1) Cong tac Cai dat hideStockUI dang BAT (mac dinh BAT) va tweak dang bat.
//   2) Agent tu thay co cuoc goi dang song qua CXCallObserver cua chinh tien trinh nay.
//   3) File trang thai CallBubbleGlass-uistate.plist do SpringBoard ghi moi 2 giay phai con TUOI (<4 giay)
//      va ghi callActive=YES. SpringBoard chet/dung -> file nguoi lanh -> man hinh mac dinh tu hien lai,
//      khong bao gio co canh mat ca hai giao dien.
// Chi an/hien cua so cua InCallService, khong hook, khong sua hanh vi cuoc goi.
#import "CBGStock.h"
#import "CBGCommon.h"
#import <UIKit/UIKit.h>
#import <CallKit/CallKit.h>

@interface CBGStockAgent : NSObject <CXCallObserverDelegate>
@property (nonatomic, strong) CXCallObserver *observer;
@property (nonatomic, assign) BOOL hasCall;
@property (nonatomic, assign) BOOL stockHidden;
@property (nonatomic, assign) NSInteger tickCount;
@end

@implementation CBGStockAgent

- (NSArray<UIWindow *> *)allWindows {
    NSMutableArray<UIWindow *> *out = [NSMutableArray array];
    for (UIScene *s in [UIApplication sharedApplication].connectedScenes) {
        if ([s isKindOfClass:[UIWindowScene class]]) {
            [out addObjectsFromArray:((UIWindowScene *)s).windows];
        }
    }
    return out;
}

- (void)start {
    CBGLog(@"[InCallService] agent khoi dong (an man hinh goi mac dinh khi bong bong dang hien cuoc goi)");
    self.observer = [[CXCallObserver alloc] init];
    [self.observer setDelegate:self queue:dispatch_get_main_queue()];
    BOOL any = NO;
    for (CXCall *c in self.observer.calls) if (!c.hasEnded) any = YES;
    self.hasCall = any;
    [NSTimer scheduledTimerWithTimeInterval:0.7 repeats:YES block:^(NSTimer *t) { [self tick]; }];
    [self tick];
    // 1.3.9: nhip tim xac nhan agent con song (kem duong dan file trang thai de doi chieu)
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        CBGLog(@"[InCallService] agent dang chay (tick song, doc uistate tai %@)", CBGUIStateFilePath());
    });
}

- (void)callObserver:(CXCallObserver *)observer callChanged:(CXCall *)call {
    BOOL any = NO;
    for (CXCall *c in observer.calls) if (!c.hasEnded) any = YES;
    self.hasCall = any;
    [self tick];
}

- (void)tick {
    self.tickCount++;
    if (self.tickCount % 15 == 1) CBGPrefsInvalidateCache(); // nap lai prefs dinh ky (doi cong tac khong can khoi dong lai)
    BOOL want = NO;
    if (CBGPrefEnabled() && CBGPrefHideStockUI() && self.hasCall) {
        NSDictionary *d = [NSDictionary dictionaryWithContentsOfFile:CBGUIStateFilePath()];
        NSTimeInterval ts = [d[@"ts"] doubleValue];
        BOOL fresh = ts > 0 && ([[NSDate date] timeIntervalSince1970] - ts) < 4.0;
        want = fresh && [d[@"callActive"] boolValue];
    }
    if (want != self.stockHidden) {
        self.stockHidden = want;
        for (UIWindow *w in [self allWindows]) w.hidden = want;
        CBGLog(@"[InCallService] man hinh goi mac dinh: %@", want ? @"AN DI (bong bong dang lam giao dien goi)" : @"HIEN LAI");
    } else if (want) {
        // Cua so moi sinh giua cuoc goi (vd vua chuyen trang thai) -> an not, khong cho lo mac dinh
        for (UIWindow *w in [self allWindows]) if (!w.hidden) w.hidden = YES;
    }
}

@end

void CBGInCallServiceStart(void) {
    static CBGStockAgent *agent = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        agent = [[CBGStockAgent alloc] init];
        // Cho tien trinh len xong moi chay (luc %ctor cua so co the chua ton tai)
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [agent start];
        });
    });
}
