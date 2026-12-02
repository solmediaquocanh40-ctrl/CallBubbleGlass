// CallBubble Glass 1.3.9 — doc du lieu that cua may cho bang goi 4 muc.
// Nguyen tac: moi nguon deu co log [DATA]; nguon nao chua chac thi DO + ghi lai bang chung,
// khong doan. Loi o bat ky nguon nao chi lam tab do trong, khong anh huong phan con lai.
#import "CBGData.h"
#import "CBGCommon.h"
#import <Contacts/Contacts.h>
#import <sqlite3.h>

@implementation CBGListItem
@end

static CGFloat CBGHueForString(NSString *s) {
    NSUInteger h = 5381;
    for (NSUInteger i = 0; i < s.length; i++) h = ((h << 5) + h) + [s characterAtIndex:i];
    return (CGFloat)(h % 360) / 360.0;
}

static NSString *CBGInitialsFor(NSString *name, NSString *fallback) {
    NSString *n = [name stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    if (!n.length) return fallback.length ? [fallback substringToIndex:1].uppercaseString : @"?";
    NSArray<NSString *> *parts = [n componentsSeparatedByCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    NSString *first = parts.firstObject.length ? [parts.firstObject substringToIndex:1] : @"";
    NSString *last = (parts.count > 1 && parts.lastObject.length) ? [parts.lastObject substringToIndex:1] : @"";
    NSString *ini = [[first stringByAppendingString:last] uppercaseString];
    return ini.length ? ini : @"?";
}

// Giai so -> ten/anh tu Danh ba (store da duoc cap quyen). Cache theo so chuan hoa (chi giu so).
static NSString *CBGDigitsOnly(NSString *s) {
    NSCharacterSet *keep = [NSCharacterSet characterSetWithCharactersInString:@"0123456789+"];
    NSMutableString *out = [NSMutableString string];
    for (NSUInteger i = 0; i < s.length; i++) {
        unichar c = [s characterAtIndex:i];
        if ([keep characterIsMember:c]) [out appendString:[NSString stringWithCharacters:&c length:1]];
    }
    return out;
}

static NSDictionary *CBGResolveContact(CNContactStore *store, NSString *number, NSMutableDictionary *cache) {
    NSString *key = CBGDigitsOnly(number);
    if (!key.length) return nil;
    NSDictionary *hit = cache[key];
    if (hit) return hit.count ? hit : nil;
    NSDictionary *found = nil;
    @try {
        CNPhoneNumber *pn = [CNPhoneNumber phoneNumberWithStringValue:number];
        NSPredicate *pred = [CNContact predicateForContactsMatchingPhoneNumber:pn];
        NSArray *keys = @[CNContactGivenNameKey, CNContactFamilyNameKey, CNContactThumbnailImageDataKey, CNContactImageDataKey];
        NSArray<CNContact *> *cs = [store unifiedContactsMatchingPredicate:pred keysToFetch:keys error:nil];
        if (cs.count) {
            CNContact *c = cs.firstObject;
            NSString *nm = [[@[c.givenName ?: @"", c.familyName ?: @""] componentsJoinedByString:@" "] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
            NSMutableDictionary *d = [NSMutableDictionary dictionary];
            if (nm.length) d[@"name"] = nm;
            NSData *img = c.thumbnailImageData ?: c.imageData;
            if (img) { UIImage *ui = [UIImage imageWithData:img]; if (ui) d[@"avatar"] = ui; }
            found = d;
        }
    } @catch (NSException *e) {}
    cache[key] = found ?: @{};
    return found;
}

#pragma mark - Danh ba (Contacts framework)

void CBGLoadContactsItems(CBGDataDone done) {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        CNContactStore *store = [[CNContactStore alloc] init];
        [store requestAccessForEntityType:CNEntityTypeContacts completionHandler:^(BOOL granted, NSError *error) {
            if (!granted) {
                CBGLog(@"[DATA] Danh ba: KHONG co quyen truy cap (%@)", error.localizedDescription ?: @"bi tu choi");
                done(@[], @"khong co quyen Danh ba");
                return;
            }
            NSArray *keys = @[CNContactGivenNameKey, CNContactFamilyNameKey, CNContactPhoneNumbersKey, CNContactThumbnailImageDataKey, CNContactImageDataKey];
            CNContactFetchRequest *req = [[CNContactFetchRequest alloc] initWithKeysToFetch:keys];
            NSMutableArray<CBGListItem *> *items = [NSMutableArray array];
            NSError *err = nil;
            [store enumerateContactsWithFetchRequest:req error:&err usingBlock:^(CNContact *c, BOOL *stop) {
                NSString *nm = [[@[c.givenName ?: @"", c.familyName ?: @""] componentsJoinedByString:@" "] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
                for (CNLabeledValue<CNPhoneNumber *> *lv in c.phoneNumbers) {
                    NSString *num = lv.value.stringValue;
                    if (!num.length) continue;
                    CBGListItem *it = [[CBGListItem alloc] init];
                    it.name = nm.length ? nm : num;
                    it.number = num;
                    it.subText = num;
                    NSData *img = c.thumbnailImageData ?: c.imageData;
                    it.avatar = img ? [UIImage imageWithData:img] : nil;
                    it.initials = CBGInitialsFor(it.name, num);
                    it.hue = CBGHueForString(it.name);
                    [items addObject:it];
                    break; // 1 so chinh / lien he cho gon
                }
            }];
            [items sortUsingComparator:^NSComparisonResult(CBGListItem *a, CBGListItem *b) {
                return [a.name localizedCaseInsensitiveCompare:b.name];
            }];
            CBGLog(@"[DATA] Danh ba: doc duoc %lu muc", (unsigned long)items.count);
            done(items, [NSString stringWithFormat:@"%lu lien he", (unsigned long)items.count]);
        }];
    });
}

#pragma mark - Gan day (CallHistory.storedata qua sqlite3)

static NSString *CBGTimeTextForDate(NSDate *d) {
    static NSDateFormatter *hm, *dm;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        hm = [[NSDateFormatter alloc] init]; hm.dateFormat = @"HH:mm";
        dm = [[NSDateFormatter alloc] init]; dm.dateFormat = @"dd/MM";
    });
    NSCalendar *cal = [NSCalendar currentCalendar];
    NSString *day = [cal isDateInToday:d] ? @"Hôm nay" : ([cal isDateInYesterday:d] ? @"Hôm qua" : [dm stringFromDate:d]);
    return [NSString stringWithFormat:@"%@ · %@", [hm stringFromDate:d], day];
}

