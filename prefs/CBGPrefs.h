// CallBubble Glass 1.0.2 — trang Cai dat (PreferenceBundle, mau ChargeGuard)
#import <Preferences/PSListController.h>
#import <Preferences/PSSpecifier.h>

@interface CBGPrefsController : PSListController
@end

// Trang xem nhat ky (UIViewController thuan — mo bang PSButtonCell + action,
// KHONG dung PSLinkCell vi class dich khong phai PSListController)
@interface CBGLogViewController : UIViewController
@property (nonatomic, strong) UITextView *textView;
- (void)shareLog;
@end
