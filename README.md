# HUE HERITAGE MUSIC

<p align="center">
  <img src="app/assets/images/app_logo.png" alt="Hue Heritage Music" width="160"/>
</p>

<p align="center">
  <b>Nền tảng số bảo tồn, học tập và sáng tạo âm nhạc truyền thống Huế (v0.0.10-beta)</b><br>
  <i>A Digital Platform for Preserving, Learning, and Creating Traditional Hue Music (v0.0.10-beta)</i>
</p>

<p align="center">
  <a href="https://github.com/ghitatruongle/hue-heritage-music-app/releases/latest">Tải ứng dụng / Releases</a> ·
  <a href="https://huggingface.co/ghitatruongle/GHM_V1_Preview">GHM V1 Preview (LoKr)</a> ·
  <a href="https://huggingface.co/ghitatruongle/GHM_V1_Preview-GGUF">GHM V1 Preview (GGUF)</a>
</p>

---

## 🇻🇳 TIẾNG VIỆT

### 1. Giới thiệu tổng quan
**HUE HERITAGE MUSIC** kết hợp trí tuệ nhân tạo (AI), xử lý tín hiệu âm thanh (DSP), phiên âm tự động (AMT) và kho lưu trữ số có cấu trúc nhằm bảo tồn, nghiên cứu, truyền dạy và sáng tạo âm nhạc truyền thống Cố đô Huế:
- **Nhã nhạc cung đình Huế** (Di sản văn hóa phi vật thể đại diện của nhân loại)
- **Ca Huế thính phòng** (Di sản văn hóa phi vật thể quốc gia)
- **Dân ca, âm nhạc nghi lễ – tín ngưỡng, Phật giáo, sân khấu truyền thống và nhạc cụ cổ truyền** (đàn tranh, đàn nguyệt, đàn nhị, đàn tỳ bà, đàn bầu, sáo trúc...)

### 2. Nguyên tắc cốt lõi
1. **Bảo toàn nguyên bản:** Bản thu gốc (`ORIGINAL`) được kiểm soát bằng mã băm SHA-256 và không bao giờ bị ghi đè.
2. **Minh bạch nguồn gốc:** Tác phẩm sinh bởi AI hoặc có AI hỗ trợ đều được gắn nhãn rõ ràng (`AI_GENERATED` / `AI_ASSISTED`).
3. **Đo lường định lượng:** Học hát và ký âm dựa trên phân tích DSP (tách giọng Demucs, trích cao độ F0, căn chỉnh DTW theo tốc độ hát).
4. **Con người là trung tâm:** Nghệ nhân và nhà nghiên cứu luôn giữ vai trò thẩm định cuối cùng.

### 3. Tính năng chính (`0.0.10-beta`)
| Nhóm | Tính năng | Mô tả ngắn |
| :--- | :--- | :--- |
| **Học và nghe** | **Giới thiệu** | 3 chủ đề song ngữ VI/EN: 6 loại hình âm nhạc truyền thống, 6 nhạc cụ và 3 nghệ nhân tiêu biểu; Admin và Cộng tác viên sửa trực tiếp (nhạc cụ/nghệ nhân có thể thêm mới) với khóa phiên bản, gộp trường độc lập và báo xung đột. |
| **Học và nghe** | **Kho di sản** | Tìm kiếm tiếng Việt không dấu & lời hát phía server, lọc thể loại/sắp xếp/phân trang, yêu thích, liên kết nhanh học hát/cover, xóa bản tự tải lên và xem **YouTube ngay trong ứng dụng** (lưu vị trí xem tiếp). |
| **Học và nghe** | **Học hát Ca Huế** | Đồng bộ đầy đủ câu mẫu đã duyệt trên iOS/Android/Desktop/Web, tải WAV ngoại tuyến (`practice.wav`), chấm điểm cao độ DTW (`classic` / `dsp_v2`), bộ chọn máy chấm thử nghiệm **YIN + Viterbi + DTW + gợi ý nghe lại AI (`ghm_vocal_v1_preview_yin_ai73_v1`)** cho `users-beta`/nhân sự kèm công tắc Admin & luyện thang âm Ngũ cung Bắc/Nam. |
| **Học và nghe** | **Phân tích F0 & Ký âm** | Phân tích song song F0 & nhạc cụ Huế (kèm `LocalPitch` ngoại tuyến), nhận diện có cache SHA-256, `WaveformView` đa định dạng WAV, ký âm MIDI/MusicXML chuẩn và `SheetMusicView` (Khuông nhạc / Cuộn nốt, ký âm Tây / Huế). |
| **Sáng tạo** | **Sáng tạo & Cover** | Sáng tác lời mới và Cover mang âm hưởng Huế từ bài di sản hoặc tệp âm thanh qua Server API, **Colab theo lô** (lịch phân việc, chống gửi trùng) hoặc **Local AI đa mô hình GGUF trực tiếp trên thiết bị**. |
| **Sáng tạo** | **Phục dựng (Beta)** | Phục dựng stereo tối đa 180s với 3 preset (*Nhẹ*, *Cân bằng*, *Lưu trữ cổ*), khử click/pop & nhiễu Wiener mềm, tải/chia sẻ WAV và so sánh *Chuẩn/Tự do*. |
| **Hệ thống** | **Giao diện ngày lễ, Lượt truy cập, Phiên đăng nhập & Song ngữ** | Giao diện **Mặc định / Tết Dương lịch / Tết Âm lịch** do Admin trưởng bật thủ công toàn máy chủ (giữ sáng/tối theo từng máy), thống kê lượt truy cập theo giờ Việt Nam cho Admin/Cộng tác viên, phiên web mặc định 48 giờ / ứng dụng cài đặt (chặn giả mạo header từ trình duyệt), `AudioFocusCoordinator` + Mini-player toàn app, đăng ký không cần mã mời, tự cấp `users-beta` từ `31/12/2026 00:00` (giờ VN) & dừng mã khẩn cấp, kiểm tra email thật không OTP (RFC 7505), song ngữ Việt/Anh 100%, khởi động Web nhanh và ký phát hành Android Release. |

