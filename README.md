# CallBubble Glass 1.2.2 — source tweak

1.2.2: sửa lỗi KHÔNG HIỆN GÌ của 1.2.1 trên máy anh — log cho thấy manager chạy đúng hết (báo đã hiện nút khởi động, đã hiện bong bóng gọi đến lúc 17:04) nhưng màn hình trống: lỗi ở tầng kết xuất cửa sổ, không phải logic. Ba sửa: (1) cửa sổ nổi gắn UIWindowScene đang active của SpringBoard (iOS 16 chạy theo scene; bản cũ tạo cửa sổ trần không scene), (2) nâng windowLevel 1200 → 5000, (3) cảm biến tiệm cận chỉ ẩn cửa sổ khi đang có cuộc gọi + tự mở lại cửa sổ nếu phát hiện bị ẩn. Thêm log chẩn đoán hình học cửa sổ ("Cua so noi: ..." và "Kiem tra cua so sau 1.5s: ...") để lần test tới chốt được nguyên nhân nếu vẫn chưa hiện.
1.2.1: sửa lỗi build prefs của 1.2.0 — `specifierWithID:` không có trong header PSListController của SDK Theos; ô hiện giá trị thanh kéo giờ duyệt `self.specifiers` khớp identifier. Phần tweak chính của 1.2.0 đã biên dịch + link + ký sạch cả arm64 lẫn arm64e (kèm CBGInApp.m mới).
1.2.0 (v2 HOÀN CHỈNH cho Zalo — thay thế 1.1.0, khỏi cần build 1.1.0): agent trong Zalo theo dõi màn hình chat (BaseChatTVC + công thức trích mã đoạn chat đã chứng minh qua ZUS) và công bố người đang chat qua file trạng thái; panel mở trong lúc đang chat 1-1 ở Zalo hiện 4 dòng: "Gọi thoại cho <tên>", "Gọi video cho <tên>", "Mở Zalo để gọi", "Quay số điện thoại (SIM)". Bấm gọi → SpringBoard ghi file lệnh + bắn Darwin notification → agent kiểm lệnh (tươi ≤30s, nonce chưa dùng, id khớp người đang chat, không phải nhóm) rồi gọi qua IMP mới nhất của cửa ZLCallManager trên instance bắt được từ lần gọi thật (cổng xác nhận của ZUS vẫn chạy nếu đang bật). Chat nhóm → panel về dạng đường tắt như cũ. Messenger: agent vẫn dò/dump (chưa có bằng chứng cửa gọi Messenger trong bất kỳ log nào của anh — không móc mò).
1.1.0 (v2 bước 1 — nền + dò trong app): dylib nạp thêm vào Messenger + Zalo; agent trong app CHỈ QUAN SÁT + DÒ (dump class/method ứng viên của gọi, dò VC đang mở, móc QUAN SÁT cửa gọi Zalo có kiểm chữ ký + gọi hàm gốc nguyên vẹn — popup xác nhận gọi của ZUS không bị ảnh hưởng). Nút gọi thẳng trong app làm ở bước 2 theo bằng chứng log bản này trả về.
1.0.4: sửa lỗi build của 1.0.3 — 2 mảng chuỗi trong CBGViews.m (bàn phím DTMF + quay số) khai thiếu generics, subscript trả `id` nên chấm `.length` bị lỗi; đã khai `NSArray<NSString *> *`.
1.0.3: nút khởi động theo ngữ cảnh app — đang ở trong Messenger/Zalo/WhatsApp/Telegram thì mở panel "Gọi qua <app>" (deep link vào tab Cuộc gọi/danh sách chat của app, không được thì mở thẳng app; dòng cuối mới là quay số SIM); ở màn hình chính/app khác thì mở thẳng bàn phím quay số SIM như trước.
1.0.2: sửa 6 lỗi build của 1.0.1 (CXCall phía nghe không có `remoteHandle`/`isVideo` trong header → số người gọi + cờ video chuyển sang dò TUCall/KVC; hằng DTMF đúng tên là `CXPlayDTMFCallActionTypeSingleTone`).
1.0.1: thêm **nút khởi động + bàn phím quay số** để chủ động gọi — 1.0.0 chỉ hiện bong bóng khi đã có cuộc gọi, thiếu hẳn đường gọi đi từ bong bóng.

Package: `com.anhdang.callbubbleglass` · Thiết kế gốc: `../README-THIET-KE.md` · Asset: `layout/Library/CallBubbleGlass.bundle/` (18 asset × @2x/@3x, lấy từ bộ thiết kế v1.3)

## Cách build (GitHub Actions)

1. Đẩy trọn cây này lên repo (đừng thiếu thư mục nào — đặc biệt `layout/`, `prefs/`, `src/`).
2. File workflow đã có sẵn trong cây ở `.github/workflows/build.yml` (bản rời kèm theo: `build-1.2.2.yml` — nếu repo chưa có thì chép vào đúng đường đó).
3. Mỗi lần sửa code phải **commit mới** rồi mới chạy build — nút Re-run chỉ chạy lại workflow của commit cũ.
4. Workflow có 3 job: **rootful** (make trần, không scheme), **rootless** (Theos gốc + scheme rootless), **roothide** (fork roothide/theos + scheme roothide). Cả 3 đều cài `ldid` trước khi build, chạy trên `macos-latest`.

## Cấu trúc

