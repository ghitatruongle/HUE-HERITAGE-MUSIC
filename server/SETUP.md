# HUONG DAN CAI DAT SERVER — HUE HERITAGE MUSIC

Hướng dẫn này dành cho người tải dự án từ GitHub về máy mới (máy không có sẵn môi trường phát triển).

## Yêu cầu hệ thống

- Python 3.12 (đã test trên macOS và Windows; Linux tương tự). **Không dùng Python 3.13+** — `basic-pitch` yêu cầu `numpy<2`
- Redis (chỉ bắt buộc khi `USE_RQ=true` — mặc định `false`)
- Git
- ffmpeg (tùy chọn, chỉ cần khi xử lý định dạng ngoài WAV)

### Ghi chú theo hệ điều hành

| Hệ điều hành | Venv | Ghi chú |
|---|---|---|
| macOS (Apple Silicon) | `python3.12 -m venv .venv-mac312` | chạy tốt toàn bộ tính năng, kể cả basic-pitch |
| Windows | `py -3.12 -m venv .venv` | kích hoạt: `.venv\Scripts\activate`; theo lộ trình phần cứng, Windows dùng cho dev/demo và suy luận turbo INT8 |
| Linux | `python3.12 -m venv .venv` | cần thêm `libsndfile1` (cho soundfile) và `ffmpeg`; app desktop cần `libsecret` + keyring để lưu token đăng nhập |

## Bước 1 — Clone dự án

```bash
git clone https://github.com/ghitatruongle/HUE-HERITAGE-MUSIC.git
cd HUE-HERITAGE-MUSIC
```

## Bước 2 — Tạo môi trường Python

```bash
cd server
python3.12 -m venv .venv
source .venv/bin/activate   # Windows: .venv\Scripts\activate
pip install -r requirements.txt
```

Lưu ý: `librosa` và `basic-pitch` yêu cầu `numpy<2` — file requirements đã khóa đúng phiên bản.

## Bước 3 — Cấu hình

File `server/.env.example` là mẫu. Tạo file thật từ mẫu:

```bash
cp .env.example .env
```

Chỉnh `SECRET_KEY` thành chuỗi ngẫu nhiên dài (không dùng giá trị mặc định khi triển khai thật):

```bash
python -c "import secrets; print(secrets.token_hex(32))"
```

Các giá trị mặc định đã hợp lệ cho chạy local:

| Biến | Mặc định | Ý nghĩa |
|---|---|---|
| `APP_NAME` | Hue Heritage Music API | Tên app |
| `SECRET_KEY` | change-me | Khóa mã hóa — **phải đổi**; server từ chối khởi động nếu `AUTH_REQUIRED=true` mà còn dùng khóa mặc định |
| `AUTH_REQUIRED` | true | đặt `false` nếu chỉ muốn test nhanh local không cần đăng nhập |
| `TOKEN_TTL_HOURS` | 48 | thời hạn sống của token đăng nhập web (giờ) |
| `ADMIN_TOKEN_TTL_HOURS` | 48 | thời hạn sống của token đăng nhập admin trên web (giờ) |
| `ADMIN_UNLOCK_WINDOW_SECONDS` | 600 | thời gian hiệu lực mở khóa xác thực lại của admin trưởng (giây) |
| `ADMIN_TRUONG_USERNAME` | ghitatruongle | tên admin trưởng duy nhất (cấm đặt `admin`) |
| `WORKER_MAX_ACTIVE` | 5 | số cộng tác viên (`worker`) hoạt động tối đa |
| `INVITE_CODES` | *(rỗng)* | mã mời dùng nhiều lần dự phòng (tùy chọn khi đăng ký) |
| `BETA_INVITE_CUTOFF_UTC` | `2026-12-30T17:00:00Z` | mốc UTC tự cấp `users-beta` khi đăng ký kèm mã mời hợp lệ (`31/12/2026 00:00` giờ VN) |
| `VOCAL_PREVIEW_ENABLED` | false | mặc định máy chấm AI Preview (`ghm_vocal_v1_preview_yin_ai73_v1`); Admin bật/tắt trực tiếp trong Tổng quan |
| `VOCAL_PREVIEW_CONCURRENCY` | 1 | số lượt chấm Preview chạy đồng thời tối đa |
| `VOCAL_PREVIEW_MAX_SECONDS` | 60.0 | trần thời lượng bản thu cho máy chấm Preview (giây) |
| `ALLOWED_ORIGINS` | `*` | CORS |
| `REDIS_URL` | redis://127.0.0.1:6379/0 | Dùng khi `USE_RQ=true` |
| `USE_RQ` | false | queue bất đồng bộ (cần Redis) |
| `ACESTEP_API_URL` | http://127.0.0.1:8001 | model AI sinh nhạc (tùy chọn) |

