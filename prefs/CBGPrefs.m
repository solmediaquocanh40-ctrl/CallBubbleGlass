// CallBubble Glass 1.3.9 — CBGPrefsController + trang xem nhat ky
#import "CBGPrefs.h"

static NSString *const kCBGDomain = @"com.anhdang.callbubbleglass";
static NSString *const kCBGChanged = @"com.anhdang.callbubbleglass/prefsChanged";
static NSString *const kCBGLogPath = @"/var/tmp/CallBubbleGlass/CallBubbleGlass.log"; // 1.3.9: khop CBGLog

@implementation CBGPrefsController

- (NSArray *)specifiers {
    if (!_specifiers) {
        _specifiers = [self loadSpecifiersFromPlistName:@"Root" target:self];
        [self refreshTransparencyValue];
    }
    return _specifiers;
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self refreshTransparencyValue];
}

- (id)readPreferenceValue:(PSSpecifier *)specifier {
    CFPreferencesAppSynchronize((__bridge CFStringRef)kCBGDomain);
    id value = CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)[specifier propertyForKey:@"key"],
                                                           (__bridge CFStringRef)kCBGDomain));
    if (value == nil) value = [specifier propertyForKey:@"default"];
    return value;
}

- (void)setPreferenceValue:(id)value specifier:(PSSpecifier *)specifier {
    CFPreferencesSetAppValue((__bridge CFStringRef)[specifier propertyForKey:@"key"],
                             (__bridge CFPropertyListRef)value, (__bridge CFStringRef)kCBGDomain);
    // Bat lai cong tac nut khoi dong -> xoa co "da keo vao dau X an" de nut hien lai
    if ([[specifier propertyForKey:@"key"] isEqualToString:@"launcher"] && [value boolValue]) {
        CFPreferencesSetAppValue(CFSTR("launcherHidden"), (__bridge CFPropertyListRef)@NO, (__bridge CFStringRef)kCBGDomain);
    }
    CFPreferencesAppSynchronize((__bridge CFStringRef)kCBGDomain);
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                         (__bridge CFStringRef)kCBGChanged, NULL, NULL, true);
    if ([[specifier propertyForKey:@"key"] isEqualToString:@"transparency"]) {
        [self refreshTransparencyValue];
    }
}

// O so hien gia tri thanh keo (PSSliderCell mac dinh khong hien so — bai hoc ChargeGuard)
- (void)refreshTransparencyValue {
    // Header PSListController cua SDK Theos khong khai bao specifierWithID: -> tim bang cach duyet specifiers
    PSSpecifier *spec = nil;
    for (PSSpecifier *s in self.specifiers) {
        if ([[s identifier] isEqualToString:@"transparencyValue"] ||
            [[s propertyForKey:@"id"] isEqualToString:@"transparencyValue"]) { spec = s; break; }
    }
    if (!spec) return;
    CFPreferencesAppSynchronize((__bridge CFStringRef)kCBGDomain);
    id v = CFBridgingRelease(CFPreferencesCopyAppValue(CFSTR("transparency"), (__bridge CFStringRef)kCBGDomain));
    NSInteger t = v ? [v integerValue] : 70;
    [spec setProperty:[NSString stringWithFormat:@"Độ trong suốt hiện tại: %ld / 100", (long)t] forKey:@"label"];
    [self reloadSpecifier:spec animated:NO];
}

#pragma mark - Nhat ky

- (void)viewLog {
    CBGLogViewController *vc = [[CBGLogViewController alloc] init];
    [self.navigationController pushViewController:vc animated:YES];
}

- (void)shareLog {
    NSString *text = [NSString stringWithContentsOfFile:kCBGLogPath encoding:NSUTF8StringEncoding error:nil];
    if (!text.length) {
        [self showNote:@"Chưa có file nhật ký.\nHãy gọi thử 1 cuộc rồi quay lại."];
        return;
    }
    NSURL *url = [NSURL fileURLWithPath:kCBGLogPath];
    UIActivityViewController *av = [[UIActivityViewController alloc] initWithActivityItems:@[url] applicationActivities:nil];
    [self presentViewController:av animated:YES completion:nil];
}

- (void)clearLog {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Xoá nhật ký?"
                                                                     message:@"File CallBubbleGlass.log sẽ bị xoá sạch."
                                                              preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"Huỷ" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Xoá" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        [[NSFileManager defaultManager] removeItemAtPath:kCBGLogPath error:nil];
        [self showNote:@"Đã xoá nhật ký."];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)showNote:(NSString *)msg {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"CallBubble Glass" message:msg
                                                              preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

@end

@implementation CBGLogViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Nhật ký CallBubble Glass";
    self.view.backgroundColor = [UIColor systemBackgroundColor];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemAction
                                                                                           target:self action:@selector(shareLog)];
    self.textView = [[UITextView alloc] initWithFrame:self.view.bounds];
    self.textView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.textView.editable = NO;
    self.textView.font = [UIFont monospacedSystemFontOfSize:11 weight:UIFontWeightRegular];
    [self.view addSubview:self.textView];
    NSString *text = [NSString stringWithContentsOfFile:kCBGLogPath encoding:NSUTF8StringEncoding error:nil];
    self.textView.text = text.length ? text : @"(Chưa có nhật ký — file sẽ tự tạo khi có cuộc gọi)";
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    if (self.textView.text.length) {
        [self.textView scrollRangeToVisible:NSMakeRange(self.textView.text.length - 1, 1)];
    }
}

- (void)shareLog {
    if (![[NSFileManager defaultManager] fileExistsAtPath:kCBGLogPath]) return;
    NSURL *url = [NSURL fileURLWithPath:kCBGLogPath];
    UIActivityViewController *av = [[UIActivityViewController alloc] initWithActivityItems:@[url] applicationActivities:nil];
    [self presentViewController:av animated:YES completion:nil];
}

@end
