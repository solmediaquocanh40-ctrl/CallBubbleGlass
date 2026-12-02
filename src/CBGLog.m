// CallBubble Glass 1.3.9 — prefs + log + asset (CBGCommon)
#import "CBGCommon.h"
#import <UIKit/UIKit.h>
#include <fcntl.h>
#include <unistd.h>
#include <sys/stat.h>

NSString *const CBGPrefsDomain = @"com.anhdang.callbubbleglass";
NSString *const CBGPrefsChangedNotification = @"com.anhdang.callbubbleglass/prefsChanged";
NSString *const CBGProbeNotification = @"com.anhdang.callbubbleglass/probe";
NSString *const CBGCallNotification = @"com.anhdang.callbubbleglass/callnow";

// 1.3.9: kenh lien lac giua cac tien trinh chuyen ve /var/tmp/CallBubbleGlass (moi tien trinh
// deu ghi/doc duoc). Ban <=1.3.8 dat o /var/mobile/Documents: SpringBoard ghi duoc nhung
// Messenger/Zalo/InCallService bi sandbox chan -> agent khong ghi duoc log, khong cong bo
// duoc nguoi dang chat, khong nhan duoc lenh goi (bang chung: 0 dong [InApp] trong moi log,
// file state Zalo khong ton tai). Thu muc tao san quyen 0777.
NSString *CBGSharedDir(void) {
    static NSString *dir;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        dir = @"/var/tmp/CallBubbleGlass";
        mkdir("/var/tmp/CallBubbleGlass", 0777);
        chmod("/var/tmp/CallBubbleGlass", 0777);
    });
    return dir;
}
NSString *CBGStateFilePath(void) { return [CBGSharedDir() stringByAppendingPathComponent:@"CallBubbleGlass-state.plist"]; }
NSString *CBGCallFilePath(void) { return [CBGSharedDir() stringByAppendingPathComponent:@"CallBubbleGlass-call.plist"]; }
NSString *CBGUIStateFilePath(void) { return [CBGSharedDir() stringByAppendingPathComponent:@"CallBubbleGlass-uistate.plist"]; }

NSString *const CBGKeyEnabled = @"enabled";
NSString *const CBGKeyTransparency = @"transparency";
NSString *const CBGKeyMinimizeStyle = @"minimizeStyle";
NSString *const CBGKeyAutoCollapse = @"autoCollapse";
NSString *const CBGKeyIntegrationSlot = @"integrationSlot";
NSString *const CBGKeyDetailedLog = @"detailedLog";
NSString *const CBGKeyLauncher = @"launcher";
NSString *const CBGKeyOpenMethod = @"openMethod";
NSString *const CBGKeyLauncherHidden = @"launcherHidden";
NSString *const CBGKeyHideStockUI = @"hideStockUI";
NSString *const CBGKeyAppSystem = @"appSystem";
NSString *const CBGKeyAppMessenger = @"appMessenger";
NSString *const CBGKeyAppZalo = @"appZalo";
NSString *const CBGKeyAppWhatsApp = @"appWhatsApp";
NSString *const CBGKeyAppTelegram = @"appTelegram";

