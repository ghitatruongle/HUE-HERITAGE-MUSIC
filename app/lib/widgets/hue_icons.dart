import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../services/locale_provider.dart';

class HueIcons {
  static const IconData accountCircle = Icons.account_circle_outlined;
  static const IconData addCircle = Icons.add_circle_outlined;
  static const IconData adminPanel = Icons.admin_panel_settings_outlined;
  static const IconData alternateEmail = Icons.alternate_email_outlined;
  static const IconData arrowBack = Icons.arrow_back_outlined;
  static const IconData arrowDownward = Icons.arrow_downward_outlined;
  static const IconData arrowForward = Icons.arrow_forward;
  static const IconData arrowForwardIos = Icons.arrow_forward_ios;
  static const IconData arrowUpward = Icons.arrow_upward_outlined;
  static const IconData audioFile = Icons.audio_file;
  static const IconData autoAwesome = Icons.queue_music_outlined;
  static const IconData autoFixHigh = Icons.auto_fix_high;
  static const IconData block = Icons.block_outlined;
  static const IconData brightness = Icons.brightness_6_outlined;
  static const IconData bugReport = Icons.bug_report_outlined;
  static const IconData build = Icons.build_outlined;
  static const IconData checkCircle = Icons.check_circle_outlined;
  static const IconData check = Icons.check;
  static const IconData chevronLeft = Icons.chevron_left_outlined;
  static const IconData chevronRight = Icons.chevron_right_outlined;
  static const IconData cleaningServices = Icons.cleaning_services_outlined;
  static const IconData close = Icons.close_outlined;
  static const IconData cloud = Icons.cloud_outlined;
  static const IconData cloudOff = Icons.cloud_off_outlined;
  static const IconData compareArrows = Icons.compare_arrows_outlined;
  static const IconData computer = Icons.computer_outlined;
  static const IconData confirmationNumber = Icons.confirmation_number_outlined;
  static const IconData contentCut = Icons.content_cut_outlined;
  static const IconData copy = Icons.copy_outlined;
  static const IconData darkMode = Icons.dark_mode_outlined;
  static const IconData delete = Icons.delete_outlined;
  static const IconData deleteSweep = Icons.delete_sweep_outlined;
  static const IconData dns = Icons.dns_outlined;
  static const IconData download = Icons.download_outlined;
  static const IconData draw = Icons.draw_outlined;
  static const IconData engineering = Icons.engineering_outlined;
  static const IconData edit = Icons.edit_outlined;
  static const IconData error = Icons.error_outlined;
  static const IconData expandMore = Icons.expand_more_outlined;
  static const IconData favorite = Icons.favorite;
  static const IconData favoriteBorder = Icons.favorite_border_outlined;
  static const IconData flag = Icons.flag_outlined;
  static const IconData folderOpen = Icons.folder_open_outlined;
  static const IconData formatQuote = Icons.format_quote_outlined;
  static const IconData forward10 = Icons.forward_10_outlined;
  static const IconData graphicEq = Icons.graphic_eq_outlined;
  static const IconData gridView = Icons.grid_view_outlined;
  static const IconData healing = Icons.healing_outlined;
  static const IconData headphones = Icons.headphones_outlined;
  static const IconData help = Icons.help_outline;
  static const IconData history = Icons.history_outlined;
  static const IconData historyToggleOff = Icons.history_toggle_off_outlined;
  static const IconData home = Icons.home_outlined;
  static const IconData info = Icons.info_outlined;
  static const IconData keyOff = Icons.key_off_outlined;
  static const IconData language = Icons.language_outlined;
  static const IconData lightMode = Icons.light_mode_outlined;
  static const IconData libraryMusic = Icons.library_music_outlined;
  static const IconData lightbulb = Icons.lightbulb_outlined;
  static const IconData link = Icons.link_outlined;
  static const IconData lock = Icons.lock_outlined;
  static const IconData lockReset = Icons.lock_reset_outlined;
  static const IconData login = Icons.login_outlined;
  static const IconData logout = Icons.logout_outlined;
  static const IconData manageAccounts = Icons.manage_accounts_outlined;
  static const IconData memory = Icons.memory_outlined;
  static const IconData menu = Icons.menu;
  static const IconData menuBook = Icons.menu_book_outlined;
  static const IconData menuOpen = Icons.menu_open;
  static const IconData mic = Icons.mic_outlined;
  static const IconData micOff = Icons.mic_off_outlined;
  static const IconData musicNote = Icons.music_note_outlined;
  static const IconData musicOff = Icons.music_off_outlined;
  static const IconData openInNew = Icons.open_in_new_outlined;
  static const IconData pauseCircle = Icons.pause_circle_outlined;
  static const IconData peopleAlt = Icons.people_alt_outlined;
  static const IconData person = Icons.person_outlined;
  static const IconData personAdd = Icons.person_add_outlined;
  static const IconData personRemove = Icons.person_remove_outlined;
  static const IconData phonelinkErase = Icons.phonelink_erase_outlined;
  static const IconData piano = Icons.piano_outlined;
  static const IconData playArrow = Icons.play_arrow_outlined;
  static const IconData playCircle = Icons.play_circle_outlined;
  static const IconData queryStats = Icons.query_stats_outlined;
  static const IconData recordDot = Icons.fiber_manual_record_outlined;
  static const IconData recordVoiceOver = Icons.record_voice_over_outlined;
  static const IconData refresh = Icons.refresh_outlined;
  static const IconData repeat = Icons.repeat_outlined;
  static const IconData replay = Icons.replay_outlined;
  static const IconData replay10 = Icons.replay_10_outlined;
  static const IconData schedule = Icons.schedule_outlined;
  static const IconData school = Icons.school_outlined;
  static const IconData search = Icons.search_outlined;
  static const IconData security = Icons.security_outlined;
  static const IconData settings = Icons.settings_outlined;
  static const IconData settingsSuggest = Icons.settings_suggest_outlined;
  static const IconData shuffle = Icons.shuffle_outlined;
  static const IconData smartDisplay = Icons.smart_display_outlined;
  static const IconData smartphone = Icons.smartphone_outlined;
  static const IconData speed = Icons.speed_outlined;
  static const IconData stop = Icons.stop_outlined;
  static const IconData storage = Icons.storage_outlined;
  static const IconData task = Icons.task_outlined;
  static const IconData uploadFile = Icons.upload_file_outlined;
  static const IconData verified = Icons.verified_outlined;
  static const IconData visibility = Icons.visibility_outlined;
  static const IconData visibilityOff = Icons.visibility_off_outlined;
  static const IconData vpnKey = Icons.vpn_key_outlined;
  static const IconData warning = Icons.warning_amber_outlined;
  static const IconData waves = Icons.waves_outlined;
  static const IconData workspacePremium = Icons.workspace_premium_outlined;
}

