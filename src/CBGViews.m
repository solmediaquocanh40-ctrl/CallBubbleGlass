// CallBubble Glass 1.3.8 — view bong bong.
// Nguyen tac: chi dung asset PNG lam tam kinh + 1 lop blur runtime duy nhat (khong long blur),
// noi dung la phan tu rieng neo bang frame tinh lai trong layoutSubviews (khong khoa khung luc khoi tao).
#import "CBGViews.h"
#import "CBGCommon.h"
#import <CoreImage/CoreImage.h>
#import <objc/message.h>
#import <math.h>
#import <stdlib.h>

static UIColor *CBGHex(uint32_t rgb) {
    return [UIColor colorWithRed:((rgb >> 16) & 0xFF) / 255.0
                           green:((rgb >> 8) & 0xFF) / 255.0
                            blue:(rgb & 0xFF) / 255.0 alpha:1.0];
}
static UIColor *CBGTextPrimary(void) { return CBGHex(0xF5F5F4); }
static UIColor *CBGTextSecondary(void) { return [CBGHex(0xF5F5F4) colorWithAlphaComponent:0.6]; }
static UIColor *CBGMint(void) { return CBGHex(0x66E3B4); }
static UIColor *CBGAcceptGreen(void) { return CBGHex(0x30D158); }
static UIColor *CBGEndRed(void) { return CBGHex(0xFF453A); }

static UILabel *CBGLabel(NSString *text, UIFont *font, UIColor *color, NSTextAlignment align) {
    UILabel *l = [[UILabel alloc] init];
    l.text = text;
    l.font = font;
    l.textColor = color;
    l.textAlignment = align;
    l.numberOfLines = 1;
    return l;
}

static UIImage *CBGGrayscale(UIImage *img) {
    if (!img) return nil;
    CIImage *ci = [CIImage imageWithCGImage:img.CGImage];
    CIFilter *f = [CIFilter filterWithName:@"CIColorControls"];
    [f setValue:ci forKey:kCIInputImageKey];
    [f setValue:@0.0 forKey:kCIInputSaturationKey];
    CIContext *ctx = [CIContext contextWithOptions:nil];
    CGImageRef out = [ctx createCGImage:f.outputImage fromRect:ci.extent];
    if (!out) return img;
    UIImage *res = [UIImage imageWithCGImage:out scale:img.scale orientation:img.imageOrientation];
    CGImageRelease(out);
    return res;
}

@implementation CBGDisplayState
@end

// ===== Dia nut tron (asset nen + glyph SF Symbols + nhan duoi) =====
@interface CBGDiscButton : UIControl
@property (nonatomic, strong) UIImageView *bgView;
@property (nonatomic, strong) UIImageView *glyphView;
@property (nonatomic, strong) UIView *fillCircle;
@property (nonatomic, strong) UILabel *captionLabel;
@property (nonatomic, copy) NSString *glyphName;
@property (nonatomic, assign) CGFloat glyphPointSize;
@property (nonatomic, strong, nullable) UIColor *fillColor;
- (instancetype)initWithDiscSize:(CGFloat)disc glyph:(NSString *)glyph caption:(nullable NSString *)caption;
- (void)refreshAppearance;
@end

@implementation CBGDiscButton
- (instancetype)initWithDiscSize:(CGFloat)disc glyph:(NSString *)glyph caption:(NSString *)caption {
    CGFloat h = disc + (caption ? 18 : 0);
    self = [super initWithFrame:CGRectMake(0, 0, disc, h)];
    if (self) {
        _glyphName = [glyph copy];
        _glyphPointSize = disc * 0.42;
        _fillCircle = [[UIView alloc] init];
        _fillCircle.layer.cornerRadius = disc / 2.0;
        _fillCircle.hidden = YES;
        _fillCircle.userInteractionEnabled = NO;
        [self addSubview:_fillCircle];
        _bgView = [[UIImageView alloc] init];
        _bgView.contentMode = UIViewContentModeScaleToFill;
        _bgView.userInteractionEnabled = NO;
        [self addSubview:_bgView];
        _glyphView = [[UIImageView alloc] init];
        _glyphView.contentMode = UIViewContentModeCenter;
        _glyphView.userInteractionEnabled = NO;
        [self addSubview:_glyphView];
        if (caption) {
            _captionLabel = CBGLabel(caption, [UIFont systemFontOfSize:11], CBGTextPrimary(), NSTextAlignmentCenter);
            _captionLabel.numberOfLines = 2; // nhan nut khong bao gio cat giua tu — cho xuong 2 dong
            _captionLabel.lineBreakMode = NSLineBreakByWordWrapping;
            [self addSubview:_captionLabel];
        }
        [self refreshAppearance];
    }
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat disc = self.bounds.size.width;
    self.fillCircle.frame = CGRectMake(1, 1, disc - 2, disc - 2);
    self.bgView.frame = CGRectMake(0, 0, disc, disc);
    self.glyphView.frame = CGRectMake(0, 0, disc, disc);
    if (self.captionLabel) self.captionLabel.frame = CGRectMake(-8, disc + 1, disc + 16, 18);
}
- (void)setSelected:(BOOL)selected {
    [super setSelected:selected];
    [self refreshAppearance];
}
- (void)setEnabled:(BOOL)enabled {
    [super setEnabled:enabled];
    [self refreshAppearance];
}
- (void)refreshAppearance {
    NSString *bgName = self.isEnabled ? (self.isSelected ? @"btn_disc_selected" : @"btn_disc_normal") : @"btn_disc_disabled";
    self.bgView.image = CBGAssetImage(bgName);
    self.fillCircle.hidden = (self.fillColor == nil);
    self.fillCircle.backgroundColor = self.fillColor;
    UIColor *glyphColor = self.isSelected ? [UIColor blackColor] : [UIColor whiteColor];
    if (!self.isEnabled) glyphColor = [UIColor colorWithWhite:1.0 alpha:0.5];
    self.glyphView.image = CBGGlyph(self.glyphName, self.glyphPointSize, glyphColor);
    self.alpha = self.isEnabled ? 1.0 : 0.85;
}
- (void)setFillColor:(UIColor *)fillColor {
    _fillColor = fillColor;
    [self refreshAppearance];
}
- (void)setGlyphName:(NSString *)glyphName {
    _glyphName = [glyphName copy];
    [self refreshAppearance];
}
@end

// ===== Avatar (anh lien he hoac chu cai dau) =====
@interface CBGAvatarView : UIView
@property (nonatomic, strong) UIImageView *imageView;
@property (nonatomic, strong) UILabel *initialsLabel;
@property (nonatomic, strong, nullable) UIImage *colorImage;
@property (nonatomic, strong, nullable) UIImage *grayImage;
- (void)setAvatar:(nullable UIImage *)img initials:(NSString *)initials gray:(BOOL)gray;
@end

@implementation CBGAvatarView
- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.layer.cornerRadius = frame.size.width / 2.0;
        self.clipsToBounds = YES;
        self.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.18];
        _imageView = [[UIImageView alloc] initWithFrame:self.bounds];
        _imageView.contentMode = UIViewContentModeScaleAspectFill;
        _imageView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [self addSubview:_imageView];
        _initialsLabel = CBGLabel(@"", [UIFont systemFontOfSize:frame.size.width * 0.36 weight:UIFontWeightSemibold], CBGTextPrimary(), NSTextAlignmentCenter);
        _initialsLabel.frame = self.bounds;
        _initialsLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [self addSubview:_initialsLabel];
    }
    return self;
}
- (void)setAvatar:(UIImage *)img initials:(NSString *)initials gray:(BOOL)gray {
    if (img) {
        if (self.colorImage != img) {
            self.colorImage = img;
            self.grayImage = nil;
        }
        if (gray) {
            if (!self.grayImage) self.grayImage = CBGGrayscale(img);
            self.imageView.image = self.grayImage;
        } else {
            self.imageView.image = img;
        }
        self.imageView.hidden = NO;
        self.initialsLabel.hidden = YES;
    } else {
        self.imageView.hidden = YES;
        self.initialsLabel.hidden = NO;
        self.initialsLabel.text = initials;
    }
}
@end

// ===== Nang cap backdrop: bao hoa mau + khuc xa displacement (API rieng, do runtime) =====
// Nguyen tac: chi GAN THU — tao duoc filter nao thi gan filter do; loi o bat ky buoc nao thi
// giu nguyen blur mac dinh cua he thong. Ket qua gan duoc ghi 1 dong [GLASS] moi phien de doi
// chieu; phan "be cong nen" that hay khong chi co mat anh tren may that moi chung minh duoc.
static BOOL gCBGGlassLogged = NO;

static CGImageRef CBGDisplacementImage(void) {
    static CGImageRef img = NULL;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        const int W = 96, H = 96;
        // Ban do dich chuyen: lech manh nhat o dai mep, gan trung tinh o giua (cong thuc cua minh hoa preview-13)
        static const double pts[7][2] = {{0, 0}, {0.04, 0.55}, {0.13, 0.22}, {0.5, 0.05}, {0.87, -0.22}, {0.96, -0.55}, {1, 0}};
        uint8_t *px = (uint8_t *)calloc((size_t)(W * H * 4), 1);
        if (!px) return;
        for (int y = 0; y < H; y++) {
            for (int x = 0; x < W; x++) {
                double u = (double)x / (W - 1), v = (double)y / (H - 1);
                double du = 0, dv = 0;
                for (int i = 0; i < 6; i++) {
                    double t0 = pts[i][0], t1 = pts[i + 1][0];
                    if (u >= t0 && u <= t1) { double f = (u - t0) / (t1 - t0); du = pts[i][1] + f * (pts[i + 1][1] - pts[i][1]); }
                    if (v >= t0 && v <= t1) { double f = (v - t0) / (t1 - t0); dv = pts[i][1] + f * (pts[i + 1][1] - pts[i][1]); }
                }
                uint8_t *p = px + (size_t)(y * W + x) * 4;
                p[0] = (uint8_t)lround(128 + du * 46);
                p[1] = (uint8_t)lround(128 + dv * 46);
                p[2] = 128;
                p[3] = 255;
            }
        }
        CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
        CGContextRef ctx = CGBitmapContextCreate(px, (size_t)W, (size_t)H, 8, (size_t)(W * 4), cs, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
        if (ctx) { img = CGBitmapContextCreateImage(ctx); CGContextRelease(ctx); }
        CGColorSpaceRelease(cs);
        // px giu nguyen (du lieu nen cua image) — 96x96 co dinh, khong dang ke
    });
    return img;
}

static id CBGMakeCAFilter(NSString *type) {
    Class cls = NSClassFromString(@"CAFilter");
    if (!cls) return nil;
    id f = nil;
    @try { f = ((id (*)(id, SEL, id))objc_msgSend)((id)cls, @selector(filterWithType:), type); } @catch (NSException *e) {}
    return f;
}

