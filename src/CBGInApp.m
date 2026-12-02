// CallBubble Glass — CBGInApp: agent trong Messenger + Zalo (v2).
// Zalo: theo doi man hinh chat (BaseChatTVC — cong thuc trich ma doan chat da chung minh
// qua ZUS), cong bo nguoi dang chat cho SpringBoard, nhan lenh goi va goi THANG qua cua
// ZLCallManager.callWithUserId:withCallType:withSource: (cua that, encoding v40@0:8@16q24q32
// trong log may anh). Messenger: chi do/dump (chua co bang chung cua goi trong bat ky log nao).
// Nguyen tac: moi moc deu kiem chu ky truoc, goi ham goc NGUYEN VEN; moc quan sat cua goi
// khong giu/khong sua — popup xac nhan goi cua ZUS tiep tuc chay nhu cu.
#import "CBGInApp.h"
#import "CBGCommon.h"
#import <UIKit/UIKit.h>
#import <CallKit/CallKit.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <string.h>

static NSString *gHostBundleID;
static NSDate *gLastDump;

// Trang thai Zalo
static id gZaloMgrInstance;              // instance ZLCallManager bat duoc tu lan goi that gan nhat
static IMP gOrigZaloCallDoor = NULL;
static long long gLastSource = 0;        // source cua lan goi that gan nhat (dung lai cho lenh goi tu panel)
static NSString *gCurrentChatID;
static NSString *gCurrentChatName;
static BOOL gCurrentChatIsGroup;
static NSString *gLastNonce;

static dispatch_queue_t CBGInAppQueue(void) {
    static dispatch_queue_t q;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ q = dispatch_queue_create("com.anhdang.callbubbleglass.inapp", DISPATCH_QUEUE_SERIAL); });
    return q;
}

static BOOL CBGIsZalo(void) { return [gHostBundleID isEqualToString:@"vn.com.vng.zingalo"]; }

#pragma mark - Dump class/method ung vien cua goi

static BOOL CBGNameIsCallCandidate(NSString *name) {
    NSString *low = name.lowercaseString;
    if ([low containsString:@"callback"] || [low containsString:@"recall"]) return NO;
    if (CBGIsZalo()) {
        if (!([name hasPrefix:@"ZL"] || [name hasPrefix:@"ZA"])) return NO;
        return [low containsString:@"call"];
    }
    return [low containsString:@"call"] || [low containsString:@"rtc"] || [low containsString:@"voip"];
}

static void CBGDumpMethodList(Class cls, BOOL classMethods, NSString *clsName, int *budget) {
    Class src = classMethods ? object_getClass(cls) : cls;
    unsigned int count = 0;
    Method *methods = class_copyMethodList(src, &count);
    CBGLog(@"  [InApp] %@ %@ — %u method:", classMethods ? @"class (meta)" : @"class", clsName, count);
    (*budget)--;
    for (unsigned int i = 0; i < count && *budget > 0; i++) {
        const char *enc = method_getTypeEncoding(methods[i]);
        CBGLog(@"    %s %@  (%s)", classMethods ? "+" : "-", NSStringFromSelector(method_getName(methods[i])), enc ?: "?");
        (*budget)--;
    }
    if (methods) free(methods);
}