static NSDictionary *gPrefsCache;
static void CBGLoadPrefsCache(void) {
    NSMutableDictionary *d = [NSMutableDictionary dictionary];
    for (NSString *k in @[CBGKeyEnabled, CBGKeyTransparency, CBGKeyMinimizeStyle, CBGKeyAutoCollapse,
                          CBGKeyIntegrationSlot, CBGKeyDetailedLog, CBGKeyLauncher, CBGKeyOpenMethod, CBGKeyLauncherHidden, CBGKeyHideStockUI,
                          CBGKeyAppSystem, CBGKeyAppMessenger, CBGKeyAppZalo, CBGKeyAppWhatsApp, CBGKeyAppTelegram]) {
        id v = CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)k, (__bridge CFStringRef)CBGPrefsDomain));
        if (v) d[k] = v;
    }
    gPrefsCache = [d copy];
}
void CBGPrefsInvalidateCache(void) {
    CFPreferencesAppSynchronize((__bridge CFStringRef)CBGPrefsDomain);
    CBGLoadPrefsCache();
}
static id CBGPref(NSString *key) {
    if (!gPrefsCache) CBGPrefsInvalidateCache();
    return gPrefsCache[key];
}
static BOOL CBGPrefBool(NSString *key, BOOL def) {
    id v = CBGPref(key);
    return v ? [v boolValue] : def;
}
BOOL CBGPrefEnabled(void) { return CBGPrefBool(CBGKeyEnabled, YES); }
BOOL CBGPrefAutoCollapse(void) { return CBGPrefBool(CBGKeyAutoCollapse, YES); }
BOOL CBGPrefIntegrationSlot(void) { return CBGPrefBool(CBGKeyIntegrationSlot, NO); }
BOOL CBGPrefDetailedLog(void) { return CBGPrefBool(CBGKeyDetailedLog, YES); }
BOOL CBGPrefLauncher(void) { return CBGPrefBool(CBGKeyLauncher, YES); }
// Danh sach chon app (1.3.8): moi nguon cuoc goi mot khoa rieng, mac dinh BAT tat ca.
// Nguon khong nhan dien duoc -> coi nhu BAT (khong chan nham cuoc goi la).
BOOL CBGAppEnabled(NSString *bundleID) {
    if (!bundleID.length) return YES;
    NSString *key = nil;
    if ([bundleID isEqualToString:@"com.facebook.Messenger"]) key = CBGKeyAppMessenger;
    else if ([bundleID isEqualToString:@"vn.com.vng.zingalo"]) key = CBGKeyAppZalo;
    else if ([bundleID isEqualToString:@"net.whatsapp.WhatsApp"]) key = CBGKeyAppWhatsApp;
    else if ([bundleID isEqualToString:@"ph.telegra.Telegraph"]) key = CBGKeyAppTelegram;
    else if ([bundleID.lowercaseString containsString:@"telephony"] ||
             [bundleID isEqualToString:@"com.apple.mobilephone"] ||
             [bundleID isEqualToString:@"com.apple.InCallService"]) key = CBGKeyAppSystem;
    if (!key) return YES;
    return CBGPrefBool(key, YES);
}
NSInteger CBGPrefOpenMethod(void) {
    id v = CBGPref(CBGKeyOpenMethod);
    NSInteger s = v ? [v integerValue] : 2;
    if (s < 0 || s > 2) s = 2;
    return s;
}
BOOL CBGPrefLauncherHidden(void) { return CBGPrefBool(CBGKeyLauncherHidden, NO); }
BOOL CBGPrefHideStockUI(void) { return CBGPrefBool(CBGKeyHideStockUI, YES); }
void CBGSetPrefBool(NSString *key, BOOL value) {
    CFPreferencesSetAppValue((__bridge CFStringRef)key, (__bridge CFPropertyListRef)@(value),
                             (__bridge CFStringRef)CBGPrefsDomain);
    CFPreferencesAppSynchronize((__bridge CFStringRef)CBGPrefsDomain);
    if (gPrefsCache) {
        NSMutableDictionary *d = [gPrefsCache mutableCopy];
        d[key] = @(value);
        gPrefsCache = [d copy];
    }
}
NSInteger CBGPrefTransparency(void) {
    id v = CBGPref(CBGKeyTransparency);
    NSInteger t = v ? [v integerValue] : 70;
    if (t < 0) t = 0;
    if (t > 100) t = 100;
    return t;
}
NSInteger CBGPrefMinimizeStyle(void) {
    id v = CBGPref(CBGKeyMinimizeStyle);
    NSInteger s = v ? [v integerValue] : 0;
    if (s < 0 || s > 2) s = 0;
    return s;
}

void CBGSavePosition(NSString *stateKey, double fracX, double fracY) {
    NSString *val = [NSString stringWithFormat:@"%.3f,%.3f", fracX, fracY];
    CFPreferencesSetAppValue((__bridge CFStringRef)[@"pos_" stringByAppendingString:stateKey],
                             (__bridge CFStringRef)val, (__bridge CFStringRef)CBGPrefsDomain);
    CFPreferencesAppSynchronize((__bridge CFStringRef)CBGPrefsDomain);
}
BOOL CBGLoadPosition(NSString *stateKey, double *fracX, double *fracY) {
    id v = CBGPref([@"pos_" stringByAppendingString:stateKey]);
    if (![v isKindOfClass:[NSString class]]) return NO;
    NSArray *parts = [(NSString *)v componentsSeparatedByString:@","];
    if (parts.count != 2) return NO;
    *fracX = [parts[0] doubleValue];
    *fracY = [parts[1] doubleValue];
    return YES;
}

// ===== Log =====
static NSString *CBGLogPath(void) { return [CBGSharedDir() stringByAppendingPathComponent:@"CallBubbleGlass.log"]; } // 1.3.9: chung 1 file log cho moi tien trinh o thu muc dung chung
static const long kCBGLogMaxBytes = 2 * 1024 * 1024;

