import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import '../core/constants/app_constants.dart';
import '../services/auth_service.dart';
import '../services/locale_provider.dart';
import '../services/server_config.dart';

class ApiError {
  final String message;

  ApiError(this.message);
}

class ApiClient {
  final Dio dio;
  final String baseHost;
  final String baseOrigin;
  final CancelToken _lifecycleCancel = CancelToken();
  bool _disposed = false;

  static Options get dspOptions => Options(receiveTimeout: AppConstants.dspTimeout, sendTimeout: AppConstants.dspTimeout);

  ApiClient({String? baseUrl})
      : baseHost = _hostOf(baseUrl ?? ''),
        baseOrigin = ServerConfig.originOf(baseUrl ?? ''),
        dio = Dio(BaseOptions(
          baseUrl: baseUrl ?? '',
          connectTimeout: AppConstants.apiTimeout,
          receiveTimeout: AppConstants.apiTimeout,
          sendTimeout: AppConstants.uploadTimeout,
        )) {
    dio.interceptors.add(_AuthInterceptor(baseOrigin, dio, () => _disposed, () => _lifecycleCancel));
    dio.interceptors.add(_RetryInterceptor(baseOrigin, dio, () => _disposed));
  }

  void cancelPending([String reason = 'cancelled']) {
    if (_disposed) return;
    _disposed = true;
    if (!_lifecycleCancel.isCancelled) {
      _lifecycleCancel.cancel(reason);
    }
    dio.close(force: true);
  }

  static String _hostOf(String url) {
    if (url.isEmpty) return '';
    try {
      return Uri.parse(url).host;
    } catch (_) {
      return '';
    }
  }

  static Map<String, dynamic> requireMap(dynamic data, RequestOptions requestOptions) {
    if (data is Map) {
      return Map<String, dynamic>.from(data);
    }
    throw DioException(requestOptions: requestOptions, error: 'Invalid response from server');
  }

  static String? errorCode(Object error) {
    if (error is DioException) {
      final detail = error.response?.data;
      if (detail is Map && detail['detail'] is Map) {
        final code = (detail['detail'] as Map)['code'];
        if (code != null) return code.toString();
      }
    }
    return null;
  }

  static const Map<String, String> _friendlyCodeDetails = {
    'no_voice': 'Không nhận ra giọng hát — hãy hát to, gần mic và thu đủ dài hơn.',
    'too_quiet': 'Âm thanh quá nhỏ — hãy hát to và gần mic hơn.',
    'too_short': 'Bản thu quá ngắn — hãy thu trọn câu hát.',
    'align_failed': 'Không đối chiếu được với bản mẫu — hãy thử thu lại.',
    'reference_invalid': 'Bản mẫu không rõ giọng — hãy chọn câu khác hoặc nạp lại bài học.',
    'ai_reference_missing': 'Câu này chưa có giọng mẫu tách riêng để chấm bằng AI — hãy chọn câu khác hoặc chuyển sang máy chấm hiện tại.',
    'about_version_required': 'Vui lòng tải lại trang hoặc cập nhật ứng dụng trước khi chỉnh sửa.',
  };