// ===== Lop nen kinh dung chung: blur (duoi) + tam PNG asset (tren) + tint theo slider =====
@implementation CBGStateView {
    UIVisualEffectView *_blurView;
    UIImageView *_plateView;
    UIView *_tintView;
    CGFloat _cornerRadius;
}
- (void)buildGlassWithPlate:(NSString *)plate cap:(CGFloat)cap radius:(CGFloat)radius {
    _cornerRadius = radius;
    _blurView = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterialDark]];
    _blurView.layer.cornerRadius = radius;
    _blurView.clipsToBounds = YES;
    [self addSubview:_blurView];
    [self tryUpgradeBackdrop:_blurView];
    _plateView = [[UIImageView alloc] init];
    UIImage *img = CBGAssetImage(plate);
    if (img) {
        _plateView.image = [img resizableImageWithCapInsets:UIEdgeInsetsMake(cap, cap, cap, cap) resizingMode:UIImageResizingModeStretch];
    }
    _plateView.layer.cornerRadius = radius;
    _plateView.clipsToBounds = YES;
    [self addSubview:_plateView];
    _tintView = [[UIView alloc] init];
    _tintView.backgroundColor = [UIColor colorWithRed:28/255.0 green:28/255.0 blue:30/255.0 alpha:1.0];
    _tintView.layer.cornerRadius = radius;
    _tintView.clipsToBounds = YES;
    _tintView.userInteractionEnabled = NO;
    [self addSubview:_tintView];
    self.layer.shadowColor = [UIColor blackColor].CGColor;
    self.layer.shadowOpacity = 0.25;
    self.layer.shadowRadius = 24;
    self.layer.shadowOffset = CGSizeMake(0, 10);
}
- (CALayer *)cbgBackdropLayer {
    if (!_blurView) return nil;
    for (UIView *sub in _blurView.subviews) {
        if ([NSStringFromClass([sub class]) rangeOfString:@"Backdrop"].location != NSNotFound) return sub.layer;
    }
    return nil;
}
- (void)tryUpgradeBackdrop:(UIVisualEffectView *)effectView {
    @try {
        CALayer *layer = [self cbgBackdropLayer];
        if (!layer) {
            if (!gCBGGlassLogged) { gCBGGlassLogged = YES; CBGLog(@"[GLASS] khong tim thay backdrop view trong UIVisualEffectView — giu blur mac dinh"); }
            return;
        }
        NSMutableArray *filters = [layer.filters mutableCopy] ?: [NSMutableArray array];
        NSUInteger before = filters.count;
        BOOL satOK = NO, dispOK = NO;
        id sat = CBGMakeCAFilter(@"colorSaturate");
        if (sat) {
            @try { [sat setValue:@1.3 forKey:@"inputAmount"]; [filters addObject:sat]; satOK = YES; } @catch (NSException *e) {}
        }
        id disp = CBGMakeCAFilter(@"displacementMap");
        CGImageRef map = CBGDisplacementImage();
        if (disp && map) {
            for (NSString *key in @[@"inputDisplacementImage", @"inputImage"]) {
                @try {
                    [disp setValue:(__bridge id)map forKey:key];
                    if ([disp valueForKey:key]) { dispOK = YES; break; }
                } @catch (NSException *e) {}
            }
            if (dispOK) {
                for (NSString *key in @[@"inputScale", @"inputAmount"]) {
                    @try { [disp setValue:@1.0 forKey:key]; break; } @catch (NSException *e) {}
                }
                [filters addObject:disp];
            }
        }
        if (satOK || dispOK) layer.filters = filters;
        if (!gCBGGlassLogged) {
            gCBGGlassLogged = YES;
            CBGLog(@"[GLASS] backdrop %@ (filter %lu -> %lu): bao hoa=%@, khuc xa displacement=%@",
                   NSStringFromClass([layer class]), (unsigned long)before, (unsigned long)filters.count,
                   satOK ? @"DA GAN" : @"khong tao duoc",
                   dispOK ? @"DA GAN (hieu ung be cong nen cho anh kiem chung bang mat)" : @"khong gan duoc — giu mo + bao hoa");
        }
    } @catch (NSException *e) {
        if (!gCBGGlassLogged) { gCBGGlassLogged = YES; CBGLog(@"[GLASS] nang cap backdrop loi (%@) — giu blur mac dinh", e.name); }
    }
}
static BOOL gCBGMotionLogged = NO;
- (void)playMorphBlurWithDuration:(CFTimeInterval)dur {
    // Blur-motion khi phong/thu: gan TAM 1 filter gaussianBlur rieng (dat ten cbgMotionBlur) vao
    // backdrop, cho inputRadius chay 16 -> 0 cung luc voi crossfade/scale cua manager, chay xong
    // tu go filter ra — danh sach filter goc cua he thong khong bi dung vao. Loi o bat ky buoc nao
    // thi bo qua (chuyen dong crossfade hien tai van chay nhu cu).
    @try {
        CALayer *layer = [self cbgBackdropLayer];
        if (!layer) return;
        id blur = CBGMakeCAFilter(@"gaussianBlur");
        if (!blur) {
            if (!gCBGMotionLogged) { gCBGMotionLogged = YES; CBGLog(@"[GLASS] blur-motion: khong tao duoc CAFilter gaussianBlur — bo qua"); }
            return;
        }
        [blur setValue:@"cbgMotionBlur" forKey:@"name"];
        [blur setValue:@16.0 forKey:@"inputRadius"];
        NSMutableArray *filters = [layer.filters mutableCopy] ?: [NSMutableArray array];
        for (id f in [filters copy]) {
            @try { if ([[f valueForKey:@"name"] isEqualToString:@"cbgMotionBlur"]) [filters removeObject:f]; } @catch (NSException *e) {}
        }
        [filters addObject:blur];
        layer.filters = filters;
        CABasicAnimation *anim = [CABasicAnimation animationWithKeyPath:@"filters.cbgMotionBlur.inputRadius"];
        anim.fromValue = @16.0;
        anim.toValue = @0.0;
        anim.duration = dur;
        anim.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
        [layer addAnimation:anim forKey:@"cbgMotionBlurAnim"];
        [blur setValue:@0.0 forKey:@"inputRadius"]; // gia tri model = 0: animation chay xong khong nhay hinh
        if (!gCBGMotionLogged) {
            gCBGMotionLogged = YES;
            CBGLog(@"[GLASS] blur-motion: da chay animation inputRadius 16 -> 0 (%.2fs) — hieu ung chay that hay khong cho anh kiem chung bang mat", dur);
        }
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)((dur + 0.1) * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            @try {
                NSMutableArray *now = [layer.filters mutableCopy];
                if (!now) return;
                BOOL changed = NO;
                for (id f in [now copy]) {
                    @try { if ([[f valueForKey:@"name"] isEqualToString:@"cbgMotionBlur"]) { [now removeObject:f]; changed = YES; } } @catch (NSException *e) {}
                }
                if (changed) layer.filters = now;
            } @catch (NSException *e) {}
        });
    } @catch (NSException *e) {
        if (!gCBGMotionLogged) { gCBGMotionLogged = YES; CBGLog(@"[GLASS] blur-motion loi (%@) — bo qua, giu crossfade", e.name); }
    }
}
- (void)layoutSubviews {
    [super layoutSubviews];
    _blurView.frame = self.bounds;
    _plateView.frame = self.bounds;
    _tintView.frame = self.bounds;
}
- (void)applyTransparency:(NSInteger)t {
    // Slider 0..100: cao = trong hon (moi lop mong di), thap = duc hon de de doc chu
    _blurView.alpha = 1.0 - (t / 100.0) * 0.45;
    _tintView.alpha = (1.0 - t / 100.0) * 0.35;
}
- (void)updateWithState:(CBGDisplayState *)state {}
- (void)startWavePulse:(UIImageView *)wave {
    wave.alpha = 0.8;
    CABasicAnimation *a = [CABasicAnimation animationWithKeyPath:@"transform.scale"];
    a.fromValue = @1.0;
    a.toValue = @1.12;
    a.duration = 0.9;
    a.autoreverses = YES;
    a.repeatCount = HUGE_VALF;
    [wave.layer addAnimation:a forKey:@"wavePulse"];
}
@end

// ===== Cua so noi =====
@implementation CBGWindow
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hit = [super hitTest:point withEvent:event];
    if (hit == self || hit == self.rootViewController.view) return nil; // cham ngoai bong bong -> xuyen qua
    return hit;
}
@end

// ===== Cuoc goi den 358x176 =====
@interface CBGIncomingView ()
@property (nonatomic, strong) CBGAvatarView *avatarView;
@property (nonatomic, strong) UILabel *nameLabel;
@property (nonatomic, strong) UILabel *subLabel;
@property (nonatomic, strong) UIImageView *waveView;
@property (nonatomic, strong) UIButton *declineBtn;
@property (nonatomic, strong) UIButton *acceptBtn;
@property (nonatomic, strong) UIButton *msgBtn;
@property (nonatomic, strong) UIButton *remindBtn;
@property (nonatomic, strong) UIView *pulseRing;
@end

@implementation CBGIncomingView
- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        [self buildGlassWithPlate:@"glass_incoming_bg" cap:37 radius:36];
        UIView *drag = [[UIView alloc] init];
        drag.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.35];
        drag.layer.cornerRadius = 2.5;
        drag.tag = 9001;
        [self addSubview:drag];
        _avatarView = [[CBGAvatarView alloc] initWithFrame:CGRectMake(0, 0, 64, 64)];
        [self addSubview:_avatarView];
        _nameLabel = CBGLabel(@"", [UIFont systemFontOfSize:20 weight:UIFontWeightSemibold], CBGTextPrimary(), NSTextAlignmentLeft);
        _nameLabel.adjustsFontSizeToFitWidth = YES;
        _nameLabel.minimumScaleFactor = 15.0 / 20.0; // ten dai: 20 -> 17 -> 15 roi moi cat
        [self addSubview:_nameLabel];
        _subLabel = CBGLabel(@"", [UIFont systemFontOfSize:13], CBGTextSecondary(), NSTextAlignmentLeft);
        [self addSubview:_subLabel];
        _waveView = [[UIImageView alloc] initWithImage:CBGAssetImage(@"waveform_mint")];
        _waveView.contentMode = UIViewContentModeScaleAspectFit;
        [self addSubview:_waveView];
        [self startWavePulse:_waveView];

        _pulseRing = [[UIView alloc] init];
        _pulseRing.layer.borderColor = CBGAcceptGreen().CGColor;
        _pulseRing.layer.borderWidth = 2;
        _pulseRing.userInteractionEnabled = NO;
        [self addSubview:_pulseRing];
        CABasicAnimation *pulse = [CABasicAnimation animationWithKeyPath:@"transform.scale"];
        pulse.fromValue = @1.0;
        pulse.toValue = @1.18;
        pulse.duration = 1.2;
        pulse.autoreverses = YES;
        pulse.repeatCount = HUGE_VALF;
        [_pulseRing.layer addAnimation:pulse forKey:@"acceptPulse"];
        CABasicAnimation *fade = [CABasicAnimation animationWithKeyPath:@"opacity"];
        fade.fromValue = @0.9;
        fade.toValue = @0.25;
        fade.duration = 1.2;
        fade.autoreverses = YES;
        fade.repeatCount = HUGE_VALF;
        [_pulseRing.layer addAnimation:fade forKey:@"acceptFade"];

        _declineBtn = [UIButton buttonWithType:UIButtonTypeCustom];
        [_declineBtn setImage:CBGAssetImage(@"btn_decline") forState:UIControlStateNormal];
        [_declineBtn addTarget:self action:@selector(onDecline) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:_declineBtn];
        _acceptBtn = [UIButton buttonWithType:UIButtonTypeCustom];
        [_acceptBtn setImage:CBGAssetImage(@"btn_accept") forState:UIControlStateNormal];
        [_acceptBtn addTarget:self action:@selector(onAccept) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:_acceptBtn];
        _msgBtn = [self pillButtonWithGlyph:@"message.fill" title:@"Tin nhắn" action:@selector(onMessage)];
        _remindBtn = [self pillButtonWithGlyph:@"clock.fill" title:@"Nhắc sau" action:@selector(onRemind)];
    }
    return self;
}
- (UIButton *)pillButtonWithGlyph:(NSString *)glyph title:(NSString *)title action:(SEL)action {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
    b.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.10];
    b.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.18].CGColor;
    b.layer.borderWidth = 1;
    b.layer.cornerRadius = 18;
    UIImage *g = CBGGlyph(glyph, 13, [UIColor whiteColor]);
    [b setImage:g forState:UIControlStateNormal];
    [b setTitle:title forState:UIControlStateNormal];
    [b setTitleColor:CBGTextPrimary() forState:UIControlStateNormal];
    b.titleLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
    b.imageEdgeInsets = UIEdgeInsetsMake(0, -3, 0, 3);
    b.titleEdgeInsets = UIEdgeInsetsMake(0, 3, 0, -3);
    [b addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    [self addSubview:b];
    return b;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width;
    UIView *drag = [self viewWithTag:9001];
    drag.frame = CGRectMake((w - 44) / 2.0, 8, 44, 5);
    self.avatarView.frame = CGRectMake(16, 22, 64, 64);
    self.nameLabel.frame = CGRectMake(94, 26, w - 94 - 16, 26);
    self.subLabel.frame = CGRectMake(94, 54, w - 94 - 110, 18);
    self.waveView.frame = CGRectMake(w - 16 - 93, 50, 93, 28);
    CGFloat rowY = self.bounds.size.height - 56 - 14;
    self.declineBtn.frame = CGRectMake(16, rowY, 56, 56);
    self.acceptBtn.frame = CGRectMake(w - 16 - 56, rowY, 56, 56);
    self.pulseRing.frame = CGRectMake(w - 16 - 56, rowY, 56, 56);
    self.pulseRing.layer.cornerRadius = 28;
    CGFloat pillW = 96, pillH = 36;
    CGFloat midX = w / 2.0;
    self.msgBtn.frame = CGRectMake(midX - pillW - 5, rowY + 10, pillW, pillH);
    self.remindBtn.frame = CGRectMake(midX + 5, rowY + 10, pillW, pillH);
}
- (void)updateWithState:(CBGDisplayState *)state {
    [self.avatarView setAvatar:state.avatar initials:state.initials gray:NO];
    self.nameLabel.text = state.name;
    self.subLabel.text = state.hasSourceApp ? [NSString stringWithFormat:@"qua %@", state.sourceName] : @"số di động";
}
- (void)onAccept { [self.delegate bubbleAnswer]; }
- (void)onDecline { [self.delegate bubbleEnd]; }
- (void)onMessage { [self.delegate bubbleMessage]; }
- (void)onRemind { [self.delegate bubbleRemind]; }
@end

