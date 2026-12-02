# CallBubble Glass 1.0.2 — source tweak

1.0.2: sửa 6 lỗi build của 1.0.1 (CXCall phía nghe không có `remoteHandle`/`isVideo` trong header → số người gọi + cờ video chuyển sang dò TUCall/KVC; hằng DTMF đúng tên là `CXPlayDTMFCallActionTypeSingleTone`).
1.0.1: thêm **nút khởi động + bàn phím quay số** để chủ động gọi — 1.0.0 chỉ hiện bong bóng khi đã có cuộc gọi, thiếu hẳn đường gọi đi từ bong bóng.

Package: `com.anhdang.callbubbleglass` · Thiết kế gốc: `../README-THIET-KE.md` · Asset: `layout/Library/CallBubbleGlass.bundle/` (18 asset × @2x/@3x, lấy từ bộ thiết kế v1.3)

## Cách build (GitHub Actions)

1. Đẩy trọn cây này lên repo (đừng thiếu thư mục nào — đặc biệt `layout/`, `prefs/`, `src/`).
2. File workflow đã có sẵn trong cây ở `.github/workflows/build.yml` (bản rời kèm theo: `build-1.0.2.yml` — nếu repo chưa có thì chép vào đúng đường đó).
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
- Cửa sổ bong bóng (level 1200) nổi trên màn hình gọi gốc của InCallService.
- Avatar/tên từ Danh bạ (quyền truy cập trong SpringBoard).
- Khúc xạ displacement: v1 dùng đường đã chứng minh (blur + bão hoà) theo đúng dự phòng trong bản thiết kế; khúc xạ chờ kiểm chứng riêng.

## Checklist test trên máy (iPhone 12 Pro, iOS 16.3.1)

0. Chưa có cuộc gọi: nút khởi động có hiện ở mép phải không? Chạm → bàn phím quay số mở? Nhập số → Gọi: cuộc gọi có bắt đầu không (log dòng "Goi di tu bong bong")? Nếu log báo lỗi CallKit thì app Điện thoại có mở với số sẵn không?
1. Cài .deb → respring.
2. Gọi SIM đến: bong bóng gọi đến hiện? Nghe/Cúp từ bong bóng chạy không?
3. Đang gọi: thẻ lớn đủ 6 nút? Bàn phím DTMF bấm số lẻ được không? Giữ máy hiện dải cam không?
4. Thu nhỏ: đầu tròn + pill; chạm lên từng nấc; kéo vào mép về nút mép; ấn giữ đầu tròn ra quạt 3 nút.
5. Gọi Messenger/Zalo: chip đúng app không? (log dòng "Cuoc goi moi: nguon=...") — lưới còn 5 nút, không Bàn phím?
6. Áp tai: bong bóng ẩn không?
7. Gửi lại file `CallBubbleGlass.log` (Cài đặt → CallBubble Glass → Nhật ký → Chia sẻ) để đối chiếu.