  static const Map<String, String> _friendlyDetails = {
    'wav decode failed': 'Tệp âm thanh không đọc được — hãy dùng tệp WAV chuẩn.',
    'empty pitch contour (silence or unvoiced audio)': 'Không nhận ra giọng hát — hãy hát to và gần mic hơn.',
    'empty contour': 'Không nhận được âm thanh để phân tích.',
    'empty file': 'Tệp rỗng — hãy chọn lại tệp.',
    'unsupported type': 'Định dạng tệp không được hỗ trợ.',
    'file content does not match its extension': 'Nội dung tệp không khớp phần mở rộng — hãy kiểm tra lại tệp.',
    'bad bpm': 'Nhịp BPM không hợp lệ.',
    'too many requests': 'Quá nhiều yêu cầu cùng lúc — chờ ít phút rồi thử lại.',
    'section not found': 'Không tìm thấy câu hát trong bài học — hãy nạp lại bài học.',
    'lesson not found': 'Không tìm thấy bài học — hãy nạp lại danh sách.',
    'password must be at least 8 characters and contain letters and digits':
        'Mật khẩu phải từ 8 ký tự trở lên và gồm cả chữ cái lẫn chữ số.',
    'admin password must be at least 12 characters and contain letters and digits':
        'Mật khẩu quản trị phải từ 12 ký tự trở lên và gồm cả chữ cái lẫn chữ số.',
    'username already exists': 'Tên tài khoản này đã có người sử dụng.',
    'email already registered': 'Địa chỉ email này đã được đăng ký.',
    'username or email already exists': 'Tên tài khoản hoặc email đã tồn tại.',
    'invalid invitation code': 'Mã mời không hợp lệ, đã hết lượt hoặc đã hết hạn.',
    'invitation code revoked': 'Mã mời này đã bị vô hiệu hóa — xóa mã để đăng ký tài khoản thường hoặc dùng mã khác.',
    'invitation code expired': 'Mã mời này đã hết hạn — xóa mã để đăng ký tài khoản thường hoặc dùng mã khác.',
    'invitation code exhausted': 'Mã mời này đã hết lượt sử dụng — xóa mã để đăng ký tài khoản thường hoặc dùng mã khác.',
    'invitation code unavailable': 'Mã mời vừa hết lượt hoặc bị vô hiệu hóa — hãy xóa mã để đăng ký thường hoặc thử mã khác.',
    'invitation code was revoked and cannot be recreated': 'Mã mời này đã bị vô hiệu hóa trước đó và không thể tạo lại.',
    'cannot change own beta status': 'Không thể tự thay đổi tư cách users-beta của chính mình.',
    'beta status applies to regular users only': 'Tư cách users-beta chỉ áp dụng cho tài khoản người dùng thường.',
    'invalid email address': 'Địa chỉ email không hợp lệ.',
    'disposable email domain is not allowed': 'Không chấp nhận email tạm/rác — hãy dùng địa chỉ email thật của bạn.',
    'reserved email domain is not allowed': 'Tên miền email giả hoặc nội bộ không hợp lệ — hãy dùng email thật.',
    'email domain looks mistyped': 'Tên miền email có vẻ bị gõ sai chính tả (ví dụ gmail.com, icloud.com) — hãy kiểm tra lại.',
    'email domain cannot receive mail': 'Tên miền email không tồn tại máy chủ nhận thư — hãy dùng địa chỉ email thật.',
    'email domain verification failed': 'Không xác minh được tên miền email lúc này — hãy kiểm tra lại email hoặc thử lại sau.',
    'username must be 3-32 characters': 'Tên tài khoản phải dài từ 3 đến 32 ký tự.',
    'username may only contain letters, digits, dot, underscore, hyphen':
        'Tên tài khoản chỉ được chứa chữ, số, dấu chấm, gạch dưới và gạch ngang.',
    'username is reserved': 'Tên tài khoản này thuộc danh sách hệ thống, không thể đăng ký.',
    'username conflicts with the admin truong account': 'Tên tài khoản trùng với tài khoản quản trị trưởng.',
    'username impersonates the admin truong account': 'Tên tài khoản không được giả danh quản trị trưởng.',
    'wrong password': 'Mật khẩu không đúng.',
    'wrong credentials': 'Tên đăng nhập hoặc mật khẩu không đúng.',
    'account disabled': 'Tài khoản đã bị vô hiệu hóa — liên hệ quản trị viên.',
    'worker limit reached': 'Số lượng cộng tác viên đang hoạt động đã đạt giới hạn.',
    'max_uses must be 0 or 1-10000': 'Số lượt sử dụng phải bằng 0 (không giới hạn) hoặc từ 1 đến 10000.',
    'invalid invite expiration': 'Thời hạn mã mời không hợp lệ.',
    'cannot change admin truong role': 'Không thể thay đổi vai trò của quản trị trưởng.',
    'role must be user or worker': 'Vai trò chỉ có thể là người dùng hoặc cộng tác viên.',
    'password change required': 'Tài khoản đang dùng mật khẩu tạm — cần đổi mật khẩu trước khi thao tác.',
    'admin reauth required': 'Cần mở khóa lại quyền quản trị bằng mật khẩu trước khi thực hiện thao tác này.',
    'too many compare requests': 'Đang đối chiếu âm thanh khác — vui lòng chờ giây lát.',
    'feature under maintenance': 'Tính năng đang bảo trì. Vui lòng quay lại sau.',
    'invalid youtube url': 'Liên kết YouTube không hợp lệ.',
    'title required': 'Vui lòng nhập tên tác phẩm.',
    'no local audio for item': 'Tác phẩm này chưa có bản thu âm tải lên máy chủ.',
    'about entry not found': 'Không tìm thấy mục giới thiệu này.',
    'invalid topic': 'Nhóm mục giới thiệu không hợp lệ.',
    'invalid motif': 'Biểu tượng minh họa không hợp lệ.',
    'invalid accent index': 'Màu nhấn không hợp lệ.',
    'invalid text length': 'Nội dung vượt quá độ dài cho phép.',
    'invalid list': 'Danh sách mục vượt quá giới hạn cho phép.',
    'invalid source url': 'Liên kết nguồn phải bắt đầu bằng http:// hoặc https://.',
    'title_vi required': 'Vui lòng nhập tên (tiếng Việt).',
    'image too large (max 1MB)': 'Ảnh vượt quá giới hạn 1 MB.',
    'image dimensions too large': 'Kích thước ảnh quá lớn.',
    'image must be png, jpeg, or webp': 'Chỉ hỗ trợ ảnh định dạng PNG, JPEG hoặc WebP.',
    'staff only': 'Chỉ quản trị trưởng và cộng tác viên mới có quyền thực hiện.',
    'bad engine': 'Máy chấm không hợp lệ.',
    'beta or staff access required for AI vocal preview': 'Máy chấm YIN Ca Huế chỉ dành cho tài khoản users-beta và nhân sự.',
    'vocal preview engine unavailable': 'Máy chấm YIN Ca Huế hiện chưa sẵn sàng trên máy chủ.',
    'vocal preview engine busy': 'Máy chấm YIN đang xử lý lượt khác — vui lòng thử lại sau ít giây hoặc dùng máy chấm hiện tại.',
    'AI vocal preview supports freestyle mode only': 'Máy chấm YIN Ca Huế chỉ hỗ trợ chế độ Tự do (Freestyle).',
    'speed must be between 0.5 and 1.5 for AI vocal preview': 'Máy chấm YIN Ca Huế hỗ trợ tốc độ từ 0,5× đến 1,5×.',
  };