static void CBGDumpCandidateClasses(void) {
    int budget = 600; // tran dong log cho 1 lan dump (co ghi ro khi cham tran)
    if (CBGIsZalo()) {
        CBGLog(@"  [InApp] — uu tien: ZLCallManager (cua goi that da chung minh) —");
        Class mgr = NSClassFromString(@"ZLCallManager");
        CBGDumpMethodList(mgr, NO, @"ZLCallManager", &budget);
        CBGDumpMethodList(mgr, YES, @"ZLCallManager", &budget); // class method: tim duong lay instance (shared...)
    }
    unsigned int total = 0;
    Class *classes = objc_copyClassList(&total);
    NSMutableArray<NSString *> *priority = [NSMutableArray array];
    NSMutableArray<NSString *> *rest = [NSMutableArray array];
    for (unsigned int i = 0; i < total; i++) {
        NSString *n = NSStringFromClass(classes[i]);
        if (!CBGNameIsCallCandidate(n)) continue;
        if (CBGIsZalo() && [n isEqualToString:@"ZLCallManager"]) continue;
        NSString *low = n.lowercaseString;
        if ([low containsString:@"manager"] || [low containsString:@"handler"] || [low containsString:@"rtc"] || [low containsString:@"voip"]) {
            [priority addObject:n];
        } else {
            [rest addObject:n];
        }
    }
    if (classes) free(classes);
    [priority sortUsingSelector:@selector(compare:)];
    [rest sortUsingSelector:@selector(compare:)];
    CBGLog(@"  [InApp] tong ung vien: %lu class (uu tien %lu, con lai %lu)",
           (unsigned long)(priority.count + rest.count), (unsigned long)priority.count, (unsigned long)rest.count);
    for (NSString *n in priority) {
        if (budget <= 0) { CBGLog(@"  [InApp] ... da cham tran 600 dong dump, dung lai"); return; }
        CBGDumpMethodList(NSClassFromString(n), NO, n, &budget);
    }
    for (NSString *n in rest) {
        if (budget <= 0) { CBGLog(@"  [InApp] ... da cham tran 600 dong dump, dung lai"); return; }
        CBGDumpMethodList(NSClassFromString(n), NO, n, &budget);
    }
}

#pragma mark - Do view controller dang mo (du phong khi khong bat duoc man hinh chat)

static void CBGProbeTopViewController(void) {
    @try {
        UIWindow *keyWin = nil;
        for (UIScene *s in [UIApplication sharedApplication].connectedScenes) {
            if ([s isKindOfClass:[UIWindowScene class]] && s.activationState == UISceneActivationStateForegroundActive) {
                for (UIWindow *w in ((UIWindowScene *)s).windows) {
                    if (w.isKeyWindow) { keyWin = w; break; }
                }
            }
            if (keyWin) break;
        }
        UIViewController *top = keyWin.rootViewController;
        for (int i = 0; i < 8 && top; i++) {
            if (top.presentedViewController) { top = top.presentedViewController; continue; }
            if ([top isKindOfClass:[UINavigationController class]]) { top = ((UINavigationController *)top).visibleViewController; continue; }
            if ([top isKindOfClass:[UITabBarController class]]) { top = ((UITabBarController *)top).selectedViewController; continue; }
            break;
        }
        if (!top) { CBGLog(@"  [InApp] VC dang mo: khong do duoc (khong co key window)"); return; }
        CBGLog(@"  [InApp] VC dang mo: %@", NSStringFromClass([top class]));
    } @catch (NSException *e) {
        CBGLog(@"  [InApp] do VC loi: %@", e.name);
    }
}

#pragma mark - Trich nguoi dang chat (cong thuc ZUS da chung minh tren may anh)

static id CBGKVC(id obj, NSString *key) {
    if (!obj || !key) return nil;
    @try { return [obj valueForKey:key]; } @catch (NSException *e) { return nil; }
}

// Trich tu VC man hinh chat: doi tuong giu cuoc tro chuyen -> ma nguoi/ten/nhom
static BOOL CBGCaptureChat(id vc, NSString **outID, NSString **outName, BOOL *outGroup) {
    @try {
        id objs[8];
        int n = 0;
        objs[n++] = vc;
        const char *holderKeys[] = {"conversationModel", "chatEntity", "entity", "talkEntity", "conversation", "model"};
        for (int i = 0; i < 6 && n < 8; i++) {
            id o = CBGKVC(vc, @(holderKeys[i]));
            if (o && o != vc) objs[n++] = o;
        }
        NSArray<NSString *> *idKeys = @[@"threadId", @"conversationId", @"chatId", @"threadID", @"zaloId", @"uid", @"userId", @"id"];
        NSArray<NSString *> *nameKeys = @[@"displayName", @"displayname", @"name", @"contactName", @"title"];
        for (int i = 0; i < n; i++) {
            id o = objs[i];
            if (!o) continue;
            NSString *foundId = nil;
            for (NSString *k in idKeys) {
                id v = CBGKVC(o, k);
                if ([v isKindOfClass:[NSString class]] && [(NSString *)v length]) { foundId = v; break; }
                if ([v isKindOfClass:[NSNumber class]]) { foundId = [(NSNumber *)v stringValue]; break; }
            }
            if (!foundId) continue;
            NSString *foundName = nil;
            for (NSString *k in nameKeys) {
                id v = CBGKVC(o, k);
                if ([v isKindOfClass:[NSString class]] && [(NSString *)v length]) { foundName = v; break; }
            }
            *outID = foundId;
            *outName = foundName;
            *outGroup = [NSStringFromClass([o class]) containsString:@"Group"];
            return YES;
        }
    } @catch (NSException *e) {
        CBGLog(@"[InApp-Zalo] trich nguoi dang chat loi: %@", e.name);
    }
    return NO;
}