// ===== Cuoc goi thu 2 dang cho 358x64 =====
@interface CBGIncomingMiniView ()
@property (nonatomic, strong) CBGAvatarView *avatarView;
@property (nonatomic, strong) UILabel *nameLabel;
@property (nonatomic, strong) UILabel *subLabel;
@property (nonatomic, strong) UIButton *acceptBtn;
@property (nonatomic, strong) UIButton *declineBtn;
@end

@implementation CBGIncomingMiniView
- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        [self buildGlassWithPlate:@"glass_slim_bg" cap:37 radius:28];
        _avatarView = [[CBGAvatarView alloc] initWithFrame:CGRectMake(0, 0, 40, 40)];
        [self addSubview:_avatarView];
        _nameLabel = CBGLabel(@"", [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold], CBGTextPrimary(), NSTextAlignmentLeft);
        _nameLabel.adjustsFontSizeToFitWidth = YES;
        _nameLabel.minimumScaleFactor = 0.75;
        [self addSubview:_nameLabel];
        _subLabel = CBGLabel(@"cuộc gọi đến", [UIFont systemFontOfSize:12], CBGMint(), NSTextAlignmentLeft);
        [self addSubview:_subLabel];
        _acceptBtn = [UIButton buttonWithType:UIButtonTypeCustom];
        [_acceptBtn setImage:CBGAssetImage(@"btn_accept") forState:UIControlStateNormal];
        [_acceptBtn addTarget:self action:@selector(onAccept) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:_acceptBtn];
        _declineBtn = [UIButton buttonWithType:UIButtonTypeCustom];
        [_declineBtn setImage:CBGAssetImage(@"btn_decline") forState:UIControlStateNormal];
        [_declineBtn addTarget:self action:@selector(onDecline) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:_declineBtn];
    }
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width;
    CGFloat h = self.bounds.size.height;
    self.avatarView.frame = CGRectMake(12, (h - 40) / 2.0, 40, 40);
    self.declineBtn.frame = CGRectMake(w - 12 - 44, (h - 44) / 2.0, 44, 44);
    self.acceptBtn.frame = CGRectMake(w - 12 - 44 - 8 - 44, (h - 44) / 2.0, 44, 44);
    self.nameLabel.frame = CGRectMake(62, 10, w - 62 - 108, 20);
    self.subLabel.frame = CGRectMake(62, 32, w - 62 - 108, 16);
}
- (void)updateSecondCallName:(NSString *)name source:(NSString *)source {
    self.nameLabel.text = name;
    self.subLabel.text = source.length ? [NSString stringWithFormat:@"cuộc gọi đến · %@", source] : @"cuộc gọi đến";
    [self.avatarView setAvatar:nil initials:name.length ? [name substringToIndex:1] : @"?" gray:NO];
}
- (void)onAccept { [self.delegate bubbleAnswerSecond]; }
- (void)onDecline { [self.delegate bubbleEndSecond]; }
@end

// ===== The lon dang goi 342x520 =====
@interface CBGExpandedView ()
@property (nonatomic, strong) CBGAvatarView *avatarView;
@property (nonatomic, strong) UILabel *nameLabel;
@property (nonatomic, strong) UILabel *timerLabel;
@property (nonatomic, strong) UIImageView *waveView;
@property (nonatomic, strong) UIView *holdStrip;
@property (nonatomic, strong) CAGradientLayer *holdGradient;
@property (nonatomic, strong) UIView *holdBar1;
@property (nonatomic, strong) UIView *holdBar2;
@property (nonatomic, strong) UILabel *holdLabel;
@property (nonatomic, strong) CBGDiscButton *muteBtn;
@property (nonatomic, strong) CBGDiscButton *speakerBtn;
@property (nonatomic, strong) CBGDiscButton *keypadBtn;
@property (nonatomic, strong) CBGDiscButton *videoBtn;
@property (nonatomic, strong) CBGDiscButton *addBtn;
@property (nonatomic, strong) CBGDiscButton *holdBtn;
@property (nonatomic, strong) CBGDiscButton *integrationBtn;
@property (nonatomic, strong) UIButton *minBtn;
@property (nonatomic, strong) UIButton *endBtn;
@end