### 4. Kiến trúc hệ thống & Hỗ trợ 6 nền tảng
- **Ứng dụng đa nền tảng (Flutter):** Android 10+ (`arm64-v8a`, hỗ trợ căn trang 16 KB ELF), iOS 13+ (iPhone 11 trở lên), Windows x64, Linux x64, macOS Apple Silicon và Web.
- **Local AI trên thiết bị (`acestep.cpp` + `ggml` + GGUF):** Tích hợp native trên macOS/iOS (`Metal` + Accelerate), Windows/Linux/Android (`Vulkan`/`CPU` SIMD), hỗ trợ quản lý tải gói GGUF đa mô hình kèm kiểm tra SHA-256 và `releaseCache` giải phóng bộ nhớ. *(Web chạy qua Server API.)*
- **Máy chủ FastAPI + SQLite + AI Engine:** Xử lý xác thực, phân quyền, kho di sản (SQLite `vi_fold`), tách giọng Demucs, phân tích F0/DTW, ký âm MusicXML chuẩn và suy luận `ACE-Step 1.5` + `GHM V1 Preview`.

### 5. Tải về & Lưu ý mở lần đầu
- Bộ cài **5 nền tảng** (`android.apk`, `windows.zip`, `macos.zip`, `linux.zip`, `web.zip`) kèm `SHA256SUMS.txt` phát hành tại:
  - [`ghitatruongle/hue-heritage-music-app`](https://github.com/ghitatruongle/hue-heritage-music-app/releases/latest)
  - [`ghitatruongle/HUE-HERITAGE-MUSIC`](https://github.com/ghitatruongle/HUE-HERITAGE-MUSIC/releases/latest)
- Trọng số mở trên Hugging Face: [`GHM_V1_Preview`](https://huggingface.co/ghitatruongle/GHM_V1_Preview) (LoKr) · [`GHM_V1_Preview-GGUF`](https://huggingface.co/ghitatruongle/GHM_V1_Preview-GGUF) (GGUF Local AI).
- Các bản desktop chưa ký chứng chỉ số: **macOS** chuột phải vào `hue_heritage_music.app` → **Open**; **Windows** SmartScreen chọn **More info** → **Run anyway**.

### 6. Triển khai máy chủ an toàn
- Đặt `AUTH_REQUIRED=true` trong `server/.env` và sinh `SECRET_KEY` tối thiểu 32 ký tự (`python -c "import secrets; print(secrets.token_hex(32))"`).
- Mọi API ghi và thao tác quản trị đều xác thực Bearer token; route phát âm thanh dùng token hoặc URL có chữ ký HMAC kèm TTL; khai báo `ALLOWED_ORIGINS` tường minh và đặt HTTPS ở tầng reverse proxy / tunnel.
- Chi tiết cài đặt từng hệ điều hành: xem [`server/SETUP.md`](server/SETUP.md) và lịch sử thay đổi tại [`CHANGELOG.md`](CHANGELOG.md).

---

## 🇬🇧 ENGLISH

### 1. Overview
**HUE HERITAGE MUSIC** combines AI, Digital Signal Processing (DSP), Automatic Music Transcription (AMT), and structured archiving to preserve, teach, and create traditional Hue music: Royal Court Music (*Nha Nhac*), chamber singing (*Ca Hue*), folk, ritual, Buddhist, traditional stage music, and heritage instruments (*dan tranh*, *dan nguyet*, *dan nhi*, *ty ba*, *dan bau*, bamboo flute, etc.).

### 2. Core Principles
1. **Preservation of Originals:** Master recordings (`ORIGINAL`) are protected by SHA-256 hashes and never overwritten.
2. **Transparent Provenance:** AI-generated or AI-assisted outputs are clearly labeled (`AI_GENERATED` / `AI_ASSISTED`).
3. **Quantitative Measurement:** Singing practice and transcription rely on DSP (Demucs vocal separation, F0 pitch tracking, speed-aware DTW alignment).
4. **Human in the Loop:** Artisans and researchers remain the final authority on cultural authenticity.

### 3. Architecture & Features (`0.0.10-beta`)
- **6 Platforms (Flutter):** Android 10+ (`arm64-v8a`, 16 KB ELF aligned), iOS 13+ (iPhone 11+), Windows x64, Linux x64, macOS Apple Silicon, and Web.
- **On-Device Local AI (`acestep.cpp` + `ggml` + GGUF):** Multi-model GGUF catalog with SHA-256 verification and native Metal / Vulkan / CPU inference *(Web uses the Server API)*.
- **FastAPI + SQLite + AI Server:** Role-based access control, DNS MX real-email validation without OTP, SQLite `vi_fold` accent-insensitive + lyrics search, server-side category/sort pagination, owner upload deletion, stereo 180s restoration presets, standard MusicXML export (ties, tempo, auto clef, polyphonic voices), cached Hue instrument detection, and `ACE-Step 1.5` + `GHM V1 Preview` synthesis.
- **0.0.10-beta Highlights:** Admin-controlled holiday themes (`default` / `new_year` / `lunar_new_year`) with per-device light/dark retention and server-switch race protection, redesigned Home banner & shared layout, Vietnam-time staff visit counter (`daily_visits`), YIN + Viterbi + DTW scoring with optional SHA-256-verified AI review-quarter suggestions (`ghm_vocal_v1_preview_yin_ai73_v1`), and hardened web (48h) / native session lifetime checks.
- **0.0.10-alpha Highlights:** Optional invite-code registration with automatic `users-beta` grant (effective `2026-12-30T17:00:00Z`), staff-scoped beta management and emergency invite revocation with `require_admin_fresh` re-auth, symmetric singing-score fixes and quality gates, optional **YIN + Viterbi + DTW (`ghm_vocal_v1_preview_yin_v1`)** engine selector with Admin feature switch and per-engine history, plus hardened AI Engine/Cover resilience.
- **0.0.9 Highlights:** Admin/worker About editing with versioned conflict handling, batched Colab generation/cover with idempotent submissions, compact paginated history, account/server-scoped data with verified `0.0.8` legacy import, de-duplicated offline practice scores, and an atomically upgrading offline web shell.
- **Unified UX & Localization:** Global `AudioFocusCoordinator` + Mini-player, persistent YouTube resume, full 100% VI/EN localization, faster Web startup, hardened CI/CD with PKCS#12 Android release signing, and `SHA256SUMS.txt`.

### 4. Downloads & Model Weights
- Installers (`android.apk`, `windows.zip`, `macos.zip`, `linux.zip`, `web.zip`): [`hue-heritage-music-app/releases/latest`](https://github.com/ghitatruongle/hue-heritage-music-app/releases/latest)
- Open weights: [`GHM_V1_Preview`](https://huggingface.co/ghitatruongle/GHM_V1_Preview) · [`GHM_V1_Preview-GGUF`](https://huggingface.co/ghitatruongle/GHM_V1_Preview-GGUF)

---

## 📄 LICENSE & COPYRIGHT / BẢN QUYỀN

- Toàn bộ tư liệu di sản, bản thu âm của nghệ nhân và dữ liệu điền dã đều được bảo vệ quyền tác giả và quyền liên quan theo quy định pháp luật.
- *All heritage recordings, artisan performances, and field research assets are protected under applicable copyright and cultural heritage preservation laws.*