static void CBGPublishChatState(void) {
    NSDictionary *st;
    if (gCurrentChatID.length) {
        st = @{@"app": @"zalo", @"userId": gCurrentChatID, @"name": gCurrentChatName ?: @"",
               @"isGroup": @(gCurrentChatIsGroup), @"ts": @([[NSDate date] timeIntervalSince1970])};
    } else {
        st = @{@"app": @"zalo", @"userId": @"", @"name": @"", @"isGroup": @NO,
               @"ts": @([[NSDate date] timeIntervalSince1970])};
    }
    [st writeToFile:CBGStateFilePath() atomically:YES];
}

// Moc viewWillAppear:/viewWillDisappear: cua BaseChatTVC (kiem chu ky truoc, goc chay truoc)
static void (*gOrigChatAppear)(id, SEL, BOOL) = NULL;
static void (*gOrigChatDisappear)(id, SEL, BOOL) = NULL;

static void CBGChatWillAppear(id self, SEL _cmd, BOOL animated) {
    if (gOrigChatAppear) gOrigChatAppear(self, _cmd, animated);
    @try {
        NSString *uid = nil, *name = nil;
        BOOL isGroup = NO;
        if (CBGCaptureChat(self, &uid, &name, &isGroup) && uid.length) {
            BOOL changed = ![uid isEqualToString:gCurrentChatID];
            gCurrentChatID = [uid copy];
            gCurrentChatName = [name copy];
            gCurrentChatIsGroup = isGroup;
            CBGPublishChatState();
            if (changed) {
                CBGLog(@"[InApp-Zalo] dang chat voi: %@ (id=%@, nhom=%@) — da cong bo cho panel",
                       name ?: @"(khong ten)", CBGMaskedHandle(uid), isGroup ? @"CO" : @"KHONG");
            }
        }
    } @catch (NSException *e) { }
}

static void CBGChatWillDisappear(id self, SEL _cmd, BOOL animated) {
    if (gOrigChatDisappear) gOrigChatDisappear(self, _cmd, animated);
    @try {
        if (gCurrentChatID.length) {
            CBGLogD(@"[InApp-Zalo] roi man hinh chat (%@) — xoa trang thai cong bo", gCurrentChatName ?: @"");
            gCurrentChatID = nil;
            gCurrentChatName = nil;
            gCurrentChatIsGroup = NO;
            CBGPublishChatState();
        }
    } @catch (NSException *e) { }
}

static BOOL CBGViewAppearSigOK(Method m) {
    if (!m) return NO;
    if (method_getNumberOfArguments(m) != 3) return NO;
    char ret[8] = {0};
    method_getReturnType(m, ret, sizeof(ret));
    char a2[8] = {0};
    method_getArgumentType(m, 2, a2, sizeof(a2));
    return ret[0] == 'v' && (a2[0] == 'B' || a2[0] == 'c');
}