  static const Map<String, String> _friendlyCodeDetailsEn = {
    'no_voice': 'No singing voice detected — sing louder, closer to the mic, and hold longer.',
    'too_quiet': 'Audio is too quiet — sing louder and closer to the mic.',
    'too_short': 'Recording is too short — capture the full phrase.',
    'align_failed': 'Could not align with the reference — please record again.',
    'reference_invalid': 'Reference clip lacks clear vocals — try another phrase or reload.',
    'ai_reference_missing': 'This phrase lacks a separated vocal reference for AI scoring — choose another phrase or switch to the classic engine.',
    'about_version_required': 'Please reload the page or update the app before editing.',
  };

  static const Map<String, String> _friendlyDetailsEn = {
    'wav decode failed': 'Audio file could not be decoded — please use a standard WAV file.',
    'empty pitch contour (silence or unvoiced audio)': 'No singing voice detected — sing louder and closer to the mic.',
    'empty contour': 'No audio signal received for analysis.',
    'empty file': 'File is empty — please select another file.',
    'unsupported type': 'Unsupported file format.',
    'file content does not match its extension': 'File content does not match its extension.',
    'bad bpm': 'Invalid BPM value.',
    'too many requests': 'Too many concurrent requests — please wait and try again.',
    'section not found': 'Lesson phrase not found — please reload the lesson.',
    'lesson not found': 'Lesson not found — please refresh the list.',
    'password must be at least 8 characters and contain letters and digits':
        'Password must be at least 8 characters and contain letters and digits.',
    'admin password must be at least 12 characters and contain letters and digits':
        'Admin password must be at least 12 characters and contain letters and digits.',
    'username already exists': 'Username is already taken.',
    'email already registered': 'Email address is already registered.',
    'username or email already exists': 'Username or email already exists.',
    'invalid invitation code': 'Invalid, exhausted, or expired invitation code.',
    'invitation code revoked': 'This invitation code has been disabled — clear it to register normally or use another code.',
    'invitation code expired': 'This invitation code has expired — clear it to register normally or use another code.',
    'invitation code exhausted': 'This invitation code has no remaining uses — clear it to register normally or use another code.',
    'invitation code unavailable': 'This invitation code just became unavailable — clear it to register normally or try another.',
    'invitation code was revoked and cannot be recreated': 'This invitation code was previously disabled and cannot be recreated.',
    'cannot change own beta status': 'You cannot change your own users-beta status.',
    'beta status applies to regular users only': 'users-beta status applies to regular user accounts only.',
    'invalid email address': 'Invalid email address.',
    'disposable email domain is not allowed': 'Disposable email addresses are not allowed.',
    'reserved email domain is not allowed': 'Reserved or fake email domains are not allowed.',
    'email domain looks mistyped': 'Email domain appears mistyped — please double-check it.',
    'email domain cannot receive mail': 'Email domain cannot receive mail.',
    'email domain verification failed': 'Could not verify email domain right now — try again later.',
    'username must be 3-32 characters': 'Username must be 3-32 characters.',
    'username may only contain letters, digits, dot, underscore, hyphen':
        'Username may only contain letters, digits, dot, underscore, and hyphen.',
    'username is reserved': 'This username is reserved.',
    'username conflicts with the admin truong account': 'Username conflicts with the chief admin account.',
    'username impersonates the admin truong account': 'Username cannot impersonate the chief admin account.',
    'wrong password': 'Incorrect password.',
    'wrong credentials': 'Incorrect username or password.',
    'account disabled': 'Account is disabled — contact the administrator.',
    'worker limit reached': 'Active contributor limit reached.',
    'max_uses must be 0 or 1-10000': 'Max uses must be 0 (unlimited) or 1-10000.',
    'invalid invite expiration': 'Invalid invitation expiration.',
    'cannot change admin truong role': 'Cannot change the chief admin role.',
    'role must be user or worker': 'Role must be user or worker.',
    'password change required': 'Temporary password in use — please change your password first.',
    'admin reauth required': 'Please re-confirm admin password before performing this action.',
    'too many compare requests': 'Another audio comparison is running — please wait.',
    'feature under maintenance': 'This feature is under maintenance. Please try again later.',
    'invalid youtube url': 'Invalid YouTube URL.',
    'title required': 'Please enter a title.',
    'no local audio for item': 'This item has no audio uploaded to the server.',
    'about entry not found': 'About entry not found.',
    'invalid topic': 'Invalid about topic.',
    'invalid motif': 'Invalid illustration motif.',
    'invalid accent index': 'Invalid accent color.',
    'invalid text length': 'Text exceeds the allowed length.',
    'invalid list': 'List exceeds the allowed limit.',
    'invalid source url': 'Reference URL must start with http:// or https://.',
    'title_vi required': 'Please enter a Vietnamese title.',
    'image too large (max 1MB)': 'Image exceeds the 1 MB limit.',
    'image dimensions too large': 'Image dimensions are too large.',
    'image must be png, jpeg, or webp': 'Only PNG, JPEG, or WebP images are supported.',
    'staff only': 'Only the chief admin and contributors can perform this action.',
    'bad engine': 'Invalid scoring engine.',
    'beta or staff access required for AI vocal preview': 'YIN Ca Hue scoring is only available to users-beta and staff accounts.',
    'vocal preview engine unavailable': 'YIN Ca Hue scoring is currently unavailable on the server.',
    'vocal preview engine busy': 'YIN scoring engine is busy — retry shortly or switch to the classic engine.',
    'AI vocal preview supports freestyle mode only': 'YIN Ca Hue scoring supports Freestyle mode only.',
    'speed must be between 0.5 and 1.5 for AI vocal preview': 'YIN Ca Hue scoring supports speed from 0.5× to 1.5×.',
  };

