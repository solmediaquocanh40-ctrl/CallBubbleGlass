// CallBubble Glass 1.3.9 — lop du lieu cho bang goi 4 muc (Ua thich / Gan day / Danh ba)
// Moi loader chay o hang doi nen, tra ket qua qua block (block duoc goi o hang doi nen —
// nguoi nhan tu dispatch ve main). "note" la dong mo ta nguon/ket qua de ghi log doi chieu.
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface CBGListItem : NSObject
@property (nonatomic, copy) NSString *name;       // ten hien thi (da giai ten tu Danh ba neu co)
@property (nonatomic, copy) NSString *number;     // so dien thoai tho (de goi)
@property (nonatomic, copy) NSString *subText;    // Danh ba: so; Gan day: gio + trang thai
@property (nonatomic, assign) BOOL missed;        // cuoc goi nho (Gan day) -> ten mau do
@property (nonatomic, strong, nullable) UIImage *avatar; // nil = dung vong chu cai dau
@property (nonatomic, copy) NSString *initials;
@property (nonatomic, assign) CGFloat hue;        // 0..1 — mau nen vong chu cai dau
@end

typedef void (^CBGDataDone)(NSArray<CBGListItem *> *items, NSString *note);

void CBGLoadContactsItems(CBGDataDone done);
void CBGLoadRecentsItems(CBGDataDone done);
void CBGLoadFavoritesItems(CBGDataDone done);

NS_ASSUME_NONNULL_END