static void CBGInstallChatTracker(void) {
    @try {
        Class cls = NSClassFromString(@"BaseChatTVC");
        if (!cls) { CBGLog(@"[InApp-Zalo] khong thay BaseChatTVC -> khong theo doi man hinh chat"); return; }
        Method ma = class_getInstanceMethod(cls, @selector(viewWillAppear:));
        Method md = class_getInstanceMethod(cls, @selector(viewWillDisappear:));
        if (CBGViewAppearSigOK(ma)) {
            gOrigChatAppear = (void (*)(id, SEL, BOOL))method_getImplementation(ma);
            method_setImplementation(ma, (IMP)CBGChatWillAppear);
            CBGLog(@"[InApp-Zalo] da moc theo doi man hinh chat (viewWillAppear: — goc chay truoc, chi doc trang thai)");
        } else {
            CBGLog(@"[InApp-Zalo] viewWillAppear: chu ky lech -> KHONG MOC (an toan)");
        }
        if (CBGViewAppearSigOK(md)) {
            gOrigChatDisappear = (void (*)(id, SEL, BOOL))method_getImplementation(md);
            method_setImplementation(md, (IMP)CBGChatWillDisappear);
        }
    } @catch (NSException *e) {
        CBGLog(@"[InApp-Zalo] moc theo doi chat loi: %@ — bo qua", e.name);
    }
}

#pragma mark - Moc QUAN SAT cua goi Zalo + bat instance

static void CBGZaloCallDoor(id self, SEL _cmd, id userId, long long callType, long long source) {
    @try {
        if (self && !gZaloMgrInstance) {
            gZaloMgrInstance = self;
            CBGLog(@"[InApp-Zalo] da bat duoc instance ZLCallManager (dung cho lenh goi tu panel)");
        }
        gLastSource = source;
        NSString *uidDesc = @"(nil)";
        if ([userId isKindOfClass:[NSString class]]) uidDesc = CBGMaskedHandle((NSString *)userId);
        else if (userId) uidDesc = NSStringFromClass([userId class]);
        CBGLog(@"[InApp-Zalo] CUA GOI CHAY (chi quan sat — cho qua nguyen ven): userId=%@, callType=%lld, source=%lld",
               uidDesc, callType, source);
    } @catch (NSException *e) { }
    if (gOrigZaloCallDoor) {
        ((void (*)(id, SEL, id, long long, long long))gOrigZaloCallDoor)(self, _cmd, userId, callType, source);
    }
}

static BOOL CBGIsIntegerEncoding(char c) { return c && strchr("cislqCISLQ", c) != NULL; }

static void CBGInstallZaloDoorObserver(void) {
    @try {
        Class cls = NSClassFromString(@"ZLCallManager");
        if (!cls) { CBGLog(@"[InApp-Zalo] khong thay class ZLCallManager -> khong moc"); return; }
        SEL sel = NSSelectorFromString(@"callWithUserId:withCallType:withSource:");
        Method m = class_getInstanceMethod(cls, sel);
        BOOL isClassMethod = NO;
        if (!m) { m = class_getClassMethod(cls, sel); isClassMethod = (m != NULL); }
        if (!m) { CBGLog(@"[InApp-Zalo] ZLCallManager khong co cua callWithUserId:withCallType:withSource: -> khong moc"); return; }
        const char *enc = method_getTypeEncoding(m);
        unsigned nargs = method_getNumberOfArguments(m);
        char ret[16] = {0}, a2[16] = {0}, a3[16] = {0}, a4[16] = {0};
        method_getReturnType(m, ret, sizeof(ret));
        if (nargs == 5) {
            method_getArgumentType(m, 2, a2, sizeof(a2));
            method_getArgumentType(m, 3, a3, sizeof(a3));
            method_getArgumentType(m, 4, a4, sizeof(a4));
        }
        BOOL sigOK = (nargs == 5) && ret[0] == 'v' && a2[0] == '@' && CBGIsIntegerEncoding(a3[0]) && CBGIsIntegerEncoding(a4[0]);
        CBGLog(@"[InApp-Zalo] cua goi (%@ method): encoding=%s, tham so=%u, tra ve=%s, args=%s/%s/%s -> chu ky %@",
               isClassMethod ? @"class" : @"instance", enc ?: "?", nargs, ret, a2, a3, a4,
               sigOK ? @"KHOP — moc quan sat" : @"LECH — KHONG MOC (an toan)");
        if (!sigOK) return;
        gOrigZaloCallDoor = method_getImplementation(m);
        method_setImplementation(m, (IMP)CBGZaloCallDoor);
        CBGLog(@"[InApp-Zalo] da moc QUAN SAT cua goi (goi ham goc nguyen ven — ZUS popup xac nhan khong bi anh huong)");
    } @catch (NSException *e) {
        CBGLog(@"[InApp-Zalo] moc quan sat loi: %@ — bo qua, app chay binh thuong", e.name);
    }
}

