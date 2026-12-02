// CallBubble Glass 1.3.8 — cac view bong bong (dung asset PNG + 1 lop blur runtime)
#import <UIKit/UIKit.h>
#import "CBGData.h"

NS_ASSUME_NONNULL_BEGIN

// Du lieu hien thi 1 cuoc goi (CBGManager dien vao, view chi doc)
@interface CBGDisplayState : NSObject
@property (nonatomic, copy) NSString *name;          // ten nguoi goi (hoac so)
@property (nonatomic, copy) NSString *sourceName;    // "Dien thoai" / "Messenger" / "Zalo"...
@property (nonatomic, assign) BOOL hasSourceApp;     // NO = cuoc goi SIM/FaceTime he thong
@property (nonatomic, strong, nullable) UIImage *avatar; // nil = dung chu cai dau
@property (nonatomic, copy) NSString *initials;
@property (nonatomic, assign) BOOL canDTMF;
@property (nonatomic, assign) BOOL canHold;
@property (nonatomic, assign) BOOL canAdd;
@property (nonatomic, assign) BOOL isVideoCall;
@property (nonatomic, assign) BOOL muted;
@property (nonatomic, assign) BOOL speakerOn;
@property (nonatomic, assign) BOOL onHold;
@property (nonatomic, copy) NSString *timerText;
@end

@protocol CBGBubbleDelegate <NSObject>
- (void)bubbleAnswer;
- (void)bubbleEnd;
- (void)bubbleMessage;
- (void)bubbleRemind;
- (void)bubbleToggleMute;
- (void)bubbleToggleSpeaker;
- (void)bubbleSpeakerLongPress:(UIView *)sender;
- (void)bubbleKeypadOpen;
- (void)bubbleKeypadBack;
- (void)bubbleDigit:(NSString *)digit;
- (void)bubbleVideo;
- (void)bubbleAdd;
- (void)bubbleToggleHold;
- (void)bubbleMinimize;      // bam nut thu nho tren the lon
- (void)bubbleBodyTap;       // cham vao than (khong trung nut) -> len 1 nac
- (void)bubbleHeadLongPress; // an giu dau tron/tab mep -> mo quat
- (void)bubbleAnswerSecond;
- (void)bubbleEndSecond;
- (void)bubbleOpenNativeUI;  // cham avatar o the lon
// Khoi dong chu dong goi (khi chua co cuoc goi nao)
- (void)bubbleLauncherTap;                 // cham nut khoi dong -> mo ban phim quay so
- (void)bubbleDialDigit:(NSString *)digit;
- (void)bubbleDialBackspace;
- (void)bubbleDialCall;                    // goi thoai
- (void)bubbleDialVideoCall;               // goi video (FaceTime)
- (void)bubbleDialClose;                   // dong bang goi, ve nut khoi dong
// Bang goi 4 muc (1.3.1)
- (void)panelDidSwitchTab:(NSInteger)tab;  // 0 = Ua thich, 1 = Gan day, 2 = Danh ba, 3 = Ban phim
- (void)panelCallNumber:(NSString *)number; // cham 1 dong danh sach -> goi ngay so do
// Panel "Goi qua <app>" khi dang o trong app chat (Messenger/Zalo/WhatsApp/Telegram)
- (void)bubbleAppCallRow:(NSInteger)row;   // 0 = tab Cuoc goi / mo app, 1 = danh sach chat, 2 = quay so SIM
- (void)bubbleAppCallClose;
@end

// Cua so noi: cham ngoai bong bong thi xuyen qua xuong duoi
@interface CBGWindow : UIWindow
@end

@interface CBGStateView : UIView
@property (nonatomic, weak, nullable) id<CBGBubbleDelegate> delegate;
- (void)buildGlassWithPlate:(NSString *)plate cap:(CGFloat)cap radius:(CGFloat)radius;
- (void)playMorphBlurWithDuration:(CFTimeInterval)dur; // blur "chay" trong luc phong/thu (filter rieng, tu don sau khi chay)
- (void)startWavePulse:(UIImageView *)wave;
- (void)applyTransparency:(NSInteger)t; // 0..100
- (void)updateWithState:(CBGDisplayState *)state;
@end

@interface CBGIncomingView : CBGStateView   // 358x176 — cuoc goi den
@end

@interface CBGIncomingMiniView : CBGStateView // 358x64 — cuoc goi thu 2 dang cho
- (void)updateSecondCallName:(NSString *)name source:(NSString *)source;
@end

@interface CBGExpandedView : CBGStateView   // 342x520 — the lon dang goi
@property (nonatomic, assign) BOOL showIntegrationSlot;
@end

@interface CBGKeypadView : CBGStateView     // 342x612 — ban phim DTMF trong bong bong
- (void)appendDigitDisplay:(NSString *)digit;
- (void)resetDigits;
@end

@interface CBGSlimView : CBGStateView       // 358x88 — thanh gon (nac 3)
@end

@interface CBGPillView : CBGStateView       // 148x44 — pill gio (nac 2)
@end

@interface CBGHeadView : CBGStateView       // dau tron 64 (vong 64, avatar 56)
@end

@interface CBGMinimizedView : CBGStateView  // dau tron + pill gio dinh kem (kieu thu nho 0)
@end

@interface CBGEdgeHeadView : CBGStateView   // dau mep 48 (nac 1)
@end

@interface CBGEdgeTabView : CBGStateView    // tab kinh mep 24x72 (nac 1, kieu thu nho 2)
@end

@interface CBGLauncherView : CBGStateView   // nut khoi dong 64 khi chua co cuoc goi (vong kinh + glyph dien thoai)
@end

@interface CBGPanelView : CBGStateView      // 342x664 — bang goi 4 muc (Ua thich / Gan day / Danh ba / Ban phim)
- (void)updateNumber:(NSString *)number;
- (void)setItems:(NSArray<CBGListItem *> *)items forTab:(NSInteger)tab;
- (void)selectTab:(NSInteger)tab;
@property (nonatomic, assign, readonly) NSInteger currentTab;
@end

@interface CBGAppCallView : CBGStateView    // 342x520 — panel "Goi qua <app>" khi dang o trong app chat
- (void)configureWithAppName:(NSString *)name primaryTitle:(NSString *)primaryTitle;
// partnerName != nil -> che do goi thang (4 dong: goi thoai/video cho nguoi dang chat, mo app, quay so SIM)
- (void)configureWithAppName:(NSString *)name primaryTitle:(NSString *)primaryTitle partnerName:(nullable NSString *)partnerName;
@end

@interface CBGFanView : UIView              // quat 3 nut quanh dau tron khi an giu
@property (nonatomic, weak, nullable) id<CBGBubbleDelegate> delegate;
- (void)showAroundPoint:(CGPoint)center inView:(UIView *)parent;
- (void)dismissFan;
@end

NS_ASSUME_NONNULL_END
