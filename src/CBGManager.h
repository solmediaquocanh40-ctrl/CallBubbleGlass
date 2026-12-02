// CallBubble Glass 1.2.0 — bo nao: nghe CallKit, do nguon/kha nang cuoc goi, dieu khien bong bong
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface CBGManager : NSObject
+ (instancetype)shared;
- (void)start; // idempotent — goi nhieu lan khong sao
@end

NS_ASSUME_NONNULL_END
