# Hue Heritage Music — Flutter Client

Ứng dụng đa nền tảng (Android, iOS, Windows, Linux, macOS, Web) cho **Hue Heritage Music**. Xem tổng quan dự án tại [`../README.md`](../README.md) và hướng dẫn máy chủ tại [`../server/SETUP.md`](../server/SETUP.md).

## Cấu trúc chính

- `lib/`: mã nguồn Dart/Flutter (API client, models, services, screens, localization VI/EN, design tokens `AppSpacing`/`AppRadius`/`AppFontSize`/`HueIcon`).
- `test/`: kiểm thử đơn vị, widget, tích hợp Web và cổng design token (`design_token_gate_test.dart`).
- `native/`: mã nguồn cầu nối Local AI (`acestep.cpp` + `ggml` + `AceStepCore`).
- `tool/`: script build native và kiểm thử service worker ngoại tuyến (`practice_worker_test.mjs`).

## Yêu cầu

- Flutter SDK stable (`3.44.8` trên CI).
- Node.js (để chạy kiểm thử service worker ngoại tuyến).

## Cài đặt & Kiểm thử

```bash
cd app
flutter pub get
flutter analyze
node --test tool/practice_worker_test.mjs
flutter test
```

Chạy 2 bộ kiểm thử Chrome Web đúng theo CI:

```bash
flutter test --platform chrome test/colab_batch_test.dart test/t8_practice_toolbar_test.dart test/v009_offline_test.dart test/v009_wave_test.dart --plain-name 'Web ' -r expanded
flutter test --platform chrome -r expanded test/about_editor_test.dart test/colab_batch_test.dart test/remote_music_history_test.dart test/v009_offline_test.dart
```

## Build phát hành

```bash
flutter build web --release
flutter build macos --release
flutter build windows --release
flutter build linux --release
flutter build apk --release
```

*(Chi tiết build native Local AI và đóng gói CI xem `.github/workflows/ci.yml`.)*