@implementation CBGExpandedView
- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        [self buildGlassWithPlate:@"glass_expanded_bg" cap:41 radius:40];
        UIView *drag = [[UIView alloc] init];
        drag.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.35];
        drag.layer.cornerRadius = 2.5;
        drag.tag = 9001;
        [self addSubview:drag];
        _avatarView = [[CBGAvatarView alloc] initWithFrame:CGRectMake(0, 0, 88, 88)];
        [_avatarView addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(onAvatarTap)]];
        [self addSubview:_avatarView];
        _nameLabel = CBGLabel(@"", [UIFont systemFontOfSize:26 weight:UIFontWeightBold], CBGTextPrimary(), NSTextAlignmentCenter);
        _nameLabel.adjustsFontSizeToFitWidth = YES;
        _nameLabel.minimumScaleFactor = 15.0 / 26.0;
        [self addSubview:_nameLabel];
        _timerLabel = CBGLabel(@"00:00", [UIFont systemFontOfSize:20 weight:UIFontWeightMedium], CBGMint(), NSTextAlignmentCenter);
        [self addSubview:_timerLabel];
        _waveView = [[UIImageView alloc] initWithImage:CBGAssetImage(@"waveform_mint")];
        _waveView.contentMode = UIViewContentModeScaleAspectFit;
        [self addSubview:_waveView];
        [self startWavePulse:_waveView];

        // 1.3.8: dai giu may gon lai thanh vien thuoc cam giua the (188x26): gradient cam,
        // 2 vach pause nau dam ben trai, chu gian cach nhe + nhip mo nhe khi dang giu.
        _holdStrip = [[UIView alloc] init];
        _holdStrip.layer.cornerRadius = 12;
        _holdStrip.layer.borderWidth = 1.0;
        _holdStrip.layer.borderColor = [[UIColor whiteColor] colorWithAlphaComponent:0.35].CGColor;
        _holdStrip.clipsToBounds = YES;
        _holdStrip.hidden = YES;
        _holdGradient = [CAGradientLayer layer];
        _holdGradient.colors = @[(__bridge id)CBGHex(0xFFB340).CGColor, (__bridge id)CBGHex(0xFF9F0A).CGColor];
        _holdGradient.startPoint = CGPointMake(0.5, 0);
        _holdGradient.endPoint = CGPointMake(0.5, 1);
        [_holdStrip.layer insertSublayer:_holdGradient atIndex:0];
        [self addSubview:_holdStrip];
        _holdBar1 = [[UIView alloc] init];
        _holdBar1.backgroundColor = CBGHex(0x3A2703);
        _holdBar1.layer.cornerRadius = 2;
        [_holdStrip addSubview:_holdBar1];
        _holdBar2 = [[UIView alloc] init];
        _holdBar2.backgroundColor = CBGHex(0x3A2703);
        _holdBar2.layer.cornerRadius = 2;
        [_holdStrip addSubview:_holdBar2];
        _holdLabel = CBGLabel(@"", [UIFont systemFontOfSize:11 weight:UIFontWeightSemibold], CBGHex(0x3A2703), NSTextAlignmentCenter);
        _holdLabel.attributedText = [[NSAttributedString alloc] initWithString:@"ĐANG GIỮ MÁY"
            attributes:@{NSFontAttributeName: [UIFont systemFontOfSize:11 weight:UIFontWeightSemibold],
                         NSForegroundColorAttributeName: CBGHex(0x3A2703),
                         NSKernAttributeName: @1.2}];
        [_holdStrip addSubview:_holdLabel];

        _muteBtn = [self discGlyph:@"mic.fill" caption:@"Tắt tiếng" action:@selector(onMute)];
        _speakerBtn = [self discGlyph:@"speaker.fill" caption:@"Loa ngoài" action:@selector(onSpeaker)];
        UILongPressGestureRecognizer *lp = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(onSpeakerLong:)];
        lp.minimumPressDuration = 0.5;
        [_speakerBtn addGestureRecognizer:lp];
        _keypadBtn = [self discGlyph:@"circle.grid.3x3.fill" caption:@"Bàn phím" action:@selector(onKeypad)];
        _videoBtn = [self discGlyph:@"video.fill" caption:@"FaceTime" action:@selector(onVideo)];
        _addBtn = [self discGlyph:@"person.crop.circle.badge.plus" caption:@"Thêm" action:@selector(onAdd)];
        _holdBtn = [self discGlyph:@"pause.circle.fill" caption:@"Giữ máy" action:@selector(onHold)];
        _integrationBtn = [self discGlyph:@"puzzlepiece.extension.fill" caption:@"Mở rộng" action:@selector(onIntegration)];
        _integrationBtn.hidden = YES;

        _minBtn = [UIButton buttonWithType:UIButtonTypeCustom];
        [_minBtn setBackgroundImage:CBGAssetImage(@"btn_disc_normal") forState:UIControlStateNormal];
        [_minBtn setImage:CBGGlyph(@"chevron.down", 20, [UIColor whiteColor]) forState:UIControlStateNormal];
        [_minBtn addTarget:self action:@selector(onMinimize) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:_minBtn];
        // 1.3.8: Ket thuc = dia tron do dung icon btn_decline (anh duyet mau preview-18) —
        // bo thanh dai + chu, dong bo voi nut tu choi o bong bong goi den.
        _endBtn = [UIButton buttonWithType:UIButtonTypeCustom];
        [_endBtn setImage:CBGAssetImage(@"btn_decline") forState:UIControlStateNormal];
        [_endBtn addTarget:self action:@selector(onEnd) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:_endBtn];
    }
    return self;
}
- (CBGDiscButton *)discGlyph:(NSString *)glyph caption:(NSString *)caption action:(SEL)action {
    CBGDiscButton *b = [[CBGDiscButton alloc] initWithDiscSize:64 glyph:glyph caption:caption];
    [b addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    [self addSubview:b];
    return b;
}
- (void)setShowIntegrationSlot:(BOOL)show {
    _showIntegrationSlot = show;
    self.integrationBtn.hidden = !show;
    [self setNeedsLayout];
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width;
    CGFloat h = self.bounds.size.height;
    UIView *drag = [self viewWithTag:9001];
    drag.frame = CGRectMake((w - 44) / 2.0, 10, 44, 5);
    // 1.3.8: vien giu may nam tren CUNG cua the (anh duyet mau preview-18); khi dang giu,
    // ca khoi avatar/ten/gio/song lui xuong 24pt de vien khong che, khong can bat cu phan nao,
    // tay keo o giua tren cung tam an di (vien cam chiem dung cho do).
    CGFloat topOff = self.holdStrip.hidden ? 0 : 24;
    drag.alpha = self.holdStrip.hidden ? 1.0 : 0.0;
    self.avatarView.frame = CGRectMake((w - 88) / 2.0, 30 + topOff, 88, 88);
    self.nameLabel.frame = CGRectMake(20, 128 + topOff, w - 40, 32);
    self.timerLabel.frame = CGRectMake(20, 162 + topOff, w - 40, 26);
    self.waveView.frame = CGRectMake((w - 93) / 2.0, 192 + topOff, 93, 28);
    self.holdStrip.frame = CGRectMake((w - 168) / 2.0, 14, 168, 24);
    self.holdGradient.frame = self.holdStrip.bounds;
    self.holdBar1.frame = CGRectMake(15, 6, 4, 12);
    self.holdBar2.frame = CGRectMake(22, 6, 4, 12);
    self.holdLabel.frame = CGRectMake(12, 0, 156, 24);
    // Luoi dong: chi xep cac dia dang HIEN, hang toi da 3 dia, hang thieu thi can giua (khong de o trong)
    NSMutableArray *visible = [NSMutableArray array];
    for (CBGDiscButton *b in @[self.muteBtn, self.speakerBtn, self.keypadBtn, self.videoBtn, self.addBtn, self.holdBtn]) {
        if (!b.hidden) [visible addObject:b];
    }
    CGFloat rowY[2] = {262, 356};
    for (NSUInteger i = 0; i < visible.count; i++) {
        NSUInteger row = i / 3;
        NSUInteger inRow = MIN((NSUInteger)3, visible.count - row * 3);
        NSUInteger col = i % 3;
        CGFloat totalW = inRow * 64 + (inRow - 1) * 22;
        CGFloat x0 = (w - totalW) / 2.0;
        ((UIView *)visible[i]).frame = CGRectMake(x0 + col * (64 + 22), rowY[row], 64, 82);
    }
    self.minBtn.frame = CGRectMake(20, h - 48 - 18, 48, 48);
    self.endBtn.frame = CGRectMake((w - 64) / 2.0, h - 64 - 16, 64, 64);
    if (self.showIntegrationSlot) {
        self.integrationBtn.frame = CGRectMake(20 + 48 + 10, h - 48 - 18, 48, 66);
    }
}
- (void)updateWithState:(CBGDisplayState *)state {
    [self.avatarView setAvatar:state.avatar initials:state.initials gray:state.onHold];
    self.nameLabel.text = state.name;
    self.timerLabel.text = state.onHold ? [NSString stringWithFormat:@"%@ · đang giữ", state.timerText] : state.timerText;
    self.holdStrip.hidden = !state.onHold;
    if (state.onHold) {
        if (![self.holdStrip.layer animationForKey:@"cbgHoldPulse"]) {
            CABasicAnimation *pulse = [CABasicAnimation animationWithKeyPath:@"opacity"];
            pulse.fromValue = @1.0; pulse.toValue = @0.72;
            pulse.duration = 1.1; pulse.autoreverses = YES; pulse.repeatCount = HUGE_VALF;
            [self.holdStrip.layer addAnimation:pulse forKey:@"cbgHoldPulse"];
        }
    } else {
        [self.holdStrip.layer removeAnimationForKey:@"cbgHoldPulse"];
    }
    self.muteBtn.glyphName = state.muted ? @"mic.slash.fill" : @"mic.fill";
    self.muteBtn.selected = state.muted;
    self.speakerBtn.glyphName = state.speakerOn ? @"speaker.wave.3.fill" : @"speaker.fill";
    self.speakerBtn.selected = state.speakerOn;
    self.keypadBtn.hidden = !state.canDTMF;
    self.holdBtn.hidden = !state.canHold;
    self.addBtn.hidden = !state.canAdd;
    self.holdBtn.glyphName = state.onHold ? @"play.circle.fill" : @"pause.circle.fill";
    self.holdBtn.selected = state.onHold;
    self.videoBtn.captionLabel.text = state.hasSourceApp ? @"Video" : @"FaceTime";
    [self setNeedsLayout];
}
- (void)onMute { [self.delegate bubbleToggleMute]; }
- (void)onSpeaker { [self.delegate bubbleToggleSpeaker]; }
- (void)onSpeakerLong:(UILongPressGestureRecognizer *)g {
    if (g.state == UIGestureRecognizerStateBegan) [self.delegate bubbleSpeakerLongPress:self.speakerBtn];
}
- (void)onKeypad { [self.delegate bubbleKeypadOpen]; }
- (void)onVideo { [self.delegate bubbleVideo]; }
- (void)onAdd { [self.delegate bubbleAdd]; }
- (void)onHold { [self.delegate bubbleToggleHold]; }
- (void)onIntegration { CBGLog(@"O dia mo rong (danh cho tweak khac): chua co tweak nao dang ky o v1"); }
- (void)onMinimize { [self.delegate bubbleMinimize]; }
- (void)onEnd { [self.delegate bubbleEnd]; }
- (void)onAvatarTap { [self.delegate bubbleOpenNativeUI]; }
@end

// ===== Ban phim DTMF 342x612 =====
@interface CBGKeypadView ()
@property (nonatomic, strong) UILabel *displayLabel;
@property (nonatomic, strong) NSMutableArray<CBGDiscButton *> *digitBtns;
@property (nonatomic, strong) UIButton *backBtn;
@property (nonatomic, strong) UIButton *endBtn;
@property (nonatomic, copy) NSString *digits;
@end

@implementation CBGKeypadView
- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        [self buildGlassWithPlate:@"glass_expanded_keypad_bg" cap:41 radius:40];
        _digits = @"";
        _displayLabel = CBGLabel(@"", [UIFont systemFontOfSize:30 weight:UIFontWeightMedium], CBGTextPrimary(), NSTextAlignmentCenter);
        _displayLabel.adjustsFontSizeToFitWidth = YES;
        _displayLabel.minimumScaleFactor = 0.5;
        [self addSubview:_displayLabel];
        _digitBtns = [NSMutableArray array];
        NSArray<NSString *> *keys = @[@"1", @"2", @"3", @"4", @"5", @"6", @"7", @"8", @"9", @"*", @"0", @"#"];
        NSArray<NSString *> *subs = @[@"", @"ABC", @"DEF", @"GHI", @"JKL", @"MNO", @"PQRS", @"TUV", @"WXYZ", @"", @"+", @""];
        for (NSUInteger i = 0; i < keys.count; i++) {
            CBGDiscButton *b = [[CBGDiscButton alloc] initWithDiscSize:72 glyph:@"" caption:nil];
            // So chinh va chu phu la 2 nhan RIENG (ban cu gop 1 nhan 2 dong cung co chu 26 -> dong chu bi
            // khung nhan 50pt cat mat; anh bao khong thay chu duoi so)
            b.glyphView.hidden = YES;
            UILabel *num = CBGLabel(keys[i], [UIFont systemFontOfSize:28 weight:UIFontWeightMedium], CBGTextPrimary(), NSTextAlignmentCenter);
            num.tag = 7000 + (NSInteger)i;
            num.frame = CGRectMake(0, subs[i].length ? 11 : 19, 72, 34);
            [b addSubview:num];
            if (subs[i].length) {
                NSMutableAttributedString *sub = [[NSMutableAttributedString alloc] initWithString:subs[i]];
                [sub addAttribute:NSKernAttributeName value:@2.4 range:NSMakeRange(0, sub.length)];
                UILabel *sl = CBGLabel(@"", [UIFont systemFontOfSize:9.5 weight:UIFontWeightSemibold], CBGTextSecondary(), NSTextAlignmentCenter);
                sl.attributedText = sub;
                sl.frame = CGRectMake(0, 45, 72, 13);
                [b addSubview:sl];
            }
            b.accessibilityLabel = keys[i];
            [b addTarget:self action:@selector(onDigit:) forControlEvents:UIControlEventTouchUpInside];
            [self addSubview:b];
            [_digitBtns addObject:b];
        }
        _backBtn = [UIButton buttonWithType:UIButtonTypeCustom];
        [_backBtn setBackgroundImage:CBGAssetImage(@"btn_disc_normal") forState:UIControlStateNormal];
        [_backBtn setImage:CBGGlyph(@"chevron.down", 20, [UIColor whiteColor]) forState:UIControlStateNormal];
        [_backBtn addTarget:self action:@selector(onBack) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:_backBtn];
        _endBtn = [UIButton buttonWithType:UIButtonTypeCustom];
        [_endBtn setImage:CBGAssetImage(@"btn_decline") forState:UIControlStateNormal];
        [_endBtn addTarget:self action:@selector(onEnd) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:_endBtn];
    }
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width;
    CGFloat h = self.bounds.size.height;
    self.displayLabel.frame = CGRectMake(20, 30, w - 40, 40);
    CGFloat disc = 72;
    CGFloat gx = (w - disc * 3) / 4.0;
    CGFloat startY = 96;
    CGFloat rowH = 92;
    for (NSUInteger i = 0; i < self.digitBtns.count; i++) {
        NSUInteger r = i / 3, c = i % 3;
        CBGDiscButton *b = self.digitBtns[i];
        b.frame = CGRectMake(gx + c * (disc + gx), startY + r * rowH, disc, disc);
    }
    self.backBtn.frame = CGRectMake(20, h - 56 - 16, 56, 56);
    self.endBtn.frame = CGRectMake((w - 64) / 2.0, h - 64 - 16, 64, 64);
}
- (void)onDigit:(CBGDiscButton *)sender {
    NSString *d = sender.accessibilityLabel ?: @"";
    if (d.length) [self.delegate bubbleDigit:d];
}
- (void)appendDigitDisplay:(NSString *)digit {
    self.digits = [self.digits stringByAppendingString:digit];
    self.displayLabel.text = self.digits;
}
- (void)resetDigits {
    self.digits = @"";
    self.displayLabel.text = @"";
}
- (void)onBack { [self.delegate bubbleKeypadBack]; }
- (void)onEnd { [self.delegate bubbleEnd]; }
@end