final Map<IconData, String> hueIconLabels = {
  HueIcons.accountCircle: 'Tài khoản',
  HueIcons.addCircle: 'Thêm',
  HueIcons.adminPanel: 'Quản trị',
  HueIcons.alternateEmail: 'Email',
  HueIcons.arrowBack: 'Quay lại',
  HueIcons.arrowDownward: 'Xuống dưới',
  HueIcons.arrowForward: 'Tiếp theo',
  HueIcons.arrowForwardIos: 'Tiếp theo',
  HueIcons.arrowUpward: 'Lên trên',
  HueIcons.audioFile: 'Tệp âm thanh',
  HueIcons.autoAwesome: 'Sáng tác',
  HueIcons.autoFixHigh: 'Tự chỉnh',
  HueIcons.block: 'Chặn',
  HueIcons.brightness: 'Độ sáng',
  HueIcons.bugReport: 'Báo lỗi',
  HueIcons.build: 'Bảo trì',
  HueIcons.checkCircle: 'Đã xác nhận',
  HueIcons.check: 'Xác nhận',
  HueIcons.chevronLeft: 'Trước đó',
  HueIcons.chevronRight: 'Mở rộng',
  HueIcons.cleaningServices: 'Dọn dẹp',
  HueIcons.close: 'Đóng',
  HueIcons.cloud: 'API trực tuyến',
  HueIcons.cloudOff: 'Ngoại tuyến',
  HueIcons.compareArrows: 'So sánh',
  HueIcons.computer: 'Thiết bị',
  HueIcons.confirmationNumber: 'Phiếu',
  HueIcons.contentCut: 'Cắt',
  HueIcons.copy: 'Sao chép',
  HueIcons.darkMode: 'Chế độ tối',
  HueIcons.delete: 'Xóa',
  HueIcons.deleteSweep: 'Xóa sạch',
  HueIcons.dns: 'Máy chủ',
  HueIcons.download: 'Tải xuống',
  HueIcons.draw: 'Vẽ',
  HueIcons.engineering: 'Cộng tác viên',
  HueIcons.edit: 'Sửa',
  HueIcons.error: 'Lỗi',
  HueIcons.expandMore: 'Mở rộng',
  HueIcons.favorite: 'Yêu thích',
  HueIcons.favoriteBorder: 'Thêm yêu thích',
  HueIcons.flag: 'Đánh dấu',
  HueIcons.folderOpen: 'Mở thư mục',
  HueIcons.formatQuote: 'Trích dẫn',
  HueIcons.forward10: 'Tới 10 giây',
  HueIcons.graphicEq: 'Dải tần âm',
  HueIcons.gridView: 'Lưới',
  HueIcons.healing: 'Khôi phục',
  HueIcons.headphones: 'Tai nghe',
  HueIcons.help: 'Trợ giúp',
  HueIcons.history: 'Lịch sử',
  HueIcons.historyToggleOff: 'Lịch sử',
  HueIcons.home: 'Trang chủ',
  HueIcons.info: 'Thông tin',
  HueIcons.keyOff: 'Khóa vô hiệu',
  HueIcons.language: 'Ngôn ngữ',
  HueIcons.lightMode: 'Chế độ sáng',
  HueIcons.libraryMusic: 'Thư viện nhạc',
  HueIcons.lightbulb: 'Gợi ý',
  HueIcons.link: 'Liên kết',
  HueIcons.lock: 'Khóa',
  HueIcons.lockReset: 'Đổi khóa',
  HueIcons.login: 'Đăng nhập',
  HueIcons.logout: 'Đăng xuất',
  HueIcons.manageAccounts: 'Quản lý tài khoản',
  HueIcons.memory: 'Phần cứng',
  HueIcons.menu: 'Menu',
  HueIcons.menuBook: 'Hướng dẫn',
  HueIcons.menuOpen: 'Mở menu',
  HueIcons.mic: 'Micro',
  HueIcons.micOff: 'Tắt micro',
  HueIcons.musicNote: 'Bản nhạc',
  HueIcons.musicOff: 'Tắt nhạc',
  HueIcons.openInNew: 'Mở liên kết',
  HueIcons.pauseCircle: 'Tạm dừng',
  HueIcons.peopleAlt: 'Người dùng',
  HueIcons.person: 'Người dùng',
  HueIcons.personAdd: 'Thêm người',
  HueIcons.personRemove: 'Xóa người',
  HueIcons.phonelinkErase: 'Xóa thiết bị',
  HueIcons.piano: 'Đàn piano',
  HueIcons.playArrow: 'Phát',
  HueIcons.playCircle: 'Phát',
  HueIcons.queryStats: 'Phân tích',
  HueIcons.recordDot: 'Đang ghi',
  HueIcons.recordVoiceOver: 'Thu giọng',
  HueIcons.refresh: 'Làm mới',
  HueIcons.repeat: 'Lặp lại',
  HueIcons.replay: 'Phát lại',
  HueIcons.replay10: 'Lùi 10 giây',
  HueIcons.schedule: 'Lịch',
  HueIcons.school: 'Học',
  HueIcons.search: 'Tìm kiếm',
  HueIcons.security: 'Bảo mật',
  HueIcons.settings: 'Cài đặt',
  HueIcons.settingsSuggest: 'Gợi ý cài đặt',
  HueIcons.shuffle: 'Ngẫu nhiên',
  HueIcons.smartDisplay: 'YouTube',
  HueIcons.smartphone: 'Thiết bị di động',
  HueIcons.speed: 'Tốc độ',
  HueIcons.stop: 'Dừng',
  HueIcons.storage: 'Lưu trữ',
  HueIcons.task: 'Tác vụ',
  HueIcons.uploadFile: 'Tải lên',
  HueIcons.verified: 'Đã xác minh',
  HueIcons.visibility: 'Hiện',
  HueIcons.visibilityOff: 'Ẩn',
  HueIcons.vpnKey: 'Khóa đăng nhập',
  HueIcons.warning: 'Cảnh báo',
  HueIcons.waves: 'Sóng âm',
  HueIcons.workspacePremium: 'Cao cấp',
};