#pragma mark - Thuc thi lenh goi thang tu panel (chi Zalo)

static id CBGResolveZaloManager(void) {
    if (gZaloMgrInstance) return gZaloMgrInstance;
    Class cls = NSClassFromString(@"ZLCallManager");
    if (!cls) return nil;
    // Du phong: thu cac class method lay instance quen thuoc (kiem chung loai tra ve)
    for (NSString *acc in @[@"sharedManager", @"sharedInstance", @"shared", @"defaultManager", @"manager"]) {
        SEL s = NSSelectorFromString(acc);
        if ([cls respondsToSelector:s]) {
            @try {
                id inst = ((id (*)(id, SEL))objc_msgSend)((id)cls, s);
                if ([inst isKindOfClass:cls]) {
                    CBGLog(@"[InApp-Zalo] lay instance qua +[%@ %@]", @"ZLCallManager", acc);
                    gZaloMgrInstance = inst;
                    return inst;
                }
            } @catch (NSException *e) { }
        }
    }
    return nil;
}

static void CBGExecuteCallRequest(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        @try {
            NSDictionary *req = [NSDictionary dictionaryWithContentsOfFile:CBGCallFilePath()];
            [[NSFileManager defaultManager] removeItemAtPath:CBGCallFilePath() error:nil];
            if (!req) { CBGLog(@"[InApp-Zalo] lenh goi: khong doc duoc file lenh -> bo qua"); return; }
            NSString *uid = req[@"userId"];
            BOOL video = [req[@"video"] boolValue];
            NSString *nonce = req[@"nonce"];
            double ts = [req[@"ts"] doubleValue];
            double age = [[NSDate date] timeIntervalSince1970] - ts;
            if (!uid.length || !nonce.length || age < 0 || age > 30.0) {
                CBGLog(@"[InApp-Zalo] lenh goi: KHONG HOP LE (uid=%@, tuoi lenh=%.0fs) -> bo qua",
                       uid.length ? @"co" : @"thieu", age);
                return;
            }
            if ([nonce isEqualToString:gLastNonce]) {
                CBGLog(@"[InApp-Zalo] lenh goi: nonce trung (da chay) -> bo qua");
                return;
            }
            if (!CBGAppEnabled(gHostBundleID)) {
                CBGLog(@"[InApp-Zalo] lenh goi: Zalo dang TAT trong Cai dat > Ung dung ap dung -> HUY");
                return;
            }
            // An toan: chi goi khi van dang o trong dung cuoc chat do
            if (![uid isEqualToString:gCurrentChatID]) {
                CBGLog(@"[InApp-Zalo] lenh goi: id khong khop nguoi dang chat (%@ vs %@) -> HUY (an toan)",
                       CBGMaskedHandle(uid), gCurrentChatID ? CBGMaskedHandle(gCurrentChatID) : @"(khong o trong chat)");
                return;
            }
            if (gCurrentChatIsGroup) {
                CBGLog(@"[InApp-Zalo] lenh goi: day la chat NHOM — cua goi 1-1 khong dung cho nhom -> HUY");
                return;
            }
            id mgr = CBGResolveZaloManager();
            if (!mgr) {
                CBGLog(@"[InApp-Zalo] lenh goi: chua co instance ZLCallManager (hay goi thu 1 cuoc Zalo binh thuong truoc de agent bat instance) -> HUY");
                return;
            }
            gLastNonce = [nonce copy];
            // Goi qua IMP MOI NHAT cua method (ton trong moi moc dang xep tren no, ke ca cong ZUS)
            Class cls = NSClassFromString(@"ZLCallManager");
            SEL sel = NSSelectorFromString(@"callWithUserId:withCallType:withSource:");
            Method m = class_getInstanceMethod(cls, sel);
            IMP imp = m ? method_getImplementation(m) : gOrigZaloCallDoor;
            if (!imp) { CBGLog(@"[InApp-Zalo] lenh goi: khong lay duoc IMP cua goi -> HUY"); return; }
            long long callType = video ? 1 : 0; // quy uoc lam viec: 0 = thoai, 1 = video (doi chieu dong CUA GOI CHAY trong log)
            CBGLog(@"[InApp-Zalo] LENH GOI TU PANEL: goi %@ cho %@ (callType=%lld, source=%lld = source lan goi that gan nhat)",
                   video ? @"VIDEO" : @"THOAI", CBGMaskedHandle(uid), callType, gLastSource);
            ((void (*)(id, SEL, id, long long, long long))imp)(mgr, sel, uid, callType, gLastSource);
        } @catch (NSException *e) {
            CBGLog(@"[InApp-Zalo] lenh goi loi: %@ — bo qua", e.name);
        }
    });
}