// ===== Thanh gon 358x88 (nac 3) =====
@interface CBGSlimView ()
@property (nonatomic, strong) CBGAvatarView *avatarView;
@property (nonatomic, strong) UILabel *nameLabel;
@property (nonatomic, strong) UILabel *timerLabel;
@property (nonatomic, strong) UIImageView *waveView;
@property (nonatomic, strong) CBGDiscButton *speakerBtn;
@property (nonatomic, strong) CBGDiscButton *endBtn;
@end

@implementation CBGSlimView
- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        [self buildGlassWithPlate:@"glass_slim_bg" cap:37 radius:28];
        _avatarView = [[CBGAvatarView alloc] initWithFrame:CGRectMake(0, 0, 48, 48)];
        [self addSubview:_avatarView];
        _nameLabel = CBGLabel(@"", [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold], CBGTextPrimary(), NSTextAlignmentLeft);
        _nameLabel.adjustsFontSizeToFitWidth = YES;
        _nameLabel.minimumScaleFactor = 0.75;
        [self addSubview:_nameLabel];
        _timerLabel = CBGLabel(@"00:00", [UIFont systemFontOfSize:13 weight:UIFontWeightMedium], CBGMint(), NSTextAlignmentLeft);
        [self addSubview:_timerLabel];
        _waveView = [[UIImageView alloc] initWithImage:CBGAssetImage(@"waveform_mint")];
        _waveView.contentMode = UIViewContentModeScaleAspectFit;
        [self addSubview:_waveView];
        [self startWavePulse:_waveView];
        _speakerBtn = [[CBGDiscButton alloc] initWithDiscSize:48 glyph:@"speaker.fill" caption:nil];
        [_speakerBtn addTarget:self action:@selector(onSpeaker) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:_speakerBtn];
        _endBtn = [[CBGDiscButton alloc] initWithDiscSize:48 glyph:@"phone.down.fill" caption:nil];
        _endBtn.fillColor = CBGEndRed();
        [_endBtn addTarget:self action:@selector(onEnd) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:_endBtn];
        UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(onBodyTap:)];
        tap.cancelsTouchesInView = NO;
        [self addGestureRecognizer:tap];
    }
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width;
    CGFloat h = self.bounds.size.height;
    self.avatarView.frame = CGRectMake(14, (h - 48) / 2.0, 48, 48);
    self.endBtn.frame = CGRectMake(w - 14 - 48, (h - 48) / 2.0, 48, 48);
    self.speakerBtn.frame = CGRectMake(w - 14 - 48 - 10 - 48, (h - 48) / 2.0, 48, 48);
    self.nameLabel.frame = CGRectMake(74, 18, w - 74 - 130, 22);
    self.timerLabel.frame = CGRectMake(74, 42, 60, 18);
    self.waveView.frame = CGRectMake(138, 40, 62, 20);
}
- (void)updateWithState:(CBGDisplayState *)state {
    [self.avatarView setAvatar:state.avatar initials:state.initials gray:state.onHold];
    self.nameLabel.text = state.name;
    self.timerLabel.text = state.timerText;
    self.speakerBtn.glyphName = state.speakerOn ? @"speaker.wave.3.fill" : @"speaker.fill";
    self.speakerBtn.selected = state.speakerOn;
}
- (void)onSpeaker { [self.delegate bubbleToggleSpeaker]; }
- (void)onEnd { [self.delegate bubbleEnd]; }
- (void)onBodyTap:(UITapGestureRecognizer *)g {
    CGPoint p = [g locationInView:self];
    if (CGRectContainsPoint(self.speakerBtn.frame, p) || CGRectContainsPoint(self.endBtn.frame, p)) return;
    [self.delegate bubbleBodyTap];
}
@end

// ===== Pill gio 148x44 (nac 2) =====
@interface CBGPillView ()
@property (nonatomic, strong) UILabel *timerLabel;
@property (nonatomic, strong) UIImageView *waveView;
@property (nonatomic, strong) CBGDiscButton *endBtn;
@end

@implementation CBGPillView
- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        [self buildGlassWithPlate:@"glass_pill_bg" cap:22 radius:22];
        _timerLabel = CBGLabel(@"00:00", [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold], CBGMint(), NSTextAlignmentLeft);
        [self addSubview:_timerLabel];
        _waveView = [[UIImageView alloc] initWithImage:CBGAssetImage(@"waveform_mint")];
        _waveView.contentMode = UIViewContentModeScaleAspectFit;
        [self addSubview:_waveView];
        [self startWavePulse:_waveView];
        _endBtn = [[CBGDiscButton alloc] initWithDiscSize:32 glyph:@"phone.down.fill" caption:nil];
        _endBtn.glyphPointSize = 13;
        _endBtn.fillColor = CBGEndRed();
        [_endBtn addTarget:self action:@selector(onEnd) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:_endBtn];
        UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(onBodyTap:)];
        tap.cancelsTouchesInView = NO;
        [self addGestureRecognizer:tap];
    }
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width;
    CGFloat h = self.bounds.size.height;
    self.timerLabel.frame = CGRectMake(14, (h - 20) / 2.0, 52, 20);
    self.waveView.frame = CGRectMake(66, (h - 16) / 2.0, 40, 16);
    self.endBtn.frame = CGRectMake(w - 6 - 32, (h - 32) / 2.0, 32, 32);
}
- (void)updateWithState:(CBGDisplayState *)state {
    self.timerLabel.text = state.timerText;
}
- (void)onEnd { [self.delegate bubbleEnd]; }
- (void)onBodyTap:(UITapGestureRecognizer *)g {
    CGPoint p = [g locationInView:self];
    if (CGRectContainsPoint(self.endBtn.frame, p)) return;
    [self.delegate bubbleBodyTap];
}
@end

// ===== Dau tron 64 (avatar 56 + vong kinh) =====
@interface CBGHeadView ()
@property (nonatomic, strong) UIImageView *ringView;
@property (nonatomic, strong) CBGAvatarView *avatarView;
@property (nonatomic, strong) UIView *dotView;
@end

@implementation CBGHeadView
- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        _ringView = [[UIImageView alloc] initWithImage:CBGAssetImage(@"glass_head_ring")];
        _ringView.contentMode = UIViewContentModeScaleAspectFit;
        [self addSubview:_ringView];
        _avatarView = [[CBGAvatarView alloc] initWithFrame:CGRectMake(0, 0, 56, 56)];
        [self addSubview:_avatarView];
        _dotView = [[UIView alloc] init];
        _dotView.backgroundColor = CBGAcceptGreen();
        _dotView.layer.cornerRadius = 6;
        _dotView.layer.borderColor = [UIColor whiteColor].CGColor;
        _dotView.layer.borderWidth = 1.5;
        [self addSubview:_dotView];
        UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(onTap)];
        [self addGestureRecognizer:tap];
        UILongPressGestureRecognizer *lp = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(onLong:)];
        lp.minimumPressDuration = 0.5;
        [self addGestureRecognizer:lp];
    }
    return self;
}
- (void)buildGlassWithPlate:(NSString *)plate cap:(CGFloat)cap radius:(CGFloat)radius {} // dau tron khong dung tam kinh
- (void)applyTransparency:(NSInteger)t {} // vong kinh la asset co dinh
- (void)layoutSubviews {
    self.ringView.frame = self.bounds;
    self.avatarView.frame = CGRectMake(4, 4, 56, 56);
    self.dotView.frame = CGRectMake(self.bounds.size.width - 16, self.bounds.size.height - 16, 12, 12);
}
- (void)updateWithState:(CBGDisplayState *)state {
    [self.avatarView setAvatar:state.avatar initials:state.initials gray:state.onHold];
    self.dotView.backgroundColor = state.onHold ? CBGHex(0xFF9F0A) : CBGAcceptGreen();
}
- (void)onTap { [self.delegate bubbleBodyTap]; }
- (void)onLong:(UILongPressGestureRecognizer *)g {
    if (g.state == UIGestureRecognizerStateBegan) [self.delegate bubbleHeadLongPress];
}
@end

// ===== Thu nho kieu 0: dau tron + pill gio dinh kem =====
@interface CBGMinimizedView ()
@property (nonatomic, strong) CBGHeadView *head;
@property (nonatomic, strong) CBGPillView *pill;
@end

@implementation CBGMinimizedView
- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        _head = [[CBGHeadView alloc] initWithFrame:CGRectMake(0, 0, 64, 64)];
        [self addSubview:_head];
        _pill = [[CBGPillView alloc] initWithFrame:CGRectMake(72, 10, 148, 44)];
        [self addSubview:_pill];
    }
    return self;
}
- (void)buildGlassWithPlate:(NSString *)plate cap:(CGFloat)cap radius:(CGFloat)radius {}
- (void)applyTransparency:(NSInteger)t { [self.pill applyTransparency:t]; }
- (void)setDelegate:(id<CBGBubbleDelegate>)delegate {
    [super setDelegate:delegate];
    self.head.delegate = delegate;
    self.pill.delegate = delegate;
}
- (void)layoutSubviews {
    self.head.frame = CGRectMake(0, 0, 64, 64);
    self.pill.frame = CGRectMake(72, 10, 148, 44);
}
- (void)updateWithState:(CBGDisplayState *)state {
    [self.head updateWithState:state];
    [self.pill updateWithState:state];
}
@end

// ===== Dau mep 48 (nac 1) =====
@interface CBGEdgeHeadView ()
@property (nonatomic, strong) UIImageView *ringView;
@property (nonatomic, strong) CBGAvatarView *avatarView;
@end

@implementation CBGEdgeHeadView
- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        _ringView = [[UIImageView alloc] initWithImage:CBGAssetImage(@"glass_edge_ring")];
        _ringView.contentMode = UIViewContentModeScaleAspectFit;
        [self addSubview:_ringView];
        _avatarView = [[CBGAvatarView alloc] initWithFrame:CGRectMake(0, 0, 40, 40)];
        [self addSubview:_avatarView];
        UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(onTap)];
        [self addGestureRecognizer:tap];
        UILongPressGestureRecognizer *lp = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(onLong:)];
        lp.minimumPressDuration = 0.5;
        [self addGestureRecognizer:lp];
    }
    return self;
}
- (void)buildGlassWithPlate:(NSString *)plate cap:(CGFloat)cap radius:(CGFloat)radius {}
- (void)applyTransparency:(NSInteger)t {}
- (void)layoutSubviews {
    self.ringView.frame = self.bounds;
    self.avatarView.frame = CGRectMake(4, 4, 40, 40);
}
- (void)updateWithState:(CBGDisplayState *)state {
    [self.avatarView setAvatar:state.avatar initials:state.initials gray:state.onHold];
}
- (void)onTap { [self.delegate bubbleBodyTap]; }
- (void)onLong:(UILongPressGestureRecognizer *)g {
    if (g.state == UIGestureRecognizerStateBegan) [self.delegate bubbleHeadLongPress];
}
@end

// ===== Tab kinh mep 24x72 (nac 1, kieu 2) =====
@interface CBGEdgeTabView ()
@property (nonatomic, strong) UIImageView *tabView;
@property (nonatomic, strong) UIView *dotView;
@end