void CBGLoadRecentsItems(CBGDataDone done) {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        NSArray<NSString *> *paths = @[
            @"/var/mobile/Library/CallHistoryDB/CallHistory.storedata",
            @"/var/jb/var/mobile/Library/CallHistoryDB/CallHistory.storedata",
            @"/var/mobile/Library/CallHistoryDB/CallHistory.db",
        ];
        sqlite3 *db = NULL;
        NSString *usedPath = nil;
        for (NSString *p in paths) {
            int orc = sqlite3_open_v2(p.UTF8String, &db, SQLITE_OPEN_READONLY, NULL);
            if (orc == SQLITE_OK) { usedPath = p; break; }
            // 1.3.9: ghi MA LOI sqlite (ban cu im lang nen khong ket luan duoc nguyen nhan)
            CBGLog(@"[DATA] mo DB that bai tai %@: rc=%d (%s)", p, orc, db ? sqlite3_errmsg(db) : "khong co handle");
            if (db) { sqlite3_close(db); db = NULL; }
        }
        if (!db) {
            // Thu them che do immutable (bo qua khoa WAL) truoc khi bo cuoc
            {
                NSString *uri = @"file:/var/mobile/Library/CallHistoryDB/CallHistory.storedata?immutable=1";
                int urc = sqlite3_open_v2(uri.UTF8String, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, NULL);
                if (urc == SQLITE_OK) { usedPath = @"immutable:CallHistory.storedata"; }
                else { CBGLog(@"[DATA] mo DB immutable that bai: rc=%d (%s)", urc, db ? sqlite3_errmsg(db) : "?"); if (db) { sqlite3_close(db); db = NULL; } }
            }
            if (!db) {
                CBGLog(@"[DATA] Gan day: KHONG mo duoc CallHistory DB (da thu %lu duong dan + immutable)", (unsigned long)paths.count);
                done(@[], @"khong mo duoc CallHistory DB");
                return;
            }
            CBGLog(@"[DATA] mo duoc CallHistory DB qua immutable");
        }
        // Doc ten cot that cua ZCALLRECORD truoc (bang chung cho vong sau neu thieu cot)
        NSMutableArray<NSString *> *cols = [NSMutableArray array];
        sqlite3_stmt *st = NULL;
        if (sqlite3_prepare_v2(db, "SELECT * FROM ZCALLRECORD LIMIT 0", -1, &st, NULL) == SQLITE_OK) {
            int n = sqlite3_column_count(st);
            for (int i = 0; i < n; i++) {
                const char *cn = sqlite3_column_name(st, i);
                if (cn) [cols addObject:[NSString stringWithUTF8String:cn]];
            }
        }
        if (st) sqlite3_finalize(st);
        CBGLog(@"[DATA] Gan day: mo %@ — cot ZCALLRECORD: %@", usedPath.lastPathComponent, [cols componentsJoinedByString:@","]);
        NSMutableArray<CBGListItem *> *items = [NSMutableArray array];
        CNContactStore *store = [[CNContactStore alloc] init];
        NSMutableDictionary *cache = [NSMutableDictionary dictionary];
        if (sqlite3_prepare_v2(db, "SELECT * FROM ZCALLRECORD ORDER BY ZDATE DESC LIMIT 80", -1, &st, NULL) == SQLITE_OK) {
            NSMutableDictionary<NSString *, NSNumber *> *idx = [NSMutableDictionary dictionary];
            int n = sqlite3_column_count(st);
            for (int i = 0; i < n; i++) {
                const char *cn = sqlite3_column_name(st, i);
                if (cn) idx[[NSString stringWithUTF8String:cn]] = @(i);
            }
            while (sqlite3_step(st) == SQLITE_ROW) {
                NSString *addr = nil;
                if (idx[@"ZADDRESS"]) {
                    const unsigned char *t = sqlite3_column_text(st, idx[@"ZADDRESS"].intValue);
                    if (t) addr = [NSString stringWithUTF8String:(const char *)t];
                }
                if (!addr.length) continue;
                double zdate = idx[@"ZDATE"] ? sqlite3_column_double(st, idx[@"ZDATE"].intValue) : 0;
                int answered = idx[@"ZANSWERED"] ? sqlite3_column_int(st, idx[@"ZANSWERED"].intValue) : 1;
                int originated = idx[@"ZORIGINATED"] ? sqlite3_column_int(st, idx[@"ZORIGINATED"].intValue) : 0;
                double dur = idx[@"ZDURATION"] ? sqlite3_column_double(st, idx[@"ZDURATION"].intValue) : 0;
                NSDate *date = zdate > 0 ? [NSDate dateWithTimeIntervalSinceReferenceDate:zdate] : nil;
                CBGListItem *it = [[CBGListItem alloc] init];
                it.number = addr;
                it.missed = (!answered && !originated);
                NSDictionary *c = CBGResolveContact(store, addr, cache);
                it.name = c[@"name"] ?: addr;
                it.avatar = c[@"avatar"];
                it.initials = CBGInitialsFor(it.name, addr);
                it.hue = CBGHueForString(addr);
                NSString *when = date ? CBGTimeTextForDate(date) : @"";
                NSString *state = it.missed ? @"Cuộc gọi nhỡ" : (originated ? @"Cuộc gọi đi" : (dur >= 60 ? [NSString stringWithFormat:@"%d phút", (int)(dur / 60)] : @"Cuộc gọi đến"));
                it.subText = when.length ? [NSString stringWithFormat:@"%@ · %@", state, when] : state;
                [items addObject:it];
            }
            sqlite3_finalize(st);
        } else {
            CBGLog(@"[DATA] Gan day: SELECT ZCALLRECORD loi: %s", sqlite3_errmsg(db));
        }
        sqlite3_close(db);
        CBGLog(@"[DATA] Gan day: doc duoc %lu muc", (unsigned long)items.count);
        done(items, [NSString stringWithFormat:@"%lu cuoc goi gan day", (unsigned long)items.count]);
    });
}