  static String describe(Object error, {String? languageCode}) {
    final isEn = (languageCode ?? LocaleProvider.currentLanguageCode) == 'en';
    final codeMap = isEn ? _friendlyCodeDetailsEn : _friendlyCodeDetails;
    final detailMap = isEn ? _friendlyDetailsEn : _friendlyDetails;
    if (error is DioException) {
      final code = error.response?.statusCode;
      switch (error.type) {
        case DioExceptionType.connectionTimeout:
        case DioExceptionType.sendTimeout:
        case DioExceptionType.receiveTimeout:
          return isEn
              ? 'Server connection timed out.'
              : 'Kết nối máy chủ quá chậm hoặc quá hạn.';
        case DioExceptionType.connectionError:
          return isEn
              ? 'Could not reach the AI server. Check your network connection.'
              : 'Không kết nối được máy chủ AI. Kiểm tra kết nối mạng của bạn.';
        case DioExceptionType.badResponse:
          final detail = error.response?.data;
          if (code == 401) {
            if (detail is Map && detail['detail'] is String) {
              final raw401 = (detail['detail'] as String).trim();
              if (raw401 == 'wrong password' || raw401 == 'wrong credentials') {
                return detailMap[raw401]!;
              }
            }
            return isEn
                ? 'Authentication required or session expired.'
                : 'Cần đăng nhập hoặc token không hợp lệ.';
          }
          if (detail is Map && detail['detail'] is String) {
            final raw = (detail['detail'] as String).trim();
            final friendly = detailMap[raw];
            if (friendly != null) return friendly;
          }
          if (code == 403) {
            return isEn
                ? 'You do not have permission to perform this action.'
                : 'Bạn không có quyền thực hiện hành động này.';
          }
          if (code == 404) {
            return isEn
                ? 'Resource not found on server.'
                : 'Không tìm thấy dữ liệu trên máy chủ.';
          }
          if (code == 413) {
            return isEn ? 'File is too large.' : 'Tệp quá lớn.';
          }
          if (detail is Map && detail['detail'] is Map) {
            final inner = detail['detail'] as Map;
            final codeKey = inner['code']?.toString();
            final friendlyCode = codeKey != null ? codeMap[codeKey] : null;
            if (friendlyCode != null) return friendlyCode;
            return isEn
                ? 'Server rejected the request. Please try again later.'
                : 'Máy chủ từ chối yêu cầu. Thử lại sau ít phút.';
          }
          if (detail is Map && detail['detail'] is String) {
            return isEn
                ? 'Server rejected the request. Please try again later.'
                : 'Máy chủ từ chối yêu cầu. Thử lại sau ít phút.';
          }
          return isEn ? 'Server returned error $code.' : 'Máy chủ trả lỗi $code.';
        default:
          return isEn ? 'Unexpected API error.' : 'Lỗi không xác định khi gọi API.';
      }
    }
    if (error is TimeoutException) {
      return isEn
          ? 'Server connection timed out.'
          : 'Kết nối máy chủ quá chậm hoặc quá hạn.';
    }
    if (error is FormatException) {
      return isEn
          ? 'Response data format is invalid.'
          : 'Dữ liệu phản hồi không đúng định dạng.';
    }
    return isEn ? 'Unexpected API error.' : 'Lỗi không xác định khi gọi API.';
  }
}