## Đăng nhập, Phân quyền & Mã mời (Auth — `0.0.10-alpha+`)

Server có các endpoint auth chính:

- `POST /api/auth/register` — đăng ký **không bắt buộc `invite_code`** (bỏ trống tạo tài khoản `user` thường); **chặn tên admin trưởng (`ghitatruongle`) kể cả trên DB trống**; mã mời hợp lệ đăng ký từ mốc `BETA_INVITE_CUTOFF_UTC` (`2026-12-30T17:00:00Z`) tự cấp `is_beta = true` (`users-beta`) nguyên tử trong cùng giao dịch trừ lượt và ghi `beta_audit_logs`
- `POST /api/auth/login` — nhận `identifier` (tên tài khoản hoặc email) + mật khẩu, trả về Bearer token kèm `role`
- `GET /api/auth/me` — xem thông tin user từ token (gồm `role` và `is_beta`)
- `GET /api/auth/users` — lọc theo `beta`/`q`; admin trưởng xem đầy đủ, `worker` chỉ thấy danh sách tối thiểu của `user` thường
- `PATCH /api/auth/users/{user_id}/beta` — cấp/thu hồi riêng cờ `is_beta` (`admin` qua `require_admin_fresh`; `worker` đang hoạt động chỉ tác động lên `user` thường, cấm tự cấp/thu hồi)
- `POST /api/auth/invites` — tạo mã mời (cho phép `admin` và `worker` đang hoạt động qua `require_staff`)
- `POST /api/auth/invites/{id}/revoke`, `POST /api/auth/invites/revoke-code`, `DELETE /api/auth/invites/{id}` — dừng khẩn cấp (DB, tệp, cấu hình qua bảng `revoked_invite_codes`, giữ lịch sử và không cho xóa rồi tái tạo) hoặc xóa mã mời; **chỉ admin trưởng qua `require_admin_fresh`**

Khởi tạo tài khoản admin trưởng lần đầu (tách riêng khỏi đăng ký công khai):

```bash
cd server
python tools/setup_admin.py
```

Vai trò (role): `admin`, `worker` và `user` (cờ `is_beta` tách riêng với role). **Admin trưởng duy nhất là `ghitatruongle`** (`ADMIN_TRUONG_USERNAME` trong `.env`). Tối đa `WORKER_MAX_ACTIVE` (`5`) cộng tác viên (`worker`) hoạt động với 3 ngoại lệ hẹp: (a) sửa mục **Giới thiệu (`About`)** kèm ảnh `<= 1 MB`; (b) tạo mã mời qua `POST /api/auth/invites`; (c) cấp/thu hồi riêng `is_beta` trên `user` thường. Mọi thao tác quản trị nhạy cảm còn lại (phân quyền, khóa/xóa user, dừng/xóa mã mời, công tắc máy chấm AI trong Admin Tổng quan, bảo trì, phân đoạn học hát, kho di sản) bắt buộc `require_admin_fresh`.

Bảo mật tài khoản admin trưởng (mặc định bật, chỉnh qua `.env`):

- **Mật khẩu admin** phải tối thiểu 12 ký tự, có cả chữ và số (áp khi admin đổi mật khẩu của mình).
- **Token đăng nhập web & ứng dụng cài đặt**: trên web mặc định `TOKEN_TTL_HOURS=48` và `ADMIN_TOKEN_TTL_HOURS=48` (sliding session khi gọi `/api/auth/me`, web kiểm lại khi quay lại từ nền cách ít nhất 5 phút). Ứng dụng cài đặt (native) gửi `X-Hue-Client: native-app` và nhận token `expires = 0` (vẫn bị thu hồi ngay khi gọi `/api/auth/revoke-all`, đổi mật khẩu, khóa tài khoản hoặc đổi vai trò). Máy chủ từ chối coi là native khi có header trình duyệt (`Origin`, `Sec-Fetch-Mode`, `Sec-Fetch-Site`, `Sec-Fetch-Dest`, `Sec-Fetch-User`), tuy nhiên giới hạn của nhận diện bằng header là các client ngoài trình duyệt vẫn có thể tự gửi header này. *(Chủ dự án đã chốt: mọi tài khoản trên web tự đăng xuất sau 48 giờ không hoạt động; ứng dụng cài đặt giữ phiên không tự hết hạn cho mọi vai trò, còn thao tác quản trị nhạy cảm vẫn qua `admin-unlock` 10 phút.)*
- **Xác thực lại trước hành động nhạy cảm**: phân quyền, tạo/khóa/xóa user, reset mật khẩu, dừng/xóa mã mời, công tắc máy chấm AI, xóa bản ghi lưu trữ đều yêu cầu nhập lại mật khẩu admin (`POST /api/auth/admin-unlock`, hiệu lực 10 phút — `ADMIN_UNLOCK_WINDOW_SECONDS`). App tự hiện hộp thoại khi cần.
- Mọi đăng nhập của admin được ghi sự kiện riêng `admin_login` vào nhật ký bảo mật.
- So khớp mật khẩu chống tấn công thời gian: user không tồn tại vẫn chạy đủ PBKDF2 (hash giả) + jitter ngẫu nhiên 2–6ms sau mỗi lần so khớp — thời gian phản hồi không tiết lộ username hay số ký tự đúng.