static void CBGTrimLogIfNeeded(void) {
    struct stat st;
    if (stat(CBGLogPath().fileSystemRepresentation, &st) != 0) return;
    if (st.st_size <= kCBGLogMaxBytes) return;
    NSData *data = [NSData dataWithContentsOfFile:CBGLogPath()];
    if (!data || data.length <= 512 * 1024) return;
    NSData *tail = [data subdataWithRange:NSMakeRange(data.length - 512 * 1024, 512 * 1024)];
    NSString *note = @"[log da cat bot vi vuot 2 MB — giu 512 KB moi nhat]\n";
    NSMutableData *out = [[note dataUsingEncoding:NSUTF8StringEncoding] mutableCopy];
    [out appendData:tail];
    [out writeToFile:CBGLogPath() atomically:NO];
}

void CBGLogWrite(NSString *line) {
    static dispatch_queue_t q;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ q = dispatch_queue_create("com.anhdang.callbubbleglass.log", DISPATCH_QUEUE_SERIAL); });
    dispatch_async(q, ^{
        CBGTrimLogIfNeeded();
        NSDateFormatter *f = [[NSDateFormatter alloc] init];
        f.dateFormat = @"HH:mm:ss.SSS";
        NSString *full = [NSString stringWithFormat:@"[%@] %@\n", [f stringFromDate:[NSDate date]], line];
        NSData *data = [full dataUsingEncoding:NSUTF8StringEncoding];
        // Ghi 1 lan bang O_APPEND (tranh xen dong khi nhieu tien trinh cung ghi — bai hoc DailyWallpaperPro)
        int fd = open(CBGLogPath().fileSystemRepresentation, O_WRONLY | O_CREAT | O_APPEND, 0644);
        if (fd >= 0) {
            (void)write(fd, data.bytes, data.length);
            close(fd);
        }
    });
}

void CBGLog(NSString *format, ...) {
    va_list args;
    va_start(args, format);
    NSString *msg = [[NSString alloc] initWithFormat:format arguments:args];
    va_end(args);
    CBGLogWrite(msg);
}
void CBGLogD(NSString *format, ...) {
    if (!CBGPrefDetailedLog()) return;
    va_list args;
    va_start(args, format);
    NSString *msg = [[NSString alloc] initWithFormat:format arguments:args];
    va_end(args);
    CBGLogWrite(msg);
}

void CBGLogSessionHeader(void) {
    UIDevice *d = [UIDevice currentDevice];
    CBGLog(@"=== CallBubble Glass 1.3.9 | iOS %@ | %@ | bat log chi tiet: %@ ===",
           d.systemVersion, d.model, CBGPrefDetailedLog() ? @"CO" : @"KHONG");
}

NSString *CBGMaskedHandle(NSString *raw) {
    if (raw.length <= 5) return raw;
    // Chi che khi giong so dien thoai (toan so/+), email/ten nhom giu nguyen
    NSCharacterSet *digits = [NSCharacterSet characterSetWithCharactersInString:@"+0123456789 "];
    if ([raw rangeOfCharacterFromSet:[digits invertedSet]].location != NSNotFound) return raw;
    NSString *head = [raw substringToIndex:3];
    NSString *tailS = [raw substringFromIndex:raw.length - 2];
    return [NSString stringWithFormat:@"%@***%@", head, tailS];
}

// ===== Asset =====
NSBundle *CBGAssetBundle(void) {
    static NSBundle *bundle;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSArray *candidates = @[@"/var/jb/Library/CallBubbleGlass.bundle", @"/Library/CallBubbleGlass.bundle"];
        for (NSString *p in candidates) {
            if ([[NSFileManager defaultManager] fileExistsAtPath:p]) {
                bundle = [NSBundle bundleWithPath:p];
                if (bundle) break;
            }
        }
        if (!bundle) CBGLog(@"LOI: khong tim thay CallBubbleGlass.bundle o /var/jb/Library hay /Library");
    });
    return bundle;
}

UIImage *CBGAssetImage(NSString *name) {
    NSBundle *b = CBGAssetBundle();
    if (!b) return nil;
    UIImage *img = [UIImage imageNamed:name inBundle:b compatibleWithTraitCollection:nil];
    if (!img) CBGLog(@"LOI: thieu asset '%@' trong bundle", name);
    return img;
}

UIImage *CBGGlyph(NSString *name, CGFloat pointSize, UIColor *color) {
    UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:pointSize weight:UIImageSymbolWeightSemibold];
    UIImage *img = [UIImage systemImageNamed:name withConfiguration:cfg];
    if (!img) return nil;
    return [img imageWithTintColor:color renderingMode:UIImageRenderingModeAlwaysOriginal];
}