class _RetryInterceptor extends Interceptor {
  final String _baseOrigin;
  final Dio _dio;
  final bool Function() _isDisposed;
  static const int _maxAttempts = 3;

  _RetryInterceptor(this._baseOrigin, this._dio, this._isDisposed);

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) async {
    if (_isDisposed() || err.type == DioExceptionType.cancel) {
      return handler.next(err);
    }
    final reqOrigin = ServerConfig.originOf(err.requestOptions.uri.toString());
    if (_baseOrigin.isNotEmpty && reqOrigin.isNotEmpty && reqOrigin != _baseOrigin) {
      return handler.next(err);
    }
    final method = err.requestOptions.method.toUpperCase();
    final idempotent = method == 'GET' || method == 'HEAD';
    final retryable = idempotent &&
        (err.type == DioExceptionType.connectionTimeout ||
            err.type == DioExceptionType.connectionError ||
            err.type == DioExceptionType.receiveTimeout ||
            (err.response?.statusCode != null && err.response!.statusCode! >= 500));
    final attempt = (err.requestOptions.extra['__retry'] ?? 0) as int;
    if (retryable && attempt < _maxAttempts - 1) {
      err.requestOptions.extra['__retry'] = attempt + 1;
      err.requestOptions.headers.remove('Authorization');
      await Future<void>.delayed(Duration(milliseconds: 400 * (attempt + 1)));
      if (_isDisposed()) {
        return handler.next(DioException.requestCancelled(requestOptions: err.requestOptions, reason: 'server_changed'));
      }
      try {
        final response = await _dio.fetch(err.requestOptions);
        return handler.resolve(response);
      } catch (e) {
        if (e is DioException) {
          return handler.next(e);
        }
        return handler.next(DioException(requestOptions: err.requestOptions, error: e));
      }
    }
    handler.next(err);
  }
}

