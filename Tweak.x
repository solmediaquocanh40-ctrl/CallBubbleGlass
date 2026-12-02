// CallBubble Glass 1.0.2 — com.anhdang.callbubbleglass
// Bong bong cuoc goi Liquid Glass: moc vao SpringBoard, nghe CallKit (CXCallObserver),
// bong bong la cua so noi rieng — chi thay lop HIEN THI, cuoc goi van chay nguyen ban CallKit.
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import "src/CBGCommon.h"
#import "src/CBGManager.h"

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
        // Du phong: neu hook tren khong chay (ban iOS khac), tu khoi dong sau 2 giay
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [[CBGManager shared] start];
        });
        %init;
    }
}