final Map<IconData, String> hueIconLabelsEn = {
  HueIcons.accountCircle: 'Account',
  HueIcons.addCircle: 'Add',
  HueIcons.adminPanel: 'Admin',
  HueIcons.alternateEmail: 'Email',
  HueIcons.arrowBack: 'Back',
  HueIcons.arrowDownward: 'Down',
  HueIcons.arrowForward: 'Next',
  HueIcons.arrowForwardIos: 'Next',
  HueIcons.arrowUpward: 'Up',
  HueIcons.audioFile: 'Audio file',
  HueIcons.autoAwesome: 'Create',
  HueIcons.autoFixHigh: 'Auto enhance',
  HueIcons.block: 'Block',
  HueIcons.brightness: 'Brightness',
  HueIcons.bugReport: 'Report bug',
  HueIcons.build: 'Maintenance',
  HueIcons.checkCircle: 'Confirmed',
  HueIcons.check: 'Confirm',
  HueIcons.chevronLeft: 'Previous',
  HueIcons.chevronRight: 'Expand',
  HueIcons.cleaningServices: 'Clean up',
  HueIcons.close: 'Close',
  HueIcons.cloud: 'Online API',
  HueIcons.cloudOff: 'Offline',
  HueIcons.compareArrows: 'Compare',
  HueIcons.computer: 'Device',
  HueIcons.confirmationNumber: 'Ticket',
  HueIcons.contentCut: 'Cut',
  HueIcons.copy: 'Copy',
  HueIcons.darkMode: 'Dark mode',
  HueIcons.delete: 'Delete',
  HueIcons.deleteSweep: 'Clear all',
  HueIcons.dns: 'Server',
  HueIcons.download: 'Download',
  HueIcons.draw: 'Draw',
  HueIcons.engineering: 'Contributor',
  HueIcons.edit: 'Edit',
  HueIcons.error: 'Error',
  HueIcons.expandMore: 'Expand',
  HueIcons.favorite: 'Favorite',
  HueIcons.favoriteBorder: 'Add favorite',
  HueIcons.flag: 'Flag',
  HueIcons.folderOpen: 'Open folder',
  HueIcons.formatQuote: 'Quote',
  HueIcons.forward10: 'Forward 10s',
  HueIcons.graphicEq: 'Frequency spectrum',
  HueIcons.gridView: 'Grid',
  HueIcons.healing: 'Restore',
  HueIcons.headphones: 'Headphones',
  HueIcons.help: 'Help',
  HueIcons.history: 'History',
  HueIcons.historyToggleOff: 'History',
  HueIcons.home: 'Home',
  HueIcons.info: 'Info',
  HueIcons.keyOff: 'Key disabled',
  HueIcons.language: 'Language',
  HueIcons.lightMode: 'Light mode',
  HueIcons.libraryMusic: 'Music library',
  HueIcons.lightbulb: 'Tip',
  HueIcons.link: 'Link',
  HueIcons.lock: 'Lock',
  HueIcons.lockReset: 'Reset password',
  HueIcons.login: 'Sign in',
  HueIcons.logout: 'Sign out',
  HueIcons.manageAccounts: 'Manage accounts',
  HueIcons.memory: 'Hardware',
  HueIcons.menu: 'Menu',
  HueIcons.menuBook: 'Guide',
  HueIcons.menuOpen: 'Open menu',
  HueIcons.mic: 'Microphone',
  HueIcons.micOff: 'Mute mic',
  HueIcons.musicNote: 'Music note',
  HueIcons.musicOff: 'Audio off',
  HueIcons.openInNew: 'Open link',
  HueIcons.pauseCircle: 'Pause',
  HueIcons.peopleAlt: 'Users',
  HueIcons.person: 'User',
  HueIcons.personAdd: 'Add user',
  HueIcons.personRemove: 'Remove user',
  HueIcons.phonelinkErase: 'Remove device',
  HueIcons.piano: 'Piano',
  HueIcons.playArrow: 'Play',
  HueIcons.playCircle: 'Play',
  HueIcons.queryStats: 'Analysis',
  HueIcons.recordDot: 'Recording',
  HueIcons.recordVoiceOver: 'Record vocal',
  HueIcons.refresh: 'Refresh',
  HueIcons.repeat: 'Loop',
  HueIcons.replay: 'Replay',
  HueIcons.replay10: 'Back 10s',
  HueIcons.schedule: 'Schedule',
  HueIcons.school: 'Learn',
  HueIcons.search: 'Search',
  HueIcons.security: 'Security',
  HueIcons.settings: 'Settings',
  HueIcons.settingsSuggest: 'Suggested settings',
  HueIcons.shuffle: 'Shuffle',
  HueIcons.smartDisplay: 'YouTube',
  HueIcons.smartphone: 'Mobile device',
  HueIcons.speed: 'Speed',
  HueIcons.stop: 'Stop',
  HueIcons.storage: 'Storage',
  HueIcons.task: 'Task',
  HueIcons.uploadFile: 'Upload',
  HueIcons.verified: 'Verified',
  HueIcons.visibility: 'Show',
  HueIcons.visibilityOff: 'Hide',
  HueIcons.vpnKey: 'Access key',
  HueIcons.warning: 'Warning',
  HueIcons.waves: 'Waveform',
  HueIcons.workspacePremium: 'Premium',
};

class HueIcon extends StatelessWidget {
  final IconData icon;
  final double? size;
  final Color? color;
  final String? semanticLabel;
  final bool decorative;

  const HueIcon(
    this.icon, {
    super.key,
    this.size,
    this.color,
    this.semanticLabel,
    this.decorative = false,
  });

  String? _resolvedLabel(BuildContext context) {
    if (decorative) return null;
    if (semanticLabel != null) return semanticLabel;
    bool isVi = true;
    try {
      isVi = Provider.of<LocaleProvider>(context).isVietnamese;
    } on ProviderNotFoundException {
      isVi = true;
    }
    return isVi ? hueIconLabels[icon] : (hueIconLabelsEn[icon] ?? hueIconLabels[icon]);
  }

  @override
  Widget build(BuildContext context) {
    return Icon(
      icon,
      size: size,
      color: color,
      semanticLabel: _resolvedLabel(context),
    );
  }
}