static void CBGCallCallback(CFNotificationCenterRef center, void *observer, CFStringRef name, const void *object, CFDictionaryRef userInfo) {
    CBGExecuteCallRequest();
}

#pragma mark - Che giao dien goi mac dinh cua app (1.3.8)

// Ly do: agent InCallService chi che duoc man hinh goi HE THONG (SIM). Man hinh goi cua
// Messenger/Zalo nam trong chinh app — phai che ngay trong app nay: khi dang co cuoc goi,
// tim VC duoc PRESENT co ten ung vien goi (call/rtc/voip) va tat alpha cua view cua no.
// Bong bong o SpringBoard la be mat dieu khien duy nhat; bam Video/avatar o bong bong thi
// SpringBoard gui thong bao showappui -> hien lai ngay + tam dung che 20 giay.
static UIView *gHiddenCallView;
static CGFloat gHiddenOrigAlpha = 1.0;
static NSDate *gSuppressSuspendUntil;
static BOOL gAppCallActive;
static BOOL gNoCandidateLogged;

// Trang thai cuoc goi doc bang POLLING (1.3.8): ban delegate viet sai ten selector
// (callObserverDidChange: khong ton tai — dung la callObserver:callChanged:) va SDK
// moi khong cho gan .delegate -> build chet 2 loi. Manager phia SpringBoard thuc te
// cung dang chay bang polling .calls, nen o day gop vao tick 1 giay san co.
static CXCallObserver *gAppUICallObserver;

static UIWindow *CBGAppKeyWindow(void) {
    for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
        if (![scene isKindOfClass:[UIWindowScene class]]) continue;
        UIWindowScene *ws = (UIWindowScene *)scene;
        for (UIWindow *w in ws.windows) if (w.isKeyWindow) return w;
        if (ws.windows.count) return ws.windows.firstObject;
    }
    return nil;
}

static void CBGRestoreAppCallUI(NSString *why) {
    if (!gHiddenCallView) return;
    UIView *v = gHiddenCallView;
    gHiddenCallView = nil;
    if (v.window) {
        v.alpha = gHiddenOrigAlpha;
        CBGLog(@"[APP-UI] hien lai giao dien goi cua app (%@)", why);
    } else {
        CBGLog(@"[APP-UI] view goi da bien mat khoi cay — bo trang thai che (%@)", why);
    }
}