#pragma mark - Ua thich (do nguon: prefs MobilePhone truoc, DB sau)

void CBGLoadFavoritesItems(CBGDataDone done) {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        NSMutableArray<CBGListItem *> *items = [NSMutableArray array];
        NSMutableArray<NSString *> *tried = [NSMutableArray array];
        // Nguon 1: CFPreferences cua app Dien thoai (khoa Favorites)
        id fav = nil;
        @try {
            fav = (__bridge_transfer id)CFPreferencesCopyAppValue(CFSTR("Favorites"), CFSTR("com.apple.mobilephone"));
        } @catch (NSException *e) {}
        [tried addObject:[NSString stringWithFormat:@"prefs com.apple.mobilephone/Favorites -> %@", fav ? NSStringFromClass([fav class]) : @"nil"]];
        CNContactStore *store = [[CNContactStore alloc] init];
        NSMutableDictionary *cache = [NSMutableDictionary dictionary];
        if ([fav isKindOfClass:[NSArray class]]) {
            for (id entry in (NSArray *)fav) {
                if (![entry isKindOfClass:[NSDictionary class]]) continue;
                NSDictionary *d = (NSDictionary *)entry;
                NSString *num = d[@"value"] ?: d[@"number"] ?: d[@"address"] ?: d[@"phoneNumber"];
                if (![num isKindOfClass:[NSString class]] || !num.length) continue;
                CBGListItem *it = [[CBGListItem alloc] init];
                it.number = num;
                NSDictionary *c = CBGResolveContact(store, num, cache);
                id rawName = d[@"name"];
                it.name = ([rawName isKindOfClass:[NSString class]] && [rawName length]) ? rawName : (c[@"name"] ?: num);
                it.avatar = c[@"avatar"];
                it.subText = num;
                it.initials = CBGInitialsFor(it.name, num);
                it.hue = CBGHueForString(num);
                [items addObject:it];
            }
        }
        // Nguon 2 (neu nguon 1 rong): liet ke bang co chu FAVORITE trong CallHistory DB de vong sau dung
        if (!items.count) {
            sqlite3 *db = NULL;
            if (sqlite3_open_v2("/var/mobile/Library/CallHistoryDB/CallHistory.storedata", &db, SQLITE_OPEN_READONLY, NULL) == SQLITE_OK) {
                sqlite3_stmt *st = NULL;
                if (sqlite3_prepare_v2(db, "SELECT name FROM sqlite_master WHERE type='table'", -1, &st, NULL) == SQLITE_OK) {
                    NSMutableArray<NSString *> *tables = [NSMutableArray array];
                    while (sqlite3_step(st) == SQLITE_ROW) {
                        const unsigned char *t = sqlite3_column_text(st, 0);
                        if (t) [tables addObject:[NSString stringWithUTF8String:(const char *)t]];
                    }
                    sqlite3_finalize(st);
                    [tried addObject:[NSString stringWithFormat:@"bang trong CallHistory DB: %@", [tables componentsJoinedByString:@","]]];
                }
                sqlite3_close(db);
            } else {
                [tried addObject:@"khong mo duoc CallHistory DB de liet ke bang"];
                if (db) sqlite3_close(db);
            }
        }
        CBGLog(@"[DATA] Ua thich: %lu muc. Da thu: %@", (unsigned long)items.count, [tried componentsJoinedByString:@" | "]);
        done(items, items.count ? [NSString stringWithFormat:@"%lu muc ua thich", (unsigned long)items.count]
                                : @"chua tim thay nguon Ua thich (xem log [DATA])");
    });
}