class _AuthInterceptor extends Interceptor {
  final String _baseOrigin;
  final Dio _dio;
  final bool Function() _isDisposed;
  final CancelToken Function() _lifecycleCancel;
  bool _healing = false;

  _AuthInterceptor(this._baseOrigin, this._dio, this._isDisposed, this._lifecycleCancel);

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    if (_isDisposed()) {
      return handler.reject(DioException.requestCancelled(requestOptions: options, reason: 'server_changed'));
    }
    options.cancelToken ??= _lifecycleCancel();
    final token = AuthService.currentToken;
    final reqOrigin = ServerConfig.originOf(options.uri.toString());
    final baseMatches = _baseOrigin.isEmpty || (reqOrigin.isNotEmpty && reqOrigin == _baseOrigin);
    if (!kIsWeb && baseMatches && options.uri.path.startsWith('/api/auth/') && !options.headers.containsKey('X-Hue-Client')) {
      options.headers['X-Hue-Client'] = 'native-app';
    }
    if (token != null && token.isNotEmpty && !options.headers.containsKey('Authorization')) {
      final tokenOrigin = AuthService.currentTokenOrigin;
      final tokenMatches = tokenOrigin == null || tokenOrigin.isEmpty || (reqOrigin.isNotEmpty && reqOrigin == tokenOrigin);
      if (baseMatches && tokenMatches) {
        options.headers['Authorization'] = 'Bearer $token';
      }
    }
    handler.next(options);
  }

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    if (_isDisposed()) {
      return handler.next(err);
    }
    final path = err.requestOptions.uri.path;
    final isAuthAttempt = path.contains('/auth/');
    if (err.response?.statusCode == 401 && !isAuthAttempt) {
      final reqOrigin = ServerConfig.originOf(err.requestOptions.uri.toString());
      final tokenOrigin = AuthService.currentTokenOrigin;
      final tokenMatches = tokenOrigin == null || tokenOrigin.isEmpty || reqOrigin == tokenOrigin;
      if (_baseOrigin.isNotEmpty && reqOrigin == _baseOrigin && tokenMatches) {
        _healThenClear(err.requestOptions);
      }
    }
    handler.next(err);
  }

  void _healThenClear(RequestOptions requestOptions) async {
    final auth = AuthService.instance;
    if (auth == null || _healing) {
      return;
    }
    _healing = true;
    try {
      final client = Dio(BaseOptions(
        connectTimeout: const Duration(seconds: 5),
        receiveTimeout: const Duration(seconds: 5),
      ));
      client.options.validateStatus = (code) => code != null && code < 500;
      client.httpClientAdapter = _dio.httpClientAdapter;
      final token = AuthService.currentToken ?? '';
      final res = await client.get(
        '${requestOptions.uri.origin}/api/auth/me',
        options: Options(headers: {
          'Authorization': 'Bearer $token',
          if (!kIsWeb) 'X-Hue-Client': 'native-app',
        }),
      );
      if ((res.statusCode == 401 || res.statusCode == 403) && AuthService.currentToken == token) {
        await auth.clearToken(expired: true);
      }
    } catch (_) {
    } finally {
      _healing = false;
    }
  }
}