@implementation CBGEdgeTabView
- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        _tabView = [[UIImageView alloc] initWithImage:CBGAssetImage(@"glass_edge_tab")];
        _tabView.contentMode = UIViewContentModeScaleAspectFit;
        [self addSubview:_tabView];
        _dotView = [[UIView alloc] init];
        _dotView.backgroundColor = CBGMint();
        _dotView.layer.cornerRadius = 4;
        [self addSubview:_dotView];
        UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(onTap)];
        [self addGestureRecognizer:tap];
        UILongPressGestureRecognizer *lp = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(onLong:)];
        lp.minimumPressDuration = 0.5;
        [self addGestureRecognizer:lp];
    }
    return self;
}
- (void)buildGlassWithPlate:(NSString *)plate cap:(CGFloat)cap radius:(CGFloat)radius {}
- (void)applyTransparency:(NSInteger)t {}
- (void)layoutSubviews {
    self.tabView.frame = self.bounds;
    self.dotView.frame = CGRectMake((self.bounds.size.width - 8) / 2.0, (self.bounds.size.height - 8) / 2.0, 8, 8);
}
- (void)updateWithState:(CBGDisplayState *)state {
    self.dotView.backgroundColor = state.onHold ? CBGHex(0xFF9F0A) : CBGMint();
}
- (void)onTap { [self.delegate bubbleBodyTap]; }
- (void)onLong:(UILongPressGestureRecognizer *)g {
    if (g.state == UIGestureRecognizerStateBegan) [self.delegate bubbleHeadLongPress];
}
@end

// ===== Quat 3 nut khi an giu dau tron =====
@interface CBGFanView ()
@property (nonatomic, strong) CBGDiscButton *endBtn;
@property (nonatomic, strong) CBGDiscButton *speakerBtn;
@property (nonatomic, strong) CBGDiscButton *expandBtn;
@property (nonatomic, assign) CGPoint centerPoint;
@end

@implementation CBGFanView
- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.backgroundColor = [UIColor colorWithWhite:0 alpha:0.18];
        _endBtn = [[CBGDiscButton alloc] initWithDiscSize:56 glyph:@"phone.down.fill" caption:nil];
        _endBtn.fillColor = CBGEndRed();
        [_endBtn addTarget:self action:@selector(onEnd) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:_endBtn];
        _speakerBtn = [[CBGDiscButton alloc] initWithDiscSize:56 glyph:@"speaker.wave.3.fill" caption:nil];
        [_speakerBtn addTarget:self action:@selector(onSpeaker) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:_speakerBtn];
        _expandBtn = [[CBGDiscButton alloc] initWithDiscSize:56 glyph:@"chevron.up" caption:nil];
        [_expandBtn addTarget:self action:@selector(onExpand) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:_expandBtn];
        UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(onBackdropTap:)];
        tap.cancelsTouchesInView = NO;
        [self addGestureRecognizer:tap];
    }
    return self;
}
- (void)showAroundPoint:(CGPoint)center inView:(UIView *)parent {
    self.frame = parent.bounds;
    self.centerPoint = center;
    [parent addSubview:self];
    BOOL leftSide = center.x < parent.bounds.size.width / 2.0;
    CGFloat dir = leftSide ? 1.0 : -1.0; // quat mo ve phia trong man hinh
    CGFloat r = 96;
    // 3 dia xep vong cung: tren / giua / duoi nhu minh hoa preview-08
    self.endBtn.center = CGPointMake(center.x + dir * r * 0.55, center.y - r * 0.82);
    self.speakerBtn.center = CGPointMake(center.x + dir * r, center.y);
    self.expandBtn.center = CGPointMake(center.x + dir * r * 0.55, center.y + r * 0.82);
    self.alpha = 0;
    self.transform = CGAffineTransformMakeScale(0.85, 0.85);
    [UIView animateWithDuration:0.22 animations:^{
        self.alpha = 1.0;
        self.transform = CGAffineTransformIdentity;
    }];
    CBGLogD(@"Quat 3 nut: da mo (phia %@)", leftSide ? @"phai" : @"trai");
}
- (void)dismissFan {
    [UIView animateWithDuration:0.18 animations:^{ self.alpha = 0; } completion:^(BOOL finished) { [self removeFromSuperview]; }];
}
- (void)onBackdropTap:(UITapGestureRecognizer *)g {
    CGPoint p = [g locationInView:self];
    for (UIView *b in @[self.endBtn, self.speakerBtn, self.expandBtn]) {
        if (CGRectContainsPoint(b.frame, p)) return;
    }
    [self dismissFan];
}
- (void)onEnd { [self dismissFan]; [self.delegate bubbleEnd]; }
- (void)onSpeaker { [self dismissFan]; [self.delegate bubbleToggleSpeaker]; }
- (void)onExpand { [self dismissFan]; [self.delegate bubbleBodyTap]; }
@end

// ===== Nut khoi dong 64 (hien khi chua co cuoc goi — cham de quay so) =====
@interface CBGLauncherView ()
@property (nonatomic, strong) UIImageView *discView;
@property (nonatomic, strong) UIImageView *glyphView;
@property (nonatomic, strong) UIView *dotView;
@end

@implementation CBGLauncherView
- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        // Dia kinh xanh bong day du (1.3.1) — ban truoc chi con vong ring mong, trong nhu mat kinh
        _discView = [[UIImageView alloc] initWithImage:CBGAssetImage(@"glass_launcher_bg")];
        _discView.contentMode = UIViewContentModeScaleAspectFit;
        [self addSubview:_discView];
        _glyphView = [[UIImageView alloc] initWithImage:CBGGlyph(@"phone.fill", 13, [UIColor whiteColor])];
        _glyphView.contentMode = UIViewContentModeCenter;
        [self addSubview:_glyphView];
        _dotView = [[UIView alloc] init];
        _dotView.backgroundColor = CBGMint();
        _dotView.layer.cornerRadius = 3;
        _dotView.layer.borderColor = [UIColor whiteColor].CGColor;
        _dotView.layer.borderWidth = 1.5;
        [self addSubview:_dotView];
        UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(onTap)];
        [self addGestureRecognizer:tap];
        CABasicAnimation *pulse = [CABasicAnimation animationWithKeyPath:@"transform.scale"];
        pulse.fromValue = @1.0;
        pulse.toValue = @1.06;
        pulse.duration = 1.4;
        pulse.autoreverses = YES;
        pulse.repeatCount = HUGE_VALF;
        [self.layer addAnimation:pulse forKey:@"launcherPulse"];
    }
    return self;
}
- (void)buildGlassWithPlate:(NSString *)plate cap:(CGFloat)cap radius:(CGFloat)radius {}
- (void)applyTransparency:(NSInteger)t {}
- (void)layoutSubviews {
    self.discView.frame = self.bounds;
    self.glyphView.frame = self.bounds;
    self.dotView.frame = CGRectMake(self.bounds.size.width - 9, self.bounds.size.height - 9, 6, 6);
}
- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event {
    // Icon nho 32 nhung vung cham giu rong 52 cho de bam
    return CGRectContainsPoint(CGRectInset(self.bounds, -10, -10), point);
}
- (void)updateWithState:(CBGDisplayState *)state {}
- (void)onTap { [self.delegate bubbleLauncherTap]; }
@end

// ===== Bang goi 4 muc 342x664 (1.3.1): Ua thich / Gan day / Danh ba / Ban phim =====
@interface CBGPanelCell : UITableViewCell
@property (nonatomic, strong) CBGAvatarView *avatarView;
@property (nonatomic, strong) UILabel *nameLabel;
@property (nonatomic, strong) UILabel *subLabel;
@property (nonatomic, strong) UIButton *callBtn;
@property (nonatomic, copy, nullable) void (^onCall)(void);
@end

@implementation CBGPanelCell
- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)rid {
    self = [super initWithStyle:style reuseIdentifier:rid];
    if (self) {
        self.backgroundColor = [UIColor clearColor];
        self.selectionStyle = UITableViewCellSelectionStyleNone;
        _avatarView = [[CBGAvatarView alloc] initWithFrame:CGRectMake(0, 0, 48, 48)];
        [self.contentView addSubview:_avatarView];
        _nameLabel = CBGLabel(@"", [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold], CBGTextPrimary(), NSTextAlignmentLeft);
        [self.contentView addSubview:_nameLabel];
        _subLabel = CBGLabel(@"", [UIFont systemFontOfSize:12.5 weight:UIFontWeightRegular], CBGTextSecondary(), NSTextAlignmentLeft);
        [self.contentView addSubview:_subLabel];
        _callBtn = [UIButton buttonWithType:UIButtonTypeCustom];
        _callBtn.backgroundColor = CBGAcceptGreen();
        _callBtn.layer.cornerRadius = 17;
        [_callBtn setImage:CBGGlyph(@"phone.fill", 15, [UIColor whiteColor]) forState:UIControlStateNormal];
        [_callBtn addTarget:self action:@selector(tappedCall) forControlEvents:UIControlEventTouchUpInside];
        [self.contentView addSubview:_callBtn];
    }
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.contentView.bounds.size.width;
    self.avatarView.frame = CGRectMake(16, 8, 48, 48);
    self.nameLabel.frame = CGRectMake(76, 12, w - 76 - 58, 20);
    self.subLabel.frame = CGRectMake(76, 35, w - 76 - 58, 16);
    self.callBtn.frame = CGRectMake(w - 50, 15, 34, 34);
}
- (void)tappedCall { if (self.onCall) self.onCall(); }
@end

@interface CBGPanelView () <UITableViewDataSource, UITableViewDelegate, UITextFieldDelegate>
@property (nonatomic, strong) UIButton *closeBtn;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UIView *keypadContent;
@property (nonatomic, strong) UILabel *displayLabel;
@property (nonatomic, strong) NSMutableArray<CBGDiscButton *> *digitBtns;
@property (nonatomic, strong) CBGDiscButton *backspaceBtn;
@property (nonatomic, strong) CBGDiscButton *videoBtn;
@property (nonatomic, strong) UIButton *callBtn;
@property (nonatomic, strong) UIView *listContent;
@property (nonatomic, strong) UIView *searchBox;
@property (nonatomic, strong) UITextField *searchField;
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UILabel *emptyLabel;
@property (nonatomic, strong, nullable) NSArray<CBGListItem *> *itemsFav;
@property (nonatomic, strong, nullable) NSArray<CBGListItem *> *itemsRec;
@property (nonatomic, strong, nullable) NSArray<CBGListItem *> *itemsCon;
@property (nonatomic, strong) NSArray<CBGListItem *> *shownItems;
@property (nonatomic, strong) UIView *tabBar;
@property (nonatomic, strong) UIView *tabHighlight;
@property (nonatomic, strong) NSMutableArray<UIView *> *tabItems;
@property (nonatomic, assign, readwrite) NSInteger currentTab;
@end

