// CallBubble Glass — agent trong tien trinh app chat (v2)
// CHI QUAN SAT + DO: dump class/method ung vien cua goi, moc QUAN SAT cua goi Zalo
// (kiem chu ky truoc khi moc, goi ham goc nguyen ven) — khong sua hanh vi cua app,
// khong dung vao co che cua ZUS (popup xac nhan goi van chay nhu cu).
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

void CBGInAppStart(void);
void CBGPhoneProbeStart(void); // 1.3.9: agent DO trong app Dien thoai (tim class hien thi USSD)

NS_ASSUME_NONNULL_END
