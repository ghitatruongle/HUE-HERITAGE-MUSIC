# CHANGELOG — HUE HERITAGE MUSIC

## 0.0.10-beta (2027-01-02)

> Phát hành truy cập sớm **0.0.10-beta**: giao diện ngày lễ (**Mặc định / Tết Dương lịch / Tết Âm lịch**) do Admin trưởng bật thủ công toàn máy chủ · thiết kế lại ba chủ đề & bố cục chung · thống kê lượt truy cập theo giờ Việt Nam (`daily_visits`) cho Admin/Cộng tác viên · gợi ý nghe lại AI (`review_quarter`) trên máy chấm thử nghiệm **`ghm_vocal_v1_preview_yin_ai73_v1`** · chính sách phiên web 48 giờ / ứng dụng cài đặt không hết hạn kèm siết chống giả mạo header trình duyệt.

- Admin và worker xem lượt truy cập hôm nay, 7 ngày qua và tổng cộng trong Tổng quan theo giờ Việt Nam (`POST /api/system/visit`, bảng `daily_visits`, giới hạn tần suất phía server).
- Admin trưởng chọn giao diện Mặc định, Tết Dương lịch hoặc Tết Âm lịch trong Tổng quan (`PATCH /api/admin/holiday-theme`, `require_admin_fresh`). Màu chủ đạo, điều hướng, nút và lời chúc trên trang chủ thay đổi theo lựa chọn, giữ nguyên chế độ sáng hoặc tối của từng thiết bị; tách trạng thái và chặn phản hồi trễ khi đổi máy chủ trong `FeatureFlagsProvider`.
- Thiết kế lại ba chủ đề và bố cục chung trên trang chủ (tranh sông Hương, tháp Phước Duyên, lối tắt tự chia cột), căn phải cụm trạng thái/tài khoản trên màn rộng và gỡ mục mở trên điện thoại khỏi màn hình tải.
- Cập nhật máy chấm thử nghiệm sang `ghm_vocal_v1_preview_yin_ai73_v1`: điểm vẫn do YIN + Viterbi + DTW tính, bổ sung gợi ý nghe lại AI (`review_quarter`) khi tệp trọng số `vocal-yin-73-e14.npz` tồn tại và khớp SHA-256 (giữ RMVPE/MERT ở phạm vi nghiên cứu ngoại tuyến).
- Siết kiểm tra phiên đăng nhập: web mặc định 48 giờ (kiểm lại khi quay lại từ nền cách ít nhất 5 phút), chặn giả mạo `X-Hue-Client: native-app` từ trình duyệt kèm `Origin` hoặc `Sec-Fetch-*` (gồm `Sec-Fetch-Dest`/`Sec-Fetch-User`), từ chối `expires` âm và giữ `expires = 0` cho ứng dụng cài đặt (áp cho mọi vai trò theo quyết định chủ dự án).

## 0.0.10-alpha (2026-12-30)

> Phát hành truy cập sớm **0.0.10-alpha**: mở đăng ký không cần mã mời · tự cấp tư cách **`users-beta`** cho mã mời hợp lệ từ `31/12/2026 00:00` giờ Việt Nam (`2026-12-30T17:00:00Z`) · dừng mã khẩn cấp (DB, tệp và cấu hình) và xác thực lại khi xóa mã · bộ chọn máy chấm **YIN + Viterbi + DTW (`ghm_vocal_v1_preview_yin_v1`)** cạnh máy chấm hiện hành (`classic` / `dsp_v2`) kèm công tắc Admin · sửa đối xứng phân đoạn & cổng chất lượng chấm hát · tăng độ bền AI Engine & Cover.

### 1 — Tài khoản, đăng ký mở & `users-beta` (`A-14`, `A-15`)
- `server/app/api/auth.py`, `admin.py`, `crud.py`, `models.py`, `session.py`, `config.py`, `setup_admin.py`, `login_screen.dart`, `settings_screen.dart`, `account_manager_section.dart`, `invite_manager_section.dart`: bỏ bắt buộc mã mời khi đăng ký (thiếu/rỗng mã tạo tài khoản `user` thường); chặn tên admin trưởng trong đăng ký công khai kể cả trên DB trống và tách thiết lập quản trị ra CLI `server/tools/setup_admin.py`
- Mã mời hợp lệ dùng khi đăng ký từ mốc `2026-12-30T17:00:00Z` tự cấp `is_beta = true` (tách riêng với vai trò `user`/`worker`/`admin`) trong cùng giao dịch tạo tài khoản và trừ lượt, kèm bảng lịch sử `beta_audit_logs`
- Cộng tác viên (`worker`) đang hoạt động được tạo mã mời (`require_staff`) và trực tiếp cấp/thu hồi riêng tư cách `users-beta` trên tài khoản `user` thường qua `PATCH /api/auth/users/{user_id}/beta`; lọc danh sách theo `beta`/`q`
- Admin trưởng dừng mã khẩn cấp trước hạn (hỗ trợ cả mã DB, tệp và cấu hình qua bảng `revoked_invite_codes`, giữ nguyên lịch sử và tư cách đã cấp) và xóa mã đều yêu cầu `require_admin_fresh` kết hợp `runWithAdminReauth` phía Flutter

### 2 — Học hát Ca Huế: Sửa chấm điểm, Bộ chọn máy chấm & YIN + DTW (`A-08 B1`, `A-13`, `A-15`, `A-17`, `A-18`)
- `compare_service.py`, `local_lesson_engine.dart`, `lessons.py`, `lesson.dart`, `compare_result.dart`: sửa bất đối xứng phân đoạn nốt tham chiếu/người hát trên server, đồng bộ Dart bỏ gập quãng tám ở `freestyle`, đóng rò rỉ điểm khi `score_valid = false`, bổ sung cổng từ chối `reversed_phrase` / `reference_bleed` / `too_quiet` và hiển thị `—` khi điểm không hợp lệ
- `vocal_preview_service.py`, `lesson_api.dart`, `lesson_practice_view.dart`, `history_service.dart`, `offline_lesson_store.dart`, `progress_sync.dart`: tích hợp máy chấm thử nghiệm `ghm_vocal_v1_preview` dùng **YIN + Viterbi + DTW (`ghm_vocal_v1_preview_yin_v1`)** qua `GET /api/lessons/engines` và trường `engine` độc lập trên `POST /api/lessons/{lesson_id}/practice`, cache `.npy` nguyên tử riêng, khóa đồng thời độc lập (`429`), hiển thị riêng tiêu chí/mốc nghe lại và cho phép chấm lại cùng bản thu mà không nhân bản lượt; giữ `classic` (`dsp_v2`) làm mặc định và tách riêng khỏi đồng bộ `offline-progress`
- Công tắc bật/tắt máy chấm AI trong **Admin → Tổng quan → Quản lý bảo trì tính năng** (`require_admin_fresh`), tự khóa lựa chọn phía Flutter khi máy chủ chưa sẵn sàng kèm nút kiểm tra lại

### 3 — Độ bền AI Engine & Cover (`A-01`)
- `server/app/ai/ace_step_engine.py`, `server/app/services/generator_service.py`: đồng bộ trạng thái LoRA từ `/v1/lora/status`, tăng timeout nạp/điều khiển LoRA (`120s`/`30s`), tự unload và thử lại khi gặp lỗi `400 already`, gửi audio Cover dạng multipart `ctx_audio` kèm MIME tương ứng, giới hạn thời lượng cắt nguồn Cover và không invalidate trạng thái khả dụng của engine với lỗi HTTP `4xx`

### 4 — Giao diện, kiểm thử & vệ sinh kho mã nguồn
- Sửa tràn ngang 320px EN trong `scale_practice_card.dart` (`Row` → `Wrap`), chuẩn hóa `AppSpacing` tại `account_manager_section.dart` và `invite_manager_section.dart` (đạt `design_token_gate_test.dart`)
- Mở rộng `.gitignore` chặn tài sản vận hành, chứng chỉ/khóa ký, file tạm `*.part`, metadata Kaggle và cache phân tích (`yin_cache/`, `rmvpe_cache/`)
- Bổ sung bộ kiểm thử `test_v009_engine_resilience.py`, `test_v010_vocal_b1_fixes.py`, `test_v010_a14_invites_and_beta.py`, `test_v010_a13_vocal_preview.py`, `v010_vocal_b1_fixes_test.dart`, `v010_a14_invites_and_beta_test.dart`, `v010_a13_engine_selector_test.dart` và chuyển các bài test server tạo admin sang helper `_admin_bootstrap.py`

## 0.0.9 (2026-12-28)

> Phát hành **0.0.9**: chỉnh sửa mục **Giới thiệu** trực tiếp cho Admin và Cộng tác viên (gộp thay đổi theo phiên bản, báo xung đột, lịch sử chỉnh sửa) · tạo nhạc/Cover qua **Colab theo lô** có lịch phân việc, chống gửi trùng và trả lại hàng đợi khi lỗi · Lịch sử phân trang gọn nhẹ · web **ngoại tuyến cập nhật nguyên tử** · tách dữ liệu theo tài khoản/máy chủ, nhập dữ liệu cũ `0.0.8` có xác nhận chủ sở hữu · đồng bộ điểm luyện hát ngoại tuyến không trùng · hàng loạt bản vá độ tin cậy sau kiểm tra độc lập.

### 1 — Giới thiệu: Admin và Cộng tác viên chỉnh sửa
- `server/app/api/about.py`, `about_service.py`, `seed_about.py`, `about_api.dart`, `about_content_provider.dart`, `about_editor_dialog.dart`, `about_screen.dart`: Cộng tác viên và Admin sửa nội dung cả ba nhóm; chỉ **Nghệ nhân** và **Nhạc cụ** được thêm mục mới, **Loại hình âm nhạc** giữ danh sách cố định và chỉ sửa nội dung; tải/xóa ảnh có giới hạn dung lượng; chỉ Admin xem lịch sử chỉnh sửa; Khách và người dùng thường chỉ đọc
- Khóa phiên bản `about_entries.content_version`: tự gộp trường không chồng lấn, trả `409 about_conflict` khi trùng trường kèm bản mới nhất, từ chối `428 about_version_required` đối với máy khách cũ không gửi `expected_version`; hộp thoại giữ bản nháp, có nút *Tải bản mới* / *Ghi đè bằng bản của tôi* và không ghi đè trường người khác đã sửa
- Cửa sổ đọc cập nhật bút chì theo quyền theo thời gian thực, hiện trạng thái chờ đồng bộ và nút thử lại khi lưu thành công nhưng đọc lại thất bại

### 2 — Tạo nhạc & Cover qua Colab theo lô
- `server/app/api/colab.py`, `music_dispatch.py`, `colab_screen.dart`, `music_api.dart`, `task_result_card.dart`: hàng đợi lô tối đa 5 bài hợp lệ, xét theo đồng hồ mỗi 5 phút, xử lý trọn hàng ở mốc 00/15/30/45, hàng rỗng không gọi GPU; bài Cover thiếu WAV chuyển sang lỗi có lý do và trả lại chỗ trong hàng
- `Idempotency-Key` được tra cứu trước khi kiểm tra đóng hàng đợi/đầy hàng nên gửi lại cùng mã và nội dung luôn trả đúng việc cũ; nút Mac/thử lại hợp nhất, trả `503` khi AI Mac tắt và `409` khi đã xếp việc
- Tải kết quả kiểm tra hạn liên kết, tự xin ký lại và thử lại một lần khi gặp 401/403; `download=1` trả `Content-Disposition: attachment`; trình phát giữ trạng thái và vị trí qua mỗi chu kỳ cập nhật 15 giây, ký lại trước khi hết hạn

### 3 — Lịch sử gọn nhẹ & Học hát đồng bộ không trùng
- `GET /api/music/creations` hỗ trợ `limit`, `offset`, `ids`, `compact=true` (lược `lyrics`, chỉ ký URL bài hoàn tất) cùng chỉ mục `ix_tasks_user_kind_created`; Lịch sử chỉ hỏi trạng thái các việc đang chờ (chia nhóm tối đa 50 mã), dừng khi ẩn tab/nền, hủy lượt cũ khi làm mới, phân biệt tải/trống/lỗi và giữ trang đã tải khi quay lại
- `lessons.py`, `progress_sync.dart`, `practice_audio.dart`, `v009 offline store`: chấm điểm trả `take_id` và `progress_saved`, ghi `take_id` vào `metrics_json`, đồng bộ `POST /api/lessons/offline-progress` khử trùng theo `take_id`, tự xếp hàng điểm khi ghi lỗi để gửi lại không cần tải lại âm thanh

### 4 — Tài khoản, phiên & dữ liệu cũ `0.0.8`
- Gắn phiên với nơi cấp (`scheme://host:port`), tách phiên cũ khi đổi máy chủ, hủy yêu cầu đang bay và chặn gửi lại chéo máy chủ; chuẩn hóa địa chỉ máy chủ (kể cả `Https://` tự viết hoa trên iOS) và báo lỗi inline khi URL sai
- `legacy_import.dart`, `history_service.dart`, `local_creations_store.dart`: giữ lịch sử/Kho Local AI riêng từng tài khoản và máy chủ (`A → B → A` không mất dữ liệu); nhập dữ liệu cũ `0.0.8` chỉ cho đúng chủ sở hữu đã xác thực, giữ bản gốc, không nhập trùng, giới hạn 200 mục và lưu phần còn lại để nhập tiếp

### 5 — Web ngoại tuyến & Triển khai
- `app/web/practice_worker.js`, `index.html`, `server/app/main.py`: service worker lưu từng phản hồi vào bộ đệm riêng theo bản dựng (tối đa 4 tệp song song), chỉ chuyển bản khi đã ghi đủ dấu hoàn tất và dọn bản cũ sau khi bản mới kích hoạt; mã bản dựng sinh động từ máy chủ (SHA-256 tệp web), `CI` thay `__HHM_BUILD_ID__` khi đóng gói web; mở `B` ngoại tuyến sau nâng cấp, `B` thiếu tệp thì vẫn mở `A`
- `app_theme.dart`: gắn `fontFamily` cho mọi component theme để Flutter Web ngoại tuyến không lặp tải phông dự phòng làm nghẽn cập nhật service worker; thêm `offline_lesson_store_web.dart` (IndexedDB an toàn)
- `.github/workflows/ci.yml`: bổ sung kiểm thử Node cho bộ nhớ đệm ngoại tuyến và hai nhóm Chrome (thực hành/lưu trữ ngoại tuyến, Giới thiệu/Lịch sử từ xa)
- Công cụ vận hành: `app/tool/check_ios_profile.py`, `server/tools/audit_practice.py`, `training/HHM_Colab_Inference.ipynb`; nâng phiên bản đồng bộ **`0.0.9+19`** (Flutter) / **`0.0.9`** (FastAPI `/health`)

## 0.0.8 (2026-12-20)