@implementation CBGPanelView
static NSString *CBGPanelTitle(NSInteger tab) {
    return @[@"Ưa thích", @"Gần đây", @"Danh bạ", @"Bàn phím"][tab];
}
- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        [self buildGlassWithPlate:@"glass_panel_bg" cap:41 radius:40];
        _currentTab = 3; // mo dau o Ban phim
        _shownItems = @[];
        _closeBtn = [UIButton buttonWithType:UIButtonTypeCustom];
        [_closeBtn setBackgroundImage:CBGAssetImage(@"btn_disc_normal") forState:UIControlStateNormal];
        [_closeBtn setImage:CBGGlyph(@"chevron.down", 16, [UIColor whiteColor]) forState:UIControlStateNormal];
        [_closeBtn addTarget:self action:@selector(onClose) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:_closeBtn];
        _titleLabel = CBGLabel(@"Bàn phím", [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold], [CBGTextPrimary() colorWithAlphaComponent:0.85], NSTextAlignmentCenter);
        [self addSubview:_titleLabel];
        // ---- Noi dung Ban phim ----
        _keypadContent = [[UIView alloc] init];
        [self addSubview:_keypadContent];
        _displayLabel = CBGLabel(@"Nhập số", [UIFont systemFontOfSize:30 weight:UIFontWeightMedium], CBGTextPrimary(), NSTextAlignmentCenter);
        _displayLabel.adjustsFontSizeToFitWidth = YES;
        _displayLabel.minimumScaleFactor = 0.45;
        [_keypadContent addSubview:_displayLabel];
        _digitBtns = [NSMutableArray array];
        NSArray<NSString *> *keys = @[@"1", @"2", @"3", @"4", @"5", @"6", @"7", @"8", @"9", @"*", @"0", @"#"];
        NSArray<NSString *> *subs = @[@"", @"ABC", @"DEF", @"GHI", @"JKL", @"MNO", @"PQRS", @"TUV", @"WXYZ", @"", @"+", @""];
        for (NSUInteger i = 0; i < keys.count; i++) {
            CBGDiscButton *b = [[CBGDiscButton alloc] initWithDiscSize:72 glyph:@"" caption:nil];
            b.glyphView.hidden = YES;
            UILabel *num = CBGLabel(keys[i], [UIFont systemFontOfSize:28 weight:UIFontWeightMedium], CBGTextPrimary(), NSTextAlignmentCenter);
            num.frame = CGRectMake(0, subs[i].length ? 11 : 19, 72, 34);
            [b addSubview:num];
            if (subs[i].length) {
                NSMutableAttributedString *sub = [[NSMutableAttributedString alloc] initWithString:subs[i]];
                [sub addAttribute:NSKernAttributeName value:@2.4 range:NSMakeRange(0, sub.length)];
                UILabel *sl = CBGLabel(@"", [UIFont systemFontOfSize:9.5 weight:UIFontWeightSemibold], CBGTextSecondary(), NSTextAlignmentCenter);
                sl.attributedText = sub;
                sl.frame = CGRectMake(0, 45, 72, 13);
                [b addSubview:sl];
            }
            b.accessibilityLabel = keys[i];
            [b addTarget:self action:@selector(onDigit:) forControlEvents:UIControlEventTouchUpInside];
            [_keypadContent addSubview:b];
            [_digitBtns addObject:b];
        }
        _backspaceBtn = [[CBGDiscButton alloc] initWithDiscSize:56 glyph:@"delete.left" caption:nil];
        [_backspaceBtn addTarget:self action:@selector(onBackspace) forControlEvents:UIControlEventTouchUpInside];
        [_keypadContent addSubview:_backspaceBtn];
        _videoBtn = [[CBGDiscButton alloc] initWithDiscSize:56 glyph:@"video.fill" caption:nil];
        [_videoBtn addTarget:self action:@selector(onVideo) forControlEvents:UIControlEventTouchUpInside];
        [_keypadContent addSubview:_videoBtn];
        _callBtn = [UIButton buttonWithType:UIButtonTypeCustom];
        UIImage *pill = CBGAssetImage(@"btn_call_pill_bg");
        [_callBtn setBackgroundImage:[pill imageWithTintColor:CBGAcceptGreen()] forState:UIControlStateNormal];
        [_callBtn setImage:CBGGlyph(@"phone.fill", 20, [UIColor whiteColor]) forState:UIControlStateNormal];
        [_callBtn setTitle:@"  Gọi" forState:UIControlStateNormal];
        [_callBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
        _callBtn.titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
        [_callBtn addTarget:self action:@selector(onCall) forControlEvents:UIControlEventTouchUpInside];
        [_keypadContent addSubview:_callBtn];
        // ---- Noi dung danh sach (3 tab dung chung) ----
        _listContent = [[UIView alloc] init];
        _listContent.hidden = YES;
        [self addSubview:_listContent];
        _searchBox = [[UIView alloc] init];
        _searchBox.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.12];
        _searchBox.layer.cornerRadius = 18;
        [_listContent addSubview:_searchBox];
        UIImageView *mag = [[UIImageView alloc] initWithImage:CBGGlyph(@"magnifyingglass", 14, CBGTextSecondary())];
        mag.contentMode = UIViewContentModeCenter;
        mag.frame = CGRectMake(6, 0, 28, 36);
        [_searchBox addSubview:mag];
        _searchField = [[UITextField alloc] init];
        _searchField.font = [UIFont systemFontOfSize:14];
        _searchField.textColor = CBGTextPrimary();
        _searchField.attributedPlaceholder = [[NSAttributedString alloc] initWithString:@"Tìm kiếm" attributes:@{NSForegroundColorAttributeName: CBGTextSecondary()}];
        _searchField.delegate = self;
        _searchField.returnKeyType = UIReturnKeyDone;
        _searchField.autocorrectionType = UITextAutocorrectionTypeNo;
        [_searchField addTarget:self action:@selector(searchChanged) forControlEvents:UIControlEventEditingChanged];
        [_searchBox addSubview:_searchField];
        _tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
        _tableView.backgroundColor = [UIColor clearColor];
        _tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
        _tableView.rowHeight = 64;
        _tableView.dataSource = self;
        _tableView.delegate = self;
        _tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
        [_tableView registerClass:[CBGPanelCell class] forCellReuseIdentifier:@"cbgcell"];
        [_listContent addSubview:_tableView];
        _emptyLabel = CBGLabel(@"Đang tải…", [UIFont systemFontOfSize:14 weight:UIFontWeightMedium], CBGTextSecondary(), NSTextAlignmentCenter);
        _emptyLabel.numberOfLines = 2;
        [_listContent addSubview:_emptyLabel];
        // ---- Thanh tab duoi ----
        _tabBar = [[UIView alloc] init];
        _tabBar.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.10];
        _tabBar.layer.cornerRadius = 31;
        _tabBar.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.35].CGColor;
        _tabBar.layer.borderWidth = 1.2;
        [self addSubview:_tabBar];
        _tabHighlight = [[UIView alloc] init];
        _tabHighlight.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.28];
        _tabHighlight.layer.cornerRadius = 23;
        [_tabBar addSubview:_tabHighlight];
        _tabItems = [NSMutableArray array];
        NSArray<NSString *> *glyphs = @[@"star.fill", @"clock.fill", @"person.fill", @"square.grid.3x3.fill"];
        for (NSInteger i = 0; i < 4; i++) {
            UIView *item = [[UIView alloc] init];
            item.tag = 9000 + i;
            UIImageView *gv = [[UIImageView alloc] initWithImage:CBGGlyph(glyphs[i], 19, [UIColor whiteColor])];
            gv.contentMode = UIViewContentModeCenter;
            gv.tag = 9100;
            [item addSubview:gv];
            UILabel *lb = CBGLabel(CBGPanelTitle(i), [UIFont systemFontOfSize:10 weight:UIFontWeightMedium], [UIColor whiteColor], NSTextAlignmentCenter);
            lb.tag = 9200;
            [item addSubview:lb];
            UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(onTabTap:)];
            [item addGestureRecognizer:tap];
            [_tabBar addSubview:item];
            [_tabItems addObject:item];
        }
        [self refreshTabAppearanceAnimated:NO];
    }
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width;
    CGFloat h = self.bounds.size.height;
    self.closeBtn.frame = CGRectMake(14, 14, 40, 40);
    self.titleLabel.frame = CGRectMake(60, 22, w - 120, 24);
    CGFloat contentH = h - 84;
    self.keypadContent.frame = CGRectMake(0, 0, w, contentH);
    self.displayLabel.frame = CGRectMake(30, 58, w - 60, 44);
    CGFloat disc = 72;
    CGFloat gx = (w - disc * 3) / 4.0;
    CGFloat startY = 122;
    CGFloat rowH = 88;
    for (NSUInteger i = 0; i < self.digitBtns.count; i++) {
        NSUInteger r = i / 3, c = i % 3;
        self.digitBtns[i].frame = CGRectMake(gx + c * (disc + gx), startY + r * rowH, disc, disc);
    }
    CGFloat rowY = 486;
    self.backspaceBtn.frame = CGRectMake(20, rowY, 56, 56);
    self.videoBtn.frame = CGRectMake(w - 20 - 56, rowY, 56, 56);
    self.callBtn.frame = CGRectMake((w - 176) / 2.0, rowY, 176, 56);
    self.listContent.frame = CGRectMake(0, 0, w, contentH);
    self.searchBox.frame = CGRectMake(16, 58, w - 32, 36);
    self.searchField.frame = CGRectMake(36, 0, w - 32 - 44, 36);
    self.tableView.frame = CGRectMake(0, 104, w, contentH - 108);
    self.emptyLabel.frame = CGRectMake(30, 200, w - 60, 60);
    self.tabBar.frame = CGRectMake(12, h - 74, w - 24, 62);
    CGFloat slot = (w - 24) / 4.0;
    for (NSUInteger i = 0; i < self.tabItems.count; i++) {
        UIView *item = self.tabItems[i];
        item.frame = CGRectMake(i * slot, 0, slot, 62);
        [item viewWithTag:9100].frame = CGRectMake(0, 7, slot, 24);
        [item viewWithTag:9200].frame = CGRectMake(0, 35, slot, 15);
    }
    [self positionHighlightAnimated:NO];
}
- (void)positionHighlightAnimated:(BOOL)animated {
    CGFloat slot = (self.bounds.size.width - 24) / 4.0;
    CGRect f = CGRectMake(self.currentTab * slot + 4.75, 8, slot - 9.5, 46);
    if (animated) {
        [UIView animateWithDuration:0.28 delay:0 usingSpringWithDamping:0.85 initialSpringVelocity:0.4 options:0 animations:^{ self.tabHighlight.frame = f; } completion:nil];
    } else {
        self.tabHighlight.frame = f;
    }
}
- (void)refreshTabAppearanceAnimated:(BOOL)animated {
    for (NSUInteger i = 0; i < self.tabItems.count; i++) {
        BOOL on = ((NSInteger)i == self.currentTab);
        UIImageView *gv = (UIImageView *)[self.tabItems[i] viewWithTag:9100];
        UILabel *lb = (UILabel *)[self.tabItems[i] viewWithTag:9200];
        NSArray<NSString *> *glyphs = @[@"star.fill", @"clock.fill", @"person.fill", @"square.grid.3x3.fill"];
        gv.image = CBGGlyph(glyphs[i], 19, on ? [UIColor whiteColor] : [UIColor colorWithWhite:1.0 alpha:0.55]);
        lb.textColor = on ? [UIColor whiteColor] : [UIColor colorWithWhite:1.0 alpha:0.55];
        lb.font = [UIFont systemFontOfSize:10 weight:on ? UIFontWeightBold : UIFontWeightMedium];
    }
    [self positionHighlightAnimated:animated];
}
- (void)selectTab:(NSInteger)tab {
    if (tab < 0 || tab > 3) return;
    BOOL changed = (tab != self.currentTab);
    self.currentTab = tab;
    self.titleLabel.text = CBGPanelTitle(tab);
    self.keypadContent.hidden = (tab != 3);
    self.listContent.hidden = (tab == 3);
    if (tab != 3) [self refilter];
    [self refreshTabAppearanceAnimated:changed];
    [self.delegate panelDidSwitchTab:tab];
}
- (void)onTabTap:(UITapGestureRecognizer *)g {
    NSInteger tab = g.view.tag - 9000;
    if (tab == self.currentTab) return;
    [self.searchField resignFirstResponder];
    [self selectTab:tab];
}
- (NSArray<CBGListItem *> *)itemsForCurrentTab {
    if (self.currentTab == 0) return self.itemsFav;
    if (self.currentTab == 1) return self.itemsRec;
    if (self.currentTab == 2) return self.itemsCon;
    return nil;
}
- (void)setItems:(NSArray<CBGListItem *> *)items forTab:(NSInteger)tab {
    if (tab == 0) self.itemsFav = items;
    else if (tab == 1) self.itemsRec = items;
    else if (tab == 2) self.itemsCon = items;
    if (tab == self.currentTab) [self refilter];
}
- (void)refilter {
    NSArray<CBGListItem *> *all = [self itemsForCurrentTab];
    NSString *q = [self.searchField.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    if (!all) {
        self.shownItems = @[];
        self.emptyLabel.text = @"Đang tải…";
    } else if (!q.length) {
        self.shownItems = all;
    } else {
        NSMutableArray<CBGListItem *> *out = [NSMutableArray array];
        for (CBGListItem *it in all) {
            if ([it.name rangeOfString:q options:NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch].location != NSNotFound ||
                [it.number rangeOfString:q options:NSCaseInsensitiveSearch].location != NSNotFound) {
                [out addObject:it];
            }
        }
        self.shownItems = out;
    }
    if (all && !self.shownItems.count) {
        self.emptyLabel.text = q.length ? @"Không tìm thấy kết quả nào"
            : (self.currentTab == 0 ? @"Chưa đọc được mục ưa thích nào\n(xem log [DATA] trong Cài đặt)"
            : (self.currentTab == 1 ? @"Chưa có cuộc gọi gần đây nào" : @"Chưa có liên hệ nào"));
    }
    self.emptyLabel.hidden = self.shownItems.count > 0;
    [self.tableView reloadData];
}
- (void)searchChanged { [self refilter]; }
- (BOOL)textFieldShouldBeginEditing:(UITextField *)textField {
    // Cua so noi cua SpringBoard phai la key window thi ban phim moi hien
    if (self.window && !self.window.isKeyWindow) {
        [self.window makeKeyWindow];
        CBGLog(@"Bang goi: da dua cua so noi thanh key window de hien ban phim tim kiem");
    }
    return YES;
}
- (BOOL)textFieldShouldReturn:(UITextField *)textField {
    [textField resignFirstResponder];
    return YES;
}
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)self.shownItems.count;
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    CBGPanelCell *cell = [tableView dequeueReusableCellWithIdentifier:@"cbgcell" forIndexPath:indexPath];
    CBGListItem *it = self.shownItems[(NSUInteger)indexPath.row];
    if (it.avatar) {
        cell.avatarView.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.18];
        [cell.avatarView setAvatar:it.avatar initials:it.initials gray:NO];
    } else {
        cell.avatarView.backgroundColor = [UIColor colorWithHue:it.hue saturation:0.55 brightness:0.72 alpha:1.0];
        [cell.avatarView setAvatar:nil initials:it.initials gray:NO];
    }
    cell.nameLabel.text = it.name;
    cell.nameLabel.textColor = it.missed ? CBGEndRed() : CBGTextPrimary();
    cell.subLabel.text = it.subText;
    __weak typeof(self) ws = self;
    cell.onCall = ^{ [ws.delegate panelCallNumber:it.number]; };
    return cell;
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    CBGListItem *it = self.shownItems[(NSUInteger)indexPath.row];
    [self.delegate panelCallNumber:it.number];
}
- (void)updateNumber:(NSString *)number {
    self.displayLabel.text = number.length ? number : @"Nhập số";
    self.displayLabel.textColor = number.length ? CBGTextPrimary() : CBGTextSecondary();
}
- (void)onDigit:(CBGDiscButton *)sender {
    NSString *d = sender.accessibilityLabel ?: @"";
    if (d.length) [self.delegate bubbleDialDigit:d];
}
- (void)onBackspace { [self.delegate bubbleDialBackspace]; }
- (void)onCall { [self.delegate bubbleDialCall]; }
- (void)onVideo { [self.delegate bubbleDialVideoCall]; }
- (void)onClose {
    [self.searchField resignFirstResponder];
    [self.delegate bubbleDialClose];
}
@end

