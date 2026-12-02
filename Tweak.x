// CallBubble Glass — com.anhdang.callbubbleglass
// SpringBoard: bong bong cuoc goi Liquid Glass (CBGManager, nghe CallKit CXCallObserver) —
// chi thay lop HIEN THI, cuoc goi van chay nguyen ban CallKit.
// Messenger/Zalo (v2): agent CBGInApp CHI QUAN SAT + DO (dump ung vien, moc quan sat cua goi
// Zalo co kiem chu ky + goi ham goc nguyen ven) — khong sua hanh vi app, khong dung ZUS.
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import "src/CBGCommon.h"
#import "src/CBGManager.h"
#import "src/CBGInApp.h"
#import "src/CBGStock.h"

// SpringBoard khong co header trong SDK Theos — hook nay khong dung self theo kieu cu the
// nen chi can forward declaration do Logos tu sinh; than hook chi goi manager.

%hook SpringBoard
- (void)applicationDidFinishLaunching:(id)application {
    %orig;
    CBGLog(@"SpringBoard da khoi dong xong -> bat CBGManager");
    [[CBGManager shared] start];
}
%end

%ctor {
    @autoreleasepool {
        NSString *bid = [[NSBundle mainBundle] bundleIdentifier];
        if ([bid isEqualToString:@"com.apple.springboard"]) {
            // Du phong: neu hook tren khong chay (ban iOS khac), tu khoi dong sau 2 giay
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                [[CBGManager shared] start];
            });
            %init;
        } else if ([bid isEqualToString:@"com.facebook.Messenger"] || [bid isEqualToString:@"vn.com.vng.zingalo"]) {
            CBGInAppStart();
        } else if ([bid isEqualToString:@"com.apple.InCallService"]) {
            CBGInCallServiceStart();
        } else if ([bid isEqualToString:@"com.apple.mobilephone"]) {
            CBGPhoneProbeStart(); // 1.3.9: do class hien thi USSD trong app Dien thoai
        }
    }
}