Nguồn mã mời (tùy chọn khi đăng ký; mã bị dừng trong `revoked_invite_codes` luôn ưu tiên chặn cao nhất):

1. Mã trong CSDL (bảng `invite_codes`) — tạo trong app (tab **Quản trị → Mã mời**) hoặc gọi `POST /api/auth/invites` (`require_staff`). Admin còn có thể tạo tài khoản trực tiếp (tab **Quản trị → Người dùng** hoặc `POST /api/auth/users`).
2. `server/INVITATION_CODES.json` (gitignored) dạng `{"valid_codes": ["MÃ_1", "MÃ_2"]}` (dùng nhiều lần)
3. biến `INVITE_CODES` trong `.env` (phân tách bằng dấu phẩy, dùng nhiều lần)

Nếu cả 3 nguồn đều rỗng, người dùng vẫn đăng ký tài khoản `user` thường được (chỉ không tự cấp `users-beta`).

### Máy chấm Học hát (`0.0.10-beta`)

- **`classic` (`dsp_v2`, mặc định)**: chế độ `standard`/`freestyle`, tốc độ `0.4–1.5×`, đồng bộ `offline-progress`.
- **`ghm_vocal_v1_preview` (`ghm_vocal_v1_preview_yin_ai73_v1`, thử nghiệm)**: điểm do **YIN + Viterbi + DTW** tính (cache riêng `yin_cache/`), kèm gợi ý vùng nghe lại AI (`review_quarter`) khi có tệp trọng số `vocal-yin-73-e14.npz` khớp SHA-256 trong `MODELS_DIR` (nếu thiếu hoặc sai SHA-256 thì trả `None`, không ảnh hưởng điểm YIN + DTW); chỉ `freestyle` tốc độ `0.5–1.5×`, mở cho `users-beta`/`worker`/`admin` khi công tắc Admin bật (`GET /api/lessons/engines`). RMVPE và MERT chỉ dùng nghiên cứu ngoại tuyến.

### Giao diện ngày lễ & Bộ đếm lượt truy cập (`0.0.10-beta`)

- `GET /api/system/features` trả thêm `holiday_theme` (`default`, `new_year`, `lunar_new_year`). Ứng dụng dùng `default` nếu trường bị thiếu hoặc lạ.
- `PATCH /api/admin/holiday-theme` chỉ cho admin trưởng qua `require_admin_fresh` (giá trị sai trả `422`).
- `POST /api/system/visit` ghi lượt truy cập theo ngày Việt Nam (UTC+7) vào bảng `daily_visits` với giới hạn tần suất phía server; phía máy khách chống đếm trùng tối đa 1 lượt / 30 phút theo từng máy chủ.
- `GET /api/admin/stats` (`require_staff`) trả thêm `visits` (`today`, `last_7_days`, `total`).

Lưu ý bảo mật:

- `AUTH_REQUIRED=false` tắt toàn bộ kiểm tra token trên các tác vụ ghi (upload, sinh nhạc, chuyển văn...) — chỉ dùng khi test local.
- Khi `AUTH_REQUIRED=true`, server từ chối khởi động nếu `SECRET_KEY` là một trong các giá trị cứng đã biết hoặc ngắn hơn 32 ký tự.
- Khi bật auth, các route tải audio yêu cầu token Bearer hoặc liên kết có chữ ký (signed URL) do server phát.
- Mọi sự kiện đăng nhập/đăng ký (thành công, thất bại, bị chặn 429) được ghi vào `logs/security.log`.
- Token web hết hạn sau `TOKEN_TTL_HOURS` / `ADMIN_TOKEN_TTL_HOURS` giờ (mặc định 48); đăng xuất chỉ xóa token phía client, còn `/api/auth/revoke-all` tăng `token_epoch` để thu hồi toàn bộ phiên cũ.
- Triển khai qua LAN thật sự nên đặt HTTPS ở tầng reverse proxy (caddy/nginx) và thu hẹp `ALLOWED_ORIGINS`.

## Bước 4 — Nạp dữ liệu di sản mẫu (Khuyến nghị)

Để nạp ngay 13 bài bản di sản kinh điển (Ca Huế & Nhã nhạc/Nhạc cụ) cùng toàn bộ siêu dữ liệu âm nhạc học, cấu trúc thể thơ và lời ca luyến láy vào cơ sở dữ liệu:

```bash
python -m app.database.seed_heritage
```

## Bước 5 — Khởi động Server (Phục vụ cả Web App & API)

```bash
python run_server.py
```

Server chạy tại `http://127.0.0.1:8000`:
- **Web App**: Mở `http://127.0.0.1:8000` trên trình duyệt để sử dụng ngay giao diện ứng dụng web di sản (hỗ trợ nén Gzip, định tuyến SPA fallback).
- **Tài liệu API**: Mở `http://127.0.0.1:8000/docs` để xem OpenAPI/Swagger.
- **Build lại Web App (khi cần)**: `cd ../app && flutter build web --release`.

Database tự tạo tại `<repo>/hue_heritage.db` (SQLite) ở lần chạy đầu tiên.

## Kiểm tra

```bash
curl http://127.0.0.1:8000/health
# => {"status":"ok","app":"Hue Heritage Music API",...}

curl http://127.0.0.1:8000/api/heritage
# => danh sách di sản

curl http://127.0.0.1:8000/api/music/models
# => {"base":"ACE-Step 1.5","base_ready":false,...}
```

## (Tùy chọn) Worker nặng — cần Redis

Nếu đặt `USE_RQ=true`, cần Redis chạy:

```bash
redis-server --daemonize yes
python -m app.workers.worker
```

## (Tùy chọn) Nối model AI sinh nhạc (ACE-Step)

Tính năng sinh nhạc/ca/cover cần máy chủ ACE-Step riêng (ngoài repo này). Khi có, đặt URL vào `ACESTEP_API_URL` trong `.env`.

Adapter LoRA cho màn "Tạo nhạc" được nhận từ thư mục `models/lora/` (mỗi adapter một thư mục con chứa `lokr_weights.safetensors` hoặc `adapter_model.safetensors`; nếu thư mục này tồn tại thì không quét thư mục `models/` khác).

## Chạy test

```bash
cd server
pip install -r requirements-dev.txt
pytest -q
```

Từ gốc repo (macOS venv chuẩn): `./.venv-mac312/bin/python -m pytest server/tests -q`.

Bài kiểm tra đối chiếu mẫu cục bộ trong `tests/test_v010_a13_vocal_preview.py` sẽ tự bỏ qua (`skip`) trên CI; khi có bộ mẫu cục bộ, truyền đường dẫn qua biến môi trường `HHM_A06_DIR`.

## Sức chịu tải (đo thật trên Mac M4, 2026-10-28)

Ramp test 1 → 1000 người dùng đồng thời bằng `tools/load_ramp.py` (đọc/xem, think-time 10–50ms):

- Đỉnh thông lượng **~700 req/s ở 25 VU**; nghẽn bắt đầu từ ~50 VU; 1 worker phục vụ ổn **~150–340 req/s** ở mức 100–1000 VU.
- Ở 700–1000 VU (stress khắc nghiệt) server **không sập, không lỗi 500** — phần vượt ngưỡng bị **xả lịch sự bằng 503** nhờ `--limit-concurrency 512`, health hồi phục ngay sau bão.
- Đăng nhập song song: ~105 lần/s (PBKDF2 600k chiếm CPU); đăng ký: ~20–25 lần/s.
- **Không dùng `--workers N > 1` với SQLite**: 2 workers làm throughput GIẢM (659 vs 718 rps) do tranh lock SQLite chéo process.
- Kịch bản thật (người dùng đọc/xem có nghỉ 2–5s giữa các thao tác) ≈ chỉ 200–500 request đồng thời ở 1000 người online → chạy thoải mái trong cấu hình trên.

Khuyến nghị vận hành LAN: 1 worker + `--limit-concurrency 512` (đã cấu hình sẵn trong `tools/deploy_lan.sh`).

Tối ưu ghi đa người dùng (2026-10-28): SQLite chạy **WAL mode** + `busy_timeout` 30s; các endpoint ghi nặng (upload, đăng ký, tạo user, xóa bản ghi) đi qua **write-slot semaphore 8** — writer xếp hàng trong app thay vì cầm kết nối pool chờ khóa; pool 100 kết nối; threadpool 192. Bộ test chuyên sâu: `tools/attack/deep_multiuser_campaign.py`.

## Khắc phục sự cố

| Lỗi | Nguyên nhân | Xử lý |
|---|---|---|
| `ModuleNotFoundError: No module named 'librosa'` | thiếu dependency | `pip install -r requirements.txt` |
| cổng 8000 bận | server khác chiếm | đổi `port=8000` trong `run_server.py` |
| transcribe báo lỗi | thiếu ffmpeg | cài ffmpeg (macOS: `brew install ffmpeg`) |