static NSDate *gGateCheckedAt;
static BOOL gGateEnabled = YES;
static void CBGSuppressTick(void) {
    {   // Poll trang thai cuoc goi (thay delegate — xem ghi chu 1.3.8 o tren)
        BOOL active = NO;
        for (CXCall *c in gAppUICallObserver.calls) if (!c.hasEnded) active = YES;
        if (active != gAppCallActive) {
            gAppCallActive = active;
            gNoCandidateLogged = NO;
            CBGLog(@"[APP-UI] trang thai cuoc goi (nhin tu trong app): %@", active ? @"DANG CO" : @"KHONG CO");
        }
    }
    // Danh sach chon app (1.3.8): app nay bi TAT trong Cai dat thi agent khong che gi ca.
    // Doc lai toi da 5 giay/lan (invalidate cache) de bat thay doi gan nhu ngay.
    if (!gGateCheckedAt || [[NSDate date] timeIntervalSinceDate:gGateCheckedAt] > 5.0) {
        gGateCheckedAt = [NSDate date];
        CBGPrefsInvalidateCache();
        BOOL en = CBGAppEnabled(gHostBundleID);
        if (en != gGateEnabled) {
            gGateEnabled = en;
            CBGLog(@"[APP-UI] Cai dat > Ung dung ap dung: %@ = %@", gHostBundleID, en ? @"BAT" : @"TAT");
        }
    }
    if (!gGateEnabled) { CBGRestoreAppCallUI(@"ung dung dang TAT trong Cai dat"); return; }
    if (gSuppressSuspendUntil && [[NSDate date] compare:gSuppressSuspendUntil] == NSOrderedAscending) {
        CBGRestoreAppCallUI(@"tam dung — nguoi dung dang xem app");
        return;
    }
    if (!gAppCallActive) { CBGRestoreAppCallUI(@"het cuoc goi"); return; }
    if (gHiddenCallView) {
        if (!gHiddenCallView.window) gHiddenCallView = nil; // view chet giua chung — tim lai o tick sau
        else return;
    }
    UIWindow *win = CBGAppKeyWindow();
    UIViewController *vc = win.rootViewController;
    NSMutableArray<NSString *> *seen = [NSMutableArray array];
    UIViewController *topCandidate = nil;
    while (vc.presentedViewController) {
        vc = vc.presentedViewController;
        NSString *cn = NSStringFromClass([vc class]);
        [seen addObject:cn];
        if (CBGNameIsCallCandidate(cn)) topCandidate = vc;
    }
    if (topCandidate && topCandidate.view && topCandidate.view.superview) {
        gHiddenCallView = topCandidate.view;
        gHiddenOrigAlpha = topCandidate.view.alpha;
        topCandidate.view.alpha = 0.0;
        CBGLog(@"[APP-UI] CHE giao dien goi cua app: %@ (chuoi present: %@)",
               NSStringFromClass([topCandidate class]), [seen componentsJoinedByString:@" > "]);
    } else if (!gNoCandidateLogged) {
        gNoCandidateLogged = YES;
        CBGLog(@"[APP-UI] dang co cuoc goi nhung chua thay VC goi duoc present (present: %@) — chua che gi ca",
               seen.count ? [seen componentsJoinedByString:@" > "] : @"(khong co)");
    }
}

static void CBGShowAppUICallback(CFNotificationCenterRef center, void *observer, CFStringRef name, const void *object, CFDictionaryRef userInfo) {
    dispatch_async(dispatch_get_main_queue(), ^{
        gSuppressSuspendUntil = [[NSDate date] dateByAddingTimeInterval:20.0];
        CBGRestoreAppCallUI(@"nguoi dung bam mo app tu bong bong");
        CBGLog(@"[APP-UI] tam dung che 20 giay (mo app xem video/dieu khien)");
    });
}

static void CBGStartAppUISuppression(void) {
    gAppUICallObserver = [[CXCallObserver alloc] init]; // khong delegate — tick 1 giay poll .calls
    BOOL active = NO;
    for (CXCall *c in gAppUICallObserver.calls) if (!c.hasEnded) active = YES;
    gAppCallActive = active;
    CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), NULL, CBGShowAppUICallback,
                                    CFSTR("com.anhdang.callbubbleglass/showappui"), NULL,
                                    CFNotificationSuspensionBehaviorDeliverImmediately);
    [NSTimer scheduledTimerWithTimeInterval:1.0 repeats:YES block:^(NSTimer *t) { CBGSuppressTick(); }];
    CBGLog(@"[APP-UI] che giao dien goi cua app: SAN SANG (dang co cuoc goi: %@)", active ? @"CO" : @"KHONG");
}

#pragma mark - Kich hoat do + khoi dong

