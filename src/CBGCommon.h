// CallBubble Glass 1.3.9 — khai bao dung chung (prefs, log, duong dan asset)
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

// ===== Prefs (domain com.anhdang.callbubbleglass) =====
extern NSString *const CBGPrefsDomain;
extern NSString *const CBGPrefsChangedNotification; // Darwin notification
extern NSString *const CBGProbeNotification;        // Darwin notification: SpringBoard -> agent trong app chat (kich hoat do)
extern NSString *const CBGCallNotification;         // Darwin notification: SpringBoard -> agent Zalo (thuc thi lenh goi thang)

// File trao doi SpringBoard <-> agent trong app (thu muc Documents dung chung, ghi nguyen tu):
// - state: agent cong bo nguoi dang chat {app, userId, name, isGroup, ts}
// - call: SpringBoard ra lenh goi {userId, video, nonce, ts}
NSString *CBGSharedDir(void);
NSString *CBGStateFilePath(void);
NSString *CBGCallFilePath(void);
NSString *CBGUIStateFilePath(void); // trang thai UI cho agent InCallService: {callActive, ts} — tu het han neu SpringBoard chet

extern NSString *const CBGKeyEnabled;        // BOOL, mac dinh YES
extern NSString *const CBGKeyTransparency;   // NSNumber 0..100, mac dinh 70
extern NSString *const CBGKeyMinimizeStyle;  // NSNumber: 0 = dau tron + pill gio, 1 = chi dau tron, 2 = tab mep
extern NSString *const CBGKeyAutoCollapse;   // BOOL, mac dinh YES (the lon de yen 4s tu roi xuong thanh gon)
extern NSString *const CBGKeyIntegrationSlot;// BOOL, mac dinh NO (o dia du phong cho tweak khac)
extern NSString *const CBGKeyDetailedLog;    // BOOL, mac dinh YES
extern NSString *const CBGKeyLauncher;       // BOOL, mac dinh YES (nut khoi dong khi chua co cuoc goi)
extern NSString *const CBGKeyOpenMethod;     // NSNumber: 0 = chi nut noi, 1 = chi cham goc trai thanh trang thai, 2 = ca hai (mac dinh 2)
extern NSString *const CBGKeyLauncherHidden; // BOOL, mac dinh NO (anh da keo nut khoi dong vao dau X de an)
extern NSString *const CBGKeyHideStockUI;    // BOOL, mac dinh YES (an han man hinh goi mac dinh khi bong bong dang hien cuoc goi)
extern NSString *const CBGKeyAppSystem;      // BOOL, mac dinh YES (ap dung bong bong cho cuoc goi SIM/FaceTime he thong)
extern NSString *const CBGKeyAppMessenger;   // BOOL, mac dinh YES
extern NSString *const CBGKeyAppZalo;        // BOOL, mac dinh YES
extern NSString *const CBGKeyAppWhatsApp;    // BOOL, mac dinh YES
extern NSString *const CBGKeyAppTelegram;    // BOOL, mac dinh YES
BOOL CBGAppEnabled(NSString *bundleID);      // nguon cuoc goi nay co duoc ap dung bong bong khong (khong ro nguon -> YES)

// Doc prefs: gia tri duoc CACHE trong RAM, chi nap lai khi goi CBGPrefsInvalidateCache
// (khoi dong + thong bao prefs thay doi) — tranh CFPreferencesAppSynchronize lien tuc tren main thread
void CBGPrefsInvalidateCache(void);
BOOL CBGPrefEnabled(void);
NSInteger CBGPrefTransparency(void);
NSInteger CBGPrefMinimizeStyle(void);
BOOL CBGPrefAutoCollapse(void);
BOOL CBGPrefIntegrationSlot(void);
BOOL CBGPrefDetailedLog(void);
BOOL CBGPrefLauncher(void);
NSInteger CBGPrefOpenMethod(void);
BOOL CBGPrefLauncherHidden(void);
BOOL CBGPrefHideStockUI(void);
void CBGSetPrefBool(NSString *key, BOOL value); // ghi pref + cap nhat cache ngay

// Vi tri da nho theo trang thai (luu dang "fracX,fracY" 0..1)
void CBGSavePosition(NSString *stateKey, double fracX, double fracY);
BOOL CBGLoadPosition(NSString *stateKey, double *fracX, double *fracY);

// ===== Log =====
// File: /var/tmp/CallBubbleGlass/CallBubbleGlass.log (1.3.9: thu muc dung chung moi tien trinh deu ghi duoc; ban cu o /var/mobile/Documents bi sandbox app chan) — ghi noi tiep O_APPEND, tu cat o 2 MB.
void CBGLogWrite(NSString *line);                       // ghi truc tiep 1 dong (da co moc thoi gian)
void CBGLog(NSString *format, ...) NS_FORMAT_FUNCTION(1, 2);   // log thuong
void CBGLogD(NSString *format, ...) NS_FORMAT_FUNCTION(1, 2);  // chi ghi khi bat "Ghi log chi tiet"
void CBGLogSessionHeader(void);                          // dong dau phien: phien ban + iOS + may
NSString *CBGMaskedHandle(NSString *raw);                // che so dien thoai: giu 3 so dau + 2 so cuoi

// ===== Asset =====
// Bundle asset nam o <jbroot>/Library/CallBubbleGlass.bundle (36 PNG @2x/@3x)
NSBundle *_Nullable CBGAssetBundle(void);
UIImage *_Nullable CBGAssetImage(NSString *name); // tra nil + ghi log neu thieu file
UIImage *_Nullable CBGGlyph(NSString *name, CGFloat pointSize, UIColor *color); // SF Symbol to mau san (dung chung Views + Manager)

NS_ASSUME_NONNULL_END