- `Tweak.x` — hook SpringBoard, khởi động CBGManager (có đường dự phòng tự khởi động sau 2 giây).
- `src/CBGLog.m` — prefs (domain `com.anhdang.callbubbleglass`), log `/var/mobile/Documents/CallBubbleGlass.log` (O_APPEND, tự cắt 2 MB), nạp asset từ bundle.
- `src/CBGManager.m` — CXCallObserver nghe mọi cuộc gọi CallKit; nguồn + khả năng cuộc gọi dò qua TUCall ở runtime (có dự phòng + ghi log); gửi hành động bằng CXCallController (Nghe/Cúp/Tắt tiếng/Giữ máy/DTMF); máy trạng thái 5 nấc + quạt 3 nút; kéo thả + hít mép + nhớ vị trí từng trạng thái; cảm biến tiệm cận ẩn bong bóng khi áp tai.
- `src/CBGViews.m` — toàn bộ view: gọi đến, mini cuộc gọi thứ 2, thẻ lớn (lưới nút động theo khả năng), bàn phím DTMF, thanh gọn, pill giờ, đầu tròn, đầu mép, tab mép, quạt. Kính = asset PNG + đúng 1 lớp blur runtime + tint theo slider.
- `prefs/` — trang Cài đặt (mẫu ChargeGuard: không link framework Preferences, entry đóng gói 2 lớp: `layout/` ở gốc + `after-stage` từ `prefs/entry.plist`).

## Phần CHƯA kiểm chứng trên máy (v1 — cần test thật)

- Dò nguồn/khả năng qua TUCall: log sẽ in `provider=` và dòng "Kha nang do duoc" — nếu trống, nút ẩn/hiện chạy theo dự phòng theo loại nguồn (SIM = đủ, VoIP = không DTMF).
- Loa ngoài qua `TUCallCenter setSpeakerEnabled:` và danh sách đường tiếng qua `routeList`/`pickRoute:` — đều dò runtime, không được thì log ghi rõ.
- Cửa sổ bong bóng (level 5000 + gan scene) nổi trên màn hình gọi gốc của InCallService.
- Avatar/tên từ Danh bạ (quyền truy cập trong SpringBoard).
- Khúc xạ displacement: v1 dùng đường đã chứng minh (blur + bão hoà) theo đúng dự phòng trong bản thiết kế; khúc xạ chờ kiểm chứng riêng.

## Checklist test trên máy (iPhone 12 Pro, iOS 16.3.1)

0. Chưa có cuộc gọi: nút khởi động có hiện ở mép phải không? (a) Ở màn hình chính, chạm → bàn phím quay số SIM mở? Nhập số → Gọi: cuộc gọi có bắt đầu không (log dòng "Goi di tu bong bong")? Nếu log báo lỗi CallKit thì app Điện thoại có mở với số sẵn không? (b) Đang ở trong Messenger, chạm nút → panel "Gọi qua Messenger" mở? (log dòng "Nut khoi dong: app phia truoc = ...") Bấm "Mở tab Cuộc gọi" → nhảy đúng tab Cuộc gọi của Messenger hay chỉ mở app? (log dòng "Panel app: mo ... -> OK/LOI") Bấm "Quay số điện thoại (SIM)" → bàn phím SIM mở? Thử tương tự trong Zalo.
1. Cài .deb → respring.
2. Gọi SIM đến: bong bóng gọi đến hiện? Nghe/Cúp từ bong bóng chạy không?
3. Đang gọi: thẻ lớn đủ 6 nút? Bàn phím DTMF bấm số lẻ được không? Giữ máy hiện dải cam không?
4. Thu nhỏ: đầu tròn + pill; chạm lên từng nấc; kéo vào mép về nút mép; ấn giữ đầu tròn ra quạt 3 nút.
5. Gọi Messenger/Zalo: chip đúng app không? (log dòng "Cuoc goi moi: nguon=...") — lưới còn 5 nút, không Bàn phím?
6. Áp tai: bong bóng ẩn không?
7. **Dò trong app (v2):** (a) Mở Zalo → vào 1 cuộc chat → gọi thoại cho người đó NHƯ BÌNH THƯỜNG (popup xác nhận của ZUS vẫn phải hiện như cũ — nếu mất popup thì báo ngay). Log phải có dòng "[InApp-Zalo] CUA GOI CHAY (chi quan sat...)" kèm userId đã che + callType, và dòng "[InApp-Zalo] dang chat voi: ...". (b) Mở Messenger → vào 1 cuộc chat → chạm nút khởi động của bong bóng (agent tự dò: log có khối "[InApp] === DO/QUET" + "VC dang mo: ..."). (c) Mở Zalo 1 lần và để yên ~10 giây (agent tự dò 1 lần lúc mở app). Xong gửi log về.
8. **Gọi thẳng Zalo (mới ở 1.2.2):** đang chat 1-1 trong Zalo → chạm nút khởi động → panel có hiện 2 dòng "Gọi thoại cho <tên>" / "Gọi video cho <tên>" không? Bấm "Gọi thoại" → cuộc gọi Zalo có bắt đầu đúng người đó không? (log: "LENH GOI TU PANEL" rồi "CUA GOI CHAY"; nếu cổng ZUS đang bật, popup xác nhận hiện trước — bấm Gọi ở popup là đúng thiết kế). Thử cả "Gọi video": nếu video mà thành thoại (hoặc ngược lại) thì báo em — số callType trong log các cuộc gọi thật sẽ chỉ đúng quy ước. Vào chat NHÓM → panel phải KHÔNG có 2 dòng gọi thẳng.
9. Gửi lại file `CallBubbleGlass.log` (Cài đặt → CallBubble Glass → Nhật ký → Chia sẻ) để đối chiếu.