static void CBGRunProbe(NSString *why) {
    dispatch_async(CBGInAppQueue(), ^{
        if (gLastDump && [[NSDate date] timeIntervalSinceDate:gLastDump] < 10.0) {
            CBGLogD(@"[InApp] bo qua lan do (%@) — moi do cach day <10 giay", why);
            return;
        }
        gLastDump = [NSDate date];
        CBGLog(@"[InApp] === DO/QUET (%@) trong %@ ===", why, gHostBundleID);
        @try { CBGDumpCandidateClasses(); } @catch (NSException *e) { CBGLog(@"  [InApp] dump loi: %@", e.name); }
        dispatch_async(dispatch_get_main_queue(), ^{ CBGProbeTopViewController(); });
    });
}

static void CBGProbeCallback(CFNotificationCenterRef center, void *observer, CFStringRef name, const void *object, CFDictionaryRef userInfo) {
    CBGRunProbe(@"lenh tu SpringBoard (cham nut khoi dong)");
}

void CBGInAppStart(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        gHostBundleID = [[[NSBundle mainBundle] bundleIdentifier] copy];
        CBGLogSessionHeader();
        CBGLog(@"[InApp] Agent v2 nap vao %@", gHostBundleID);
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), NULL, CBGProbeCallback,
                                        (__bridge CFStringRef)CBGProbeNotification, NULL,
                                        CFNotificationSuspensionBehaviorDeliverImmediately);
        if (CBGIsZalo()) {
            CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), NULL, CBGCallCallback,
                                            (__bridge CFStringRef)CBGCallNotification, NULL,
                                            CFNotificationSuspensionBehaviorDeliverImmediately);
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                CBGInstallZaloDoorObserver();
                CBGInstallChatTracker();
            });
        }
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(6.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            CBGRunProbe(@"tu do 1 lan luc mo app");
        });
        dispatch_async(dispatch_get_main_queue(), ^{ CBGStartAppUISuppression(); });
    });
}

#pragma mark - Agent DO trong app Dien thoai (USSD) — 1.3.9

// Muc dich: ket qua *101# do app Dien thoai tu hien popup den; dump SpringBoard chi thay
// class GUI ma (CXSendMMIOrUSSDCodeAction), khong thay class HIEN THI. Agent nay chi DO:
// quet class chua "ussd"/"mmi" trong tien trinh com.apple.mobilephone + liet ke method
// lien quan. KHONG hook, KHONG sua hanh vi — bang chung cho vong lam USSD tren kinh.
static void CBGPhoneProbeScan(void) {
    unsigned int total = 0;
    Class *classes = objc_copyClassList(&total);
    NSMutableArray<NSString *> *hits = [NSMutableArray array];
    for (unsigned int i = 0; i < total; i++) {
        NSString *n = NSStringFromClass(classes[i]);
        NSString *low = [n lowercaseString];
        if ([low containsString:@"ussd"] || [low containsString:@"mmi"]) [hits addObject:n];
    }
    if (classes) free(classes);
    [hits sortUsingSelector:@selector(localizedCaseInsensitiveCompare:)];
    CBGLog(@"[USSD-PROBE] tim thay %lu class chua ussd/mmi trong app Dien thoai", (unsigned long)hits.count);
    int budget = 240;
    for (NSString *n in hits) {
        CBGLog(@"[USSD-PROBE] class: %@", n);
        Class cls = NSClassFromString(n);
        unsigned int mc = 0;
        Method *ms = class_copyMethodList(cls, &mc);
        for (unsigned int i = 0; i < mc && budget > 0; i++) {
            NSString *sel = NSStringFromSelector(method_getName(ms[i]));
            NSString *low = [sel lowercaseString];
            if ([low containsString:@"ussd"] || [low containsString:@"mmi"] || [low containsString:@"response"] || [low containsString:@"alert"]) {
                CBGLog(@"[USSD-PROBE]   %@ :: %@", n, sel);
                budget--;
            }
        }
        if (ms) free(ms);
    }
    if (!hits.count) CBGLog(@"[USSD-PROBE] khong co class ussd/mmi — se mo rong tu khoa o vong sau");
}

void CBGPhoneProbeStart(void) {
    CBGLog(@"[USSD-PROBE] agent trong app Dien thoai khoi dong (chi do USSD, khong hook)");
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ CBGPhoneProbeScan(); });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(8.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ CBGPhoneProbeScan(); });
}