// ===== Panel "Goi qua <app>" 342x520 (hien khi cham nut khoi dong luc dang o trong app chat) =====
@interface CBGAppCallView ()
@property (nonatomic, strong) UIButton *closeBtn;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *noteLabel;
@property (nonatomic, strong) UIButton *row0Btn;
@property (nonatomic, strong) UIButton *row1Btn;
@property (nonatomic, strong) UIButton *row2Btn;
@property (nonatomic, strong) UIButton *row3Btn;
@property (nonatomic, strong) UILabel *hintLabel;
@property (nonatomic, copy) NSString *appName;
@property (nonatomic, assign) BOOL partnerMode;
@end

@implementation CBGAppCallView
- (UIButton *)makeRowWithGlyph:(NSString *)glyph title:(NSString *)title action:(SEL)action {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
    [b setBackgroundImage:CBGAssetImage(@"pill_small_bg") forState:UIControlStateNormal];
    [b setImage:CBGGlyph(glyph, 20, [UIColor whiteColor]) forState:UIControlStateNormal];
    [b setTitle:[NSString stringWithFormat:@"  %@", title] forState:UIControlStateNormal];
    [b setTitleColor:CBGTextPrimary() forState:UIControlStateNormal];
    b.titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
    b.titleLabel.adjustsFontSizeToFitWidth = YES;
    b.titleLabel.minimumScaleFactor = 0.7;
    [b addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    [self addSubview:b];
    return b;
}
- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        [self buildGlassWithPlate:@"glass_expanded_bg" cap:41 radius:40];
        _closeBtn = [UIButton buttonWithType:UIButtonTypeCustom];
        [_closeBtn setBackgroundImage:CBGAssetImage(@"btn_disc_normal") forState:UIControlStateNormal];
        [_closeBtn setImage:CBGGlyph(@"chevron.down", 16, [UIColor whiteColor]) forState:UIControlStateNormal];
        [_closeBtn addTarget:self action:@selector(onClose) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:_closeBtn];
        _titleLabel = CBGLabel(@"Gọi qua app", [UIFont systemFontOfSize:20 weight:UIFontWeightSemibold], CBGTextPrimary(), NSTextAlignmentCenter);
        [self addSubview:_titleLabel];
        _noteLabel = CBGLabel(@"", [UIFont systemFontOfSize:13 weight:UIFontWeightRegular], CBGTextSecondary(), NSTextAlignmentCenter);
        _noteLabel.numberOfLines = 2;
        [self addSubview:_noteLabel];
        _row0Btn = [self makeRowWithGlyph:@"phone.fill" title:@"Mở tab Cuộc gọi" action:@selector(onRow0)];
        _row1Btn = [self makeRowWithGlyph:@"message.fill" title:@"Mở danh sách chat" action:@selector(onRow1)];
        _row2Btn = [self makeRowWithGlyph:@"phone.arrow.up.right.fill" title:@"Quay số điện thoại (SIM)" action:@selector(onRow2)];
        _row3Btn = [self makeRowWithGlyph:@"phone.arrow.up.right.fill" title:@"Quay số điện thoại (SIM)" action:@selector(onRow3)];
        _row3Btn.hidden = YES;
        _hintLabel = CBGLabel(@"Ở màn hình chính hoặc app khác, nút khởi động mở thẳng bàn phím quay số SIM.", [UIFont systemFontOfSize:12 weight:UIFontWeightRegular], CBGTextSecondary(), NSTextAlignmentCenter);
        _hintLabel.numberOfLines = 2;
        [self addSubview:_hintLabel];
    }
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width;
    self.closeBtn.frame = CGRectMake(14, 14, 40, 40);
    self.titleLabel.frame = CGRectMake(24, 58, w - 48, 26);
    self.noteLabel.frame = CGRectMake(30, 90, w - 60, 36);
    if (self.partnerMode) {
        self.row0Btn.frame = CGRectMake(18, 148, w - 36, 60);
        self.row1Btn.frame = CGRectMake(18, 222, w - 36, 60);
        self.row2Btn.frame = CGRectMake(18, 296, w - 36, 60);
        self.row3Btn.frame = CGRectMake(18, 370, w - 36, 60);
    } else {
        self.row0Btn.frame = CGRectMake(18, 160, w - 36, 64);
        self.row1Btn.frame = CGRectMake(18, 238, w - 36, 64);
        self.row2Btn.frame = CGRectMake(18, 316, w - 36, 64);
    }
    self.hintLabel.frame = CGRectMake(30, 452, w - 60, 32);
}
- (void)configureWithAppName:(NSString *)name primaryTitle:(NSString *)primaryTitle {
    [self configureWithAppName:name primaryTitle:primaryTitle partnerName:nil];
}
- (void)configureWithAppName:(NSString *)name primaryTitle:(NSString *)primaryTitle partnerName:(NSString *)partnerName {
    self.appName = name;
    self.partnerMode = (partnerName.length > 0);
    self.titleLabel.text = [NSString stringWithFormat:@"Gọi qua %@", name];
    if (self.partnerMode) {
        self.noteLabel.text = [NSString stringWithFormat:@"Đang chat với %@ trong %@ — bấm là gọi thẳng qua %@.", partnerName, name, name];
        [self.row0Btn setImage:CBGGlyph(@"phone.fill", 20, [UIColor whiteColor]) forState:UIControlStateNormal];
        [self.row0Btn setTitle:[NSString stringWithFormat:@"  Gọi thoại cho %@", partnerName] forState:UIControlStateNormal];
        [self.row1Btn setImage:CBGGlyph(@"video.fill", 20, [UIColor whiteColor]) forState:UIControlStateNormal];
        [self.row1Btn setTitle:[NSString stringWithFormat:@"  Gọi video cho %@", partnerName] forState:UIControlStateNormal];
        [self.row2Btn setImage:CBGGlyph(@"message.fill", 20, [UIColor whiteColor]) forState:UIControlStateNormal];
        [self.row2Btn setTitle:[NSString stringWithFormat:@"  %@", primaryTitle] forState:UIControlStateNormal];
        self.row3Btn.hidden = NO;
    } else {
        self.noteLabel.text = [NSString stringWithFormat:@"Cuộc gọi chạy trong %@ — chọn 1 dòng, bong bóng tiếp quản khi cuộc gọi bắt đầu.", name];
        [self.row0Btn setImage:CBGGlyph(@"phone.fill", 20, [UIColor whiteColor]) forState:UIControlStateNormal];
        [self.row0Btn setTitle:[NSString stringWithFormat:@"  %@", primaryTitle] forState:UIControlStateNormal];
        [self.row1Btn setImage:CBGGlyph(@"message.fill", 20, [UIColor whiteColor]) forState:UIControlStateNormal];
        [self.row1Btn setTitle:@"  Mở danh sách chat" forState:UIControlStateNormal];
        [self.row2Btn setImage:CBGGlyph(@"phone.arrow.up.right.fill", 20, [UIColor whiteColor]) forState:UIControlStateNormal];
        [self.row2Btn setTitle:@"  Quay số điện thoại (SIM)" forState:UIControlStateNormal];
        self.row3Btn.hidden = YES;
    }
    [self setNeedsLayout];
}
- (void)onRow0 { [self.delegate bubbleAppCallRow:0]; }
- (void)onRow1 { [self.delegate bubbleAppCallRow:1]; }
- (void)onRow2 { [self.delegate bubbleAppCallRow:2]; }
- (void)onRow3 { [self.delegate bubbleAppCallRow:3]; }
- (void)onClose { [self.delegate bubbleAppCallClose]; }
@end