> Phát hành **0.0.8**: vá triệt để luyện hát Ca Huế và tải câu mẫu ngoại tuyến trên iPhone/native · nâng cấp lớn thuật toán DSP học hát, Local AI đa mô hình, Phục dựng âm thanh stereo 180s theo preset, Ký âm MusicXML/SheetMusicView & Nhận diện nhạc cụ Huế · bổ sung `AudioFocusCoordinator` + Mini-player toàn app, nâng cấp YouTube, Kho di sản (tìm kiếm tiếng Việt không dấu & lời hát, yêu thích, lọc/phân trang phía server, liên kết nhanh học hát/cover, xóa bản tải lên của mình), sửa tương phản Light Mode màn Lịch sử, hoàn thiện song ngữ Việt/Anh 100%, tăng tốc khởi động Web & siết CI/CD (ký phát hành Android Release PKCS#12, kiểm tra ELF 16 KB Android 15+, `SHA256SUMS.txt`).

### 1 — Học hát Ca Huế & Bản vá iPhone Offline Audio
- `lesson_api.dart`, `offline_lesson_store.dart`, `lesson_practice_view.dart`: luôn truyền `include_practice_clips=true` trên cả iOS/Android/Desktop để hiện đủ bài luyện hát đã duyệt; lưu & hủy cache theo `practice_url`; ưu tiên tải/phát `practice.wav` trực tiếp (kể cả khách với bài clip-only không video) và tự dự phòng `/local-audio.wav` khi cần
- `server/app/services/lesson_service.py` & DSP học hát (Tracks 01–04): tinh chỉnh chuẩn hóa, căn chỉnh và chấm điểm DTW nhằm nâng độ chính xác mà không cần huấn luyện thêm mô hình so sánh riêng

### 2 — Local AI đa mô hình (Track 05)
- `local_model_manifest.dart`, `local_model_manager.dart`, `local_ai_controller.dart`, `creation_screen.dart`, `settings_screen.dart`: hỗ trợ danh mục nhiều mô hình GGUF, tải bền bỉ kèm kiểm tra SHA-256 và giao diện chọn/quản lý gọn nhẹ

### 3 — Phục dựng, Ký âm / MusicXML / SheetMusicView & Nhận diện nhạc cụ (Track 06)
- **Phục dựng âm thanh**: nâng trần `180s` hỗ trợ stereo WAV, chuỗi DSP (lọc DC, high-pass, notch 50 Hz cho chế độ *Lưu trữ cổ*, khử click/pop theo MAD, giảm nhiễu Wiener mềm theo thống kê cực tiểu, chuẩn hóa mềm + đo nền nhiễu theo khung tĩnh), 3 preset (*Nhẹ*, *Cân bằng*, *Lưu trữ cổ*), sidecar báo cáo nhất quán với tệp WAV, tải/chia sẻ WAV và chế độ so sánh *Chuẩn/Tự do*
- **Ký âm & SheetMusicView**: sửa MusicXML chuẩn (`<tie>`/`<tied>` qua vạch nhịp, tách trường độ ghép luôn có `<type>`, `<metronome>`/`<sound tempo>`, tự chọn khóa Sol/Fa, `<voice>`/`<backup>` cho đa thanh), bổ sung tự dò BPM, `POST /api/music/transcribe-item/{item_id}`, báo rõ khi dự phòng từ Basic Pitch sang DSP, nghe thử nốt ký âm bằng PCM synth và nâng cấp `SheetMusicView` (chế độ Khuông nhạc / Cuộn nốt, ký âm Tây / Huế, thu phóng & cuộn ngang)
- **Nhận diện nhạc cụ & Phân tích**: resample 16 kHz, bộ đặc trưng spectral flatness/bandwidth/crest/attack flux/band energy/MFCC, chấm điểm mềm theo họ nhạc cụ Huế kèm `top_k`, tổng hợp tỷ trọng & bộ nhớ đệm SHA-256; `AnalysisScreen` chạy song song F0 & nhạc cụ kèm dự phòng `LocalPitch` ngoại tuyến; `WaveformView` kiểm tra chặt header RIFF/WAVE và hỗ trợ PCM 8/16/24/32-bit + float 32-bit đa kênh

### 4 — Audio Focus, Mini-player, YouTube, Kho di sản & Trang chủ (Track 07)
- `audio_focus_coordinator.dart`, `mini_player_bar.dart`, `audio_player_bar.dart`: điều phối độc quyền âm thanh toàn app giữa trình phát, mẫu học hát, YouTube và thu âm; bổ sung Mini-player gọn trên `ResponsiveScaffold`; hỗ trợ Blob URL trên Web, hiển thị giờ (`H:MM:SS`), kéo xem mốc giây, `-10s/+10s`, tốc độ, lặp và tự xin lại URL ký khi hết hạn
- `video_resume.dart`, `youtube_embed_player.dart`: lưu vị trí xem tiếp vào `SharedPreferences`, tạm dừng khi ẩn ứng dụng, đổi tốc độ không dựng lại iframe
- **Kho di sản & Trang chủ**: SQLite `vi_fold` tìm kiếm tiếng Việt không dấu và lời hát an toàn với wildcard `LIKE`; lọc `category` & sắp xếp `sort` phía server giữ phân trang đầy đủ; bổ sung yêu thích, tìm kiếm debounce + nút xóa, liên kết nhanh *Học hát bài này* / *Cover bằng AI*, `DELETE /api/heritage/{id}` cho chính chủ upload (`is_owner`/`can_delete`); Trang chủ chuyển sang khóa tab động và thêm chấm trạng thái `/health` thật

### 5 — Sửa lỗi UI/Auth, Song ngữ 100%, Tốc độ Web & Đóng gói/CI (Tracks 08–10)
- Sửa nút *Xóa lịch sử* bị chìm trắng-trên-trắng ở Light Mode (`history_screen.dart`), thêm chip lọc *Nhạc cụ*, *Sáng tác/Cover*, *Đối chiếu* và xóa từng mục; sửa mũi tên *Quay lại* ở `CreationScreen`; sửa `OfflineBanner` ổn định stream & `SafeArea`; sửa Guest mode xóa JWT lưu cũ, thêm `AutofillGroup` và hiển thị thông báo hết hạn phiên trên `LoginScreen`; sửa `RefreshIndicator` & chi tiết lỗi ở `AdminScreen`; giới hạn LRU 100 mục & backoff lỗi tạm ở `AvatarView`
- Hoàn thiện song ngữ Việt/Anh 100% cho `ApiClient.describe`, `HueIcon`, `HeritageItem.metadataRows`, `AboutCardData.sourceLabelEn`, `LocalCreationsStore` và `flutter_localizations`
- Tối ưu khởi động Web: chỉ đóng gói `assets/images/app_logo.png` (giữ nguyên `app_logo.jpg` trên kho), thu nhỏ `web/splash/img/dark-4x.png` từ ~1 MB xuống ~82 KB, bỏ fetch cấu hình chặn trước `runApp()` trên Web và tinh gọn `web/index.html`
- **Android & CI/CD**: hỗ trợ ký phát hành PKCS#12 qua `key.properties` hoặc biến môi trường (bắt buộc fail-fast khi build tag phát hành), bổ sung cờ căn trang **16 KB ELF** (`-DANDROID_SUPPORT_FLEXIBLE_PAGE_SIZES=ON`, `-Wl,-z,max-page-size=16384`, giữ nguyên `useLegacyPackaging = true` cho `ggml_backend_load_all_from_path`), ưu tiên NDK 28, kiểm tra `DT_NEEDED` + `PT_LOAD` 16 KB trên mọi `.so`, cố định `SPIRV-Headers`, chống xây dựng Web trùng lặp, xuất `SHA256SUMS.txt` và bổ sung bộ kiểm thử toàn diện
- Nâng phiên bản đồng bộ **`0.0.8+18`** (Flutter) / **`0.0.8`** (FastAPI `/health`)

## 0.0.7 (2026-12-19)

> Phát hành **0.0.7**: kiểm tra email thật/giả khi đăng ký không cần OTP (chuẩn hóa RFC/IDNA, chặn miền giả/nội bộ, phát hiện gõ sai tên miền phổ biến, chặn danh sách mail tạm/rác và xác minh bản ghi DNS MX thật) · tối ưu hiệu năng & sửa lỗi tồn đọng trên máy chủ FastAPI/SQLite/Demucs và bổ sung `releaseCache` đồng bộ cho plugin Local AI Windows/Linux · thiết kế lại mục **Giới thiệu** 3 chủ đề (6 loại hình âm nhạc, 6 nhạc cụ, 3 nghệ nhân) kèm phát **YouTube ngay trong ứng dụng**, bổ sung mục **Thông tin** ngắn gọn (3 khối) và tinh chỉnh giao diện di động/máy tính.

### 1 — Xác minh Email thật khi đăng ký (không OTP)
- `email_validator.py` + `dnspython`: chuẩn hóa cú pháp/IDNA, chặn tên miền dành riêng (`.local`, `example.*`, `test.*`, IP literal), chặn tên miền gõ sai phổ biến (`gmial.com`, `hotmial.com`, `iclod.com`...), chặn danh sách tên miền mail tạm/rác (hỗ trợ khớp cả subdomain) và kiểm tra bản ghi DNS MX thật (từ chối Null MX `0 .` theo RFC 7505) kèm cache TTL có giới hạn trong RAM
- `auth.py`: kiểm tra dữ liệu & email thật trước khi băm mật khẩu PBKDF2 và trước khi giữ khóa `_invite_lock`, giúp không chặn đăng ký đồng thời khi chờ DNS và chống lãng phí CPU trên yêu cầu rác
- `api_client.dart` & `login_screen.dart`: kiểm tra định dạng chặt phía client và ánh xạ đầy đủ thông báo lỗi email sang tiếng Việt dễ hiểu

### 2 — Sửa lỗi tồn đọng & Tối ưu Server / Native
- `session.py` & `models.py`: bổ sung PRAGMA tối ưu SQLite (`temp_store=MEMORY`, `cache_size=-32000`, `mmap_size=134217728`) và 10 chỉ mục cho các bảng truy vấn nóng (`audio_files`, `tasks`, `heritage_items`, `practice_sessions`, `crash_reports`, `artifact_owners`, `artifact_access`, `users`)
- `feature_flags.py` & `crud.py`: bổ sung cache TTL 15 giây an toàn đa luồng cho cờ tính năng hệ thống và tự động xóa cache ngay khi quản trị viên thay đổi
- `auth.py`, `rate_limit.py`, `maintenance.py`, `vocal_separator.py`: vá rò rỉ khóa rỗng trong bộ đếm thất bại đăng nhập/đăng ký, siết giới hạn bộ nhớ rate-limit khi có burst, sửa truy vấn N+1 khi dọn thư mục câu mẫu mồ côi, và trả mô hình Demucs về CPU sau suy luận MPS/CUDA để giải phóng bộ nhớ GPU
- `windows/runner/local_ai_plugin.cpp`, `linux/runner/local_ai_plugin.cc` & `local_ai_native_channel.dart`: bổ sung method `releaseCache` đồng bộ với Apple/Android để giải phóng warm cache Local AI theo yêu cầu

### 3 — Giới thiệu, Thông tin & Phát YouTube trong ứng dụng
- `about_content.dart`, `about_screen.dart` & `guide_art.dart`: xây dựng mục **Giới thiệu** song ngữ Việt/Anh gồm 3 chủ đề (**Các loại hình âm nhạc truyền thống** — 6 thẻ, **Nhạc cụ** — 6 thẻ, **Nghệ nhân** — 3 thẻ), hiển thị dạng lưới thích ứng trên máy tính và danh sách gọn trên điện thoại, chạm thẻ mở hộp thoại/sheet xem chi tiết và bản nhạc tiêu biểu
- `youtube_embed_player.dart`, `youtube_source.dart`, `video_resume.dart` & `media_visibility.dart`: nhúng phát YouTube trực tiếp trong app/web (`youtube_player_iframe`, `desktop_webview_window`), lưu vị trí xem tiếp và tự tạm dừng khi rời tab; bổ sung `libwebkit2gtk-4.1-dev` cho Linux CI trong `.github/workflows/ci.yml`
- `project_info_screen.dart`: thêm mục **Thông tin** trong nhóm **Hệ thống** gồm 3 khối ngắn gọn (Về dự án + phiên bản, Mục đích dự án, 6 Chức năng chính chạm mở thẳng tab tương ứng)
- Cập nhật `.gitignore` chặn `lesson_only_clips.json` / `practice_clips.json` và nâng phiên bản đồng bộ `0.0.7+17` (Flutter) / `0.0.7` (FastAPI `/health`)

## 0.0.6 (2026-12-14)

> Phát hành **0.0.6 chính thức (6 nền tảng: macOS Apple Silicon, iOS 13+ / iPhone 11+, Windows 64-bit, Linux 64-bit, Android 10+ 64-bit, Web)**: chạy tạo nhạc AI trực tiếp trên thiết bị qua `acestep.cpp` (`ggml` + GGUF LoKr tích hợp sẵn) không cần mạng · đại tu Học hát Ca Huế (tách giọng Demucs, căn câu/chữ theo dải năng lượng, chỉnh phân đoạn & nghe câu mẫu cho quản trị trưởng `ghitatruongle`, tải câu mẫu dùng offline & DTW theo tốc độ) · thống nhất Cover & Hát nguyên bản (bài di sản hoặc tệp âm thanh trên cả Server API lẫn Local AI) · tối ưu vùng an toàn Dynamic Island trên iOS & vá bảo mật phát âm thanh.

### 1 — AI tạo nhạc Local đa nền tảng (`acestep.cpp` + `ggml`)
- **Đóng gói 5 nền tảng native**: macOS Apple Silicon (`Metal` + Accelerate), iOS iPhone 11 trở lên (`Metal` + stream từng tầng DiT với `uint64_t` pread an toàn cho GGUF lớn & release cache khi cảnh báo RAM/background), Windows 64-bit (`Vulkan`/`CPU` SIMD), Linux 64-bit (`Vulkan`/`CPU`), và Android 10+ `arm64-v8a` (`Vulkan`/`CPU` SIMD, JNI bridge + WakeLock + release cache)
- **Tối ưu suy luận & bộ nhớ**: Cache ấm tách khóa `store_key`/`ctx_key` tránh nạp lại trọng số khi đổi chế độ; chế độ **Nhanh** / **Chuẩn** tự động gợi ý theo phần cứng (`inferenceSteps` 16–32, `cfgEndRatio` 0.75–1.0, `vaeChunk` 128–768), prefetch nhóm tầng có kiểm tra hủy sớm và RAII dọn buffer an toàn
- **Quản lý gói GGUF**: Tải từ Hugging Face (`HF` mirror/resume + kiểm tra SHA-256 + dự phòng 512 MB ổ đĩa), tự động kích hoạt chế độ Local và giải phóng bộ nhớ khi đóng plugin

### 2 — Học hát Ca Huế (Offline & Online đồng bộ)
- **Tách giọng & căn nhịp chuẩn xác**: `lesson_service.py` dùng Demucs tách giọng hát chính trước khi trích F0/căn phân đoạn theo dải năng lượng vocal, lưu nguyên bảng chữ theo thời gian thực và bỏ qua Demucs thừa khi admin chỉ sửa lời
- **Công cụ quản trị cho `ghitatruongle`**: tab Học hát trong Admin cho phép dựng lại phân đoạn tự động, thêm/sửa/xóa mốc giây & lời từng câu (`PUT /api/lessons/{id}/sections`), tải lên/xóa câu mẫu riêng và nghe trước an toàn
- **Học offline & chấm điểm chuẩn**: tải trọn bộ câu mẫu về máy (tự hủy cache WAV cũ theo `sample_rev` / mốc giây / `alignmentMode`), truyền đúng `speed` đã hát của từng lần thu vào DTW (`compare_service.py` & `local_lesson_engine.dart`), xuất mốc từ tuyệt đối & `octaveShift` đồng nhất server/app, sửa decode Web/MP3/Ogg trong `audio_wav_utils.dart`

### 3 — Sáng tạo & Cover thống nhất · Giao diện iOS & Bảo mật
- **Cover & Hát nguyên bản hợp nhất**: chọn nguồn từ Kho di sản (hỗ trợ tải bản gốc `/api/heritage/{id}/local-source` lưu cục bộ) hoặc từ tệp âm thanh người dùng trên cả Server API (`/api/music/cover-upload`) và Local AI (`coverAudio`), chặn gửi nhầm `[Instrumental]` kèm `vocal_language=vi`
- **Giao diện iPhone 11+ & Dynamic Island**: áp dụng `SafeArea` đỉnh màn hình chuẩn trên `ResponsiveScaffold`, tách `AnimatedBuilder` chỉ cho câu đang phát/thu trong `LessonPracticeView` để giảm giật cuộn
- **Siết bảo mật API & nâng phiên bản**: chặn giả mạo `X-Hue-Client: native-app` từ trình duyệt qua header `Origin`/`Sec-Fetch-*`, áp dụng `heritage_audio_public` thống nhất trên `/api/music/heritage-tunes`, giới hạn whitelist `/api/lessons/` trên `/api/music/play-url` và nâng đồng bộ `0.0.6+16` (Flutter) / `0.0.6` (FastAPI)

## 0.0.5 (2026-12-06)

> Phát hành **0.0.5 chính thức (5 nền tảng: Windows, macOS, Linux, Android, Web)**: hoàn thiện giao diện sắc tím Huế biên tập tinh gọn · hoàn thiện khả năng chạy & xuất âm thanh đồng bộ trên đủ 5 nền tảng · xây nền móng kiến trúc + dò cấu hình phần cứng `Tạo nhạc trên máy (Beta)` cho Windows/macOS (chưa hỗ trợ chính thức, hoàn thiện ở bản kế tiếp) · nâng chuẩn Server AI cho **`GHM V1 - Preview`**, hợp nhất các bản `0.0.5-preview` → `0.0.5-beta3`.

### 1 — Hoàn thiện đủ 5 nền tảng (Windows · macOS · Linux · Android · Web)
- **Linux**: tích hợp `just_audio_media_kit` + `media_kit_libs_linux` khởi tạo qua conditional import (`linux_audio_init.dart`) và bổ sung `libmpv-dev` vào `.github/workflows/ci.yml` để phát nhạc ổn định không lỗi MissingPluginException
- **Android & Desktop YouTube**: thay `Process.run` trong `youtube_embed_stub.dart` bằng `url_launcher` với kiểm tra `http`/`https` và dự phòng sao chép liên kết; bổ sung `<queries>` `ACTION_VIEW` (`https`/`http`) vào `AndroidManifest.xml`
- **macOS Release**: cập nhật `Release.entitlements` (`com.apple.security.app-sandbox = false`, giữ quyền mạng đầy đủ) tránh chặn socket/LAN khi đóng gói `.app`
- **Lưu & phát âm thanh tạo mới đa nền tảng**: `MusicTask.localFilePath`, `TaskResultCard` hỗ trợ phát `filePath` cục bộ và nút "Lưu âm thanh" tương thích Web (signed URL download), Desktop (`FilePicker.saveFile`), và Mobile (`share_plus`)

### 2 — Tinh chỉnh giao diện sắc tím Huế biên tập
- Giữ trọn bản sắc tím Huế & vàng đồng cổ (`#5A2E66`, `#7B4A8B`, `#D9B552` / `#624A00`) trên nền ngà ấm (`#F8F5EF`) và nền tối ấm (`#131114`), bo góc chuẩn `12px`, vẫn đạt tương phản WCAG AA (>= 4.5:1 chữ, >= 3.0:1 đồ hoạ)
- `FeatureHeader` dạng tiêu đề biên tập phẳng (border `1px` + thanh nhấn vàng dọc `3px`), bỏ lưới thoi rườm trong `HeritageMotif`, thay icon ✨ bằng `queue_music_outlined`, đồng bộ nút thao tác nhanh trên Trang chủ và làm dịu câu chữ mang tính khẩu hiệu AI

### 3 — Nền móng AI cục bộ trên máy (Beta — chưa hỗ trợ chính thức)
- `MusicGenerationBackend` + `RemoteServerMusicBackend` tách lớp backend sáng tác (`creation_screen.dart` gọi qua abstraction, sẵn sàng cho sidecar `acestep.cpp` ở phiên bản kế tiếp)
- `HardwareProbeService` (macOS `sysctl`/`df`, Windows GPU/VRAM/RAM/Vulkan, pure `evaluateHardwareCapability` với 4 mức) hiển thị tại mục **Tạo nhạc trên máy (Beta)** trong Cài đặt trên Windows/macOS với ghi chú rõ đang ở giai đoạn Beta — chưa hỗ trợ chính thức

### 4 — Nâng cấp Server AI chuẩn `GHM V1 - Preview`
- `lora_adapter.py`: tự động nhận diện `ghm_v1_preview` (`hf_export/lokr_weights.safetensors` và fallback `p3_total/p3_total/epoch_30`) đồng thời bảo toàn kiểm soát path traversal
- `ace_step_engine.py`: bổ sung cấu hình chuẩn `GHM V1 - Preview` (`inference_steps=32`, `guidance_scale=4.0`, `sampler_mode="euler"`, `shift=3.0`, `thinking=False`), truyền `lyrics` thực cho Ca Huế (`vocal_language="vi"`), ép `instrumental=True` + `[Instrumental]` cho nhạc không lời, ép Golden Cover (`cover_noise_strength=0.5`, `audio_cover_strength=0.75`, chặn `0.0`), và hỗ trợ tùy chọn backend `acestep.cpp` (`ACESTEP_BACKEND=auto|python|cpp`)
- `generator_service.py` & `music_gen.py`: tách `lyrics` khỏi caption `_fold_extra`, tự động `Prepend` trigger tag đúng thể loại (`hue_heritage_vocal, authentic Hue dialect singing`, `hue_heritage_nha_nhac`, `hue_heritage_solo_instrument`), và truyền `task_type="cover"` + nguồn âm thanh máy chủ cho yêu cầu cover có bản gốc cục bộ
- Nâng phiên bản đồng bộ `0.0.5+15` (Flutter) và `0.0.5` (FastAPI `/health`)

## 0.0.5-beta3 (2026-12-02)

> Đợt "Phát hành công khai ban đầu: Kho di sản YouTube + lời GHM V1 Preview + Entry Gate + Bật/tắt bảo trì tính năng + Logo Web sắc nét": hỗ trợ gắn & phát trực tiếp link YouTube trong Kho di sản kèm bộ 44 bài GHM V1 Preview · màn hình chào Đăng nhập / Đăng ký (mã mời) / Khách cho người chưa đăng nhập · quản trị trưởng `ghitatruongle` bật/tắt bảo trì riêng cho Sáng tạo cùng AI & Ký âm · tăng kích thước (+10%) & thay ảnh 1024px sắc nét cho logo tải Web.

### 1 — Kho di sản hỗ trợ YouTube & 44 bài GHM V1 Preview
- `HeritageItem` bổ sung cột `youtube_url` qua `MIGRATION_COLUMNS`; `/api/heritage` trả thêm `youtube_url`, `youtube_id`, `has_audio`
- API quản trị trưởng (`require_admin_fresh`): `POST /api/heritage/youtube` tạo tác phẩm di sản mới từ link YouTube không cần file âm thanh, `PATCH /api/heritage/{id}` cập nhật link YouTube & lời bài hát; chặn tải `/audio` khi bản ghi chưa có tệp nội bộ
- Cập nhật `seed_heritage.py` cùng `seed_data_ghm_v1_preview.py`: tổng hợp đủ 44 bài bản từ đợt huấn luyện `GHM V1 Preview` (17 bài Ca Huế kèm lời luyến láy đầy đủ, 21 bản hòa tấu Nhã nhạc cung đình & 6 bản độc tấu nhạc cụ), đồng thời vá thiếu `type` ở bản ghi cũ như `Lý Ngựa Ô`
- `SecurityHeadersMiddleware`: mở CSP `frame-src` (`youtube.com`, `youtube-nocookie.com`) và `img-src` (`i.ytimg.com`), giữ `Referrer-Policy: no-referrer` trên `/api/*` & `/health` và dùng `strict-origin-when-cross-origin` cho trang Web SPA để nhúng YouTube ổn định
- UI Kho di sản: widget `YoutubeEmbedPlayer` nhúng `<iframe>` trên Web và mở liên kết/sao chép trên Desktop/Mobile; bộ chuyển nguồn khi có cả file lẫn YouTube; chip chuyển "Lời luyến láy (GHM V1 Preview)" / "Lời bài hát"; hộp thoại "Thêm bài từ YouTube" & "Gắn / Sửa YouTube & Lời" trong tab Lưu trữ Admin

### 2 — Logo Web sắc nét & lớn hơn 10%
- `app/web/index.html`: thay ảnh 16×16 bị mờ bằng `splash/img/dark-4x.png` (1024×1024), phóng `.logo-box` +10% (`88px → 97px`, `border-radius: 22px → 24px`), bỏ `#splash` chồng lặp; tái tạo `app/web/favicon.png` chuẩn `64×64` từ `app_logo.png`
- `app_logo.dart`: bật `FilterQuality.high`

### 3 — Màn hình chào công khai cho người chưa đăng nhập
- `AuthService.needsEntryChoice` & `HueHeritageApp`: người chưa đăng nhập vào thẳng `LoginScreen(entryGate: true)` với 3 lựa chọn rõ ràng — Đăng nhập, Đăng ký (giữ mã mời bắt buộc) hoặc Tiếp tục với tài khoản Khách trên cả 2 tab; đăng xuất quay lại màn hình chào

### 4 — Bật/tắt bảo trì Sáng tạo cùng AI & Ký âm
- Bảng `SystemSetting` (`system_settings`), `GET /api/system/features` công khai & `PATCH /api/admin/features` cho `ghitatruongle`
- Backend trả HTTP `503 feature under maintenance` trên nhóm endpoint `/music/generate|cover|sing-original|sing-new-lyrics` và `/music/transcribe|evaluate` cho tài khoản Khách, `user` và `worker` khi tắt; riêng `ghitatruongle` vẫn thao tác để kiểm tra
- Giao diện Sáng tạo & Ký âm hiển thị thẻ "Tính năng đang bảo trì"; Bảng điều khiển Admin có công tắc bật/tắt trực tiếp

### 5 — Tinh chỉnh công khai & kiểm thử
- Làm gọn câu chữ nội bộ/kiểm thử trong `app_strings.dart`, bản địa hoá nhãn `Mean F0`/`Frames` trong `analysis_screen.dart`, lọc bản ghi có âm thanh trong Phục chế, hiển thị avatar trên `HomeScreen`, thống nhất chiều rộng nhãn metadata ở `heritage_list_screen.dart`, nâng phiên bản `0.0.5-beta3+14`

## 0.0.5-beta2 (2026-11-25)

> Đợt "Mã mời nhiều lượt + thời hạn · nâng/hạ vai trò · ẩn máy chủ AI với user · gates C3→C8": mã mời `max_uses` (0 = vô hạn, 1–10000) + `expires_at` theo phút/giờ, cấp cho cả admin lẫn worker · `PATCH /users/{id}/role` (admin-unlock, trần 5, epoch-revoke) · Settings ẩn máy chủ AI khỏi user thường · sửa tràn layout 320px · đóng nốt gate motion/navigation/polish · web bỏ service worker + cho phép zoom · `db_backup.sh` chống path lạ và backup hỏng · env-tunable `DB_WRITE_SLOTS` — pytest 481/481 · flutter 297/297 · parity 3.13 480+1skip · analyze 0 · battery D0→D16 CLEAN · web release ✓.

### T1 — Mã mời nhiều lượt + thời hạn
- `InviteCode` thêm `max_uses` (0 = vô hạn · 1–10000), `used_count`, `expires_at` qua MIGRATION_COLUMNS (ALTER tự động khi boot, backfill bản ghi cũ = mã một lần)
- `POST /api/auth/invites` nhận `max_uses`, `expires_minutes` (1–525600), `expires_hours` (≤8760); nhánh phút ưu tiên hơn giờ; ngoài khoảng → 400
- Trừ lượt nguyên tử: `UPDATE invite_codes SET used_count = used_count + 1 WHERE ... AND used_count < max_uses` — `rowcount > 0` mới cấp tài khoản, chống race đa luồng
- Chặn đăng ký khi hết lượt hoặc quá `expires_at`; mã cũ dạng một lần vẫn hoạt động qua `used_by`/`used_at`
- UI: hộp thoại tạo mã có preset số lượt (1 / vô hạn / tuỳ chỉnh) + preset thời hạn (30 phút / 2 giờ / 24 giờ / 7 ngày / 30 ngày / tuỳ chỉnh); danh sách mã hiện badge hết lượt / hết hạn / không giới hạn
- Worker tạo được mã (`require_staff`), chỉ admin liệt kê và xoá mã

### T2 — Nâng/hạ vai trò worker cho tài khoản hiện có
- `PATCH /api/auth/users/{user_id}/role` (`require_admin_fresh`): chỉ nhận `user` / `worker`, cấm đổi vai `ghitatruongle` (400), áp trần 5 active worker (409 `worker limit reached`), thành công thì `bump_token_epoch` thu hồi mọi phiên cũ
- `PATCH /users/{id}/active` dùng chung `_ensure_worker_capacity`
- UI tab Tài khoản: nút "Chọn làm cộng tác viên" / "Hạ về người dùng thường" + hộp thoại xác nhận, chạy qua `runWithAdminReauth`

### T3 — Ẩn máy chủ AI khỏi user thường
- `settings_screen.dart`: mục Máy chủ AI / Địa chỉ máy chủ / nút Đổi máy chủ chỉ render khi `auth.isLoggedIn && auth.isStaff` — user thường không thấy hạ tầng
- Sửa tràn layout màn hẹp 320px: `LayoutBuilder` + `HueButtonSize.small`, thêm `Flexible` trong `hue_button.dart`

### T4 — Gates C3→C8
- C3+C4 motion & state: dispose controller, busy-gate, jank, đồng bộ ô trạng thái
- C5 navigation: boot không ép login-first, back về Home/thoát app đúng chủ đích, bảo toàn state qua chuyển tab
- C6–C8 polish & design tokens: `HueIcon`, `AppFontSize`, `AppTheme` thống nhất; 40 khoá bản địa hoá VI/EN mới cho luồng mời và vai trò

### T5 — Bảo mật & vận hành
- `DB_WRITE_SLOTS` (mặc định 8) + `UVICORN_LIMIT_CONCURRENCY` (mặc định 1024) vào `Settings` và `.env.example`; `write_slot` khởi tạo từ cấu hình thay vì hằng số
- `db_backup.sh`: validate `KEEP` là số nguyên dương, escape dấu `'` trong đường dẫn, xoá bản backup hỏng theo `PRAGMA quick_check`, vòng xoá luân phiên thay `xargs`
- Battery D0→D16 trên sân cô lập `:8004`: D0 124 test · D2 26/26 · D3 29.440 req bypass=0 · D4 12.818 req sink=0 · D5 39.022 req forged=0 · D6 19/19 · D7 8/8 · D8 14/14 · D9 5/5 · D10 16/16 · D11 7/7 shed=3.739 · D12 5/5 (default-config `:8006`) · D13 13/13 · D14+D15 18/18 · D16 3 lớp — 0 breach, 0 5xx-thật, 0 Traceback

### T6 — Web & tài nguyên
- `app/web/index.html`: bỏ `user-scalable=no` (cho phép zoom), splash gọi `removeSplashFromWeb()` có guard + `pointerEvents='none'`, bỏ đăng ký service worker
- Logo `app/assets/images/app_logo.png` tối ưu 1.238.423 → 940.569 byte

### T7 — Test mới
- Server 6 file: `test_beta2_wave1_p0` · `test_beta2_wave2_speed_lifecycle` · `test_invite_and_role_features` (gồm race đa luồng + trần lượt) · `test_review_round1_fixes` · `test_security_hardening_locks` · `test_staff_double_gate_lock`
- Flutter 7 file: `beta2_wave3` · `c3_c4_motion_flow_gate` · `c5_g1_g5_gate` · `c6_c7_c8_polish_gate` · `invite_and_role_ui` · `populated_layout_theme_gate` · `review_round1_flutter`

## 0.0.5-beta1 (2026-11-22)

> Đợt "Worker + Avatar + Học hát + Tốc độ tải": role Worker (tối đa 5, quyền cụ thể) · ảnh đại diện admin & worker (PIL resize 256, magic-byte, 2MB cap) · học hát nâng cấp (octave normalize, ngũ cung thật, per-word verdict, busy-gate, force-align timing) · tốc độ tải (startup song song, web gzip) · security hardening (rate-limit avatar, must-change gate, RIFF magic strict, env-tunable ×7) · review code toàn dự án (10 findings vá hết) · battery bảo mật D0→D16 CLEAN · loadtest B1+B2 SLO · gates C1→C8 xanh — pytest 435/435 · flutter 224/224 · parity 3.13 433+1skip · macOS release ✓.

### T1 — Role Worker (tối đa 5)
- Thêm role `worker` vào schema `users` (String(16)) qua MIGRATION_COLUMNS — ALTER tự động khi boot
- Boot-guard giữ nguyên role worker qua restart (không tẩy về user) + clamp trần 5 (giữ newest 5, demote cũ hơn + epoch++)
- Dependency `require_staff` (worker hoặc admin) — áp cho 5 endpoint: GET users/stats/storage/learning-stats + POST invites
- `POST /auth/users` thêm param `role` (user/worker) + trần 5 active worker (409 khi vượt) + security_log ghi `role=`
- Admin UI: `_CreateUserCard` thêm dropdown vai; UsersTab đếm Worker x/5; hiển thị role + avatar trong list
- Worker chỉ xem danh sách tk đã đăng ký (read-only, không reset-password/khóa/tạo); xem database chỉ đọc (GET /admin/*); tạo mã mời (POST /invites)
- Test khóa: `test_worker_role.py` 11 test (boot-guard, trần 5, forbillen 403 matrix, cap-active-only, must-change)

### T2 — Ảnh đại diện (admin + worker)
- Cột `avatar` VARCHAR(256) qua MIGRATION_COLUMNS
- `POST /me/avatar`: chỉ admin/worker (user thường 403) · PIL resize 256×256 · magic-byte PNG/JPEG · trần 2MB → 413
- `GET /api/avatars/{user_id}`: cần đăng nhập, FileResponse media-type đúng
- `/me` + `/users` + login trả `avatar` URL
- Client: `file_picker` chọn ảnh → `AuthEndpoints.uploadAvatar` (multipart) → `AvatarView` widget (cache + negative-cache TTL 60s + evict khi upload)
- Settings: card "Tài khoản của tôi" + nút "Đổi ảnh đại diện" (chỉ admin/worker thấy)
- Test khóa: `test_avatar.py` 8 test (upload/serve/403 user/bad-type/oversize/replace-removes-old/requires-auth)
- Security: heavy-rate-limit `POST /me/avatar` (per-user 90/phút) + must-change-password gate

### T3 — UI vai + avatar
- Admin screen vai-aware: worker thấy 4 tab (Dashboard/Người dùng/Mã mời/Kho — chỉ xem); admin đủ 7 tab
- `home_screen.dart:181`: tab Quản trị cho worker (`isAdmin || role == 'worker'`)
- AccountManagerSection: avatar + chip vai + read-only mode cho worker
- InviteManagerSection: `workerMode` — tạo mã mời, không list (list thuộc admin)
- Settings: card "Tài khoản của tôi" (avatar + username + role badge + nút đổi ảnh)
- `AvatarView` widget dùng chung (fallback icon + memory cache + negative-cache TTL)
- `hue_icons.dart`: +icon `engineering` (Cộng tác viên) + 93 label VI

### T4 — Học hát
- `analyze-pitch` trần 15s→35s (`MAX_COMPARE_SECONDS`) + `truncated` flag + `duration_full` — client hiện ghi chú "đã cắt"
- `my-progress` trả `server_today` — streak ghim theo ngày server (hết lệch TZ khi lên VPS)
- Client map 422 `no_voice/too_quiet/too_short/align_failed/reference_invalid` → message VI thân thiện
- Force-align timing đã có từ 0.0.5-preview — giữ nguyên (xác chứng)
- Test khóa: `test_t4_sing_fixes.py` 4 test + `api_hardening_test.dart` 2 test

### T5 — Tốc độ tải
- Startup: 5 await tuần tự → `Future.wait` song song (main.dart:36-40) — harness 210ms→172ms
- Web: transfer 1.08MB gzip (từ 3.7MB raw) — deferred loading chưa áp (rủi ro layout, track riêng)
- Pagination: lessons list 13 items < trần 100 — chưa cần phân trang

### T6 — UI polish + security hardening
- **ShimmerScope**: 12 skeleton dùng chung 1 AnimationController (trước: 12 riêng) + reduced-motion tĩnh — test 3/3
- **C1 contrast**: role chip + avatar fallback đổi sang M3 `primaryContainer/onPrimaryContainer` (light 6.65 · dark 6.30 — trước 2.43) — pin test
- **Color gate**: `design_token_gate_test.dart` thêm RegExp `Color(0x|Colors.[a-zA-Z]+` + whitelist 9 file — chặn hardcode màu mới
- **busy-gate**: nút "Đổi ảnh đại diện" disable-when-busy (`_avatarBusy` + `HueButton.loading`) — test khóa tap-đúp → 1 upload
- **Security**: avatar upload vào `HEAVY_POST_PATHS` (per-user 90/phút) + `require_staff` thay `_bearer_user` (must-change gate) + RIFF size=0 strict magic + `safe_task_error` strip path/.py từ task.error
- **env-tunable ×7**: AVATAR_MAX_BYTES/PIXELS, COMPARE_MAX_SECONDS, LARGE_BODY_LIMIT, SIGNED_URL_TTL_SECONDS, HERITAGE_UPLOAD_MAX_BYTES, THREAD_LIMITER_TOKENS — qua Settings + `.env.example`

### Review code + battery bảo mật + loadtest
- Code review A2→E1: 1 TRUNG body-limit avatar + 9 NHỎ (atomic write, queue dispatch, error mapping, compensating-delete, task_error sanitize, SSE gone skip, 403 map VI) — **vá hết có test khóa**
- Battery D0→D16 trên sân `~/hue_bao_mat_007` :8004 (driver dựng mới): D0 143 security tests · D2 probe 26/26 · D3 SQLi 27k req bypass=0 · D4 XSS sink=0 · D5 CSRF 45k forged=0 · D6 PWD 19/19 · D7 IDOR 8/8 · D8 UPLOAD 12/12 · D9 RACE 5/5 · D10 TOKEN 16/16 · D11 DOS 7/7 · D12 RATE A/B 7/7 · D13 AMAX 13/13 · D14 KC · D15 FINAL — **0 breach, 0 5xx-thật, 0 Traceback**
- Loadtest B1+B2 trên sân `~/hue_on_dinh_006` :8005 (driver dựng mới): SMOKE 49/49 · soak 109k req RSS 112MB p99 6.4ms · restart-bão recovery 3.0s · DSP-STORM plateau · MEGA burst/sawtooth/cold/restart 24k→29.5k SLO toàn xanh

### Gates cuối
- pytest server/tests: **435/435** (70 file)
- flutter analyze: **0** · flutter test: **224/224** (37 file) · flutter build web: ✓ · flutter build macos --release: ✓ 55.6MB
- Parity Python 3.13: 433+1skip (basic-pitch wheel) = ngang 3.12
- Battery bảo mật D0→D16: 0 breach · 0 5xx-thật · 0 Traceback · invariant admins==1==ghitatruongle

## 0.0.5-alpha (2026-11-20)

> Đợt "hoàn thiện chất lượng tổng thể": review code toàn dự án + 8 gate UI chất lượng (theme, layout, motion, điều hướng, polish) + battery bảo mật D0→D16 trên sân mới + dọn dẹp repo — 0 lỗ hổng mở, mọi gate xanh.

### Review code toàn dự án (A2→A4/E1)
- Đối chiếu hợp đồng API↔client: **khớp 54/54 endpoint** (path/method/shape/error)
- Vá 2 lỗi TRUNG: `/api/music/evaluate` thiếu body-limit 15MB trong `LARGE_BODY_PATHS` (413 sai) · `rate_limit.py` dọn key stale không hiệu quả (leak bộ nhớ vô hạn) — cả 2 có test khóa đỏ-trước/xanh-sau

### Gate C1/C2 — theme + layout (hue-theme-layout-gates)
- Vá nút danger dark theme: chữ trắng trên `#F87171` chỉ 2.77:1 → ink `#161524` đạt 6.51:1, test khóa widget cả 2 theme
- Nạp font JetBrainsMono vào ma trận render + test glyph dấu tiếng Việt (92/92 glyph đủ)
- Quét 48 hardcode màu — tất cả nằm whitelist; hot-switch theme giữ state 13/13

### Gate C3/C4 — motion + trạng thái (hue-motion-flow-gates)
- Vá mounted-guard `_countInLeft` sau await (unmount giữa count-in dùng notifier đã dispose)
- Ma trận 17 màn × 3 trạng thái = **45 PASS · 6 N/A · 0 THIẾU**; home/account/invite đổi sang `EmptyState`/`SkeletonLoader` dùng chung; task failed → `ErrorPanel` thân thiện VI
- Scroll median 2.81ms < gate 25ms · metronome tick 0.82ms

### Gate C5 — điều hướng (hue-navigation-flow-gates)
- G1–G5 toàn PASS: bản đồ boot→Home khớp, PopScope 2 shell, 5 state-type giữ state, QR/deep-link = GAP đúng, 0 màn chết (17/17), 0 nút vô hiệu
- Test khóa mới mobile 320×640: back-tab-trong→Home · Home bubble thoát chủ đích · tab giữ state

### Gate C6/C7/C8 — polish (hue-polish-gates)
- **A11y**: map 92 label tiếng Việt + widget `HueIcon` auto-inject `semanticLabel` — swap 121 call site, 0 `Icon(HueIcons.` còn; test khóa cấm quay lại
- Vùng chạm rail thu gọn 44→48dp; share kiểm file tồn tại trước khi share
- **fontSize scale chặt 10 cỡ**: 10.5→11 (61 chỗ), 13.5→13 (9 chỗ), gate whitelist khít; logo test thật ≥1024²; QR/share = GAP đúng

### Battery bảo mật D0→D16 — sân mới :8006 (0 breach)
- Dựng sân cô lập mới (`~/hue_bao_mat_006/`, SECRET/MK riêng) sau khi MK sân cũ mất — **13 campaign toàn CLEAN, ~700k lượt bắn, 0 breach, 0 5xx-thật, 0 Traceback**
- SQLi 79k · CSRF 486k (4 pha bằng chứng kiến trúc Bearer-only) · IDOR 16/16 · upload 18/18 · race 15/15 (CAS 1-winner) · token 20/20 · DoS 16/16 · rate 8/8 boundary default · admin-max 27/0 · kill-chain 29/29 · final 25k req server dự
- D16 3 lớp: vá↔test khóa khớp · sweep bề mặt live · invariants admins==1==ghitatruongle

### Vệ sinh dự án
- Xóa ~5.9G: cache build + 4 venv cũ + 4 sân test (:8003–8006 bootout đúng cách) — giữ `.venv-mac312` + production :8000 nguyên vẹn
- 63 script test cũ chuyển `~/hue_archive`; repo chỉ còn code + server + tài sản thật
- Regression sau dọn: pytest **398/398** · analyze **0** · flutter **204/204**

### Sửa lỗi nhỏ
- Warmup lesson ngắn không còn văng Traceback (warning + skip)
- `rss_mb` health đo RSS hiện tại thay vì peak; `/health` miễn shedding
- PBKDF2_ITERATIONS thành env knob có warning khi < 600k; `_logout` mounted-guard

## 0.0.5-preview (2026-11-15)

> Đợt "giao diện Huế + luyện hát chốt hạ": hoàn thiện T1→T10 — sáng/tối đạt WCAG AA, font display đầy đủ weight, đàn nguyệt thay đĩa vinyl, chống lag scroll/render; chấm điểm trung thực (octave-normalize, mã lỗi cấu trúc, per-word thật, thang Ca Huế phi-cân bằng, ornament thưởng); máy trạng thái luyện hát sạch + trải nghiệm dạy học đầy đủ; web không freeze; review vòng 1 vá 9/10 + battery bảo mật D1→D16 toàn CLEAN với 1 lỗ hổng thật đã vá gốc (PBKDF2 GIL starvation).

### Giao diện Huế + sáng/tối (T1–T4)
- **Hệ vàng kim đạt WCAG AA**: mọi chỗ hardcode route qua `goldReadable()`; ink đậm hơn `#7A5E00` (≥4.5:1 trên mọi nền sáng); token chart user; pin contrast mở rộng (text 4.5 · UI 3.0 · container · accent blend 14%)
- **Tertiary container tường minh**: dark `#0B3A35`/`#B8E8DD` (9.35) · light `#D6F2EA`/`#0B3A35` (10.62) — hết vi phạm 2.67
- **Font display đầy đủ**: PlayfairDisplay SemiBold/Bold (weight 600/700) — hết faux-bold tiêu đề; `fontFamilyFallback` cho display styles; web `color-scheme` meta chống FOUC
- **Đàn nguyệt thay đĩa vinyl**: `DanNguyetDisc` (thân gỗ + rosette 8 cánh + 2 dây + bridge) — vẽ đúng 12→300px; `ImperialTabBar` vàng kim thống nhất learning/restoration/creation; sidebar rim ấn triện; EmptyState gold ring + scrollable
- **Chống lag**: Home chuyển `CustomScrollView` + `SliverGrid` lazy; `RepaintBoundary` quanh chart hướng dẫn/VU/preview/skeleton/header creation; perf gate tick thu **median 0.88ms** và scroll 200 mục **2.66ms** (< 8ms)

### Chấm điểm trung thực (T5)
- **Octave-normalize**: hát lệch quãng tám (nam/nữ) không còn bị điểm 0 — err chuẩn hóa ±1200c + flag `octave_diff` + hint; drill thang âm giữ nguyên phạt octave (`octave_normalize=False`)
- **Mã lỗi cấu trúc thay điểm 0 im lặng**: âm yếu/quá ngắn/không giọng/mẫu hỏng → 422 `{code: too_quiet/no_voice/too_short/reference_invalid}` + client dịch VI/EN (hết dump JSON thô)
- **Truncation flag**: take >35s ghi `truncated` + `uploaded_seconds`/`analyzed_seconds` — client cảnh báo "chỉ chấm Ns đầu"
- Verdict người học 20/50→**35/65 cents** · ngưỡng segmentation hợp nhất 80=100c · metrics tính trên contour đã smooth · `sample_key` bỏ sha256 lặp mỗi request

### Per-word thật (T6)
- `words[]` trả onset/offset/voiced_ratio/err/verdict **từng từ** (line_times voiced-segment + chia tỷ lệ ký tự, `words_alignment` khai báo trung thực) — sửa lỗi trục thời gian section≥1 toàn "unclear"; client word chips **bấm được** (nghe mẫu đúng đoạn từ) + karaoke highlight word-level

### Thang Ca Huế phi-cân bằng (T7)
- Thay 12-TET piano: **Bắc [0,154,386,498,702] · Nam [0,154,386,631,702] cents** (Trần Văn Khê), tên nốt Cung/Thương/Tần/Xứng/Phu; match tolerance 130c; reference audio/contour dùng tần số mới
- **Ornament không bị phạt**: vibrato MAD ×0.4 + thưởng tối đa +5 vào score; **DTW band 0.12→0.25** cho phép học chậm align được

### Máy trạng thái luyện hát sạch (T8)
- Hết chấm nhầm take: xóa result cũ khi thu lại · `takeNo` chốt trước await upload · epoch kill khi đổi lesson · grade khóa khi đang thu/đếm nhập · cross-tab mic guard · scale grade guard
- **Count-in có UI đếm ngược** (beat flash + số) · lỗi có retry + dịch VI/EN theo mã · MIDI download ký URL cả desktop · `RecordingController.anyBusy` registry

### Trải nghiệm dạy học (T9)
- Contour hướng dẫn hiện **trước + sau khi thu** (không chỉ khi đang thu); A/B take thật (take tốt nhất có huy hiệu, bấm nghe lại); thang âm nghe lại bản thu; count-in theo tốc độ 0.5x; history chart theo ngày thật + rows bấm xem được bài học

### Web parity + hiệu năng (T10)
- `LocalPitch.analyzeChunked` (yield mỗi 24 frame) — web hết freeze sau take; test parity chunked↔sync

### Điều hướng + a11y + tài nguyên (C5–C7)
- **C5**: `LazyIndexedStack` giữ nguyên state tab khi chuyển qua lại (hết mất form/kết quả) + `PopScope` back ở tab trong → về Home (hết thoát nhầm app) · history rows bấm xem được
- **C6**: tooltip 3 IconButton còn thiếu · tap target 48dp (speed/take chips + word chips) · Tab traversal + Semantics field có test
- **C7**: assets đúng chuẩn 2 file logo 1024² · test render dpr 1x/2x/3x

### 🔴 Vá thật: PBKDF2 GIL starvation (D11)
- Flood CPU 40 luồng làm health trễ 5s (GIL starve event loop) — `_PBKDF2_GATE` semaphore (2–8 theo CPU) bó concurrent PBKDF2 trong `hash_password`/`verify_password`; rerun DOS raid **16/16** health 6/6 mẫu 200

### Kiểm định
- pytest **389/389** (+2 test khóa PBKDF2 gate) · flutter analyze **0** · flutter test **151/151** · matrix render **14 màn × 9 khổ (đủ xoay) × 2 theme** 0 overflow · font VN **7/7 đủ dấu** (fontTools cmap) · build web ✓ · secrets/debug scan diff = 0
- **Bảo mật D1→D16 toàn CLEAN trên sân cô lập :8004**: basic probe **24/24** · SQLI **84.016 lượt CLEAN** (13 nhóm) · XSS **1.848 CLEAN** + khai thác thật thất bại 4 lớp (JSON escape · USERNAME_RE · CSP · Flutter canvas 0 DOM sink) · CSRF **478.628 forged CLEAN** + kiến trúc Bearer-only/zero-cookie đo được · PWD-HUNT **23/23** · IDOR+ma trận **16/16 (204 tổ hợp 0 lệch)** · UPLOAD **18/18** (traversal/MIME/chunked/signed-URL) · RACE **15/15** · TOKEN **20/20** (TTL 72h/8h · ký chéo · epoch kill phủ slid) · DOS **16/16** (sau vá) · RATE-LIMIT **8/8** (default config: boundary req 119 · XFF toàn 429 · 429 uniform) · ADMIN-MAX **27/27 "bất khả xâm nhập"** (kể cả dưới bão 16 thread) · KILL-CHAIN **29/29 giai đoạn chặn** (7 chuỗi phối hợp) · FINAL ASSAULT **24.818 req · 0 breach** · D16 review final **0 lỗ hổng mở** (3 lớp: vá↔test 18/18 · spot sweep 8/8 · invariants admins==1 'admin'=0)
- **MEGA B2**: 24k→29.5k VU × 4 hình thái — 5xx=0 · health max 19ms/50 mẫu · RSS 308<400MB · shedding env-tunable chứng minh
- Sân bảo mật mới :8004 `~/hue_bao_mat_005/` (DB/SECRET/invite riêng, launchd KeepAlive)

## 0.0.4 (chính thức) (2026-11-14)

> Đợt "dạy học hát trọn vẹn + chốt hạ dọn nợ": karaoke theo timing âm học thật của bản mẫu, chấm điểm theo từng từ, so sánh take, chuỗi ngày luyện tập; song ngữ trọn lời gợi ý chấm điểm; web có đủ VU meter + tự dừng im lặng + xem trước giọng; knob backlog cho bão tải.

### Dạy học — timing thật (thay chia đều thời lượng)
- **Timing từng câu lời từ âm học của bản mẫu**: `line_times` tính từ các khung có giọng (F0 > 0) của contour bản mẫu — câu nào gắn vào cụm giọng tương ứng, ranh giới câu là điểm giữa khoảng lặng giữa hai cụm; câu chưa khớp được cụm thì chia đều **trong vùng có giọng** (không còn trải lời lên phần im lặng đầu/cuối câu). Server tính lúc build bài học bằng contour full-res (32ms/frame), lưu vào cache; bài học cũ chưa có `line_times` được tính lại khi trả API từ contour cache (không phải rebuild cache)
- **Karaoke khi thu dùng timing thật**: dòng đang hát bôi đậm theo cửa sổ câu thật + vạch ranh giới câu (nét đứt) trên đường tham chiếu; mất `line_times` thì tự quay về chia đều (fallback, không vỡ)
- **Chấm theo từng từ**: dải từ của câu tô màu theo verdict của nốt rơi vào cửa sổ từ (xám = không có dữ liệu nốt), tooltip từ hiển thị verdict + cents + onset ms
- **Đếm nhập (count-in) bài học đã dùng BPM thật của bài** từ trước — bản này giữ nguyên và kiểm chứng; thang âm vẫn 60 BPM (thang âm không có BPM riêng)

### Song ngữ trọn lời gợi ý chấm điểm
- Server trả thêm **mã có cấu trúc**: `hint_codes` từng nốt (pitch_high/pitch_low/pitch_slightly_high/pitch_slightly_low/onset_late/onset_early/hold_longer/vibrato_good/unclear_voice/ref_unclear_here/note_not_in_ref), `verdict_counts` + `summary_codes` ở metrics (chấm lesson lẫn thang âm đều có) — text tiếng Việt giữ nguyên làm fallback cho client cũ
- Client tự ghép lời gợi ý VI/EN từ mã + số liệu đã parse (cents, ms) — hết cảnh user EN nhìn text Việt; áp cho tooltip nốt, summary chấm câu, thang âm
- Mã nguồn logic dịch/tách tách thành `teaching_utils.dart` (thuần Dart, có test riêng)

### So sánh take + tiến độ luyện tập
- **Điểm từng take được lưu lại** (3 take/câu) — chọn take nào hiện đúng kết quả đã chấm của take đó, có hàng "Điểm từng take: T3: 86.2 · T4: 71.5" để so A/B; take chưa chấm thì chấm lại như cũ
- **Chuỗi ngày luyện (streak)**: đếm ngày luyện liên tiếp (hôm nay hoặc hôm qua về trước), tổng số lần luyện, biểu đồ 7 ngày gần nhất — tính từ lịch luyện tập máy chủ (mọi bài học) hoặc lịch cục bộ khi không đăng nhập

### Web parity học hát
- **VU meter hoạt động trên web**: bản ghi âm web (pcm16bits → MicRecorderDelegate) có `getAmplitude` dBFS thật — poll 200ms (desktop 120ms) thay cho timer 1s cũ; sửa lại khẳng định cũ "web không có getAmplitude" ở mục 0.0.4-preview (đo lại trong source record_web 2.1.3: có, trả dBFS thật)
- **Tự dừng im lặng chạy cả web**: cùng ngưỡng -35 dB / 1.2s với desktop
- **Xem trước giọng trên web**: `LocalPitch.analyze` chạy trên take bytes (giới hạn 10s để nhẹ máy) — trước đây chỉ desktop

### Hạ tầng tải
- Knob `UVICORN_BACKLOG` (mặc định 2048) cho `run_server.py`, `deploy_lan.sh` và plist launchd — Linux VPS hưởng lợi khi bão tải; **macOS bị kernel cap `kern.ipc.somaxconn=128`** (đã đo ở bien-ban-kiem-dinh-0.0.1: `--backlog 8192` không giúp gì) — ghi chú vận hành đầy đủ trong `.env.example` (kèm cách chỉnh shedding theo cỡ server)

### Kiểm toán nợ cũ (audit 0.0.0) — chốt trạng thái
- **A13 (hướng dẫn bảo mật deploy LAN): ĐÃ ĐÓNG** — phát hành trong 0.0.1-alpha với mã B12 (README mục "Triển khai an toàn" + SETUP.md "Lưu ý bảo mật")
- **S11 (email chỉ @gmail.com): ĐÃ ĐÓNG** — 0.0.1 chính thức đổi sang validate email regex chuẩn, ghi trong CHANGELOG 0.0.1
- **S15 (`instrumental: true` cứng trong payload engine): GIỮ NGUYÊN CÓ CHỦ ĐÍCH** — chống phantom vocal theo quy tắc 8, chỉ mở khi model dot2.3 hoàn thành (`server/app/ai/ace_step_engine.py`)
- **Nhóm 3B (tách màn khổng lồ): ĐÃ ĐÓNG** — 0.0.1-beta tách `TaskResultCard`/`InviteManagerSection`/`AccountManagerSection`/`ScalePracticeCard`
- **Nhóm 3D (mã mời one-time): ĐÃ ĐÓNG** — 0.0.1-alpha (W1–W9) + harden race 0.0.1
- **Nhóm 3E (signed URL tải audio công khai): ĐÃ ĐÓNG** — 0.0.1-alpha + mở rộng scope visibility 0.0.2
- Nhóm 3A/3C: không tìm thấy định nghĩa trong repo (chỉ còn trong handoff/session cũ) — ghi nhận trung thực, không thể triage nếu không có bản audit gốc

### Vá sau review vòng 1 (2026-11-14) — 3 TRUNG + 5 NHỎ đã vá, 3 NHỎ không-vá-có-lý
- **Xem trước giọng gắn theo take** (`_takePreviewNo` + `_previewTakeMatches`): chuyển take trong hàng A/B không còn hiện nhầm đường pitch của take khác — preview chỉ hiện khi take đang chọn đúng là take được phân tích
- **Web "đang phân tích giọng..." + defer**: web analyze chuyển sang sau-khi-paint (state hiển thị trước, tính sau qua microtask có guard epoch + try/catch + dọn flag) — hết khựng UI ngay khi bấm dừng mà không biết app đang làm gì; desktop giữ nguyên `compute` isolate
- **Streak chuẩn múi giờ**: server lưu `created_at` UTC (chứng minh bằng snippet: stored=CURRENT_TIMESTAMP=UTC ≠ localtime+7h) — client giờ cộng `DateTime.now().timeZoneOffset` khi parse để chốt ngày theo lịch người dùng, test hermetic với offset inject (không phụ thuộc TZ máy test)
- **line_times bó anchor khi nhiều câu**: câu đầu/cuối bó vào cụm được chọn làm anchor (không còn tính cả cụm nhỏ đã loại nằm trước câu 1); giữ nguyên phủ trọn vùng có giọng cho trường hợp 1 câu — test ghim riêng với fixture có cụm nhỏ 0.1s trước cụm thật
- `lesson_detail`: chỉ tính lại `line_times` khi cache **không có key** (`lt is None`) — section vô lời không còn recompute mỗi request
- Dọn biểu thức phòng thủ thừa trong `section_line_times` (`max(ws, min(ws, we))` → `ws`) — bất biến ws≤we do các cụm rời nhau và anchor có thứ tự
- **my-progress 1 request/grade**: fetch all (limit 400) rồi filter theo bài học phía client, thay 2 request liên tiếp khi mở bài + khi chấm
- `.env.example`: ghi chú launchd — đổi `ProgramArguments` của plist cần bootout/bootstrap lại (kickstart -k không nạp args mới)
- **Không vá có lý do**: NHỎ-3 (fallback line_times thô hơn trên cache cũ — bài build mới đã full-res, cache cũ tự sửa khi rebuild bài học; ép rebuild sẽ vỡ case audio-đã-xóa-cache-còn) và NHỎ-5 (ghép note→từ theo midpoint — đổi sang overlap-ratio là churn không rõ lợi ích, giữ + ghi chú thiết kế) và NHỎ-8 (kernel cap macOS âm thầm — đã ghi docs trong .env.example, không có cách cảnh báo runtime gọn)

### ⭐ REVIEW BẢO MẬT LẦN CUỐI 0.0.4 (2026-11-14, [D16]) — 0 LỖ HỔNG MỞ
- **Lớp 1 — đối chiếu vá↔test (4 vá · 14/14 test khóa PASS)**: ① register timing-oracle → dummy-hash trên failure path ↔ `test_pwdhunt_005_locks` (counter hash deterministic) ② change-password TOCTOU → CAS atomic ↔ `test_race_005_locks` (8-luồng 1-winner + stale 401 + unit stale-reject) ③ nested-JSON RecursionError → depth-guard 64 + handler ↔ `test_dos_005_locks` (4000 tầng → 400 · 30 tầng vẫn qua · handler tồn tại) ④ 429 differential → uniformize 17 site ↔ `test_ratelimit_005_locks` (3 nguồn đồng nhất + source-scan + atomic race) · cộng `test_token_005_locks` (4 test TTL/cross-sign/sliding/unlock-window)
- **Lớp 2 — quét lại toàn bộ bề mặt (46/46 nhóm OK + IDOR mini)**: auth gates 5 · SQLI spot 4 · XSS door + headers 4 · signed-URL giả + body 50MB + nested-depth 3 · 429 uniform 2 nguồn · practice-midi đoán mò · **IDOR admin_only tái-tạo + xác nhận visibility + attacker 404/404** · admin invariants 3 (admins==1 · account 'admin'=0 · integrity ok)
- **Lớp 3 — bằng chứng sống**: pytest **355/355** · **0 Traceback** sandbox · zone check sạch · staged=0 · 14 campaign trước đó toàn CLEAN (chi tiết từng campaign trong memory sổ cái)

### Rate-limit bypass raid 005 (2026-11-14) — 8/8 PASS · uniformize toàn bộ 429
- **Đo được — không bypass**: xoay 150 username → 0×200, boundary 401→429 sạch tại ngưỡng IP-bucket (~120) không trượt · xoay **7 vector IP-header** (XFF đơn/chain, X-Real-IP, True-Client-IP, Forwarded, X-Originating-IP, Client-IP) sau bucket nóng → **toàn 429** (`_client_ip` chỉ đọc socket host) · pre-gate unlock: boundary **401×5 → 429×20 sạch** (2 tầng: pre-gate 20 + failure-bucket 5) · **40 luồng đồng thời khi bucket đầy → toàn 429** (`hit_and_allow` atomic lock — không slip) · unlock bằng user → 403, anon → 401, **đúng MK khi pre-gate 429 → vẫn 429** (không đường VIP)
- **Lỗ hổng differential ĐÃ VÁ**: 429 từ các nguồn có **3 nhóm wording khác nhau** ("too many requests, slow down" / "too many failed attempts…" / "too many concurrent…" + "live streams" + dấu ";" — lộ bucket nào chạm) → **uniformize 17 điểm raise** về hằng số `RATE_LIMIT_DETAIL = "too many requests"` + header `Retry-After: 30` đồng nhất (rate_limit.py), security_log giữ chi tiết phía server; đo lại: **1 biến thể duy nhất**
- **Test khóa mới** (`test_ratelimit_005_locks.py`, +3): body 429 từ 3 nguồn (login-flood/unlock/change-password) đồng nhất · source-scan mọi điểm raise 429 phải dùng hằng số (bắt regression) · `hit_and_allow` 200 luồng đồng thời limit 20 → **đúng 20 lượt qua** (atomic)

### Vá sau DoS-raid 005 (2026-11-14) — 1 lỗ hổng thật: nested-JSON gây 500 RecursionError
- **Tái hiện**: POST `/api/task` với JSON lồng 4000 tầng → **500** (`RecursionError: maximum recursion depth exceeded` trong traceback — json/pydantic parse nổ recursion trên body không giới hạn độ sâu)
- **Vá 2 lớp**: ① **depth pre-check** trong `BodyLimitMiddleware` — mọi body `application/json` được scan O(n) đo nesting, **>64 tầng → 400 "json nesting too deep"** trước khi vào route (bảo vệ mọi JSON route, nesting 30 tầng hợp lệ vẫn qua) ② **exception handler `RecursionError` toàn cục → 400** (phòng thủ các nhánh parse khác)
- **Đo lại sau vá**: nested 4000 → **400** · nesting 30 → vẫn 200 · CPU-flood login 40 luồng × 45s (81.945 req PBKDF2) → **0 5xx** (lockout 429 giữ) · SSE hold 8 kết nối × 30s — probe đọc trong lúc giữ 4/4 200 max 26ms (SSE async + limit 8/client + deadline 960s) · 6 transcribe DSP đồng thời (dồn worker pool) → 0 5xx, shed đúng inflight guard, **tự hồi phục** · 50MB stream → 413 trong 0.1s · health toàn bão 5-28ms
- **Test khóa mới** (`test_dos_005_locks.py`, +3): nested 4000 → 400 + "nesting" · nesting 30 vẫn qua · RecursionError handler tồn tại toàn cục

### FINAL ASSAULT 005 (2026-11-14, [D15]) — 9/9 PASS · TỔ CHỨC HACKER THẤT BẠI
- 10 team × 3 đợt × 90s = **28.582 req** đa hình thức đồng thời (SQLI/XSS/CSRF/BRUTE/IDOR/DoS/ABUSE-revoke-churn/HEADER-XFF + health-watch 3s + nền tải thật): **breach=0 · 5xx-thật=0 · health-fail=0** xuyên suốt
- Bất biến sau chiến dịch: admins==1==ghitatruongle · users chỉ tăng từ đăng ký hợp lệ · items không mất · PRAGMA integrity ok · **0 Traceback** · admin login 200 cuối

### Token & session raid 005 (2026-11-14) — 20/20 PASS live + 4/4 test khóa — 0 lỗ hổng, khóa cơ chế sliding đo được
- **TTL đo được**: parse token payload thật — user **72.00h**, admin **8.00h** (±1 phút); sửa expires/epoch trong token → 401 (sig binds cả hai)
- **Token reuse**: sau change-password cả 2 token cũ chết ngay (epoch) · sau revoke-all cả 2 token chết + login lại OK
- **Sliding session — cơ chế đo được**: `/api/auth/me` **re-mint token sliding** (expires tính lại từ thời điểm gọi, 72.00h, epoch giữ nguyên) — session sống khi user active; bất invariant khóa: **token đã-slide cũng chết sau revoke-all/change-password** (epoch kill phủ sliding) · /me không bump epoch (không tự nâng quyền)
- **Ký chéo token ↔ signed-URL bị từ chối cả 2 chiều**: token-sig làm URL `s` → 401 · URL-sig làm Bearer → 401 (payload HMAC khác format: `id.expires.epoch` vs `path.expires.scope`) — unit `verify_path` trực tiếp
- **Step-up unlock**: unlock mở window admin-create 200 · **hết window (monkeypatch 1s) → 403 "admin reauth required"** (window mặc định 600s)
- Test khóa mới `test_token_005_locks.py` (+4)

### Vá sau Race-raid 005 (2026-11-14) — 1 lỗ hổng TOCTOU change-password (stale-read)
- **Tái hiện**: 9 luồng change-password đồng thời (owner + 8 "attacker" cùng biết MK cũ) — **9/9 thành công** vì mỗi request verify `old_password` trên **snapshot hash cũ** rồi ghi đè lẫn nhau (last-writer-wins) → MK cuối là của luồng commit chậm nhất, **owner bị khóa khỏi account của chính mình** (login OwnerNew 401) — kịch bản thực: owner đổi MK để thu hồi quyền attacker → attacker đua cùng lúc → thu hồi thất bại 50/50
- **Vá — CAS atomic** (`crud.change_password_cas`): một câu `UPDATE users SET password_hash=:new, must_change_password=0, token_epoch=token_epoch+1 WHERE id=:id AND password_hash=:old_hash` — verify + write + bump epoch trong 1 statement; `rowcount=0` → 401 "wrong password" (stale snapshot bị từ chối) + log `change_password_stale_race`
- **Đo lại sau vá**: 8 luồng đồng thời → **đúng 1×200**, 7 stale → 401 · epoch=+1 chính xác (không mất increments) · MK winner login 200 · MK luồng thua KHÔNG thành MK thực · cả 2 token cũ chết · write-storm 24 luồng × 45s (register/task/upload/crash-report/task-list) → **0 5xx-thật, 0 'database is locked'** (WAL + busy_timeout=30s), integrity_check ok
- **Race đã chặn sẵn (đo được)**: register trùng username/email 12 luồng → đúng 1 winner (`_invite_lock` + IntegrityError fallback) · upload cùng sha 12 luồng → đúng 1 item (unique sha256 + IntegrityError→dedup) — không cần vá thêm
- **Test khóa mới** (`test_race_005_locks.py`, +2): CAS từ chối stale old_hash + epoch tăng đúng · 8-luồng đồng thời đúng 1 winner + MK luồng thua không thành MK thực + token cũ chết
- **Cập nhật test cũ** `test_beta_accounts.test_parallel_change_password_all_old_tokens_die`: assertion "tất cả 200" khẳng định hành vi last-writer-wins (chính là lớp lỗi vừa vá) → đổi sang contract CAS (1 winner + thua 400/401), giữ nguyên invariant cốt lõi "chỉ 1 token sống sót + token gốc chết"

### Vá sau PWD-hunt 005 (2026-11-14) — 1 lỗ hổng thật: register timing-oracle username enumeration
- **Gốc**: register dup-username/email trả 409 **trước** khi `hash_password` chạy (chỉ path thành công làm PBKDF2 600k) → dup ~1ms vs tạo mới ~48ms → **timing delta 47ms cho phép dò username** (login đã có dummy-verify từ trước — register thiếu)
- **Vá**: failure path của `_validate_registration` giờ chạy **dummy `hash_password(p)`** trước khi raise — mọi nhánh lỗi đều tốn cùng lượng PBKDF2 như tạo mới; đo lại thật: delta **47.1ms → 0.5ms**
- **Test khóa mới** (`test_pwdhunt_005_locks.py`, +2): ① dup-username/dup-email phải vẫn chạy hash (counter monkeypatch — deterministic, không assert timing flaky) ② chain admin-create: không reauth-unlock → 403 "admin reauth required" · unlock sai MK 4 lần → 401/429 · unlock đúng → tạo được; vi-policy <12 ký tự bị chặn
- **Sự cố test-isolation đã xử lý**: fixture file mới để lại `ghitatruongle` password khác trong DB session dùng chung → `_mk_admin` của `test_rate_limit_locks` login fail; vá scoped teardown (chỉ xoá user mình tạo), full suite xanh trở lại

### Kiểm định
- pytest **341/341** (340 → +1: clamp anchor với cụm nhỏ trước cụm thật) · flutter analyze **0** · flutter test **123/123** (121 → +2: utcOffset dịch ngày đúng cho offset ±h) · zone check 0 đụng · secrets/IP scan diff = 0 · staged = 0 — **chưa commit/push**
- **Phát hành 0.0.4 (chính thức) 2026-11-14**: bump version 5+1 chỗ · commit `db9031c` (37 file: 29 sửa + 8 mới) · CI **12m17s 6/6 jobs xanh** (flutter/server/windows/android/linux/release) · Release private + public **đủ 5 gói** (android.apk 64.3MB · linux 13.5MB · macOS ditto 24.6MB PlistBuddy 0.0.4 ✓ · web 21.2MB · windows 16.2MB) · **LAN :8000 health version 0.0.4**
- **Chiến dịch ổn định trên server cô lập (2026-11-14)**: verify_beta3 **TOÀN XANH exit 0** — SMOKE **39/0** · DSP-STORM (restore/analyze/compare/transcribe) **5xx=0** health max 308ms RSS peak ~1080MB · STABILITY **6/6 SẠCH** (re-login · practice_sessions · mẫu nghệ nhân · bài học · **P6 restart giữa bão** · **0 Traceback**)
- **Soak 900s 20VU** (`stability_soak.py --soak-seconds 900`): P1 upload-matrix SẠCH · P2 link-storm 120 link sha256 khớp SẠCH · P3 mixed **OK=134.628 · 4xx=0 · 5xx=0 · ex=0 · p50 73ms · p95 316ms** · RSS 316→721→367MB (178 mẫu, không rò) · health max 363ms 0/179 lỗi · P4 **kill -9 giữa upload hồi phục 1.1s · 10/10 file nguyên vẹn** · log server **0 Traceback**
- **Parity engine-optional**: venv basic-pitch **341/341** · venv stub không basic-pitch (PYTHONPATH stub ImportError) **340 passed + 1 skip** đúng mô-típ — điểm DSP teaching mới (timing/hint codes) không đòi engine nặng
- **Giao diện**: analyze **0** · flutter **123/123** — gồm `ui_render_matrix_003` (11 test = **11 màn × 7 kích thước × 2 theme = 154 render 0 exception**), `i18n_bounded_003` (quét toàn bộ screens/widgets), `theme_contrast_test` (WCAG × 2 theme), `ui_hardening_003`
- **MEGA LOAD 24k→29.5k × 4 hình thái — ĐẠT (orchestrator durable `~/hue_mega_005.py`, token mint thật 29.500 user/env)**:
  - **BURST 24k stagger=0**: 27.977 req · 200:448 · 503-shed 12.142 (**5xx-thật=0**) · health rechecks 5-12ms · RSS 194MB
  - **BURST 29.5k**: 32.536 req · 503-shed 6.770 · **5xx-thật=0** · health 5-12ms · RSS 202MB
  - **SAWTOOTH 5 răng ×12s (24k→8k→29.5k→6k→24k ≈ 175k req)**: **5xx-thật=0 cả 5 răng** · health recheck ngay/+3s/+8s/+15s/+30s = 25 mẫu toàn 200, max **479ms** (< 500) · RSS ≤ 234MB
  - **RESTART GIỮA ĐỈNH**: kill -9 giây 12 của burst 29.5k → **markers 2/2 sha256 nguyên vẹn** · login mega00000 =200 · SAU-RESTART burst 29.5k **5xx-thật=0**, health 5-12ms · đo recovery riêng (respawn cùng port, client storm vẫn chạy): **kill → health 200 = 14.31s** (nghẽn accept queue bởi storm client còn chạy — somaxconn=128 trap đã ghi; sau khi storm tắt, health 5-14ms)
  - **COLD-SPIKE (env durable mới, không warmup, thẳng 29.5k)**: **5xx-thật=0** · shed 29.4% · health 13-17ms · RSS 180MB
  - **BARE env (SHED_CONCURRENCY=2500, không --limit-concurrency — chỉ qua env, 0 sửa code)**: BURST 24k **5xx-thật=0** · **shed% bare 21.7% < prod 43.4%** — shedding co giãn theo ENV, cùng code (chứng env-tunable) · health 12-17ms
  - **RSS trần 400MB: max 234MB** · lỗi client (ConnectError 10-25k/bão) là phía client — somaxconn=128 trap đã ghi, KHÔNG phải 5xx server
  - **Env audit**: **43 field Settings 100% env-tunable** (pydantic-settings BaseSettings, gồm núm mới `uvicorn_backlog`); 3 kênh áp dụng: `run_server.py` (limit_concurrency + backlog), `deploy_lan.sh` (--limit-concurrency/--backlog từ env), `.env.example` (37 entry) — không sửa code khi đổi cỡ server; shedding trả **503 + Retry-After** (`main.py:237`), max_in_flight = `settings.shed_concurrency` (`:373`)



## 0.0.4-preview (2026-11-13) — đã phát hành

> Đợt "fix lỗi + tăng tốc": vá 8 lỗi thật (nổi bật nhất là MIDI ký âm bị velocity 1 — gần câm), tăng tốc phân tích âm thanh (cache bản mẫu chấm điểm nhanh ~20 lần), và hoàn thiện tính năng **học hát Ca Huế** — hướng dẫn ngay trong lúc thu (đường tham chiếu + lời bôi đậm theo nhịp), hiển thị đủ điểm chấm, tự động chấm sau thu.

### Sửa lỗi thật
- **MIDI ký âm velocity = 1 (gần câm)**: basic-pitch trả amplitude 0..1 nhưng code cắt `int()` thành 0 — giờ quy đổi đúng `round(127 × amplitude)` như chính basic-pitch làm (`velocity_from_amplitude`)
- **Nút "Chấm điểm"/"Chấm lại" biến mất ở các câu cũ** sau khi thu câu khác (gating theo 1 biến duy nhất) — giờ theo từng câu, có take/kết quả là chấm được
- **Mọi câu thu chung 1 file tạm `/tmp/hue_practice.wav`** — giờ mỗi lần thu một file riêng theo câu + mốc thời gian (hết rủi ro gửi nhầm audio câu khác)
- **Nút "Phân tích" bật được đang khi đang thu** ở tab nghe (phân tích file dở) — giờ khoá khi đang thu
- **3 endpoint upload bài học đọc whole-body trước khi check 15MB** — thêm pre-check `Content-Length` như transcribe (lớp 2 bên dưới BodyLimit middleware)
- **Ký âm không có cache theo sha** — gửi lại cùng file chạy lại toàn bộ inference; giờ có sidecar notes `{sha}_{bpm}.notes.json` (response thêm `"cached": true` khi trúng)
- **SHA-256 15MB chạy trên event loop** + hash trùng lần 2 trong write_artifacts — chuyển vào thread + truyền digest đi
- **Task "pending/queued" chết khi restart không được dọn** — recovery sweep thêm khi chạy chế độ inline (RQ giữ nguyên hành vi)

### Tăng tốc phân tích âm thanh (server)
- **Cache contour bản mẫu chấm điểm**: practice/compare không còn phân tích lại audio mẫu bất biến mỗi lần — benchmark thật: **0.49s → 0.02s (~×20)** cho bản mẫu 12s, điểm số bất biến; cache theo (sha-bài-học, câu, mtime+size file mẫu) tự vô hiệu khi admin upload mẫu mới, tối đa 32 mục
- `_write_wav16` (build bài học) vectorize numpy: loop per-sample 400k lần → 7ms
- `onset_trim` vectorize: 320k mẫu → 5.6ms (trước đây loop Python per-sample)
- `rms`/`zero_crossing_rate`/`spectrum` (features) vectorize numpy + cache Hann window; có test so khớp với phép tính tay
- **Resample có lọc chống chồng phổ** (`scipy.resample_poly` thay nội suy tuyến tính) khi hạ 44.1k→16k — chính xác hơn cho giọng hát, không chỉ nhanh hơn
- Basic-pitch: pre-resample 22050 trước khi ghi WAV tạm (librosa không phải resample nữa); knob `BASIC_PITCH_WARMUP=1` để nạp model ngay khi khởi động server (mặc định tắt, .env.example có hướng dẫn)
- `GET /api/lessons` hết parse cả JSON cache (kèm contour 400 điểm) từng bài chỉ để lấy số câu — đếm từ thư mục WAV section
- Knob mới env-tunable: `HEAVY_INFLIGHT_PER_USER` (mặc định 2); endpoint `/api/music/evaluate` có gate inflight (trước đây không có); dọn knob chết `DATASETS_DIR`

### Tăng tốc giao diện học hát (client)
- **Hết rebuild toàn màn hình 8 lần/giây khi thu**: VU meter chuyển sang `ValueNotifier` + `ValueListenableBuilder` (timer 120ms không còn `setState` cả trang)
- `LocalPitch` (phân tích giọng trên máy): **nội suy parabolic** khớp chuẩn server (trước đây lệch tới ~40 cents do chọn lag nguyên) + tái dùng buffer
- Ký URL mẫu nghe mở song song (`Future.wait`) thay N+1 tuần tự; **thanh tiến độ upload** khi chấm điểm (onProgress của API trước đây bỏ trống)
- Chart xem trước take giới hạn 300 điểm

### Hoàn thiện học hát Ca Huế
- **Hướng dẫn trong lúc thu**: đường tham chiếu của câu + lời karaoke bôi đậm theo nhịp thu (mô hình chia đều theo thời lượng — mô phỏng, chưa có timing từng câu chữ thật)
- **Hiển thị đủ điểm chấm**: số nốt khớp/thiếu, cảnh báo "bản mẫu không rõ — đang chấm với bản gốc nhiễu" khi `referenceQuality=poor` (trước đây parse mà không dùng)
- **Verdict từng nốt dịch song ngữ** theo mã (`ok/minor/off/octave/unclear`) — lời gợi ý chi tiết vẫn là text server tiếng Việt (hạn chế đã biết)
- **Tự động chấm sau khi thu** (tùy chọn tắt/mở, mặc định tắt) + đếm nhập trước thu thang âm
- Bỏ cap 24 nốt chip; tooltip nốt hiển thị verdict đã dịch + gợi ý

### Kiểm định
- pytest **320/320** (mốc 0.0.3 = 305 → +15: velocity, cache roundtrip/invalidation, pre-check 413, recovery task, cache reference ×5, resample anti-alias, write_wav16, summary, inflight)
- flutter analyze **0** · flutter test **107/107** (+4: parabolic 220Hz/330Hz, WAV hỏng → null, key i18n mới)
- Benchmark DSP thật: compare **×19.7** · onset_trim 5.6ms/320k mẫu · write_wav16 7ms/400k mẫu · resample anti-alias 53ms/441k mẫu
- Probe live trên sân tập :8003 với code mới: **8/8 PASS** (cache trúng lần 2 + notes identical · body 16MB → 413 · evaluate guard · health) · **0 Traceback** · `integrity_check=ok`

### Vá sau review vòng 1 (2026-11-13) — 2 TRUNG + 7 NHỎ
- **Cache ký âm tách key theo bpm chính xác + engine** (`{bpm:g}_{engine}`): bpm 60.5/60.7 không còn ăn nhầm cache của nhau, engine yêu cầu được tôn trọng (trước đây key `int(bpm)` làm 60.5 trả notes quantize theo 60; artifacts giữ nguyên key cũ — hành vi có sẵn)
- **Ghi notes cache atomic** (tmp + replace, pattern lesson cache) + log warning khi lỗi thay vì nuốt im lặng
- **Key cache bản mẫu chấm điểm = sha256 bytes** thay mtime+size (diệt TOCTOU stat-sau-read; chi phí hash ~40ms « 0.5s DSP)
- **`_reference_state` khóa theo key khi tính**: 4 thread cùng mẫu mới chỉ tính 1 lần (lock-map có trần 256, test 4-thread ghim `estimate_f0` gọi đúng 1 lần)
- Resample: pad cuối lặp mẫu cuối thay zero (tránh click nếu resample_poly trả ngắn — nhánh phòng thủ)
- `lesson_summary` chỉ đếm glob WAV khi cache JSON đã có (hết trạng thái "đếm dở trong lúc build")
- Client: guard `mounted` cho `_uploadProgress` (finally + onProgress) — hết throw ValueNotifier-sau-dispose khi rời màn giữa chừng; `_stopEverything` guard `!mounted` sau các await player (gốc thật của race — stop-handler đã có sẵn guard `!mounted` tại :244, nhận xét review vòng 1 về chỗ này đã được sửa lại)
- Client: dọn file take cũ trong /tmp (xóa file đường-path trước khi `_recordPaths` ghi đè sau khi take mới đọc bytes thành công; xóa nốt toàn bộ khi dispose)
- Auto-grade chỉ nộp take **≥ 2 giây** (bản thu cắt sớm bởi tự-dừng-im-lặng không tự chấm)
- Web: timer 1s cập nhật `_recElapsed` → karaoke + vạch tiến độ hoạt động cả trên web (VU meter vẫn ẩn — không có getAmplitude trên web)
- Dọn unused import trong test ghim

### Hạn chế đã biết (trung thực)
- Lời gợi ý chấm điểm chi tiết (`hint` từng nốt, `summary_hint`) vẫn là tiếng Việt từ server — chỉ nhãn verdict được dịch; bản dịch đầy đủ cần server trả mã có cấu trúc (bản sau)
- Karaoke khi thu chia đều thời lượng theo số dòng lời — chưa có timing từng câu chữ thật
- Web: không có VU meter/tự-dừng-im-lặng/xem-trước-giọng (phần trước đã ghi — giữ nguyên); hướng dẫn khi thu trên web hoạt động với timer 1s (mượt ít hơn desktop)
- Cache transcribe/notes sống theo retention `practice_midi_retention_days` (7 ngày, cùng thư mục artifact) — hết hạn là tính lại; artifact `.mid`/`.musicxml` vẫn trùng key cho bpm lẻ (hành vi có sẵn từ trước, không đổi trong đợt này để không hỏng artifact cũ)
- `HEAVY_INFLIGHT_PER_USER` áp mỗi (loại × user) — một user vẫn có thể chạy song song nhiều loại DSP khác nhau (thiết kế cũ, giữ nguyên)
- `int | None` trong `user_inflight.py` đòi Python ≥3.10 — nền đã yêu cầu ≥3.10 từ trước (`security_log.py`), không phải lỗi mới
- venv Python 3.9 không import được app (tình trạng có trước từ 0.0.3)
- N6 glít metronome phần còn lại phụ thuộc nền tảng (giữ nguyên từ 0.0.2)

## 0.0.3 (chính thức) (2026-11-11)

> Bản chính thức của chuỗi 0.0.3: nền beta đã kiểm định trọn vẹn + đợt đại tu ĐỒ HOẠ & GIAO DIỆN — bản sắc "cung đình Huế" bằng font riêng và hoạ tiết vẽ code, hệ chuyển động trọn vẹn, dọn sạch màu cứng và thống nhất bộ widget. Không thêm tính năng mới, không đổi cấu trúc điều hướng.

### Đồ hoạ — bản sắc thị giác
- **Font riêng 2 tầng, hỗ trợ trọn dấu tiếng Việt** (giấy phép OFL, bundle ~1.1MB): Playfair Display cho tiêu đề (chất serif cung đình) + Be Vietnam Pro cho thân bài — hết cảnh mỗi nền tảng một mặt chữ (trước đây khai 'Roboto' nhưng không bundle)
- **Hoạ tiết cung đình vẽ bằng CustomPainter** (không cần file ảnh): lớp sóng nước + hoa văn kim cương phủ mờ trên hero Trang chủ, banner Sáng tạo, card album; **đĩa nhựa VinylDisc** vẽ rãnh vây + máng sáng thay icon `Icons.album` ở màn nghe Kho di sản
- Màn Đăng nhập có header thương hiệu (logo + tên app chữ display)

### Giao diện — sửa lỗi thật
- **3 chỗ chữ gần như tàng hình ở light mode trong màn Sáng tạo** (lời bài hát, hướng dẫn vần, banner giai điệu khoá dùng màu dark-theme viết cứng) — giờ theo theme
- Note "không đặt lại mật khẩu" màn Đăng nhập không còn hộp vàng sáng lùn trong dark mode
- Sidebar và pill trạng thái server dùng đúng token theme (trước đây lặp palette viết cứng ngoài AppTheme)
- TabBar pill ở Học hát/Phục dựng và spinner trong nút so sánh dùng `onPrimary`; card engine offline Quản trị dùng `statusDanger` thay `redAccent`
- Thống nhất widget kit có sẵn: EmptyState (Lịch sử/Sáng tạo/Kho lưu trữ/Mời/Tài khoản), ErrorPanel (Đăng nhập/Sáng tạo/Mời/Tài khoản), `statusColor()` và ChartPalette dùng một nguồn duy nhất

### Chuyển động (motion) — từ số 0 lên hệ trọn vẹn
- Page transitions chuẩn nền tảng (Cupertino trên macOS/iOS, fade-up Android/Windows/Linux)
- **Skeleton loader nhấp nháy thay 10 chỗ spinner trần** (Kho di sản, Sáng tạo, Quản trị ×4 — Tổng quan/Kho/Bài học/Crash — Bảo mật, Phục dựng, danh sách bài học Học hát, player đang nạp)
- Stagger entrance cho lưới Trang chủ (danh sách dài chỉ dùng skeleton — không stagger từng dòng để tránh phát lại animation khi cuộn)
- Chart: tooltip chạm tới tay, trục Hz/giây chuẩn hoá, lưới mảnh — một helper chung cho cả 5 biểu đồ

### Responsive, a11y, i18n
- `AppBreakpoints` hằng số chung thay 3 mốc phân tán 720/860/900
- Nút chạm tối thiểu 44dp (nút Phục dựng trong danh sách, nút hủy tác vụ, switch đếm nhập bỏ scale 0.85, nút VI/theme sidebar thu gọn)
- Semantics + Tooltip cho công tắc luyến láy (trước đây là GestureDetector trần)
- Label dropdown giọng/tông độ/tâm trạng dịch sang tiếng Anh cho user EN — **value gửi máy chủ giữ nguyên chuỗi Việt (API không đổi)**

### Vận hành
- Dọn dẹp định kỳ **giữ lại marker `.gitkeep`** (3 marker storage/heritage bị maintenance xoá mất trước đây — đã khôi phục + test ghim)
- Bump version `0.0.3-beta` → `0.0.3` (FastAPI title, /health extended, app, smoke assert)

### Kiểm định
- pytest **296/296** trên venv có basic-pitch (thêm 1 test `.gitkeep` survives cleanup); parity venv Python 3.9 không còn import được app (code cần ≥3.10 — tình trạng có trước, không thuộc đợt này)
- flutter analyze **0** · flutter test **90/90** (+9: 3 test màu cứng light/dark, 1 render motif + đĩa nhựa, 4 test 360dp cho Sáng tạo/Phục dựng/Học hát/Quản trị, 1 test label i18n)
- Build web release OK

## 0.0.3-beta (2026-11-09)

> Đợt vá nền tảng ổn định: chấm dứt triệt để lỗi "chết im lặng" khi ký âm đồng thời (NK3), trả nợ UI trần lưu trữ đã hứa ở 0.0.2, và siết endpoint tác vụ không còn nhận đường dẫn file từ client.

### Máy chủ — hết treo vô hạn khi ký âm đồng thời (NK3)
- Basic-pitch có trần chờ khoá (mặc định 90s, `BASIC_PITCH_LOCK_WAIT_TIMEOUT`): engine bận trả 503 "engine busy" lịch sự thay vì treo request vô hạn; lối tắt cache model đọc ngoài khoá nên không còn chặn đứng sau trần này
- Trần thời gian chạy 1 lần predict (mặc định 600s, `BASIC_PITCH_RUN_TIMEOUT`): engine kẹt bị cô lập (poisoned) — trả 503 cho mọi request mới cho tới khi thread kẹt kết thúc rồi tự phục hồi với model mới; không còn chết lan toàn bộ
- Worker pool không còn nuốt exception im lặng: mọi lỗi task (kể cả BaseException) đều vào log; worker sống sót qua task lỗi và tiếp tục rút hàng đợi

### Máy chủ — endpoint tác vụ sạch hơn
- `POST /api/task` không còn nhận `audio_path` do client cung cấp — chỉ nhận `heritage_id`; server tự tra file gốc theo item và kiểm quyền xem trước khi dispatch, client gửi kèm audio_path cũng bị bỏ qua

### Ứng dụng
- Màn Cài đặt có khối **"Lưu trữ"**: người dùng thường thấy "đã dùng X / trần Y" kèm thanh tiến độ (đỏ khi chạm trần); admin trưởng thấy "Không giới hạn"; refresh tự động khi mở màn — trả nợ ghi nhận "UI hiển thị sẽ vào bản sau" của 0.0.2

### Kiểm định
- Review chuyên sâu 2 vòng (tự soi từng diff + 2 agent độc lập tuần tự server → client): **12 findings — các lỗi thật đã vá hết**, đáng chú ý nhất: bản rewrite basic-pitch từng làm **mất khối ghi WAV** (file 0 byte → predict luôn fail → fallback DSP âm thầm, test cũ không bắt được vì fake predict không đọc file) — đã khôi phục + thêm test ghim đọc lại file WAV; và race 2 helper predict đồng thời trên cùng model sau một lần stall — đã thêm re-check trong khoá
- pytest **279/279 (0 skip)** trên venv có basic-pitch — test 440Hz chạy thật engine neural (model nạp + predict + bắt đúng MIDI 69); **278 passed + 1 skip** trên venv không có basic-pitch (parity); thêm 9 test NK3: lock-timeout fail-fast · fast-path cache model không chặn khoá predict · ghi WAV hợp lệ (1 kênh/16-bit/đúng số mẫu) · engine stall poisoned + tự phục hồi · 503 cả 2 endpoint transcribe + evaluate · pool sống sót BaseException + log · task theo heritage_id (404 chặn lộ item admin_only · 400 thiếu heritage_id · audio_path client bị bỏ qua)
- flutter analyze **0** · flutter test **76/76** (thêm 6 test card Lưu trữ + nhánh quota=0)
- Build web release OK · Storm ký âm 16 người dùng đồng thời trên server cô lập: **CLEAN** — 16/16 → 200 (wall 4.7s với basic-pitch thật, 0 thread kẹt), wave hồi phục 16/16 → 200 trong 0.1–0.3s, health 0 bad, 0 Traceback; probe đơn chứng minh `engine=basic_pitch`, bắt đúng 440Hz
- Verify orchestrator trên server cô lập 0.0.3-beta (chạy lại sau review-fix): Smoke E2E **39/39** · DSP-storm **SỐNG/SẠCH** (restore 12×200 · analyze 18×200 + 6×429 đúng trần per-user · compare/transcribe 200 hết · **5xx=0** · health max 391ms · RSS đỉnh ~864MB) · Stability restart-giữa-bão **SẠCH** — dữ liệu nguyên vẹn, 0 Traceback

### Hạn chế đã biết (trung thực)
- Helper predict nếu kẹt cứng trong native code (hiếm) sẽ giữ engine ở trạng thái 503 cho tới khi thread đó tự kết thúc hoặc server khởi động lại; trạng thái này lộ ra ở `/health` extended qua `basic_pitch_stalled` để giám sát

### Bảo mật — đợt săn vá 2026-11-10 (bổ sung sau bản beta)
- Vá: F-pwd1 · F-rl1 (rate-limit) · F-race + 3 đường IDOR chặn (B1/B2/B3) · guard mạo danh admin (impersonation-guard) · hardening epoch-equality / early-abort / race-serialized
- Thêm 4 bộ test khóa mới: test_idor_locks · test_nk3_resilience · test_rate_limit_locks · test_upload_surface_locks
- pytest sau đợt này: **295/295 (0 skip)** · flutter test 81/81 · basic 45/45 · Kill-chain 43/43 · Final assault 42.2k hits=0

## 0.0.2 (chính thức) (2026-11-08)

> Bản chính thức của chuỗi 0.0.2: nền beta3 đã kiểm định trọn vẹn + lớp "governance" cho chạy dài ngày tháng — dọn dẹp tự động khi server đang chạy, trần lưu trữ theo người dùng, backup cơ sở dữ liệu, crash-log chỉ admin xem. Không thêm tính năng mới ngoài các mục bền vững này.

### Độ bền lưu trữ (disk governance)
- **Dọn dẹp định kỳ khi server đang chạy** (mỗi 6 giờ, `MAINTENANCE_INTERVAL_HOURS`): toàn bộ retention 7/14/30 ngày không còn chỉ chạy lúc khởi động hay chờ admin bấm nút — server chạy bằng launchd nhiều tháng vẫn tự giữ đĩa sạch
- Thêm 3 cây lưu trữ vào dọn dẹp: `heritage/restored/` (bản phục hồi trước đây ghi đĩa vĩnh viễn), `heritage/musicxml/` (MusicXML ký âm) và `lesson_samples/<sha>` mồ côi khi bản ghi gốc đã bị xóa (`RESTORED_RETENTION_DAYS`, `MUSICXML_RETENTION_DAYS`)
- **Trần lưu trữ theo người dùng** (mặc định 500MB, `USER_STORAGE_QUOTA_MB`): upload vượt trần nhận 413 kèm thông điệp dung lượng đã dùng; admin trưởng không trần; `/api/auth/me` trả `storage_used_bytes` / `storage_quota_bytes`
- Xóa tài khoản giờ xóa sạch `practice_sessions` của họ (trước đây thành mồ côi vĩnh viễn trong DB)

### Độ bền server khi chạy dài
- **Worker pool có trần** (`WORKER_THREADS=8`): transcribe/restore/instruments + sinh nhạc không còn spawn thread mới mỗi task — 100 người dùng đồng thời không còn nhân vô hạn thread
- `ThrottleInterval=15` vào plist launchd — crash-loop không còn spin-restart liên tục dồn ứ log (log launchd trước đây đã tới 30MB)
- `/health` chế độ extended thêm `rss_mb` / `threads` / `db_wal_mb` — giám sát rò rỉ bộ nhớ và WAL khi chạy dài

### Độ bền dữ liệu
- Script backup `server/tools/db_backup.sh`: sqlite online backup không khóa server + integrity check + xoay N bản (mặc định giữ 7) — chạy tay hoặc treo launchd/cron
- Bảng `schema_meta.schema_version` — migration có mốc version chính thức, chuẩn bị cho nâng schema tương lai

### Crash log — chỉ admin trưởng xem
- App gửi crash-log lên server lúc khởi động (nếu còn đăng nhập): `POST /api/crash-reports` (bắt buộc đăng nhập, ≤256KB, rate-limit)
- Chỉ admin trưởng xem được: tab **"Crash"** mới trong màn Quản trị (danh sách, xem chi tiết, xóa tất cả); người dùng thường không thấy crash của ai, kể cả của mình trên server
- Vẫn lưu cục bộ xoay 5×256KB; gửi thành công thì dọn bản chính để không gửi trùng

### Ứng dụng — dọn đĩa khi dùng lâu
- File tạm phát nhạc/beep metronome (`hue_play_*.wav` / `hue_beep_*.wav`) trước đây mọc mới mỗi lần bấm và không bao giờ xóa — giờ tự xóa file cũ ngay và dọn nốt khi đóng; hết cảnh đầy đĩa khi luyện tập dài
- File tải về rồi chia sẻ trên mobile (MIDI/MusicXML ký âm, bản luyện) được **xóa sau khi chia sẻ** — temp dir không còn tích đống

### Hạn chế đã biết (trung thực)
- Màn hình hiển thị "đã dùng X / trần Y" cho người dùng đọc từ `/api/auth/me` — API đã trả đủ, UI hiển thị sẽ vào bản sau
- N6 glít metronome: đã chặn tiếng click chảy vào bản thu + chuỗi hóa thao tác; phần còn lại phụ thuộc nền tảng
- SQLite 1 file: khi mở ra public internet nên đặt sau reverse-proxy và bật backup định kỳ bằng `db_backup.sh`

### Kiểm định
- pytest **263/263** (thêm 14 test hồi quy: dọn dẹp 3 cây + lesson_samples mồ côi · quota 413/admin exempt · cascade practice_sessions · schema_meta · worker pool · backup roundtrip + xoay · crash-report flow admin-only + trần 256KB)
- flutter analyze **0** · flutter test **70/70** (thêm tab Crash 7 tab Quản trị + file tạm tự xóa) · build web release OK
- Smoke E2E **39/39** + verify orchestrator TOÀN XANH trên server cô lập 0.0.2 (DSP-storm SỐNG/SẠCH: restore 12×200 · analyze 18×200+6×429 đúng trần per-user · compare/transcribe 200 hết · **5xx=0**, health max 334ms; stability restart-giữa-bão SẠCH; 0 Traceback)
- Soak dài **1800s (30 phút)** 18 VU: **28/28 SẠCH** — OK=68.495 · 4xx lịch sự=5.719 · **5xx=0 · 0 exception** · p50=158ms · p95=583ms · hồi phục <20s · restart giữa soak không mất dữ liệu
- Battery tấn công trên sân tập chạy code 0.0.2: SQLi / XSS / CSRF / **Kill-chain 6 chuỗi** / **PWD-Hunt 14/14** (driver dựng lại) — toàn bộ **0 breach**; duy nhất 1 phát hiện = artifact test đã biết từ beta3 (422 body-thiếu trả trước 403 khi thiếu xác thực lại — auth vẫn ép khi request đủ)

## 0.0.2-beta3 (2026-11-08, bản beta cuối cùng, trọng tâm ổn định server + client)

> Đợt nâng cấp vá 17 phát hiện ổn định mới (kiểm chứng file:line từng cái) + hoàn tất 9 mục beta2 để lại; trả nợ "DTW 35MB"; mở vùng kiểm định trống duy nhất còn lại: endpoint DSP nặng chưa từng chịu tải thật.

### Máy chủ — hết chặn event loop + RAM đỉnh
- Decode WAV không còn đứng toàn máy chủ: `/api/music/analyze-pitch` chuyển decode sang luồng nền (trước đây 1 file 15MB chặn mọi người dùng khác 1–4 giây)
- Upload heritage không còn chặn event loop khi băm SHA-256 + ghi đĩa
- RAM đỉnh khi chấm điểm giảm hàng chục lần: decode cắt theo thời lượng TRƯỚC khi giải mã + dùng mảng NumPy thay danh sách Python (trước đây ~0.5–1GB/request cho file dài)
- Ký âm mở kết nối DB SAU khi xử lý xong — hết cảnh ghim kết nối suốt nhiều phút DSP; xác thực người dùng mở phiên DB ngắn thay vì giữ suốt request
- File DSP >2MB không còn bị cắt 413 oan: `/api/music/instruments`, `/api/music/restore`, `/api/music/transcribe` nhận đúng trần 15MB như khai báo
- Khi máy quá tải, đăng nhập quản trị không còn bị từ chối 503 theo nhầm (miễn shedding cho login/admin-unlock; vẫn giới hạn theo IP)
- CORS mặc định an toàn hơn: bật xác thực mà khai `ALLOWED_ORIGINS=*` thì trình duyệt chéo nguồn không còn được phép (app desktop/mobile không bị ảnh hưởng); khai danh sách origin rõ ràng để mở lại

### Máy chủ — CPU DSP + chống stampede
- `harmonicity` tính bằng NumPy nhanh ~280 lần (trước đây mỗi request nhạc cụ đốt phút CPU bằng vòng lặp thuần Python)
- STFT/khôi phục dùng FFT NumPy — khôi phục file 8s từ 60–180s CPU xuống ~0.3s
- Cache bài học có khóa theo bài — nhiều request đầu tiên cùng lúc chỉ build 1 lần (hết stampede)
- Mỗi người dùng tối đa 2 tác vụ DSP nặng đồng thời (nhạc cụ / khôi phục / so sánh / ký âm / luyện tập) — vượt trả 429 lịch sự thay vì đốt máy chủ

### Ứng dụng — chống sập, jank và race
- Vào nền khi đang thu: thu âm dừng có kiểm soát qua đúng khóa thu âm (hết giữ khóa mic, hết lệch trạng thái); player nhạc tạm dừng
- Chọn file phân tích lỗi plugin/quyền hiện thông báo lỗi thay vì im lặng kẹt màn hình
- Đổi máy chủ giữa phiên: token KHÔNG còn gắn vào máy chủ lạ người dùng nhập; watcher cũ được thay thế; 401 nhất thời tự thẩm định lại phiên trước khi đăng xuất (mất phiên chỉ khi máy chủ xác nhận token chết)
- Chờ kết quả tạo nhạc: phân biệt rõ "máy chủ khởi động lại, tác vụ mất" với mạng chập chờn
- Khi offline, các tác vụ nặng (phân tích / tạo nhạc / khôi phục) chặn sớm với thông báo ngay — hết chờ timeout vô nghĩa

### Thuật toán chấm điểm
- DTW chỉ cấp phát vùng băng thay vì 2 ma trận full n×m — bộ nhớ đỉnh 34.3MB → 0.63MB (−54×) với đầu ra GIỐNG HỆT (kiểm chứng trên bộ fixture ngẫu nhiên có seed)

### Giữ nguyên theo thiết kế
- URL ký trên bài `admin_only` do admin chủ động mint vẫn cho khách giữ link truy cập (ngữ nghĩa chia sẻ chủ ý được test OC ghim); URL cũ vẫn chết đúng khi đổi visibility (kiểm tra lại bằng 4 test mới)

### Hạn chế đã biết (ghi nhận trung thực)
- N6 glít metronome: đã chặn tiếng click chảy vào bản thu + chuỗi hóa thao tác; còn lại phụ thuộc nền tảng
- N7 crash-log chỉ lưu cục bộ trên máy (không gửi máy chủ) — quyết định riêng tư, xem lại sau bản chính thức
- Quota lưu trữ theo người dùng chưa có; hiện giới hạn số tác vụ đồng thời (2/user) thay thế
- PWD-Hunt driver không còn trong kho kiểm thử — mặt phá dò mật khẩu được phủ bởi các đợt trước (9 hình thức, CLEAN) + ADMIN-MAX lần này
- Kill-Chain C2 "URL sống sau flip admin_only" = hành vi chia sẻ chủ ý theo thiết kế OC (như mục trên), không phải lỗ hổng

## 0.0.2-beta2 (2026-11-07) — "Ổn định toàn diện app + giao diện"

> Bản beta với trọng tâm độ ổn định: 15 track vá theo kết quả nghiên cứu sâu 2 vòng + audit 32 file (37 phát hiện), giữ nguyên trọn vẹn tính năng của beta1.

### Phiên đăng nhập & mạng
- Gõ sai mật khẩu admin-unlock/đổi mật khẩu không còn bị đá khỏi phiên (401 từ /api/auth/* không xóa token)
- Timeout phân lớp: request thường 30s, xử lý DSP/upload 15 phút đặt đúng chỗ, upload có sendTimeout 2 phút — hết cảnh GET nhỏ treo 15 phút
- Retry tự lấy token mới nhất trước khi thử lại; thông báo lỗi che hostname/đường dẫn máy
- Stream sự kiện tác vụ decode UTF-8 an toàn — tiếng Việt cắt giữa ký tự không còn làm chết stream
- Lời bài hát gửi qua JSON body thay vì query string

### Thu âm & luyện tập
- Khóa thu âm 1 luồng duy nhất (mutex + epoch): bấm đúp, tự dừng theo im lặng, auto-stop timer, đổi câu, đổi bài không còn chen nhau ghi rác
- Lỗi micro giữa chừng thoát sạch trạng thái thay vì kẹt nút "Đang thu"
- Rời màn hình khi đang thu: micro được nhả đúng (stop trước dispose) — hết cảnh màn khác không thu được
- 3 nút nghe (vòng lặp / người mẫu / đoạn tham chiếu) có generation guard — bấm nhanh hết lệch đèn play/stop

### Chống treo/kẹt màn hình
- Dialog "Đang xử lý" Phục hồi tự đóng cả khi rời tab giữa lúc upload — hết cảnh treo toàn app phải khởi động lại
- Xem trước giọng, phân tích, chuyển tab tác vụ: đầy đủ mounted guard — hết crash setState-sau-dispose
- Tải thêm ở 4 màn danh sách (Thư viện/Bảo mật/Tài khoản/Mời) có epoch guard — kết quả tìm kiếm cũ không còn trộn vào list mới; lỗi tải thêm hiện thông báo

### Hiệu năng & bộ nhớ
- Giải mã sóng âm chuyển sang isolate riêng (compute) + memoize — hết cảnh quét lại file lớn mỗi tick tiến độ
- Bản thu tạm được xóa sau khi dùng; file tải về trên mobile được dọn sau khi chia sẻ
- ID lịch sử duy nhất tuyệt đối (chống trùng trên web) — cập nhật trạng thái không còn sửa nhầm dòng

### Giao diện
- Sửa tràn màn hình chắc chắn trên điện thoại: hàng BPM+engine Phân tích, nút bottom-sheet Phục hồi
- Thanh điều hướng tự tính slot an toàn theo số tab — hết bom nổ chậm khi giảm số tab
- Vàng kim hiện 2 sắc: sáng nền tối, đậm nền sáng — chart/badge/chip đạt chuẩn tương phản cả 2 theme (test WCAG mở rộng +8 case)
- Thống nhất ErrorPanel cho Học hát/Luyện tập/Phân tích/Phục hồi

### Hạ tầng & nền
- Lưới bắt lỗi toàn cục: lỗi async lọt được ghi log xoay 5 file trong thư mục tài liệu app thay vì crash trắng vô vết
- Không còn nạp phiên đăng nhập 2 lần lúc khởi động; Connectivity dùng 1 instance
- Giới hạn 2 request chấm điểm đồng thời mỗi user (429 khi vượt) — 1 user không nuốt sạch threadpool DSP

## 0.0.2-beta1 (2026-11-06) — "Học hát hoàn thiện + Nâng cấp giao diện"

> Bản beta chốt chất lượng: nghiên cứu B (tách nốt phía bản mẫu làm lại 2 giai đoạn), sửa tận cùng lỗi signed-URL hết hạn, và nâng cấp UI theo hệ design token thống nhất.

### Thuật toán chấm điểm (server)
- Tách nốt phía bản mẫu 2 giai đoạn (B1): đường nốt trung tâm median-nặng riêng cho bản mẫu + ngưỡng delta — nốt mẫu phủ trọn thời gian có giọng kể cả bản nhạc cụ và bản thu cổ
- Merge mảnh vụn phía bản mẫu (B2): nốt quá ngắn hoặc cách đứt quãng nhỏ được ghép lại — hết cảnh phạt oan "thiếu nốt" khi mẫu vỡ vụn
- Bộ đánh giá chuẩn hóa (B5): bộ câu hand-label đo precision/recall onset theo chuẩn MIREX; cờ `REFERENCE_SEGMENTATION=v2` cho phép rollback 1 dòng

### Cứu kết nối phát nhạc (client)
- Signed URL hết hạn 6h không còn "chết" bài luyện: phát lỗi tự re-sign lại 1 lần rồi phát tiếp
- Nút nghe mẫu nghệ nhân báo lỗi rõ + retry thay vì im lặng không phản hồi

### Nâng cấp giao diện
- Hệ design token trong `AppTheme`: border + 4 màu trạng thái chuẩn (thành công/cảnh báo/lỗi/info) + gradient thương hiệu #2A1545 một nguồn duy nhất
- TextTheme + component themes: TabBar, Chip, Dialog, SnackBar (floating), Tooltip, ListTile — hết cảnh mỗi màn tự bày kiểu chữ
- Sửa màn Sáng tạo tối om trong light mode; sửa tương phản nút vàng chữ trắng light mode; widget dùng chung hết dark-only
- Widget kit chung: ErrorPanel có nút thử lại, EmptyState có icon + nút hành động — áp vào Thư viện/Phục hồi/Quản trị/Học hát/Phân tích
- AudioPlayerBar v2: loading không nhảy layout, tooltip, trạng thái buffering, API bản compact cho màn nhỏ
- Chart kit thống nhất: 1 bảng màu cho cả app (vàng = bản mẫu, xanh = giọng bạn) thay 3 bộ màu riêng lẻ
- Màn Học hát polish: nhịp thu âm nhấp nháy, VU meter theo theme, switch đúng kích thước chạm, badge điểm thành card
- Login polish: chip vai trò theo theme, nút hiện/ẩn mật khẩu trên cả 3 ô nhập
- A11y + i18n sweep: đủ tooltip, touch target ≥ 40px, chuẩn hóa toàn bộ chuỗi lọt tiếng Anh

### Polish luyện tập
- Xem trước giọng trên máy ẩn ở web (hết khựng 1-3s khi chấm take trên trình duyệt)
- Đếm nhập viết lại: hủy được, lỗi metronome hiển thị thay vì nuốt lặng lẽ
- Chip verdict render từ `verdict_code` — hết so chuỗi literal tiếng Việt
- Gỡ mâu thuẫn trần thời lượng: câu dài tới 35s được chấm đủ thay vì cụt 30s
- Lưu tiến độ/MIDI lỗi được ghi log thay vì nuốt im lặng

### Hạ tầng
- `/health` thành endpoint async: giám sát luôn trả lời kể cả khi server quá tải (không xếp hàng threadpool)
- Admin trưởng luôn đăng nhập được dưới flood đăng nhập (miễn trừ IP-flood-bucket cho admin trưởng — mọi khóa khác giữ nguyên)
- Version app khớp server `0.0.2-beta1` (alpha2 trước đây bị lệch app=alpha1)
- `.env.example` đủ biến cấu hình (`ADMIN_TRUONG_USERNAME`, `STORAGE_DIR`, `MODELS_DIR`, `DATASETS_DIR`, `WEB_DIR`) + ghi rõ default

## 0.0.2-alpha2 (2026-11-05) — "Học hát cho người dùng"

> Bản nâng cấp lớn của chế độ Học hát: thuật toán so khớp làm lại từ gốc, thu âm mẫu nghệ nhân theo câu, hướng dẫn từng nốt, luyện thang ngũ cung chấm bằng DTW thật.

### Thuật toán so khớp (server)
- **Hợp nhất lưới thời gian 16kHz**: bản gốc, bản mẫu và bản thu đều được đưa về 16kHz mono trước khi so khớp — hết cảnh hai bên so trên hai độ phân giải frame khác nhau; cache bài học cũ tự nhận và dựng lại
- **DTW banded + numpy vector hóa**: Sakoe-Chiba band 12% thay vì full-band O(n·m) thuần Python — chấm bản thu 30s từ nhiều giây xuống ~50-300ms, kết quả tối ưu tương đương (đã kiểm chứng 120 ca ngẫu nhiên so với bản chuẩn)
- **Chấm theo nốt, không phạt luyến láy**: tách nốt cả hai bên (median-smooth 7 frame + lọc mảnh rác ranh giới), ghép cặp nốt giữ thứ tự (sequence alignment, cho phép bỏ nốt thừa/thiếu), so median nốt — rền/vọng đúng nốt không còn bị trừ điểm
- **Điểm mới 3 thành phần**: Pitch 50% · Nhịp 30% (lệch onset từng cặp nốt qua DTW, phạt nốt thiếu/thừa) · Đều giọng 20% (MAD so với moving-median — rung đẹp không bị tính là nhiễu)
- **Phát hiện "Sai quãng tám"**: lệch ±1050-1350 cents được báo riêng thay vì gộp chung "Lệch" — lỗi phổ biến nhất của người mới
- **Verdict code hóa**: trả thêm `verdict_code` (ok/minor/off/octave/unclear) — client tô màu theo code, không còn so chuỗi literal
- **Fix tracker pitch vỡ trên rền sâu**: ngưỡng chọn đỉnh 0.98×best (đỉnh subharmonic ngang best mới được nhặt) + spike-fix median (lệch >700 cents so với median trượt bị thay) — vibrato ±60c @5.5Hz giờ track chuẩn (trước đây nhảy 158→1032Hz)
- `/api/music/compare` giữ nguyên các field cũ — màn Phục hồi/Phân tích không bị vỡ

### Thu âm mẫu nghệ nhân theo câu (tính năng mới)
- `POST/DELETE /api/lessons/{id}/sections/{n}/sample.wav` — chỉ admin trưởng (bắt buộc admin-unlock), magic-byte WAV, ≤15MB; `GET` auth audio (Bearer/signed URL gắn scope visibility)
- Storage `storage/heritage/lesson_samples/<sha>/<section>.wav` — 1 mẫu active mỗi câu, upload mới thay cái cũ
- Khi có mẫu, luyện tập **so khớp với giọng mẫu nghệ nhân thay vì bản nhạc gốc** — kết quả báo rõ `reference: sample|original`
- Lesson detail trả thêm `has_sample` + `sample_url` từng câu
- AdminScreen thêm tab **"Mẫu học hát"**: chọn bài → từng câu → upload/thay/xóa/nghe thử ngay tại chỗ, kèm thống kê luyện tập (`GET /api/admin/learning/stats`)
- play-url nhận diện đường sample và ký URL gắn scope visibility (bản ghi "Chỉ admin" không lộ qua URL ký)

### Hướng dẫn từng nốt + UX luyện tập (client)
- **Chip nốt mới**: mũi tên ↑/↓ + số cents lệch, màu theo verdict_code; giữ nền có sóng rền; **chạm chip → nghe đúng đoạn đó của bản mẫu** (lùi 0.25s)
- **Hint hành động được từng nốt**: "Cao hơn 45 cents — hát trầm xuống", "Vào trễ 180ms", "Giữ nốt dài hơn", "Rền đẹp — giữ chất này" (tooltip chip)
- **Tổng quan câu**: 4 badge Tổng/Cao độ/Nhịp/Đều giọng + chỉ số Hoa mỹ (% nốt có rền + rate Hz) + tóm tắt tiếng Việt ("5 nốt chuẩn, 2 nốt lệch cao độ, thiếu 1 nốt so với mẫu")
- **A-B loop + tốc độ chậm**: chọn 0.5x/0.75x/1.0x cho toàn màn luyện — học câu khó chậm rãi
- **Bộ thu thông minh**: tự dừng khi im lặng ~1.2s (VU meter trực tiếp khi thu, DBFS realtime) thay vì Timer cứng; vẫn có trần an toàn
- **Quản lý take**: giữ tối đa 3 take gần nhất mỗi câu, chip chọn take, nghe lại từng take, nút "Chấm lại" chấm lại take đã chọn không cần thu lại
- **Xem trước giọng trên máy** (không cần server): decode WAV + autocorrelation ngay trên device, vẽ đường pitch của take so với đường mục tiêu của câu (dữ liệu contour bài học vốn có, trước đây lấy về nhưng không vẽ)
- **Tiến độ trên máy chủ**: bảng `practice_sessions` (user, lesson, section, 4 điểm + metrics JSON) — biểu đồ tiến độ lấy từ server khi đăng nhập (đổi máy không mất), không có server thì fallback lịch sử cục bộ; tag nguồn hiển thị rõ

### Luyện thang ngũ cung làm lại
- Chấm bằng **DTW thật với reference contour phân tích** thay vì histogram chroma — kiểm soát đúng octave, đúng thứ tự, đúng nhịp từng nốt; sai octave giờ bị trừ điểm thật (trước đây ăn điểm tuyệt đối)
- Thêm **chọn tone nền (transpose)** −6..+6 nửa cung cho cả bản mẫu (.wav) và chấm điểm
- Kết quả trả kèm "Từng nốt": tên nốt + lệch cents + verdict code + hint

### Hạ tầng
- Body limit per-route: `/api/lessons/*`, `/api/music/analyze-pitch`, `/api/music/compare` lên 15MB (khớp ngưỡng endpoint tuyên bố, hết dead code); `/api/lessons/*` POST vào nhóm rate-limit nặng
- Bảng `practice_sessions` tự migrate khi khởi động (index user+lesson); `GET /api/lessons/my-progress`; `GET /api/admin/learning/stats`

### Kiểm định
- pytest **168/168** (thêm 14 test hồi quy alpha2: DTW equivalence, chấm điểm tổng thể, vibrato không bị phạt, octave, thiếu nốt, transpose, 16k resample + cache rebuild, sample flow + visibility + signed URL, practice_sessions + my-progress, body limit lớn)
- flutter analyze **0** · flutter test **36/36** · build web release OK

## 0.0.2-alpha1 (2026-11-03)

> Bản 0.0.2-preview nội bộ (chưa phát hành) chốt thành 0.0.2-alpha1.

### Riêng tư dữ liệu — file test/thử mẫu không còn lộ cho người dùng
- Thêm chế độ hiển thị từng bản ghi: `Công khai` / `Chỉ admin` (cột `visibility` + `owner_user_id` tự migrate vào DB khi khởi động, bản cũ giữ nguyên công khai)
- **Upload của admin trưởng tự động ở chế độ "Chỉ admin"** — file test/thử mẫu không xuất hiện với người dùng thường ở mọi đường đọc: thư viện, chi tiết, audio, audio-url, play-url, heritage-tunes, bài học, cover/sing-original/sing-new-lyrics, luyện tập
- **Công tắc "Chỉ admin" ngay trong tab Kho lưu trữ** (Admin → Storage) — đổi chế độ tức thì, không cần tải lại trang
- **Vá lỗ signed-URL**: chữ ký gắn kèm chế độ hiện tại của bản ghi (`vis:...`) — chuyển bản ghi sang "Chỉ admin" làm vô hiệu ngay mọi URL ký cũ, không phải chờ TTL 6h; URL mới cấp cho admin vẫn phát bình thường
- Người dùng thường dò trộm bản ghi ẩn qua bất kỳ endpoint nào đều nhận 404 (không lộ sự tồn tại)

### Giao diện bảo mật — tab "Bảo mật" mới trong Quản trị
- Bảng sự kiện bảo mật đọc trực tiếp từ security.log của server: đăng nhập thành công/sai mật khẩu, flood IP, admin-unlock, đổi visibility, xóa bản ghi, tạo/xóa tài khoản, mã mời…
- Thống kê 24 giờ dạng chip + thời điểm đăng nhập admin gần nhất; lọc theo loại sự kiện, tìm theo username/IP; phân trang "Tải thêm"
- Server bổ sung 2 endpoint: `GET /api/admin/security/events` + `GET /api/admin/security/summary` (chỉ admin), log thêm sự kiện `heavy_rate_limited`

### Chống giật lag
- **Diệt "refetch storm"**: danh sách Người dùng / Mã mời trước đây gọi API lại mỗi lần rebuild giao diện — giờ fetch một lần khi mở tab, hành động (xóa/khóa/tạo) cập nhật cục bộ không tải lại cả danh sách
- **Keep-alive cả 5 tab Quản trị**: chuyển qua lại tab không còn gọi lại API, giữ nguyên trạng thái cuộn
- Phân trang "Tải thêm" cho: Kho lưu trữ, Người dùng, Mã mời, Thư viện di sản (hết cảnh cắt lặng im ở mốc 200 bản ghi)
- Server: vá N+1 query ở `GET /api/admin/storage` (1 query gộp thay vì query từng bản ghi), cache thống kê Dashboard TTL 30s (riêng dung lượng generated TTL 60s, `?refresh=1` bỏ qua)

### Dọn dẹp tự động
- Tự xóa task đã hoàn tất quá `TASK_RETENTION_DAYS` (mặc định 30 ngày) khi khởi động server — bảng tasks trước đây phình vô hạn
- Nút "Dọn dẹp dữ liệu thừa" trong tab Kho lưu trữ: xóa bản thu AI đã tạo / practice MIDI / cache bài học quá hạn (`GENERATED_RETENTION_DAYS`, `PRACTICE_MIDI_RETENTION_DAYS`, `LESSON_CACHE_RETENTION_DAYS`), báo dung lượng thu hồi + số task đã xóa, ghi sự kiện bảo mật
- Mở rộng nút Dọn dẹp: quét toàn bộ cây `storage/analysis` (nhóm cache phân tích, `ANALYSIS_RETENTION_DAYS=30`) trừ cache bài học đã có mốc hạn riêng; app hiển thị dung lượng thu hồi theo từng nhóm

### Hardening
- `AUTH_REQUIRED` mặc định **true** ngay trong code — server quên cấu hình không còn mở cửa hoàn toàn
- `.env.example` bổ sung 4 biến retention + `ENABLE_DOCS` (khớp tên biến thật trong code)

### Bảo mật — vòng rà soát cuối (2026-11-04)
- **Vá DoS khóa tài khoản admin duy nhất**: kẻ tấn công chỉ cần 5 lần đăng nhập sai là khóa tài khoản admin 15 phút (lặp vô hạn = khóa vĩnh viễn). Thứ tự đăng nhập mới: mật khẩu ĐÚNG luôn được vào và xóa bộ đếm; chỉ mật khẩu SAI khi đang khóa mới nhận 429
- **Chính sách mật khẩu đồng nhất**: mọi mật khẩu mới (đăng ký, đổi mật khẩu, admin tạo user) tối thiểu 8 ký tự gồm cả chữ và số (admin giữ tối thiểu 12)
- **Khóa đăng nhập sai hợp nhất**: cùng một tài khoản qua username hay email chung một bộ đếm — hết cảnh ngân sách dò gấp đôi
- **Thêm Content-Security-Policy** cho toàn bộ response (chống XSS lớp hai, frame-ancestors 'none')
- **Tự nâng hạn mức file descriptor khi khởi động** — hết cảnh SQLite không mở được DB khi chạy qua launchd dưới tải lớn
- **Dọn thêm cây `storage/analysis`** theo `ANALYSIS_RETENTION_DAYS` trong nút Dọn dẹp
- Kho kiểm thử mới: raid SQLi, raid XSS, raid CSRF, raid dò mật khẩu, raid xâm nhập admin, raid kill-chain 8 chuỗi phối hợp, tổng tấn công tổ chức hacker trên nền 10k-15k người dùng — toàn bộ SẠCH

### Khác
- Version app `0.0.2+1`, server stage `0.0.2-alpha1`
- Quét liên tục (`continuous_sweep.py`) mở rộng từ 4 bộ → 28 mục: thêm 3 suite tấn công basic/intermediate/advanced (95 + 66 + 81 checks) + 21 tool atk thời beta vào chu kỳ 6 giờ
- Kiểm định: pytest 154/154 (test hồi quy mới: analysis, SQLi, CSRF, password-hardening), flutter analyze 0, flutter test 30/30, build web release OK, smoke E2E 23/23, quét liên tục 28/28 SẠCH (~400+ kịch bản) + 7 raid chuyên sâu toàn SẠCH, LAN chạy 0.0.2-alpha1

## 0.0.1 (chính thức) (2026-10-28)

### Sửa lỗi — tải lại trang không còn bị đăng xuất
- **Nguyên nhân gốc**: server gắn header `Clear-Site-Data` trên response trả web app → trình duyệt xóa sạch token đăng nhập mỗi lần F5. Đã bỏ header (giữ no-cache để vẫn nhận bản build mới qua service worker).
- **Sliding session**: `/api/auth/me` cấp lại token mới mỗi lần mở app + xác thực phiên lúc khởi động — hết hạn thì đăng xuất êm có thông báo, mất mạng giữ nguyên phiên
- TTL mặc định khuyến nghị 72h (`.env.example`)

### Quản trị hệ thống (admin xịn xò)
- **Màn hình Quản trị 4 tab** (chỉ admin trưởng thấy): Tổng quan (số liệu user/invite/kho/task + trạng thái engine AI), Người dùng, Mã mời, Kho lưu trữ
- **Tạo tài khoản trực tiếp** không cần mã mời — mật khẩu tạm tự sinh, buộc đổi ở lần đăng nhập đầu (`must_change_password`)
- Reset mật khẩu hộ cũng gắn cờ buộc đổi; app tự hiện hộp thoại nhắc đổi
- **Quản lý kho lưu trữ**: xem dung lượng từng bản ghi (gốc + MIDI/MusicXML/phục dựng), xóa cascade cả file lẫn cache bài học
- **Vá lỗ hổng**: hủy task sinh nhạc (`/music/task/{id}/cancel`) trước đây ai cũng gọi được — giờ bắt buộc đăng nhập + đúng chủ task

### Nền móng app di động
- Tải MIDI/MusicXML trên Android/iOS mở **hộp lưu/chia sẻ của hệ điều hành** (share_plus) thay vì ghi im lặng vào thư mục tạm
- **Splash screen** có thương hiệu (Android 12+/iOS/Web)
- Pin minSdk 23 / targetSdk 35; cấu hình ký release Android qua `key.properties` (mẫu `key.properties.example`, fallback debug signing để CI luôn build được)
- **CI build APK**: mỗi tag có thêm `hue-heritage-music-android.apk` trong Release

### Bảo mật
- Validate email chuẩn (regex) thay cho luật "@gmail.com duy nhất" — cả server lẫn form đăng ký
- `.env.example`: bỏ mã mời mặc định `QHH2026`; mặc định `AUTH_REQUIRED=true`
- Test hồi quy cho magic-bytes upload + các endpoint admin mới

### Quốc tế hóa & polish
- ~150 chuỗi tiếng Việt hardcode trong 18 file UI chuyển vào `AppStrings` (108 key mới, vi + en)
- Phân tích bản thu: lỗi nhận diện nhạc cụ hiện thông báo riêng thay vì im lặng

### Giả lập tấn công 3 mức độ (nhẹ / trung bình / nâng cao)
- Chiến dịch 44 kịch bản tự viết: `server/tools/attack/atk_tiered_campaign.py` (dò quét không xác thực → lạm dụng có xác thực → giả mạo token/giả danh admin/race) + chạy lại bộ 20 script tấn công chuyên sâu
- **Vá 1 lỗ hổng mức trung vừa tìm ra**: tài khoản mang mật khẩu tạm (`must_change_password`) trước đây vẫn gọi được toàn bộ API ghi (upload, sinh nhạc, xóa...) — giờ bị 403 trên mọi request ghi, chỉ mở `change-password`/`revoke-all` cho tới khi đổi mật khẩu
- Kết quả sau vá: 44/44 bị chặn, admin-takeover CLEAN (42 lần thử), privilege-escalation CLEAN, invite-race với mã one-time thật CLEAN (atomic DB lock giữ vững); pentest 37/37; pytest 115/115

### Giả lập tải 1 → 1000 người dùng cùng lúc
- Tool ramp test mới `server/tools/load_ramp.py`: đỉnh **~718 req/s @25 VU**, phục vụ ổn 150–340 req/s tới 1000 VU, **không crash / không 500** ở bất kỳ mức nào
- **Vá blackout cạn DB pool khi stress cực hạn** (1000 VU treo 60s): `deploy_lan.sh` thêm `--limit-concurrency 512` → xả tải lịch sự bằng 503, hồi phục tức thì
- Ghi khuyến nghị: KHÔNG dùng `--workers > 1` với SQLite (đo thật: 2 workers chậm hơn) — chi tiết trong SETUP.md mục "Sức chịu tải"

### Giả lập 1000 người dùng + hacker tấn công đồng thời
- Tool `server/tools/load_under_attack.py`: 100 user thật duyệt web + 5 luồng tấn công (brute force, token giả, POST flood, upload độc, dò admin) chạy song song ở các mức 25/100/400/1000 VU
- Kết quả: server giữ vững toàn bộ, user thật 0 lỗi ở tải ≤100 VU, hacker bị chặn hàng nghìn phát (429/401/403/404), không rò dữ liệu — chi tiết biên bản mục 2d

### Chống tấn công thời gian khi so khớp mật khẩu
- Login với user **không tồn tại** giờ vẫn chạy đủ PBKDF2 trên hash giả (trước đây nhanh hơn hẳn → dò được user tồn tại qua thời gian phản hồi)
- **Jitter ngẫu nhiên 2–6ms** (nguồn ngẫu nhiên mật mã) vào mọi lần so khớp mật khẩu (login, đổi mật khẩu, admin-unlock) — che nốt sai khác microseconds của so sánh
- Test hồi quy đo thời gian: 2 đường đăng nhập sai trả cùng thông điệp và cùng tầng giá

### Bảo mật tài khoản admin
- **Mật khẩu admin bắt buộc ≥12 ký tự, có chữ + số**; mật khẩu tạm reset cho admin dài ≥12 ký tự
- **Token admin chỉ sống 8 giờ** (`ADMIN_TOKEN_TTL_HOURS`) — user thường giữ 24–72h
- **Xác thực lại mật khẩu admin** trước mọi hành động phá hủy (tạo user, khóa/mở, xóa user, reset mật khẩu hộ, xóa bản ghi kho) — hiệu lực 10 phút, app tự hiện hộp thoại
- Sự kiện `admin_login` ghi riêng vào nhật ký bảo mật

### Kiểm định
- 121/121 pytest, 29/29 flutter test, analyze 0, build web release OK, pentest 37/37, tấn công 44/44, hack chuyên sâu đa người dùng VERDICT SẠCH, smoke E2E 23/23 — biên bản đầy đủ: `docs/bien-ban-kiem-dinh-0.0.1.md`
- **Nâng cấp chịu tải ghi**: SQLite WAL mode + write-slot semaphore cho endpoint ghi nặng + pool 100 + threadpool 192 — vá treo server khi ~100 upload đồng thời (400 VU: 400/400 timeout → 11/1773)
- **Vá CPU-flood đăng nhập/đăng ký**: PBKDF2 giờ chạy trên mọi lần thử (chống timing) khiến xoay username flood được CPU — thêm trần **120 login/phút/IP** + **200 đăng ký/phút/IP** (`AUTH_FLOOD_IP_LIMIT`, `REGISTER_IP_RATE_LIMIT`)
- **`/api/music/models` yêu cầu đăng nhập** (trước đây lộ engine + adapter AI cho ẩn danh)
- Phiên offline mở app không còn treo 5s (xác thực phiên chạy nền sau khi UI hiện); chuỗi "Gmail" cũ đổi hết thành "Email"; ghi chú quên mật khẩu sửa theo tính năng reset của admin
- **Vá lộ riêng tư bản thu luyện tập (red-team cao cấp)**: tên file practice MIDI đoán được theo timestamp → dò được bản thu hát của người khác; đổi sang tên random 24 ký tự mật mã, enumeration 4000 lần → 0 hit; ma trận phân quyền 31 route × 3 vai trò toàn sạch (`tools/attack/redteam_v3.py` 45/45)
- **Vá body DoS (red-team nâng cao)**: JSON API trần 2MB qua `BodyLimitMiddleware` (trước đây nuốt body 20MB+ vào RAM); upload đọc stream có trần 50MB + middleware ngắt giữa stream khi chunked vượt trần (trước đây chunked không content-length nuốt vô hạn) — red-team v2 31/31 (`tools/attack/redteam_v2.py`)

## 0.0.1-beta (2026-10-26)

### Bảo mật
- Xóa sạch mã mời mặc định `QHH2026` (config default rỗng; mã one-time quản lý qua UI admin)
- Token TTL 72h → **24h**; cơ chế **token_epoch** thu hồi phiên: đổi mật khẩu / "đăng xuất mọi thiết bị" / admin vô hiệu hóa tài khoản → mọi token cũ chết ngay
- Tài khoản có cờ `active`: admin khóa mở được; đăng nhập bị chặn khi bị khóa
- Nhật ký bảo mật xoay vòng 5MB × 3 bản

### Tài khoản
- **User tự đổi mật khẩu** (xác nhận mật khẩu cũ, tự đăng xuất thiết bị khác)
- **Admin trưởng**: danh sách tài khoản kèm vai trò/trạng thái, vô hiệu hóa/kích hoạt (không thể tự khóa mình), **đặt lại mật khẩu hộ** (mật khẩu tạm tự sinh, tự copy clipboard)

### Bảo mật (kiểm định xâm nhập)
- **Vá bypass rate limit** qua giả mạo X-Forwarded-For (uvicorn tin XFF từ localhost) — `--no-proxy-headers` trên mọi đường khởi động
- **Tắt Swagger/OpenAPI công khai** (trần thông tin API) — bật qua env `HUE_ENABLE_DOCS=1`
- Bộ pentest 48 kịch bản tự động: `server/tools/security_test.py` (auth bypass, SQLi, path traversal, upload độc, IDOR, headers)

### Hiệu năng
- **F0 tracking vector hóa numpy batch-FFT**: so sánh hát 2×10s **475ms → 163ms**; trần 4000 frames bỏ → contour phủ **cả bài dài** (30s audio = 27–42ms)
- Oracle test đối chiếu kết quả F0 cũ/mới trên nhiều tần số

### Học hát
- **Nghe lại bản thu của mình** ngay trong thẻ kết quả (web + desktop)
- **Metronome đếm nhập** 4 nhịp theo BPM bài học (tiếng tick sinh trực tiếp, bật/tắt được)
- **Xuất MIDI bản luyện** (nốt người dùng hát → file .mid tải về cho coach)
- **Tiến độ chi tiết**: trung bình 5 lượt gần nhất + danh sách từng buổi kèm điểm

### Giao diện & kỹ thuật
- Tách màn khổng lồ thành widget riêng: `TaskResultCard`, `InviteManagerSection`, `AccountManagerSection`, `ScalePracticeCard` — không đổi hành vi
- i18n: các màn Học hát / Luyện tập / Ký âm / player chuyển hết qua vi/en
- Icon launcher sinh cho Android/iOS/Windows/macOS từ logo chính thức
- **Service worker web bật lại** (Flutter quản version) — mở lần 2 không tải lại ~4MB
- CI: khi đánh tag → tự build web + macOS và đính vào GitHub Release
- `/health` chế độ mở rộng (env `HUE_HEALTH_EXTENDED=1`): engine online, task chạy/đợi, dung lượng đĩa
- `server/tools/deploy_lan.sh` — deploy LAN một lệnh; launchd plist cho tự khởi động sau reboot

## 0.0.1-alpha (2026-10-25) — commit `9b6ff8a`

- W1–W9: sửa poll/hủy task, cache engine, retry GET-only, bảo mật nền (secret guard, rehash PBKDF2, security headers, gzip audio, cache immutable), App ID `com.ghita.hueheritagemusic` 6 nền tảng, version đọc từ build, keyring cảnh báo Linux, save-as desktop, user_id task, rate limit 429, semaphore sinh nhạc, signed URLs, **Học hát Pha 1** (luyện theo câu + overlay cao độ + điểm), mã mời one-time, SSE progress, CI, luyện thang ngũ cung
- Vá debug: SSE spinner/fallback, recorder guard, double-sign, race role, pool DB + threadpool (50 tải đồng thời), warmup nền bài học (5.7s → 0.03s), fix copy clipboard trên HTTP

## 0.0.0 (2026-10-12) — `aa179d6`

- Bản phát hành đầu tiên: 10 màn hình Flutter, FastAPI server, AMT ký âm, DSP phục chế, so sánh hát, sinh nhạc ACE-Step, phân quyền cơ bản, invite code
