class AppStrings {
  final String languageCode;

  const AppStrings(this.languageCode);

  bool get isVi => languageCode == 'vi';
  String get visitTitle => isVi ? 'Lượt truy cập' : 'Visits';
  String get visitToday => isVi ? 'Hôm nay' : 'Today';
  String get visitWeek => isVi ? '7 ngày qua' : 'Last 7 days';
  String get visitTotal => isVi ? 'Tổng cộng' : 'All time';
  String get visitNote => isVi ? 'Giờ Việt Nam · Mỗi thiết bị tính tối đa 1 lượt trong 30 phút' : 'Vietnam time · Up to one visit per device every 30 minutes';
  String get riverGreeting => isVi ? 'Âm sắc cố đô' : 'Sounds of Hue';
  String get holidayTitle => isVi ? 'Giao diện ngày lễ' : 'Holiday theme';
  String get holidayDefault => isVi ? 'Mặc định' : 'Default';
  String get holidayNewYear => isVi ? 'Tết Dương lịch' : 'New Year';
  String get holidayLunar => isVi ? 'Tết Âm lịch' : 'Lunar New Year';
  String get holidayGreeting => isVi ? 'Chúc mừng năm mới' : 'Happy New Year';
  String get lunarGreeting => isVi ? 'Xuân an khang' : 'Happy Lunar New Year';
  String get colabManage => isVi ? 'Quản lý hàng đợi Colab' : 'Manage Colab queue';
  String get colabEntry => isVi ? 'Tạo mới hoặc Cover theo đợt · Colab' : 'Batch generation or cover · Colab';
  String get colabUnavailable => isVi ? 'Máy chủ chưa hỗ trợ Colab.' : 'Colab is unavailable on this server.';
  String get colabCheck => isVi ? 'Kiểm tra mô tả và số giây.' : 'Check the prompt and duration.';
  String get colabRefresh => isVi ? 'Cập nhật' : 'Refresh';
  String get colabAccept => isVi ? 'Nhận bài Colab' : 'Accept Colab jobs';
  String get colabInstructions => isVi ? 'Chọn tối đa 5 bài. Tải ZIP vào notebook, giải nén kết quả và nhập các WAV giữ nguyên tên. Chỉ chuyển sang Mac khi đã dừng lượt Colab.' : 'Select up to 5 jobs. Upload the ZIP in the notebook, unpack results and import WAVs with original names. Stop Colab before switching to Mac.';
  String get colabExport => isVi ? 'Xuất ZIP' : 'Export ZIP';
  String get colabImport => isVi ? 'Nhập WAV' : 'Import WAV';
  String get colabMetrics => isVi ? 'Đọc metrics.json' : 'Read metrics.json';
  String get colabRate => isVi ? 'Mức dùng trên Colab (CU/giờ)' : 'Colab rate (CU/hour)';
  String colabSummary(int count, String average, String cost) => isVi
      ? '$count bài · trung bình $average giây/bài · ~$cost CU chỉ tính suy luận'
      : '$count jobs · average $average s/job · ~$cost CU for inference only';
  String get colabReview => isVi ? 'Kết quả tự cập nhật. Bạn có thể rời màn hình và quay lại sau.' : 'Results update automatically. You can leave and return later.';
  String get colabPrompt => isVi ? 'Mô tả nhạc' : 'Music prompt';
  String get colabLyrics => isVi ? 'Lời Việt · bỏ trống nếu không lời' : 'Vietnamese lyrics · blank for instrumental';
  String get colabWav => isVi ? 'Cover từ WAV · 44,1 kHz stereo PCM16' : 'Cover WAV · 44.1 kHz stereo PCM16';
  String get colabRemove => isVi ? 'Bỏ WAV · tạo mới' : 'Remove WAV · generate new';
  String get colabConsent => isVi ? 'Tôi có quyền và đồng ý để quản trị viên gửi mô tả, lời và WAV đã chọn lên Google Colab. Thời lượng phải khớp tệp. Hủy sau khi xuất chỉ chặn nhận kết quả.' : 'I have permission and agree to the operator sending my prompt, lyrics and selected WAV to Google Colab. Match the file duration. Cancelling after export only blocks result import.';
  String get colabQueue => isVi ? 'Gửi vào hàng đợi' : 'Queue job';
  String get colabPaused => isVi ? 'Colab đang tạm ngừng nhận bài.' : 'Colab submissions are paused.';
  String get colabExported => isVi ? 'Đã xuất · chờ WAV' : 'Exported · awaiting WAV';
  String get colabWaiting => isVi ? 'Chờ duyệt' : 'Pending review';
  String get colabSchedule => isVi ? 'Tự động chốt hàng theo giờ Việt Nam' : 'Schedule batches in Vietnam time';
  String get colabStart => isVi ? 'Cấp mã phiên GPU' : 'Issue GPU session key';
  String get colabStop => isVi ? 'Thu hồi phiên' : 'Revoke session';
  String get colabKey => isVi ? 'Chỉ nhập mã này vào notebook của dự án. Phiên tối đa 30 phút, 3 gói. Notebook tự ngắt khi hết bài.' : 'Enter this key only in the project notebook. Up to 30 minutes and 3 packets. The notebook disconnects once the queue drains.';
  String get colabMacOnly => isVi ? 'Chỉ xử lý trên máy chủ Mac' : 'Process on Mac only';
  String colabNext(String check, String deadline) => isVi
      ? 'Do tài nguyên AI có hạn, máy chủ đang chuẩn bị xử lý. Yêu cầu đã được lưu. Vui lòng đợi. Kiểm tra tiếp lúc $check, vào hàng xử lý chậm nhất lúc $deadline (giờ Việt Nam).'
      : 'AI resources are limited. Your request is saved. Next check at $check, scheduled by $deadline (Vietnam time).';
  String colabState(String state) => switch (state) {
        'colab_sent' => colabExported,
        'colab_ready' => isVi ? 'Đang chờ máy xử lý' : 'Waiting for a worker',
        'colab_gpu' => isVi ? 'Đang xử lý nhóm trên GPU' : 'Processing batch on GPU',
        'colab_mac' => isVi ? 'Đang đợi máy dự phòng Mac sẵn sàng' : 'Waiting for the backup Mac',
        'queued' => isVi ? 'Đã xếp hàng trên Mac' : 'Queued on Mac',
        'running' => isVi ? 'Đang tạo nhạc trên Mac' : 'Generating on Mac',
        'done' => isVi ? 'Đã hoàn tất' : 'Completed',
        'cancelled' => isVi ? 'Đã hủy' : 'Cancelled',
        'error' => isVi ? 'Lỗi xử lý' : 'Processing error',
        'loading' => isVi ? 'Đang chuẩn bị GPU' : 'Preparing GPU',
        'ready' => isVi ? 'Sẵn sàng' : 'Ready',
        'busy' => isVi ? 'Đang xử lý' : 'Busy',
        'closed' => isVi ? 'Đã đóng phiên' : 'Session closed',
        'expired' => isVi ? 'Hết hạn' : 'Expired',
        'offline' => isVi ? 'Mất tín hiệu' : 'Signal lost',
        _ => colabWaiting,
      };
  String colabStats(Map session, int packets) {
    final state = colabState(session['state'] as String);
    final title = isVi ? '$state · $packets gói' : '$state · $packets packets';
    if (session['seconds'] == null) return title;
    final stats = "${session['seconds']} s · ${session['rate']} CU/h · ≈ ${session['estimated_cu']} CU";
    return isVi
        ? "$title · ${session['completed']} bài xong\nTín hiệu ${session['last_signal']} · Hết hạn ${session['expires']}\n$stats"
        : "$title · ${session['completed']} completed\nSignal ${session['last_signal']} · Expires ${session['expires']}\n$stats";
  }
  String get colabCancel => isVi ? 'Hủy' : 'Cancel';
  String get takeInterrupted => isVi ? 'Ghi âm bị gián đoạn. Hãy kiểm tra lại đoạn vừa thu.' : 'Recording interrupted. Check the last take.';
  String get removeSavedPhrases => isVi ? 'Xóa các câu mẫu đã tải? Bản thu và tiến độ của bạn vẫn được giữ.' : 'Remove downloaded phrases? Your takes and progress will be kept.';
  String get pitchBasics => isVi ? 'Cơ bản • Bám giai điệu' : 'Basics • Follow the melody';
  String get ornamentSkill => isVi ? 'Nâng cao • Luyến láy' : 'Advanced • Ornaments';
  String get sampleRecording => isVi ? 'Bản thu mẫu' : 'Reference recording';
  String get phraseRecording => isVi ? 'Trích đoạn luyện hát' : 'Practice excerpt';
  String get startFirstPhrase => isVi ? 'Nghe câu đầu' : 'Play first phrase';
  String get savedLessonUpdate => isVi ? 'Câu mẫu đã đổi • Tải bản mới' : 'Guide changed • Update';
  String get unverifiedSource => isVi ? 'Chưa có thông tin xác minh' : 'Not documented';
  String get learningTip => isVi ? 'Chọn bài, nghe mẫu rồi thu thử. Dùng tai nghe để tránh lẫn tiếng mẫu.' : 'Choose a song, listen, then record. Use headphones to keep the guide out of your take.';
  String get referenceVocal => isVi ? 'Cao độ từ giọng đã tách' : 'Pitch from isolated vocals';
  String get referenceMix => isVi ? 'Cao độ từ bản phối' : 'Pitch from the mix';
  String get simulatedGuide => isVi ? 'Mẫu mô phỏng • Chỉ để luyện tập' : 'Simulated melody • Practice only';
  String savedPhraseCount(int saved, int total) => isVi ? 'Đã lưu $saved/$total câu' : '$saved/$total phrases saved';
  String get removeLessonDownload => isVi ? 'Xóa bài đã tải' : 'Remove download';
  String get micTooLoud => isVi ? 'Quá lớn • Lùi xa mic' : 'Too loud • Step back';
  String get micTooQuiet => isVi ? 'Quá nhỏ • Gần mic hơn' : 'Too quiet • Move closer';
  String get onDeviceGrade => isVi ? 'Điểm trên thiết bị' : 'On-device score';
  String get requestOnlineGrade => isVi ? 'Gửi bản thu để chấm lại online' : 'Send take for online grading';
  String get singWholePhrase => isVi ? 'Hát rõ và đủ câu để nhận xét chính xác hơn.' : 'Sing the whole phrase clearly for a better assessment.';
  String get practiceFirstNote => isVi ? 'Nghe lại nốt đầu rồi ngân theo ở tốc độ chậm.' : 'Listen to the first note and sustain it at a slower tempo.';
  String get tapBeat => isVi ? 'Gõ nhịp theo mẫu trước khi hát lại.' : 'Tap the beat with the sample before singing again.';
  String get pendingScores => isVi ? 'Đang chờ đồng bộ điểm' : 'Scores pending sync';
  String get includesLocalScores => isVi ? 'Có điểm trên thiết bị' : 'Includes on-device scores';

  String get shortArchive => isVi ? 'Di sản' : 'Archive';
  String get shortPractice => isVi ? 'Học hát' : 'Sing';
  String get shortCreate => isVi ? 'Sáng tạo' : 'Create';
  String get shortMore => isVi ? 'Thêm' : 'More';
  String get viewVideo => isVi ? 'Xem video' : 'Watch video';
  String get viewDetails => isVi ? 'Xem tư liệu' : 'View details';
  String get resumeVideo => isVi ? 'Xem tiếp' : 'Resume';
  String get videoUnavailable => isVi ? 'Không thể phát tại đây. Hãy thử lại hoặc mở trên YouTube.' : 'Playback unavailable here. Retry or open on YouTube.';
  String get lyricsOnlyLabel => isVi ? 'Chỉ đọc lời' : 'Lyrics only';
  String get recordingReadFailed => isVi
      ? 'Không đọc được bản thu vừa rồi. Hãy thu lại và thử một lần nữa.'
      : 'Could not read the recording. Please record again.';
  String get signInForLessonDownload => isVi
      ? 'Đăng nhập để tải câu mẫu và luyện hát ngoại tuyến.'
      : 'Sign in to download reference phrases for offline practice.';
  String get practiceTextOnly => isVi
      ? 'Bài này chưa có câu mẫu để luyện và chấm điểm. Bạn có thể đọc lời bên dưới.'
      : 'Practice and scoring are unavailable until this song has reference phrases. You can read the lyrics below.';
  String get allLyrics => isVi ? 'Lời cả bài' : 'Full lyrics';
  String get noLyricsYet => isVi ? 'Chưa có lời cho đoạn này' : 'No lyrics for this section yet';
  String get instrumentalOnly => isVi ? 'Bản nhạc không lời' : 'Instrumental';
  String get practiceContinue => isVi ? 'Học tiếp' : 'Continue practicing';
  String get navHome => isVi ? 'Trang chủ' : 'Home';
  String get navHeritage => isVi ? 'Kho di sản' : 'Heritage Archive';
  String get navLearning => isVi ? 'Học hát Ca Huế' : 'Singing Practice';
  String get navAnalysis => isVi ? 'Phân tích F0' : 'Pitch Analysis';
  String get navTranscription => isVi ? 'Audio -> Bản nhạc' : 'Audio to Sheet';
  String get navCover => isVi ? 'Cover' : 'Cover Song';
  String get navInstruments => isVi ? 'Nhạc cụ' : 'Instruments';
  String get authTitle => isVi ? 'Tài khoản' : 'Account';
  String get appTitle => isVi ? 'Di sản âm nhạc Huế' : 'Hue Heritage Music';
  String get appSubtitle => isVi
      ? 'Lưu giữ, luyện hát và sáng tác Ca Huế, Nhã nhạc cung đình cùng nhạc cụ truyền thống.'
      : 'Preserve, practice, and compose Ca Hue, Royal Court Music, and traditional instruments.';

  String get featuresHeader => isVi ? 'Chức năng' : 'Features';
  String get settingsTitle => isVi ? 'Cài đặt' : 'Settings';
  String get projectInfoTitle => isVi ? 'Thông tin dự án' : 'Project Info';
  String get taskHistoryTitle => isVi ? 'Lịch sử tác vụ' : 'Task History';

  String get navCreation => isVi ? 'Sáng tạo cùng Ca Huế' : 'Hue Heritage Studio';
  String get navRestoration => isVi ? 'Phục dựng' : 'Restoration';
  String get navAbout => isVi ? 'Giới thiệu' : 'About';
  String get navInfo => isVi ? 'Thông tin' : 'Info';
  String get navMore => isVi ? 'Danh mục' : 'More';

  String get aboutTraditions => isVi ? 'Các loại hình âm nhạc truyền thống' : 'Traditional music forms';
  String get aboutArtisans => isVi ? 'Nghệ nhân' : 'Artisans';
  String get aboutOverview => isVi ? 'Loại hình âm nhạc, nhạc cụ và nghệ nhân' : 'Music forms, instruments and artisans';
  String get aboutRecordings => isVi ? 'Bản nhạc tiêu biểu' : 'Selected recordings';
  String get aboutBack => isVi ? 'Quay lại danh sách' : 'Back to list';
  String get aboutSourceError => isVi ? 'Không mở được nguồn tham khảo.' : 'Could not open this reference.';
  String get aboutPrevCard => isVi ? 'Thẻ trước' : 'Previous card';
  String get aboutNextCard => isVi ? 'Thẻ tiếp theo' : 'Next card';
  String get aboutClose => isVi ? 'Đóng' : 'Close';

  String get navGroupListen => isVi ? 'Học và nghe' : 'Learn and listen';
  String get navGroupCreate => isVi ? 'Sáng tạo' : 'Create';
  String get navGroupSystem => isVi ? 'Hệ thống' : 'System';
  String get navGroupAdmin => isVi ? 'Quản trị' : 'Admin';
  String get serverSectionTitle => isVi ? 'Máy chủ AI' : 'AI Server';
  String get serverChangeAction => isVi ? 'Đổi máy chủ' : 'Change server';
  String get recentActivityTitle => isVi ? 'Hoạt động gần đây' : 'Recent activity';
  String get recentActivityEmpty => isVi
      ? 'Chưa có hoạt động nào — chọn một tính năng bên dưới để bắt đầu.'
      : 'No activity yet — pick a feature below to get started.';
  String get quickAccessTitle => isVi ? 'Truy cập nhanh' : 'Quick access';
  String get homeResumeCta => isVi ? 'Tiếp tục luyện' : 'Resume practice';

  String get analysisHeaderSubtitle => isVi
      ? 'Nhận diện cao độ và nhạc cụ từ bản thu của bạn'
      : 'Pitch and instrument recognition from your recordings';
  String get transcriptionHeaderSubtitle => isVi
      ? 'Chuyển bản thu thành bản nhạc MIDI / MusicXML'
      : 'Turn recordings into MIDI / MusicXML sheet music';

  String get wizardStepTune => isVi ? 'Chọn điệu' : 'Pick tune';
  String get wizardStepLyrics => isVi ? 'Viết lời' : 'Write lyrics';
  String get wizardStepStyle => isVi ? 'Giọng & phong cách' : 'Voice & style';
  String get wizardNext => isVi ? 'Tiếp' : 'Next';
  String get wizardBack => isVi ? 'Quay lại' : 'Back';
  String get abPlayBoth => isVi ? 'Phát đồng thời' : 'Play both';
  String get abStopBoth => isVi ? 'Dừng phát' : 'Stop playback';
  String get restorationUploading => isVi ? 'Đang tải bản thu lên…' : 'Uploading recording…';

  String get featHeritageTitle => isVi ? 'Kho di sản số' : 'Heritage Archive';
  String get featHeritageDesc => isVi
      ? 'Lưu trữ, tra cứu và thưởng thức các bản ghi âm cổ truyền nguyên bản (Chỉ nghe nhạc)'
      : 'Browse, search, and listen to authentic historical heritage recordings';

  String get featLearningTitle => isVi ? 'Học hát Ca Huế' : 'Singing Practice';
  String get featLearningDesc => isVi
      ? 'Nghe từng câu, thu âm rồi so sánh cao độ và nhịp với mẫu'
      : 'Listen, record and compare pitch and timing with the guide';

  String get featAnalysisTitle => isVi ? 'Phân tích bản thu' : 'Pitch Analysis';
  String get featAnalysisDesc => isVi
      ? 'Phân tích đường cao độ F0 của một bản thu bất kỳ'
      : 'Analyze F0 fundamental frequency curve of any recording';
  String get analysisNoServer => isVi
      ? 'Chưa cấu hình máy chủ. Vào Cài đặt để nhập địa chỉ.'
      : 'Server not configured. Go to Settings to enter the address.';
  String get analysisPickHint => isVi
      ? 'Chọn bản thu để phân tích cao độ F0 và nhận diện nhạc cụ.'
      : 'Pick a recording to analyze its F0 pitch and detect instruments.';
  String get analysisPickBtn => isVi ? 'Chọn tệp âm thanh' : 'Choose audio file';
  String analysisFileLabel(String name) => isVi ? 'Tệp: $name' : 'File: $name';
  String get analysisF0Title => isVi ? 'Đường cao độ F0' : 'F0 Pitch Curve';
  String analysisTruncatedNote(String cut, String? full) => isVi
      ? 'Bản thu dài hơn $cut${full == null ? '' : ' (dài $full)'} — chỉ phân tích đoạn đầu, phần sau không có trong biểu đồ.'
      : 'Recording is longer than $cut${full == null ? '' : ' (full $full)'} — only the first part was analyzed.';
  String analysisMeanF0(String hz) => isVi ? 'F0 trung bình: $hz Hz' : 'Mean F0: $hz Hz';
  String learnFrames(int n) => isVi ? '$n khung' : '$n frames';
  String get analysisInstrumentsTitle => isVi ? 'Nhạc cụ nhận diện được' : 'Detected Instruments';
  String get analysisNoInstruments => isVi ? 'Không nhận diện được nhạc cụ nào.' : 'No instruments detected.';
  String get analysisInstrumentsFail => isVi
      ? 'Không nhận diện được nhạc cụ (máy chủ gặp sự cố với bản thu này).'
      : 'Instrument detection failed (the server had trouble with this recording).';

  String get featTranscriptionTitle => isVi ? 'Audio -> Bản nhạc' : 'Audio to Sheet';
  String get featTranscriptionDesc => isVi
      ? 'Chuyển bản thu âm thành file MIDI và bản nhạc MusicXML'
      : 'Transcribe audio recordings into MIDI and MusicXML sheet music';

  String get featCreationTitle => isVi ? 'Sáng tạo cùng Ca Huế' : 'Hue Heritage Studio';
  String get featCreationDesc => isVi
      ? 'Hát nguyên bản di sản hoặc sáng tạo lời thơ mới trên lòng bản cố định'
      : 'Recreate original heritage pieces or sing new verses over classical melodies';


  String get featRestorationTitle => isVi ? 'Phục dựng (Beta)' : 'Restoration (Beta)';
  String get featRestorationDesc => isVi
      ? 'Đối chiếu bản ghi tìm tên bài & Khôi phục chất lượng âm thanh'
      : 'Cross-match recordings to find titles & restore audio quality';


  String get featHistoryTitle => isVi ? 'Lịch sử' : 'History';
  String get featHistoryDesc => isVi
      ? 'Xem lại các tác vụ đã thực hiện và trạng thái của chúng'
      : 'Review executed tasks, processing status, and results';


  String get searchHint => isVi
      ? 'Tìm theo tên, nghệ nhân, nhạc cụ, thời gian, địa điểm...'
      : 'Search by title, artisan, instrument, period, location...';
  String get searchBtn => isVi ? 'Tìm' : 'Search';
  String get noRecordings => isVi ? 'Chưa có bản ghi' : 'No recordings found';
  String get originalAudio => isVi ? 'Bản gốc' : 'Original';
  String get restoredAudio => isVi ? 'Bản phục chế' : 'Restored';
  String get restoreActionBtn => isVi ? 'Phục dựng' : 'Restore';
  String get closeBtn => isVi ? 'Đóng' : 'Close';
  String get obscureHidePassword => isVi ? 'Ẩn mật khẩu' : 'Hide password';
  String get obscureShowPassword => isVi ? 'Hiện mật khẩu' : 'Show password';
  String get clearSelectedFile => isVi ? 'Xóa tệp đã chọn' : 'Remove selected file';
  String get practiceNoLessons => isVi ? 'Chưa có bài học nào. Hãy nạp dữ liệu di sản trên máy chủ (bài có file âm thanh sẽ thành bài học).' : 'No lessons yet. Load heritage data on the server (any item with audio becomes a lesson).';
  String get practicePickLesson => isVi ? 'Chọn bài học' : 'Choose lesson';
  String get practiceVideo => isVi ? 'Nghe câu này trên YouTube' : 'Play phrase on YouTube';
  String get practiceOtherVideo => isVi ? 'Xem bản khác trên YouTube' : 'Watch another performance on YouTube';
  String get practiceDifferentRecording => isVi
      ? 'Bản YouTube khác bản dùng để chấm. Bạn có thể nghe tham khảo, thời gian và lời có thể khác.'
      : 'This video is a different performance. Its timing and lyrics may differ from the scored recording.';
  String get practiceWebUnavailable => isVi
      ? 'Câu này chưa có bản thu được phép phát trên web.'
      : 'No recording of this phrase is available for web playback.';
  String get practiceNoRecording => isVi
      ? 'Chưa có bản hát phù hợp để phát câu này.'
      : 'No matching recording is available for this phrase.';
  String get practiceNativeLogin => isVi
      ? 'Đăng nhập trên ứng dụng để nghe đúng bản thu từng câu.'
      : 'Sign in on the installed app to hear the original phrase.';
  String get practiceListenLoop => isVi ? 'Nghe mẫu (lặp)' : 'Listen (loop)';
  String get practiceStopSample => isVi ? 'Dừng mẫu' : 'Stop sample';
  String get practiceRecord => isVi ? 'Thu câu này' : 'Record this phrase';
  String get practiceStopRecord => isVi ? 'Dừng thu' : 'Stop recording';
  String get practiceGrade => isVi ? 'Chấm điểm' : 'Grade';
  String get practiceRecorded => isVi ? 'Đã thu xong — bấm "Chấm điểm".' : 'Recorded — tap "Grade".';
  String get practiceScaleTitle => isVi ? 'Luyện thang ngũ cung' : 'Pentatonic scale practice';
  String get practiceScaleHint => isVi ? 'Nghe mẫu thang âm rồi hát theo — chấm độ bám thang (chroma).' : 'Listen to the scale sample then sing along — scored by chroma adherence.';
  String get practiceScale => isVi ? 'Điệu thang' : 'Scale';
  String get practiceScaleNotes => isVi ? 'Nốt' : 'Notes';
  String get practiceScaleSample => isVi ? 'Mẫu thang' : 'Scale sample';
  String get practiceScaleRecord => isVi ? 'Thu tiếng hát' : 'Record singing';
  String get practiceScaleGrade => isVi ? 'Chấm thang' : 'Grade scale';
  String get practiceMicDenied => isVi ? 'Hãy cho phép dùng mic trong cài đặt ứng dụng hoặc trang web, rồi thử lại.' : 'Allow microphone access in your app or site settings, then try again.';
  String get practiceMicStartFail => isVi ? 'Không bắt đầu được ghi âm. Kiểm tra quyền microphone.' : 'Could not start recording. Check microphone permission.';
  String get practiceBusySection => isVi ? 'Đang thu câu hát — hãy dừng bản thu đó trước.' : 'A phrase recording is in progress — stop it first.';
  String get practiceBusyScale => isVi ? 'Đang thu luyện thang — hãy dừng bản thu đó trước.' : 'A scale recording is in progress — stop it first.';
  String get practiceReplayTake => isVi ? 'Nghe lại bản thu của bạn:' : 'Replay your take:';
  String get practiceMidiBtn => isVi ? 'MIDI bản luyện' : 'Practice MIDI';
  String get practiceSaved => isVi ? 'Đã lưu' : 'Saved';
  String get practiceProgressTitle => isVi ? 'Tiến độ gần đây' : 'Recent progress';
  String get practiceAvg5 => isVi ? 'TB 5 lượt' : 'Avg of 5';
  String get practiceLastScore => isVi ? 'Điểm lần gần nhất' : 'Latest score';
  String get practiceSentence => isVi ? 'Câu' : 'Phrase';
  String practiceHistoryPhrase(String title, int n) => isVi ? '$title — Câu $n' : '$title — Phrase $n';
  String practiceHistoryScale(String name) => isVi ? 'Luyện thang $name' : 'Scale practice $name';
  String lessonModeChip(String mode) => isVi ? 'Điệu $mode' : 'Mode $mode';
  String lessonSectionCount(int n) => isVi ? '$n câu' : '$n phrases';
  String practiceCountInLabel(String bpmInfo) => isVi ? 'Đếm nhập $bpmInfo' : 'Count-in $bpmInfo';
  String get practiceCountInFail => isVi ? 'Không phát được tiếng đếm nhập — bắt đầu thu luôn' : 'Metronome count-in failed — starting to record';
  String get practiceScoreTotal => isVi ? 'Tổng' : 'Total';
  String get practiceScorePitch => isVi ? 'Cao độ' : 'Pitch';
  String get practiceScoreRhythm => isVi ? 'Nhịp' : 'Rhythm';
  String get practiceScoreStability => isVi ? 'Đều giọng' : 'Stability';
  String practiceOrnamentValue(String pct, String rate) => isVi
      ? 'Rền/vọng: $pct% nốt (~$rate Hz)'
      : 'Vibrato: $pct% notes (~$rate Hz)';
  String practiceAvgError(String cents) => isVi ? 'Sai số TB: $cents cents' : 'Avg deviation: $cents cents';
  String practiceScaleResult(String score, String onScale) => isVi
      ? 'Độ bám thang: $score/100 (trong thang: $onScale%)'
      : 'Scale adherence: $score/100 (on scale: $onScale%)';
  String get practiceListenSample => isVi ? 'Nghe mẫu nghệ nhân' : 'Listen to master sample';
  String get practiceSampleUnavailable => isVi ? 'Chưa tải được mẫu nghệ nhân — chạm để thử lại' : 'Could not load the master sample — tap to retry';
  String get practiceRefSample => isVi ? 'So với giọng mẫu' : 'vs master sample';
  String get practiceRefOriginal => isVi ? 'So với bản gốc' : 'vs original';
  String get practiceRefPoorWarning => isVi
      ? 'Bản mẫu không rõ — đang chấm với bản gốc nhiễu (cao độ + đều giọng)'
      : 'Master sample unclear — grading against the noisy original (pitch + stability only)';
  String practiceMatchedNotes(int matched, int missing) => isVi
      ? (missing > 0 ? 'Khớp $matched nốt · thiếu $missing nốt' : 'Khớp $matched nốt')
      : (missing > 0 ? 'Matched $matched notes · $missing missing' : 'Matched $matched notes');
  String get verdictOk => isVi ? 'Chuẩn' : 'In tune';
  String get verdictMinor => isVi ? 'Lệch nhẹ' : 'Slightly off';
  String get verdictOff => isVi ? 'Lệch cao độ' : 'Off pitch';
  String get verdictOctave => isVi ? 'Sai quãng tám' : 'Octave off';
  String get verdictUnclear => isVi ? 'Không rõ' : 'Unclear';
  String practiceHintPitchHigh(int cents) => isVi ? 'Cao hơn $cents cents — hát trầm xuống' : 'Too high by $cents cents — sing lower';
  String practiceHintPitchLow(int cents) => isVi ? 'Thấp hơn $cents cents — hát cao lên' : 'Too low by $cents cents — sing higher';
  String practiceHintPitchSlightlyHigh(int cents) => isVi ? 'Hơi cao $cents cents' : 'Slightly high $cents cents';
  String practiceHintPitchSlightlyLow(int cents) => isVi ? 'Hơi thấp $cents cents' : 'Slightly low $cents cents';
  String practiceHintOnsetLate(int ms) => isVi ? 'Vào trễ $ms ms' : 'Late by $ms ms';
  String practiceHintOnsetEarly(int ms) => isVi ? 'Vào sớm $ms ms' : 'Early by $ms ms';
  String get practiceHintHoldLonger => isVi ? 'Giữ nốt dài hơn' : 'Hold the note longer';
  String get practiceHintVibratoGood => isVi ? 'Rền đẹp — giữ chất này' : 'Nice vibrato — keep this quality';
  String get practiceHintUnclearVoice => isVi ? 'Chưa rõ giọng — thu gần mic hơn' : 'Voice unclear — sing closer to the mic';
  String get practiceHintRefUnclearHere => isVi ? 'Bản mẫu không rõ nốt ở đoạn này' : 'Reference unclear here';
  String get practiceHintNoteNotInRef => isVi ? 'Nốt này không có trong bản mẫu' : 'This note is not in the reference';
  String get practiceHintOctaveDiff => isVi ? 'Hát lệch quãng tám — hãy hát cùng quãng với bản mẫu' : 'Octave off — sing in the same octave as the reference';
  String get practiceErrTooQuiet => isVi ? 'Bản thu quá nhỏ — hãy hát to và gần mic hơn' : 'Recording too quiet — sing louder and closer to the mic';
  String get practiceErrNoVoice => isVi ? 'Không nhận ra giọng hát trong bản thu' : 'No singing voice detected in the recording';
  String get practiceErrTooShort => isVi ? 'Bản thu quá ngắn để chấm điểm' : 'Recording too short to score';
  String get practiceErrRefInvalid => isVi ? 'Bản mẫu bài học chưa phân tích được — hãy nạp lại bài học' : 'Lesson reference could not be analyzed — reload the lesson';
  String practiceCountingIn(int n) => isVi ? 'Đếm nhập $n' : 'Count-in $n';
  String get practiceCountInRunning => isVi ? 'Đang đếm nhập…' : 'Counting in…';
  String practiceTruncatedFlag(double analyzed, double uploaded) => isVi
      ? 'Chỉ chấm ${analyzed.toStringAsFixed(0)}s đầu trên ${uploaded.toStringAsFixed(0)}s bản thu'
      : 'Only first ${analyzed.toStringAsFixed(0)}s of ${uploaded.toStringAsFixed(0)}s analyzed';
  String get practiceWordTapHint => isVi ? 'bấm từ để nghe mẫu đoạn đó' : 'tap a word to hear that part';
  String get practiceWordApprox => isVi ? '(thời lượng từ ước lượng theo câu lời)' : '(word timing estimated per lyric line)';
  String get practiceBestTake => isVi ? 'Take tốt nhất' : 'Best take';
  String get practiceLessonGone => isVi ? 'Bài học này không còn trong danh sách' : 'This lesson is no longer in the list';
  String practiceHintCountOk(int n) => isVi ? '$n nốt chuẩn' : '$n notes in tune';
  String practiceHintCountMinor(int n) => isVi ? '$n nốt lệch nhẹ' : '$n slightly off';
  String practiceHintCountOff(int n) => isVi ? '$n nốt lệch cao độ' : '$n notes off pitch';
  String practiceHintCountUnclear(int n) => isVi ? '$n nốt chưa khớp được' : '$n unmatched notes';
  String practiceHintCountMissing(int n) => isVi ? 'thiếu $n nốt so với mẫu' : '$n notes missing vs reference';
  String get practiceHintSummaryRefPoor => isVi
      ? 'Bản mẫu không rõ từng nốt — chấm cao độ và đều giọng'
      : 'Master sample unclear — graded on pitch and steadiness';
  String get practiceWordScoreTitle => isVi ? 'Chấm theo từ' : 'Word-by-word score';
  String get practiceWordMissing => isVi ? 'Thiếu' : 'Missing';
  String practiceStreakDays(int n) => isVi ? 'Chuỗi $n ngày liên tiếp' : '$n-day streak';
  String practicePracticeCount(int n) => isVi ? '$n lần luyện' : '$n practices';
  String get practiceWeekLabel => isVi ? '7 ngày gần nhất' : 'Last 7 days';
  String get practiceNoPracticeYet => isVi ? 'Chưa luyện ngày nào' : 'No practice yet';
  String get practiceCompareTakes => isVi ? 'Điểm từng take' : 'Score per take';
  String get practiceAnalyzingPreview => isVi ? 'Đang phân tích giọng...' : 'Analyzing voice...';
  String get practiceAutoGrade => isVi ? 'Tự chấm sau thu' : 'Auto-grade';
  String get practiceGuideTitle => isVi
      ? 'Hướng dẫn khi thu — hát theo đường tham chiếu và lời bôi đậm'
      : 'Recording guide — follow the reference line and bolded lyric';
  String practiceTakeChip(int n) => isVi ? 'Take $n' : 'Take $n';
  String get practiceRegrade => isVi ? 'Chấm lại' : 'Re-grade';
  String get practiceSlowSpeed => isVi ? 'Tốc độ nghe' : 'Playback speed';
  String get practiceTakePreview => isVi ? 'Xem trước giọng (trên máy) — so với đường mục tiêu' : 'Local pitch preview — vs target contour';
  String get practiceSilenceStopHint => isVi ? 'Tự dừng khi bạn ngắt giọng ~3.8s' : 'Auto-stops ~3.8s after you pause';
  String get practiceServerProgress => isVi ? 'Tiến độ trên máy chủ' : 'Server-side progress';
  String get practiceLocalProgress => isVi ? 'Tiến độ trên máy này' : 'On-device progress';
  String get practiceTranspose => isVi ? 'Tone nền' : 'Backing tone';
  String practiceTransposeValue(String v) => v == '0' ? (isVi ? 'Giọng chuẩn' : 'Standard') : (isVi ? 'Lệch $v nửa cung' : '$v semitones');
  String get practiceScalePerfTitle => isVi ? 'Từng nốt' : 'Note by note';
  String get adminTabLearning => isVi ? 'Mẫu học hát' : 'Learning samples';
  String get adminLearningHint => isVi
      ? 'Upload giọng mẫu nghệ nhân cho từng câu — người học sẽ nghe và so khớp với giọng mẫu này.'
      : 'Upload master-artisan sample takes per phrase — learners hear and match against them.';
  String get adminLearningPickLesson => isVi ? 'Chọn bài học' : 'Pick lesson';
  String get adminLearningNoSample => isVi ? 'Chưa có mẫu' : 'No sample';
  String get adminLearningHasSample => isVi ? 'Đã có mẫu' : 'Sample ready';
  String get adminLearningUpload => isVi ? 'Upload mẫu' : 'Upload sample';
  String get adminLearningReplace => isVi ? 'Thay mẫu khác' : 'Replace sample';
  String get adminLearningDelete => isVi ? 'Xóa mẫu' : 'Delete sample';
  String get adminLearningUploaded => isVi ? 'Đã lưu mẫu cho câu' : 'Sample saved for phrase';
  String get adminLearningDeleted => isVi ? 'Đã xóa mẫu câu' : 'Phrase sample deleted';
  String get adminLearningPickWav => isVi ? 'Chọn file .wav (≤15MB)' : 'Pick a .wav file (≤15MB)';
  String adminLearningPhrase(int n) => isVi ? 'Câu $n' : 'Phrase $n';
  String adminLearningStatLine(int sessions, int users, int recent) => isVi
      ? '$sessions lượt luyện · $users người tập · $recent lượt 7 ngày qua'
      : '$sessions sessions · $users learners · $recent in last 7 days';
  String get adminLearningRebuildBtn => isVi ? 'Tự căn lại (Demucs)' : 'Auto-align (Demucs)';
  String get adminLearningRebuilding => isVi ? 'Đang tách giọng & căn đoạn...' : 'Isolating vocals & aligning...';
  String get adminLearningRebuildDone => isVi ? 'Đã căn lại các đoạn từ bản thu và lời mới.' : 'Re-aligned phrases from audio and latest lyrics.';
  String get adminLearningModeManual => isVi ? 'Đã chỉnh thủ công' : 'Manual timing';
  String get adminLearningModeDemucs => isVi ? 'Tách giọng Demucs' : 'Demucs vocal align';
  String get adminLearningModeDsp => isVi ? 'Tự động DSP' : 'DSP auto-align';
  String get adminLearningPreviewAudio => isVi ? 'Nghe đoạn cắt' : 'Listen cut';
  String get adminLearningStopPreview => isVi ? 'Đóng nghe' : 'Close audio';
  String get adminLearningEditSection => isVi ? 'Chỉnh mốc & lời' : 'Edit timing & lyrics';
  String adminLearningEditSectionTitle(int n) => isVi ? 'Chỉnh Câu $n' : 'Edit Phrase $n';
  String get adminLearningStartSec => isVi ? 'Bắt đầu (giây)' : 'Start (sec)';
  String get adminLearningEndSec => isVi ? 'Kết thúc (giây)' : 'End (sec)';
  String get adminLearningLyricsLabel => isVi ? 'Lời câu hát' : 'Phrase lyrics';
  String get adminLearningAddSection => isVi ? 'Thêm đoạn' : 'Add phrase';
  String get adminLearningDeleteSection => isVi ? 'Xóa đoạn' : 'Delete phrase';
  String get adminLearningSaveSection => isVi ? 'Lưu & cắt lại' : 'Save & re-slice';
  String get adminLearningSectionsSaved => isVi ? 'Đã lưu mốc thời gian và cắt lại đoạn audio.' : 'Saved section bounds and re-sliced audio.';
  String get adminLearningInvalidBounds => isVi ? 'Mốc bắt đầu phải nhỏ hơn kết thúc (tối thiểu 0.5 giây).' : 'Start must be less than end (min 0.5s).';
  String get adminLearningEmptyLyrics => isVi ? 'Chưa gán lời cho đoạn này' : 'No lyrics assigned to this phrase';
  String get listenTabTitle => isVi ? 'Thu & phân tích' : 'Record & analyze';
  String get practiceTabTitle => isVi ? 'Luyện tập theo bài' : 'Practice by lesson';
  String get learnRecordBtn => isVi ? 'Thu âm giọng hát' : 'Record your voice';
  String get learnStopBtn => isVi ? 'Dừng thu âm' : 'Stop recording';
  String get learnRecording => isVi ? 'Đang thu âm...' : 'Recording...';
  String get learnAnalyzeBtn => isVi ? 'Phân tích cao độ' : 'Analyze pitch';
  String get learnRetry => isVi ? 'Thử lại' : 'Retry';
  String get audioLoadFail => isVi ? 'Không tải được bản ghi âm. Kiểm tra kết nối với máy chủ AI.' : 'Could not load the recording. Check the AI server connection.';
  String get transcribeNoTake => isVi ? 'Chưa có bản thu. Hãy thu âm ở màn Học hát hoặc chọn tệp.' : 'No recording yet. Record in Learning or pick a file.';
  String get transcribeBpmRange => isVi ? 'BPM trong khoảng 1-300' : 'BPM must be 1-300';
  String get transcribePickFile => isVi ? 'Chưa chọn tệp âm thanh.' : 'No audio file chosen.';
  String get transcribeNoSha => isVi ? 'Thiếu mã băm để tải file' : 'Missing hash for download';
  String get transcribePickBtn => isVi ? 'Chọn tệp' : 'Pick file';
  String get transcribeUseLast => isVi ? 'Dùng bản thu vừa ghi' : 'Use last recording';
  String get transcribeSource => isVi ? 'Nguồn' : 'Source';
  String get transcribeEngine => isVi ? 'Bộ máy' : 'Engine';
  String get transcribeRunBtn => isVi ? 'Phân tích ký âm' : 'Transcribe';
  String get transcribeMidiBtn => isVi ? 'Tải MIDI' : 'Download MIDI';
  String get transcribeXmlBtn => isVi ? 'Tải MusicXML' : 'Download MusicXML';
  String get transcribePickHint => isVi
      ? 'Chọn tệp âm thanh (bản thu đã lưu ở máy chủ sẽ được liên kết khi ký âm).'
      : 'Pick an audio file (recordings already stored on the server will be linked during transcription).';
  String get transcribeRecordedSource => isVi ? 'bản thu vừa ghi' : 'last recording';
  String transcribeHistoryTitle(String source, int notes) => isVi
      ? 'Ký âm $source ($notes nốt)'
      : 'Transcription of $source ($notes notes)';
  String transcribeDownloadedFile(String name) => isVi ? 'Đã tải xuống $name' : 'Downloaded $name';
  String transcribeSavedTempFile(String name) => isVi ? 'Đã lưu $name vào thư mục tạm' : 'Saved $name to temp folder';
  String transcribeSavedTo(String path) => isVi ? 'Đã lưu $path' : 'Saved to $path';
  String transcribeShareDialog(String name) => isVi ? 'Đã mở hộp thoại lưu/chia sẻ cho $name' : 'Opened save/share dialog for $name';
  String transcribeNotesSummary(String label, int notes) => isVi ? '$label · $notes nốt' : '$label · $notes notes';
  String transcribeMoreNotes(int n) => isVi
      ? '... và $n nốt nữa (xem trong tệp MIDI/MusicXML)'
      : '... and $n more notes (see the MIDI/MusicXML file)';
  String saveFileDialog(String name) => isVi ? 'Lưu $name' : 'Save $name';

  String get creationBannerSubtitle => isVi
      ? 'Gìn giữ lòng bản cổ truyền — sáng tạo lời ca mới theo điệu thức Huế'
      : 'Preserving traditional melodies — composing new verses in Hue modes';
  String get creationTabOriginal => isVi ? 'Hát Nguyên Bản' : 'Sing Original';
  String get creationTabNewLyrics => isVi ? 'Sáng Tạo Lời Mới' : 'New Lyrics';
  String get creationPickTuneLabel => isVi ? 'Chọn Bài Bản Di Sản:' : 'Choose a Heritage Piece:';
  String get creationFolkArtist => isVi ? 'Nghệ nhân dân gian Huế' : 'Hue folk artisan';
  String get creationModeLabel => isVi ? 'Hơi / Điệu thức:' : 'Mode / Scale:';
  String get creationVerseLabel => isVi ? 'Thể thơ:' : 'Verse form:';
  String get creationInstrumentsLabel => isVi ? 'Dàn nhạc cụ:' : 'Instrumental ensemble:';
  String get creationLyricsTitle => isVi ? 'Lời Ca Di Sản Chuẩn Mực' : 'Canonical Heritage Lyrics';
  String get creationModeOrnamented => isVi ? 'Chế độ: Có luyến láy' : 'Mode: With ornaments';
  String get creationModePlain => isVi ? 'Chế độ: Lời thơ' : 'Mode: Plain verse';
  String get creationNoLyrics => isVi ? '[Không có lời ca]' : '[No lyrics]';
  String get creationListenMaster => isVi ? 'Nghe Bản Gốc Nghệ Nhân' : 'Listen to the Artisan Original';
  String get creationCollapseMaster => isVi ? 'Thu gọn nghe bản gốc' : 'Collapse original player';
  String creationOriginalTrack(String title) => isVi ? 'Bản gốc: $title' : 'Original: $title';
  String get creationAiRecreateTitle => isVi ? 'Tái hiện bài bản nguyên gốc' : 'Recreate Original Heritage Piece';
  String get creationVocalLabel => isVi ? 'Giọng hát' : 'Voice';
  String get creationTempoLabel => isVi ? 'Tốc độ' : 'Tempo';
  String get creationDurationLabel => isVi ? 'Thời lượng' : 'Duration';
  String get creationMoodLabel => isVi ? 'Cảm xúc' : 'Mood';
  String get creationLoraModelLabel => isVi ? 'Mô hình LoRA' : 'LoRA model';
  String get creationLoraBaseDefault => isVi ? 'Mô hình nền mặc định' : 'Default base model';
  String get creationDefault => isVi ? 'Mặc định' : 'Default';
  String get creationRunOriginalBtn => isVi ? 'Tái hiện nguyên bản' : 'Recreate Original Piece';
  String get creationRunNewLyricsBtn => isVi ? 'Phối giọng hát lời mới' : 'Generate With New Lyrics';
  String get creationLyricsRequired => isVi ? 'Vui lòng nhập lời thơ hoặc sáng tác mới.' : 'Please enter new or original verses.';
  String get creationFallbackTuneTitle => isVi ? 'Bài bản di sản' : 'Heritage piece';
  String creationLockedMelody(String title) => isVi ? 'KHÓA 100% GIAI ĐIỆU LÒNG BẢN: $title' : 'MELODY 100% LOCKED: $title';
  String get creationLockedMelodyDesc => isVi
      ? 'Hệ thống dùng toàn bộ xương sống giai điệu lòng bản di sản cổ truyền làm nhạc nền. AI sẽ giữ nguyên vẹn giai điệu và hát chính xác theo lời thơ mới do bạn sáng tạo.'
      : 'The system uses the full traditional heritage melody as the backing track. The AI keeps the melody intact and sings exactly your new lyrics.';
  String get creationRhymeGuideTitle => isVi ? 'Hướng Dẫn Thể Thơ & Vần Điệu:' : 'Verse Form & Rhyme Guide:';
  String creationRhymeGuideDefault(String? bpm) {
    final bpmText = bpm ?? (isVi ? 'khoan thai' : 'leisurely');
    return isVi
        ? 'Khuyên dùng thơ Lục bát hoặc thể 4 chữ, ngắt nhịp tương ứng với nhịp $bpmText.'
        : 'Prefer Luc Bat or four-word verse, phrasing to match the $bpmText tempo.';
  }
  String get creationSampleVerseTitle => isVi ? 'Gợi ý thơ mẫu 1 chạm:' : 'One-tap sample verses:';
  String get creationSampleLucBat => isVi ? 'Thơ Lục bát Sông Hương' : 'Perfume River Luc Bat';
  String get creationSampleFourWord => isVi ? 'Thơ 4 chữ rộn ràng' : 'Lively four-word verse';
  String get creationSampleTuTinh => isVi ? 'Tự tình cố đô' : 'Old Capital Musings';
  String get creationComposeTitle => isVi ? 'Soạn Thảo Lời Thơ Mới *' : 'Compose New Verses *';
  String creationWordCount(int n) => isVi ? '$n từ' : '$n words';
  String get creationLyricsHint => isVi
      ? 'Nhập lời ca hoặc bài thơ do bạn sáng tác vào đây...\n(Ví dụ: thơ lục bát, thơ 4 chữ hoặc khúc hát đối đáp)'
      : 'Type your own lyrics or poem here...\n(e.g. Luc Bat, four-word verse or an antiphonal song)';
  String get creationEmptyTunesTitle => isVi ? 'Chưa có bài bản di sản nào trong cơ sở dữ liệu' : 'No heritage pieces in the database yet';
  String get creationEmptyTunesDesc => isVi
      ? 'Chưa có bài bản nào được đồng bộ từ máy chủ. Quản trị viên có thể bổ sung trực tiếp trong Kho di sản.'
      : 'No heritage pieces synced from the server yet. Administrators can add works directly in the Heritage Archive.';
  String get creationReloadData => isVi ? 'Tải lại dữ liệu' : 'Reload data';
  String creationPollLost(int attempts) => isVi
      ? 'Mất kết nối máy chủ khi chờ kết quả (đã thử $attempts lần). Tác vụ vẫn chạy phía máy chủ.'
      : 'Lost server connection while waiting for the result (tried $attempts times). The task is still running on the server.';
  String get creationTaskLost => isVi
      ? 'Máy chủ đã khởi động lại hoặc tác vụ không còn tồn tại. Hãy thử tạo lại.'
      : 'The server restarted or the task no longer exists. Please create it again.';

  String get serverNotConfigured => isVi ? 'Chưa cấu hình máy chủ.' : 'Server not configured.';
  String get errorPrefix => isVi ? 'Lỗi' : 'Error';
  String get noData => isVi ? 'Chưa có dữ liệu' : 'No data';

  String get cancelBtn => isVi ? 'Hủy' : 'Cancel';
  String get processing => isVi ? 'Đang xử lý...' : 'Processing...';

  String get themeModeTitle => isVi ? 'Chế độ giao diện' : 'Appearance';
  String get themeSystem => isVi ? 'Theo hệ thống' : 'System Default';
  String get themeLight => isVi ? 'Giao diện Sáng' : 'Light Mode';
  String get themeDark => isVi ? 'Giao diện Tối' : 'Dark Mode';

  String get languageTitle => isVi ? 'Ngôn ngữ' : 'Language';
  String get langEnglish => 'English';
  String get langVietnamese => 'Tiếng Việt';

  String get settingsAppInfo => isVi ? 'Ứng dụng' : 'Application';
  String get settingsName => isVi ? 'Tên' : 'Name';
  String get settingsDescription => isVi ? 'Mô tả' : 'Summary';

  String get storageTitle => isVi ? 'Lưu trữ' : 'Storage';
  String get storageUsed => isVi ? 'Đã dùng' : 'Used';
  String get storageQuota => isVi ? 'Trần dung lượng' : 'Quota';
  String get storageUnlimited => isVi ? 'Không giới hạn' : 'Unlimited';

  String get offlineMessage => isVi
      ? 'Mất kết nối mạng. Một số chức năng cần internet.'
      : 'No network connection. Some online features may be unavailable.';

  String get playBtn => isVi ? 'Phát' : 'Play';
  String get audioPause => isVi ? 'Tạm dừng' : 'Pause';
  String get creationLoraStrength => isVi ? 'Độ mạnh LoRA' : 'LoRA strength';
  String get transcribeBpm => isVi ? 'Nhịp/phút (BPM)' : 'BPM';
  String get restoreDspDone => isVi ? 'DSP xong' : 'DSP done';
  String get restoreClicks => isVi ? 'cú nhấp' : 'clicks';
  String get restoreSampleRate => isVi ? 'Tần số mẫu' : 'Sample rate';
  String get restoreAlgorithm => isVi ? 'Thuật toán' : 'Algorithm';
  String get commonOk => isVi ? 'Đồng ý' : 'OK';
  String get authTogglePassword => isVi ? 'Hiện/ẩn mật khẩu' : 'Show/hide password';
  String get versionLabel => isVi ? 'Phiên bản' : 'Version';
  String get sidebarTagline => isVi ? 'Di sản Âm nhạc Huế' : 'Hue Heritage Music';
  String get sheetDisclaimer => isVi
      ? 'Bản nhạc dự đoán tự động – cần nghệ nhân kiểm duyệt.'
      : 'Auto-predicted sheet music – needs artisan review.';
  String get sheetEmpty => isVi ? 'Chưa có nốt nhạc để hiển thị' : 'No notes to display';
  String get waveformEmpty => isVi ? 'Chưa có dữ liệu sóng âm' : 'No waveform data';
  String get taskStatusLabel => isVi ? 'Trạng thái tác vụ:' : 'Task status:';
  String taskNotice(String reason) {
    if (reason.startsWith('dit_step:')) {
      final parts = reason.substring(9).split(':');
      if (parts.length == 2) {
        return isVi
            ? 'Đang tạo nhạc AI (DiT) — Bước ${parts[0]} (Tầng ${parts[1]})'
            : 'Synthesizing music (DiT) — Step ${parts[0]} (Layer ${parts[1]})';
      }
    }
    if (reason.startsWith('vae_tile:')) {
      final tileInfo = reason.substring(9).trim();
      if (tileInfo.isNotEmpty) {
        return isVi
            ? 'Đang giải mã âm thanh (VAE) — Khối $tileInfo'
            : 'Decoding waveform (VAE) — Tile $tileInfo';
      }
    }
    final mapped = switch (reason) {
      'loading_audio' => isVi ? 'Đang đọc âm thanh gốc...' : 'Reading reference audio...',
      'loading_models' => isVi ? 'Đang nạp mô hình lượng tử hóa trên máy...' : 'Loading quantized on-device models...',
      'text_encoding' => isVi ? 'Đang mã hóa lời và mô tả (Text Encoder)...' : 'Encoding lyrics and prompt (Text Encoder)...',
      'vae_encoding' => isVi ? 'Đang mã hóa âm thanh gốc (VAE Encode)...' : 'Encoding reference audio (VAE)...',
      'encoding_and_dit' => isVi ? 'Đang tổng hợp nhạc trên thiết bị (DiT)...' : 'Synthesizing music on-device (DiT)...',
      'vae_decoding' => isVi ? 'Đang giải mã âm thanh (VAE)...' : 'Decoding waveform (VAE)...',
      'saving_wav' => isVi ? 'Đang xuất tệp WAV chuẩn -1.0 dB...' : 'Writing -1.0 dB headroom WAV...',
      'cancelling' => isVi ? 'Đang dừng tác vụ an toàn...' : 'Stopping on-device task safely...',
      'insufficient_disk_space' => isVi
          ? 'Bộ nhớ trống trên máy không đủ để hoàn tất tác vụ.'
          : 'Not enough free storage on device to complete this task.',
      'local_busy' => isVi
          ? 'Đang có một tác vụ tạo nhạc trên máy chạy. Vui lòng chờ hoàn tất hoặc bấm Hủy trước.'
          : 'Another on-device synthesis task is already running. Wait for it to finish or cancel first.',
      'failed to decode source audio' => isVi
          ? 'Không giải mã được file nhạc Cover (hỗ trợ WAV, MP3, M4A, FLAC, OGG).'
          : 'Could not decode source Cover audio (supports WAV, MP3, M4A, FLAC, OGG).',
      'local_engine_unavailable' => localAiPlatformSupportNotice,
      'local_model_not_installed' => isVi
          ? 'Chưa tải gói mô hình Local. Hãy vào Cài đặt để tải từ Hugging Face.'
          : 'Local model bundle not installed. Download a bundle from Hugging Face in Settings.',
      'local_unsupported_web' => isVi
          ? 'Chế độ chạy trên máy không khả dụng trên trình duyệt Web.'
          : 'On-device synthesis is unavailable on Web.',
      'cancelled' => isVi ? 'Đã hủy tác vụ.' : 'Task cancelled.',
      _ => null,
    };
    if (mapped != null) return mapped;
    return isVi ? 'Thông báo: $reason' : 'Notice: $reason';
  }

  String taskProgressMeta(int percent, String elapsed, String eta) {
    if (eta.isNotEmpty) {
      return isVi
          ? '$percent% · Đã chạy $elapsed · Còn ~$eta'
          : '$percent% · Elapsed $elapsed · ETA ~$eta';
    }
    return isVi ? '$percent% · Đã chạy $elapsed' : '$percent% · Elapsed $elapsed';
  }
  String get taskBlockedNote => isVi
      ? 'Máy chủ AI đang tạm thời sẵn sàng chờ mô hình di sản. Vui lòng thử lại sau ít phút hoặc liên hệ quản trị viên.'
      : 'The AI server is waiting for the heritage music model to become ready. Please try again shortly or contact an administrator.';
  String get taskAiGenerated => isVi ? 'BẢN PHỐI TẠO MỚI' : 'GENERATED RENDITION';
  String get taskDownloadBtn => isVi ? 'Lưu âm thanh' : 'Save audio';
  String get taskDownloading => isVi ? 'Đang lưu...' : 'Saving...';
  String taskDownloadedFile(String name) => isVi ? 'Đã tải xuống $name' : 'Downloaded $name';
  String taskSavedTo(String path) => isVi ? 'Đã lưu bản nhạc tại $path' : 'Saved audio to $path';
  String taskShareDialog(String name) => isVi ? 'Đã mở hộp thoại lưu/chia sẻ cho $name' : 'Opened save/share dialog for $name';
  String get taskSaveFailed => isVi ? 'Không lưu được tệp âm thanh.' : 'Could not save audio file.';
  String get localAiSectionTitle => isVi ? 'Tạo nhạc trên máy (Beta)' : 'On-Device Music AI (Beta)';
  String get localAiBetaBadge => 'BETA';
  String get localAiBetaNotice => isVi
      ? 'Chạy trực tiếp mô hình GGUF trên thiết bị hoặc chuyển qua chế độ API bất cứ lúc nào. Tải gói mô hình trực tiếp từ Hugging Face thay vì đóng gói sẵn trong ứng dụng.'
      : 'Run quantized GGUF models directly on-device or switch to the API server anytime. Download bundles straight from Hugging Face instead of bundling them inside the app.';
  String get localAiCheckHardwareBtn => isVi ? 'Kiểm tra cấu hình máy' : 'Check hardware';
  String get localAiChecking => isVi ? 'Đang kiểm tra phần cứng...' : 'Probing hardware...';
  String get localAiChipLabel => isVi ? 'Vi xử lý' : 'Processor';
  String get localAiGpuLabel => 'GPU';
  String get localAiRamLabel => isVi ? 'RAM hệ thống' : 'System RAM';
  String get localAiDiskLabel => isVi ? 'Ổ đĩa trống' : 'Free disk';
  String get localAiAvailMemLabel => isVi ? 'RAM khả dụng' : 'Available memory';
  String get localAiEngineStatusLabel => isVi ? 'Bộ chạy C++ Local' : 'Native C++ engine';
  String get localAiEngineReady => isVi ? 'Đã sẵn sàng (GPU / CPU)' : 'Linked & ready (GPU / CPU)';
  String get localAiEngineMissing => isVi ? 'Chưa gắn trên nền tảng này' : 'Not linked on this platform yet';
  String get localAiVramUnknown => isVi ? 'Tự động nhận diện' : 'Auto-detected';
  String get localAiTierOptimal => isVi
      ? 'Đạt chuẩn tối ưu cho tạo nhạc trên máy'
      : 'Optimal ready for on-device synthesis';
  String get localAiTierMinimum => isVi
      ? 'Đạt mức tối thiểu (khuyên dùng gói gọn)'
      : 'Minimum ready (compact bundle advised)';
  String get localAiTierCpuSlow => isVi
      ? 'Tương thích chậm (chạy bằng CPU)'
      : 'Slow compatibility (CPU fallback)';
  String get localAiTierUnsupported => isVi
      ? 'Chưa đạt yêu cầu phần cứng tối thiểu'
      : 'Does not meet minimum hardware requirements';
  String localAiTierRecommendation(String quant, double downloadGb) => isVi
      ? 'Đề xuất tốt nhất cho máy này: $quant (~${downloadGb.toStringAsFixed(2)} GB từ Hugging Face)'
      : 'Recommended for this device: $quant (~${downloadGb.toStringAsFixed(2)} GB from Hugging Face)';
  String localAiReasonLabel(String code) => switch (code) {
        'low_ram' => isVi ? 'RAM dưới 8 GB' : 'Less than 8 GB RAM',
        'low_disk' => isVi ? 'Dung lượng trống dưới 4 GB' : 'Less than 4 GB free disk space',
        'mobile_low_ram' => isVi
            ? 'RAM dưới ngưỡng an toàn (iOS >= 4 GB, Android >= 6 GB)'
            : 'Device RAM below safe threshold (iOS >= 4 GB, Android >= 6 GB)',
        'mobile_low_disk' => isVi ? 'Bộ nhớ trống dưới mức tối thiểu (3.0 GB)' : 'Free storage below minimum (3.0 GB)',
        'mobile_32bit_cpu' => isVi ? 'Thiết bị dùng CPU 32-bit, không chạy được mô hình 64-bit Local' : '32-bit mobile CPU cannot run 64-bit GGUF inference',
        'android_old_os' => isVi ? 'Cần Android 10 (API 29) trở lên để chạy AI cục bộ' : 'Requires Android 10 (API 29) or newer for local AI',
        'ios_metal_ready' => isVi ? 'iPhone hỗ trợ GPU Metal + Stream từng tầng DiT (~0.9–1.1 GB RAM)' : 'iOS Metal GPU + per-layer DiT streaming ready (~0.9–1.1 GB RAM)',
        'ios_metal_unsupported' => isVi ? 'Cần iPhone 11 trở lên (chip A13 / Metal Apple6+)' : 'Requires iPhone 11 or newer (A13 / Metal Apple6+)',
        'ios_simulator_cpu' => isVi ? 'Máy ảo iOS chạy CPU + Accelerate (máy thật dùng GPU Metal)' : 'iOS Simulator runs CPU + Accelerate (physical device uses Metal GPU)',
        'android_vulkan_ready' => isVi ? 'Android 64-bit hỗ trợ GPU Vulkan 1.2+' : '64-bit Android with Vulkan 1.2+ GPU support',
        'vulkan_12_missing' => isVi ? 'Chưa có GPU Vulkan 1.2+ đạt chuẩn — đang dự phòng CPU (chậm hơn GPU)' : 'No Vulkan 1.2+ GPU detected — CPU fallback (slower than GPU)',
        'igpu_vulkan' => isVi ? 'GPU tích hợp Vulkan dùng chung RAM hệ thống (khuyên dùng RAM >= 12 GB)' : 'Integrated Vulkan GPU sharing system RAM (>= 12 GB advised)',
        'linux_desktop' => isVi ? 'Linux 64-bit (Vulkan / CPU đa luồng)' : '64-bit Linux (Vulkan / multi-thread CPU)',
        'windows_desktop' => isVi ? 'Windows 64-bit (Vulkan / CPU đa luồng)' : '64-bit Windows (Vulkan / multi-thread CPU)',
        'tight_disk_compact_quant' => isVi ? 'Ổ lưu trữ còn ít — ưu tiên gói siêu gọn Q3_K_M (1.74 GB)' : 'Tight storage — compact Q3_K_M bundle (1.74 GB) advised',
        'apple_silicon' => isVi ? 'Apple Silicon (hỗ trợ Metal)' : 'Apple Silicon (Metal ready)',
        'dedicated_gpu' => isVi ? 'Có GPU rời đạt mức VRAM khuyến nghị' : 'Dedicated GPU meets VRAM target',
        'cpu_fallback' => isVi ? 'Chưa thấy GPU rời đủ VRAM — dự kiến chạy CPU' : 'No dedicated GPU with target VRAM — CPU fallback',
        'non_desktop' => isVi ? 'Không hỗ trợ chạy Local trên nền tảng này' : 'On-device inference unavailable on this platform',
        _ => code,
      };
  String get localAiPlatformSupportNotice => isVi
      ? 'Hỗ trợ tạo nhạc Local trên macOS Apple Silicon (M1+), iOS (iPhone 11+), Windows/Linux 64-bit (RAM >= 8 GB) và Android 10+ 64-bit (RAM >= 6 GB). Thiết bị khác vui lòng dùng Chế độ API.'
      : 'Supports on-device Local AI on Apple Silicon Macs (M1+), iOS (iPhone 11+), 64-bit Windows/Linux (>= 8 GB RAM), and 64-bit Android 10+ (>= 6 GB RAM). Other devices please use API Mode.';
  String get localAiDeleteBundleTitle => isVi ? 'Xóa gói mô hình' : 'Delete model bundle';
  String localAiDeleteBundleConfirm(String name) => isVi
      ? 'Xóa "$name" khỏi bộ nhớ máy? Các thành phần dùng chung bởi gói khác sẽ được giữ lại.'
      : 'Remove "$name" from device storage? Shared components still used by another bundle will be kept.';
  String localAiErrorText(String raw) {
    if (raw == 'local_engine_unavailable') {
      return localAiPlatformSupportNotice;
    }
    if (raw == 'insufficient_disk_space') {
      return isVi
          ? 'Bộ nhớ trống trên máy không đủ để tải gói này (cần thêm tối thiểu 512 MB đệm an toàn).'
          : 'Not enough free storage to download this bundle (requires at least 512 MB safety headroom).';
    }
    if (raw.contains('manifest_invalid') || raw.contains('SocketException') || raw.contains('connection')) {
      return isVi
          ? 'Không kết nối được tới Hugging Face. Kiểm tra mạng rồi thử làm mới lại.'
          : 'Could not reach Hugging Face. Check your connection and try refreshing.';
    }
    return raw;
  }
  String get localAiModeTitle => isVi ? 'Chế độ vận hành' : 'Inference Mode';
  String get localAiModeRemote => isVi ? 'Qua API (Kết nối trực tuyến)' : 'Remote API (Online)';
  String get localAiModeLocal => isVi ? 'Chạy Local trên máy (Hugging Face)' : 'On-Device Local (Hugging Face)';
  String get localAiModeRemoteShort => isVi ? 'Chế độ API' : 'API Mode';
  String get localAiModeLocalShort => isVi ? 'Chạy trên máy' : 'Local AI';
  String get localAiHfSectionTitle => isVi
      ? 'Kho mô hình Hugging Face (GHM V1 Preview GGUF)'
      : 'Hugging Face Model Store (GHM V1 Preview GGUF)';
  String get localAiWifiNotice => isVi
      ? 'Khuyên dùng Wi-Fi khi tải gói 1.7–3.1 GB. Hỗ trợ tải tiếp nếu tạm dừng và kiểm tra SHA256 tự động.'
      : 'Wi-Fi recommended for 1.7–3.1 GB downloads. Supports HTTP Range resume and automatic SHA256 verification.';
  String get localAiHfRefreshBtn => isVi ? 'Làm mới từ Hugging Face' : 'Refresh from HF';
  String localAiDiskUsedLabel(double gb) => isVi
      ? 'Đã chiếm bộ nhớ trên máy: ${gb.toStringAsFixed(2)} GB'
      : 'Local model storage used: ${gb.toStringAsFixed(2)} GB';
  String localAiBundleTitle(String id, String quant) => switch (id) {
        'high_precision_q8_q5_embq6' => isVi ? 'Chuẩn cao nhất ($quant + TE Q5-embQ6)' : 'High Precision ($quant + TE Q5-embQ6)',
        'candidate_1_quality_first' => isVi ? 'Ứng viên #1: Ưu tiên chất giọng ($quant)' : 'Candidate #1: Quality First ($quant)',
        'candidate_2_compact_speed' => isVi ? 'Ứng viên #2: Gọn & nhanh ($quant)' : 'Candidate #2: Compact & Fast ($quant)',
        'ultra_compact_q3_q4_embq6' => isVi ? 'Siêu gọn nhẹ ($quant)' : 'Ultra-Compact ($quant)',
        _ => quant,
      };
  String localAiBundleDesc(String id) => switch (id) {
        'high_precision_q8_q5_embq6' => isVi ? 'Sát BF16 gốc nhất — hợp Mac, PC hoặc iPhone/Android RAM từ 8 GB.' : 'Closest to original BF16 — best for Mac, PC, or 8 GB+ devices.',
        'candidate_1_quality_first' => isVi ? 'HNR Ca Huế cao nhất trên iPhone 4 GB (~0.90 GB RAM stream).' : 'Best Ca Hue vocal quality for 4 GB mobile (~0.90 GB streamed RAM).',
        'candidate_2_compact_speed' => isVi ? 'Nhẹ hơn ~288 MiB, tốc độ CPU nhanh hơn ~20–23%.' : '~288 MiB smaller and ~20–23% faster CPU DiT throughput.',
        'ultra_compact_q3_q4_embq6' => isVi ? 'Dung lượng thấp nhất (1.74 GB), giọng ổn định, T2M trôi nhẹ.' : 'Smallest footprint (1.74 GB), stable vocal HNR with mild T2M drift.',
        _ => '',
      };
  String get localAiRecommendedBadge => isVi ? 'Khuyên dùng' : 'Recommended';
  String get localAiInstalledBadge => isVi ? 'Đã cài' : 'Installed';
  String get localAiActiveBadge => isVi ? 'Đang chọn' : 'Active';
  String get localAiPartialBadge => isVi ? 'Tải dở' : 'Partial';
  String get localAiDownloadBtn => isVi ? 'Tải về máy' : 'Download';
  String get localAiResumeBtn => isVi ? 'Tải tiếp' : 'Resume';
  String get localAiDeleteBtn => isVi ? 'Xóa gói' : 'Delete';
  String get localAiUseBtn => isVi ? 'Dùng gói này' : 'Select';
  String get localAiVerifyingSha => isVi ? 'Đang kiểm tra toàn vẹn SHA256...' : 'Verifying SHA256 checksum...';
  String localAiVerifyingShaProgress(int percent) => isVi
      ? 'Đang kiểm tra toàn vẹn SHA256... ($percent%)'
      : 'Verifying SHA256 checksum... ($percent%)';
  String localAiDownloadProgressText(String fileName, int idx, int total, double recvMb, double totalMb) => isVi
      ? 'Đang tải ($idx/$total) $fileName · ${recvMb.toStringAsFixed(0)} / ${totalMb.toStringAsFixed(0)} MB'
      : 'Downloading ($idx/$total) $fileName · ${recvMb.toStringAsFixed(0)} / ${totalMb.toStringAsFixed(0)} MB';
  String localAiDownloadSpeedMeta(double mbPerSec, String eta) {
    final spd = '${mbPerSec.toStringAsFixed(1)} MB/s';
    if (eta.isNotEmpty) {
      return isVi ? '$spd · Còn ~$eta' : '$spd · ETA ~$eta';
    }
    return spd;
  }
  String get localAiCellularTitle => isVi ? 'Đang dùng dữ liệu di động (4G/5G)' : 'Using Cellular Data (4G/5G)';
  String localAiCellularConfirm(double gb) => isVi
      ? 'Bạn đang dùng mạng di động. Gói mô hình này cần tải khoảng ${gb.toStringAsFixed(2)} GB. Nên dùng Wi-Fi để tránh tốn dung lượng.'
      : 'You are on cellular data. This model download needs about ${gb.toStringAsFixed(2)} GB. Wi-Fi is recommended.';
  String get localAiCellularContinueBtn => isVi ? 'Vẫn tải' : 'Download anyway';
  String localAiModelFamilyLabel(String name) => isVi ? 'Dòng mô hình: $name' : 'Model family: $name';
  String get localAiNeedModelAction => isVi
      ? 'Chưa có gói mô hình cho chế độ Local. Hãy tải mô hình từ Hugging Face trong Cài đặt.'
      : 'No model bundle installed for Local mode. Download one from Hugging Face in Settings.';
  String get localAiOpenSettingsBtn => isVi ? 'Mở Cài đặt tải mô hình' : 'Open Settings to download';
  String get localAiCoverFileBtn => isVi ? 'Chọn nhạc gốc Cover (tùy chọn)' : 'Pick local Cover audio (optional)';
  String get localAiClearCoverBtn => isVi ? 'Bỏ file Cover' : 'Clear audio';
  String get localAiSpeedModeLabel => isVi ? 'Tốc độ AI cục bộ' : 'Local AI speed';
  String get localAiSpeedFast => isVi ? 'Nhanh (20 bước)' : 'Fast (20 steps)';
  String get localAiSpeedStandard => isVi ? 'Chuẩn (32 bước)' : 'Standard (32 steps)';
  String get creationStyleModeLabel => isVi ? 'Chế độ phối' : 'Style mode';
  String get creationStyleHue => isVi ? 'Bản sắc Huế' : 'Hue Heritage';
  String get creationStyleNeutral => isVi ? 'Trung tính' : 'Neutral';
  String get creationVocalLanguageLabel => isVi ? 'Ngôn ngữ hát' : 'Vocal language';
  String vocalLanguageLabel(String code) => switch (code) {
        'vi' => isVi ? 'Tiếng Việt' : 'Vietnamese',
        'en' => isVi ? 'Tiếng Anh' : 'English',
        'auto' => isVi ? 'Tự động' : 'Auto',
        _ => code,
      };
  String get coverDurationCapHint => isVi
      ? 'Âm thanh gốc Cover được giới hạn an toàn tối đa 78s để tránh tràn bộ nhớ.'
      : 'Cover source audio is safely capped at 78s to prevent memory spikes.';
  String localAiCoverSelectedText(String name) => isVi
      ? 'File Cover trên máy: $name (Sáng tác có khung giai điệu gốc, cắt an toàn ≤ 78s)'
      : 'Local Cover source: $name (SDEdit guided, safely capped at 78s)';
  String get localAiNoCoverHint => isVi
      ? 'Không chọn file âm thanh trên máy: chạy sáng tác thuần (Text2Music) 100% offline.'
      : 'No local audio picked: runs pure Text2Music 100% offline.';
  String get localAiCoverFormatError => isVi
      ? 'Chế độ Cover hỗ trợ tệp .wav, .mp3, .m4a, .flac hoặc .ogg.'
      : 'Cover supports .wav, .mp3, .m4a, .flac, or .ogg audio files.';
  String get localAiKeepAwakeHint => isVi
      ? 'Khi chạy trên iPhone thật, giữ ứng dụng mở và màn hình sáng để GPU Metal hoàn tất bản nhạc.'
      : 'On physical iOS devices, keep the app open and screen awake while Metal runs.';
  String get taskFailedGeneric => isVi ? 'Tác vụ thất bại.' : 'Task failed.';

  String modulesCount(int n) => isVi ? '$n chức năng' : '$n modules';


  String get serverOnline => isVi ? 'Máy chủ AI: Trực tuyến' : 'AI Server: Online';
  String get serverOffline => isVi ? 'Máy chủ AI: Ngoại tuyến' : 'AI Server: Offline';

  String get masterDetailEmptyTitle => isVi
      ? 'Chọn một tác phẩm từ danh sách'
      : 'Select a recording from the archive';
  String get masterDetailEmptySubtitle => isVi
      ? 'Xem thông tin lịch sử, lời ca và thưởng thức bản thu âm di sản'
      : 'Inspect metadata, lyrics, and listen to authentic heritage recordings';

  String get heritageArchiveTitle => isVi ? 'Kho Di sản Âm nhạc Số' : 'Digital Heritage Archive';
  String get heritageArchiveSubtitle => isVi
      ? 'Lưu trữ và thưởng thức các bản ghi âm cổ truyền nguyên bản'
      : 'Preserve and enjoy authentic traditional heritage recordings';
  String heritageTonal(String t) => isVi ? 'Cung bậc / Tông: $t' : 'Mode / Key: $t';
  String heritageNowPlaying(String title) => isVi ? 'Đang phát: $title' : 'Now playing: $title';
  String get heritageLyricsTitle => isVi ? 'Lời ca di sản' : 'Heritage Lyrics';
  String get heritageInfoTitle => isVi ? 'Thông tin tư liệu di sản' : 'Heritage Documentation';
  String get heritageOriginalNote => isVi
      ? 'Bản thu gốc di sản được bảo toàn nguyên trạng, dành riêng cho nghe và thưởng thức.'
      : 'The original heritage recording is preserved intact, for listening and enjoyment only.';

  String get restorationLabTitle => isVi
      ? 'Phân hệ Nghiên cứu Phục dựng Âm thanh Cổ truyền (Beta)'
      : 'Heritage Audio Restoration Research Lab (Beta)';
  String get restorationLabDesc => isVi
      ? 'Công cụ DSP chuyên sâu phục vụ nghiên cứu bảo tồn: Khử nhiễu nền, bù trừ DC-offset, triệt tiêu xung nhiễu (clicks & pops) và cân bằng phổ âm thanh bản ghi lịch sử.'
      : 'Dedicated DSP tools for heritage acoustic research: broadband denoising, DC-offset filtering, click/pop suppression, and spectral normalization.';

  String get restorationBeforeLabel => isVi ? 'Bản thu gốc (Trước phục dựng)' : 'Original (Before Restoration)';
  String get restorationAfterLabel => isVi ? 'Bản phục dựng (Sau xử lý DSP)' : 'Restored (After DSP Processing)';
  String get restorationRunBtn => isVi ? 'Chạy phục dựng (Beta)' : 'Run Restoration (Beta)';
  String get restorationMetricsTitle => isVi ? 'Chỉ số Kỹ thuật Phục dựng DSP' : 'DSP Restoration Metrics';
  String get restorationDcRemoved => isVi ? 'Thành phần DC đã khử' : 'DC Offset Removed';
  String get restorationClicksFixed => isVi ? 'Xung nhiễu đã sửa' : 'Clicks & Pops Fixed';
  String get restorationPeakChange => isVi ? 'Mức đỉnh biên độ' : 'Peak Amplitude Level';
  String get restorationNoiseFloor => isVi ? 'Mức nền nhiễu ước lượng' : 'Estimated Noise Floor';
  String get restorationAlgorithm => isVi
      ? 'Giải thuật: Median Filter + High-pass IIR + Adaptive Limiter'
      : 'Algorithm: Median Filter + High-pass IIR + Adaptive Limiter';
  String get restorationEmptyTitle => isVi
      ? 'Chọn một bản thu để nghiên cứu phục dựng'
      : 'Select a recording to research restoration';
  String get restorationEmptySubtitle => isVi
      ? 'Thực hiện khử nhiễu, sửa xung click/pop và so sánh trực tiếp A/B'
      : 'Perform denoising, click/pop repair, and compare audio A/B directly';

  String get restorationTabDsp => isVi ? 'Khôi phục chất lượng âm thanh' : 'Audio Restoration';
  String get restorationTabCompare => isVi ? 'Đối chiếu & Tìm tên bài' : 'Cross-Compare & Identify';
  String get comparePickSample => isVi ? 'Bản ghi mẫu (Kho di sản)' : 'Reference Heritage Track';
  String get comparePickTarget => isVi ? 'Bản ghi cần đối chiếu / nhận diện' : 'Target Track to Identify';
  String get compareRunBtn => isVi ? 'Đối chiếu âm học & Nhận diện bài' : 'Run Acoustic Matching & Identify';
  String get compareIdentifiedMatch => isVi ? 'Làn điệu nhận diện khớp nhất' : 'Best Matching Tune';
  String get compareContourTitle => isVi ? 'Biểu đồ đối chiếu cao độ F0' : 'F0 Pitch Contour Alignment';
  String get compareUploadPrompt => isVi ? 'Tải lên bản ghi của bạn để đối chiếu' : 'Upload Your Own Recording to Compare';
  String get restorationUploadVintageBtn => isVi ? 'Tải lên bản thu cũ để phục dựng' : 'Upload Vintage Recording';
  String get restorationCompareAB => isVi
      ? 'So sánh Đối chứng A/B (Trước & Sau phục dựng)'
      : 'A/B Reference Comparison (Before & After Restoration)';
  String get compareTabDescription => isVi
      ? 'Đối chiếu bản thu âm cổ chưa rõ nguồn gốc với cơ sở dữ liệu làn điệu Ca Huế và Nhã nhạc cung đình để tìm ra tên bài và kiểm định âm luật.'
      : 'Cross-compare vintage recordings against the Hue heritage tune database to identify song names and verify musical scales.';
  String get compareNoTarget => isVi ? 'Chưa chọn bản ghi cần đối chiếu' : 'No target track selected';
  String get compareVerdictHigh => isVi ? 'Trùng khớp điệu thức cao' : 'High Match';
  String get compareVerdictModerate => isVi ? 'Tương đồng một phần điệu thức' : 'Moderate Match';
  String get compareVerdictDifferent => isVi ? 'Khác làn điệu hoặc chênh lệch âm giai' : 'Different Tune';
  String get compareResultsTitle => isVi ? 'Kết quả Nhận diện & Đối chiếu' : 'Identification & Match Results';
  String compareVerdictLine(String verdict) => isVi ? 'Nhận định: $verdict' : 'Verdict: $verdict';
  String compareMetricsLine(String cents, String ms) => isVi
      ? 'Sai số cao độ: $cents cents · Lệch thời gian: $ms ms'
      : 'Pitch deviation: $cents cents · Time offset: $ms ms';
  String get compareChartSample => isVi ? 'Bản ghi mẫu' : 'Sample track';
  String get compareChartTarget => isVi ? 'Bản ghi đối chiếu' : 'Comparison track';
  String get compareChartSampleDataset => isVi ? 'Bản ghi mẫu (Dataset)' : 'Sample track';

  String get emptyHistory => isVi ? 'Chưa có hoạt động nào được ghi lại trên thiết bị này.' : 'No activity recorded on this device yet.';
  String get clearHistory => isVi ? 'Xóa lịch sử' : 'Clear History';
  String get confirmClearHistory => isVi ? 'Bạn có chắc chắn muốn xóa toàn bộ lịch sử hoạt động trên thiết bị này?' : 'Are you sure you want to clear all activity history on this device?';
  String get serverMusic => isVi ? 'Nhạc trên máy chủ' : 'Server music';
  String get musicSyncFailed => isVi ? 'Chưa tải được nhạc. Ứng dụng sẽ thử lại.' : 'Could not load music. Retrying automatically.';
  String get musicHistoryPrivacy => isVi ? 'Chọn bài trên máy chủ để nghe hoặc tải về. Xóa lịch sử chỉ xóa các mục lưu trên thiết bị.' : 'Select server music to play or download. Clearing history removes only entries stored on this device.';
  String get historyPrivacyNote => isVi ? 'Lịch sử được lưu trữ bảo mật cục bộ trên thiết bị của bạn và không gửi lên máy chủ.' : 'Activity history is stored securely on your local device and never sent to any server.';
  String get historyFilterAll => isVi ? 'Tất cả' : 'All';
  String get historyFilterPractice => isVi ? 'Luyện tập' : 'Practice';
  String get historyStatusDone => isVi ? 'Hoàn thành' : 'Done';
  String get historyStatusError => isVi ? 'Lỗi' : 'Error';
  String get historyStatusRunning => isVi ? 'Đang chạy' : 'Running';
  String get historyPlayLocalBtn => isVi ? 'Nghe bản đã tạo' : 'Play local audio';
  String get historyHidePlayerBtn => isVi ? 'Thu gọn trình phát' : 'Hide player';
  String historyScore(String score) => isVi ? '$score đ' : '$score pts';
  String historySingOriginal(String title) => isVi ? 'Hát nguyên bản: $title' : 'Sing original: $title';
  String historySingNew(String title) => isVi ? 'Sáng tạo mới: $title' : 'New creation: $title';
  String get deleteBtn => isVi ? 'Xóa' : 'Delete';
  String get collapseSidebar => isVi ? 'Thu gọn thanh bên' : 'Collapse sidebar';
  String get expandSidebar => isVi ? 'Mở rộng thanh bên' : 'Expand sidebar';

  String get featSettingsSubtitle => isVi
      ? 'Cấu hình kết nối máy chủ AI, giao diện và ngôn ngữ'
      : 'Configure AI server connection, UI theme and language';

  String get authScreenTitle => isVi ? 'Tài khoản & Xác thực' : 'Account & Authentication';
  String get authTabLogin => isVi ? 'Đăng nhập' : 'Sign In';
  String get authTabRegister => isVi ? 'Đăng ký' : 'Register';
  String get authLoginIdLabel => isVi ? 'Tên tài khoản hoặc Email' : 'Username or Email';
  String get authLoginIdHint => isVi ? 'user123 hoặc abc@gmail.com' : 'user123 or abc@gmail.com';
  String get authPasswordLabel => isVi ? 'Mật khẩu' : 'Password';
  String get authPasswordMinLabel =>
      isVi ? 'Mật khẩu (tối thiểu 8 ký tự, gồm chữ và số)' : 'Password (min 8 chars, letters & digits)';
  String get authUsernameLabel => isVi ? 'Tên tài khoản' : 'Username';
  String get authGmailLabel => 'Email';
  String get authGmailHint => isVi ? 'vidu@tenmien.vn' : 'you@example.com';
  String get authInviteLabel => isVi ? 'Mã mời (không bắt buộc)' : 'Invitation code (optional)';
  String get authInviteHint => isVi
      ? 'Để trống để đăng ký thường, hoặc nhập mã hợp lệ để nhận users-beta (từ 31/12/2026)'
      : 'Leave blank for a regular account, or enter a valid code for users-beta (from Dec 31, 2026)';
  String get authClearInviteAndRegister =>
      isVi ? 'Xóa mã mời và đăng ký thường' : 'Clear code and register normally';
  String get authBetaBadge => 'users-beta';
  String get authLoginBtn => isVi ? 'Đăng nhập' : 'Sign In';
  String get authRegisterBtn => isVi ? 'Đăng ký tài khoản' : 'Create Account';
  String get authGuestBtn => isVi ? 'Tiếp tục với tài khoản Khách' : 'Continue as Guest';
  String get authEntrySubtitle => isVi
      ? 'Đăng nhập, đăng ký tài khoản hoặc trải nghiệm ngay với tài khoản Khách.'
      : 'Sign in, create an account, or explore right away as a Guest.';
  String get authGuestNote => isVi
      ? '* Tài khoản Khách cho phép nghe nhạc, học hát và thử tính năng mở nhưng không lưu lịch sử cá nhân.'
      : '* Guest mode lets you listen, practice, and explore open features without saving personal history.';
  String get authNoResetNote => isVi
      ? 'Quên mật khẩu? Liên hệ quản trị viên để được đặt lại (bạn sẽ nhận mật khẩu tạm).'
      : 'Forgot your password? Contact the administrator for a reset (you will receive a temporary password).';

  String vocalChoiceLabel(String value) => isVi
      ? value
      : switch (value) {
          'Nữ' => 'Female',
          'Nam' => 'Male',
          'Không lời' => 'Instrumental',
          _ => value,
        };

  String tempoChoiceLabel(String value) => isVi
      ? value
      : switch (value) {
          'Chậm' => 'Slow',
          'Vừa' => 'Medium',
          'Nhanh' => 'Fast',
          _ => value,
        };

  String moodChoiceLabel(String value) => isVi
      ? value
      : switch (value) {
          'Trữ tình' => 'Lyrical',
          'Thiết tha' => 'Soulful',
          'Tươi vui' => 'Cheerful',
          'Hào sảng' => 'Heroic',
          _ => value,
        };

  String get authStorageWarning => isVi
      ? 'Máy này chưa có kho bảo mật (keyring/libsecret trên Linux) nên không lưu được phiên đăng nhập. Hãy cài libsecret hoặc dùng Chế độ Khách.'
      : 'This machine has no secure keyring (libsecret on Linux), so sign-in cannot be saved. Install libsecret or use Guest Mode.';
  String get authRegisterFootnote => isVi
      ? '* Mỗi email chỉ tạo 1 tài khoản. Mã mời không bắt buộc; mã hợp lệ từ 31/12/2026 (00:00 giờ VN) tự cấp users-beta.'
      : '* Each email creates one account. Invite code is optional; valid codes from Dec 31, 2026 (00:00 ICT) grant users-beta.';
  String get authOrDivider => isVi ? 'HOẶC' : 'OR';
  String get authLogoutBtn => isVi ? 'Đăng xuất' : 'Sign Out';
  String get authGuestModeBtn => isVi ? 'Chế độ Khách' : 'Guest Mode';
  String get authLoggedInChip => isVi
      ? 'Chế độ Tài khoản — Lưu phiên đăng nhập trên máy này'
      : 'Account Mode — sign-in saved on this device';
  String get authRoleAdmin => isVi ? 'Quản trị trưởng (Admin)' : 'Head Administrator';
  String get authRoleUser => isVi ? 'Người dùng' : 'User';
  String get authInviteTitle => isVi ? 'Quản lý mã mời (Admin)' : 'Invite Code Management (Admin)';
  String get authInviteManageHint => isVi
      ? 'Hỗ trợ mã dùng 1 lần, nhiều lần (hoặc không giới hạn) và đặt thời hạn tự hết hiệu lực. Tạo, sao chép hoặc xóa tại đây.'
      : 'Supports single-use, multi-use (or unlimited) codes and expiration times. Create, copy or delete here.';
  String get authInviteEmpty => isVi ? 'Chưa có mã mời nào trong cơ sở dữ liệu.' : 'No invite codes in the database yet.';
  String get accountEmpty => isVi ? 'Chưa có tài khoản nào trong cơ sở dữ liệu.' : 'No accounts in the database yet.';
  String get authInviteCreate => isVi ? 'Tạo mã mời mới' : 'Create new invite code';
  String get authInviteUsed => isVi ? 'Đã dùng' : 'Used';
  String get authInviteExhausted => isVi ? 'Hết lượt' : 'Exhausted';
  String get authInviteExpired => isVi ? 'Hết hạn' : 'Expired';
  String get authInviteAvailable => isVi ? 'Còn hiệu lực' : 'Available';
  String get authInviteUnlimited => isVi ? 'Không giới hạn lượt' : 'Unlimited uses';
  String get authInviteUsesUnit => isVi ? 'lượt' : 'uses';
  String get authInviteExpiresAt => isVi ? 'Hết hạn:' : 'Expires:';
  String get authInviteNeverExpires => isVi ? 'Không hết hạn' : 'No expiry';
  String get authInviteCodeLabel => isVi ? 'Mã tùy chỉnh (để trống = tự sinh)' : 'Custom code (blank = auto)';
  String get authInviteNoteLabel => isVi ? 'Ghi chú (không bắt buộc)' : 'Note (optional)';
  String get authInviteUsesLabel => isVi ? 'Số lượt sử dụng tối đa' : 'Maximum uses';
  String get authInviteCustomUsesLabel => isVi ? 'Nhập số lượt (0 = không giới hạn, 1-10000)' : 'Enter uses (0 = unlimited, 1-10000)';
  String get authInviteExpiryLabel => isVi ? 'Thời hạn hiệu lực' : 'Expiration duration';
  String get authInviteCustomExpiryLabel => isVi ? 'Thời hạn tùy chỉnh' : 'Custom duration';
  String get authInviteDurationMinutes => isVi ? 'Phút' : 'Minutes';
  String get authInviteDurationHours => isVi ? 'Giờ' : 'Hours';
  String get authInvitePresetOne => isVi ? '1 lượt' : '1 use';
  String get authInvitePresetUnlimited => isVi ? 'Không giới hạn' : 'Unlimited';
  String get authInvitePresetCustom => isVi ? 'Tùy chỉnh' : 'Custom';
  String get authInvitePreset30m => isVi ? '30 phút' : '30 min';
  String get authInvitePreset2h => isVi ? '2 giờ' : '2 hours';
  String get authInvitePreset24h => isVi ? '24 giờ' : '24 hours';
  String get authInvitePreset7d => isVi ? '7 ngày' : '7 days';
  String get authInvitePreset30d => isVi ? '30 ngày' : '30 days';
  String get authInviteInvalidCode => isVi ? 'Mã tùy chỉnh phải từ 4 đến 64 ký tự.' : 'Custom code must be 4-64 characters.';
  String get authInviteInvalidUses => isVi ? 'Số lượt phải là 0 hoặc từ 1 đến 10000.' : 'Uses must be 0 or 1-10000.';
  String get authInviteInvalidExpiry => isVi ? 'Thời hạn phải lớn hơn 0 (tối đa 365 ngày).' : 'Expiration must be > 0 (max 365 days).';
  String get authInviteCopy => isVi ? 'Sao chép' : 'Copy';
  String get authInviteCopied => isVi ? 'Đã sao chép' : 'Copied';
  String get authInviteCopyFail => isVi ? 'Không sao chép được tự động — hãy ghi tay mã' : 'Auto-copy failed — please note the code manually';
  String get authInviteDelete => isVi ? 'Xóa mã' : 'Delete code';
  String get authInviteDeleteConfirm => isVi ? 'Xóa mã mời' : 'Delete invite code';
  String get authInviteRevoke => isVi ? 'Vô hiệu hóa' : 'Disable';
  String get authInviteRevoked => isVi ? 'Đã vô hiệu hóa' : 'Disabled';
  String get authInviteRevokeConfirm =>
      isVi ? 'Vô hiệu hóa ngay mã mời này (không ảnh hưởng tài khoản đã cấp)?' : 'Disable this invite code immediately (existing accounts remain unchanged)?';
  String get authInviteRevokedDone => isVi ? 'Đã vô hiệu hóa mã mời' : 'Invite code disabled';
  String get authInviteRevokedAt => isVi ? 'Dừng lúc:' : 'Disabled at:';
  String get authInviteExternalTitle => isVi ? 'Mã cấu hình / tệp' : 'Config / file codes';
  String get authInviteSourceFile => isVi ? 'Tệp' : 'File';
  String get authInviteSourceConfig => isVi ? 'Cấu hình' : 'Config';
  String get authInviteCreated => isVi ? 'Đã tạo mã mời' : 'Invite code created';
  String get authInviteLoadFail => isVi ? 'Không tải được danh sách mã mời' : 'Failed to load invite codes';
  String get accountManagerLoadFail => isVi ? 'Không tải được danh sách tài khoản' : 'Failed to load accounts';
  String get changePasswordBtn => isVi ? 'Đổi mật khẩu' : 'Change password';
  String get changePasswordOld => isVi ? 'Mật khẩu hiện tại' : 'Current password';
  String get changePasswordNew =>
      isVi ? 'Mật khẩu mới (tối thiểu 8 ký tự, gồm chữ và số)' : 'New password (min 8 chars, letters & digits)';
  String get changePasswordConfirm => isVi ? 'Nhập lại mật khẩu mới' : 'Confirm new password';
  String get changePasswordMismatch => isVi
      ? 'Mật khẩu mới chưa khớp hoặc chưa đủ 8 ký tự gồm cả chữ và số.'
      : 'New passwords do not match or lack 8+ chars with letters and digits.';
  String get changePasswordDone => isVi ? 'Đã đổi mật khẩu — các thiết bị khác bị đăng xuất.' : 'Password changed — other devices were signed out.';
  String get logoutEverywhereBtn => isVi ? 'Đăng xuất mọi thiết bị' : 'Sign out on all devices';
  String get logoutEverywhereConfirm => isVi
      ? 'Thu hồi toàn bộ phiên đăng nhập của tài khoản này trên mọi thiết bị (kể cả máy hiện tại)?'
      : 'Revoke all sessions of this account on every device (including this one)?';
  String get logoutEverywhereDone => isVi ? 'Đã thu hồi toàn bộ phiên.' : 'All sessions revoked.';
  String get accountManagerTitle => isVi ? 'Danh sách tài khoản (Admin)' : 'Accounts (Admin)';
  String get accountManagerHint => isVi
      ? 'Vô hiệu hóa/kích hoạt tài khoản, chọn cộng tác viên, hoặc đặt lại mật khẩu hộ.'
      : 'Disable/enable accounts, assign worker role, or reset a password.';
  String get accountManagerHintWorker => isVi
      ? 'Chế độ cộng tác viên: xem danh sách tối thiểu và cấp/thu hồi users-beta cho người dùng thường.'
      : 'Worker mode: minimal account list with users-beta grant/revoke for regular users.';
  String get accountBetaFilterAll => isVi ? 'Tất cả' : 'All';
  String get accountBetaFilterOnly => 'users-beta';
  String get accountBetaFilterNone => isVi ? 'Chưa beta' : 'Non-beta';
  String get accountSearchHint => isVi ? 'Tìm theo tên tài khoản...' : 'Search username...';
  String get accountGrantBeta => isVi ? 'Cấp beta' : 'Grant beta';
  String get accountRevokeBeta => isVi ? 'Thu hồi beta' : 'Revoke beta';
  String get accountBetaGrantConfirm => isVi ? 'Cấp tư cách users-beta cho' : 'Grant users-beta to';
  String get accountBetaRevokeConfirm => isVi ? 'Thu hồi tư cách users-beta của' : 'Revoke users-beta from';
  String get accountBetaUpdated => isVi ? 'Đã cập nhật users-beta cho' : 'Updated users-beta for';
  String get accountMakeWorker => isVi ? 'Chọn làm cộng tác viên' : 'Assign as worker';
  String get accountRevokeWorker => isVi ? 'Hạ về người dùng thường' : 'Set as regular user';
  String get accountRoleChangeTitle => isVi ? 'Thay đổi vai trò' : 'Change account role';
  String get accountRolePromoteConfirm => isVi
      ? 'Cấp quyền cộng tác viên cho'
      : 'Grant worker role to';
  String get accountRoleDemoteConfirm => isVi
      ? 'Chuyển về tài khoản người dùng thường cho'
      : 'Demote to regular user for';
  String get accountRoleUpdated => isVi ? 'Đã cập nhật vai trò' : 'Updated role for';
  String get adminCreateUserRole => isVi ? 'Vai trò' : 'Role';
  String get adminRoleUser => isVi ? 'Người dùng' : 'User';
  String get adminRoleWorker => isVi ? 'Cộng tác viên' : 'Worker';
  String get adminRoleAdmin => isVi ? 'Quản trị trưởng' : 'Admin';
  String get adminStatWorkers => isVi ? 'Cộng tác viên' : 'Workers';
  String get adminStatWorkerCap => isVi ? 'trên trần 5' : 'of 5 cap';
  String get authInviteWorkerHint => isVi
      ? 'Bấm tạo để nhận mã mời mới (dùng cho người đăng ký). Danh sách mã thuộc quyền admin.'
      : 'Tap create to get a new invite code (for registrations). The code list belongs to the admin.';
  String get authInviteWorkerEmpty => isVi
      ? 'Chưa tạo mã mời nào trong phiên này.'
      : 'No invite codes created in this session yet.';
  String get accountAvatarTitle => isVi ? 'Tài khoản của tôi' : 'My account';
  String get accountAvatarChange => isVi ? 'Đổi ảnh đại diện' : 'Change avatar';
  String get accountAvatarUpdated => isVi ? 'Đã cập nhật ảnh đại diện.' : 'Avatar updated.';
  String get accountAvatarFail => isVi ? 'Cập nhật ảnh đại diện thất bại.' : 'Avatar update failed.';
  String get accountAvatarPickFail => isVi ? 'Không chọn được ảnh.' : 'Could not pick an image.';
  String get accountResetPassword => isVi ? 'Đặt lại mật khẩu' : 'Reset password';
  String get accountResetConfirm => isVi ? 'Đặt lại mật khẩu cho' : 'Reset password for';
  String get accountTempPassword => isVi ? 'Mật khẩu tạm' : 'Temporary password';
  String get accountDeleteTitle => isVi ? 'Xóa tài khoản' : 'Delete account';
  String get accountDeleteConfirm => isVi ? 'XÓA VĨNH VIỄN tài khoản' : 'PERMANENTLY delete account';
  String get accountDeleteIrreversible => isVi ? 'Hành động này không thể hoàn tác.' : 'This cannot be undone.';
  String get accountDeleted => isVi ? 'Đã xóa tài khoản' : 'Account deleted';
  String get onboardingTitle => isVi ? 'Kết nối máy chủ AI' : 'Connect to AI Server';
  String get onboardingHint => isVi
      ? 'Nhập địa chỉ máy chủ HUE HERITAGE MUSIC (bạn có thể thay đổi sau trong Cài đặt).'
      : 'Enter the HUE HERITAGE MUSIC server address (changeable later in Settings).';
  String get onboardingUrlLabel => isVi ? 'Địa chỉ máy chủ' : 'Server address';
  String get onboardingConnect => isVi ? 'Kết nối' : 'Connect';
  String get onboardingLater => isVi ? 'Để sau' : 'Later';
  String get onboardingEnterUrl => isVi ? 'Vui lòng nhập địa chỉ máy chủ.' : 'Please enter the server address.';
  String get onboardingSaveFail => isVi ? 'Không lưu được địa chỉ.' : 'Could not save the address.';
  String get authDefaultUser => isVi ? 'Người dùng' : 'User';
  String get authGuestUsername => isVi ? 'Khách' : 'Guest';
  String get authTooltipLoggedIn => isVi ? 'Tài khoản' : 'Account';
  String get authTooltipGuest => isVi ? 'Tài khoản / Chế độ Khách' : 'Account / Guest Mode';
  String get authErrLoginId => isVi ? 'Vui lòng nhập tên tài khoản hoặc Email' : 'Please enter your username or Email';
  String get authErrPasswordEmpty => isVi ? 'Vui lòng nhập mật khẩu' : 'Please enter your password';
  String get authErrUsernameShort => isVi
      ? 'Tên tài khoản phải có ít nhất 3 ký tự'
      : 'Username must be at least 3 characters';
  String get authErrEmail => isVi
      ? 'Địa chỉ email không hợp lệ'
      : 'Invalid email address';
  String get authErrPasswordShort => isVi
      ? 'Mật khẩu phải từ 8 ký tự trở lên và gồm cả chữ cái lẫn chữ số'
      : 'Password must be at least 8 characters and contain letters and digits';
  String get authErrInvite => isVi ? 'Vui lòng nhập mã mời hợp lệ' : 'Please enter a valid invite code';

  String get sessionExpired => isVi
      ? 'Phiên đăng nhập đã hết hạn, vui lòng đăng nhập lại.'
      : 'Your session has expired, please log in again.';

  String get mustChangeTitle => isVi ? 'Đổi mật khẩu' : 'Change password';
  String get mustChangeBody => isVi
      ? 'Quản trị viên đã đặt mật khẩu tạm cho tài khoản của bạn. Hãy đặt mật khẩu mới để bảo mật.'
      : 'An administrator set a temporary password for your account. Please set a new one.';
  String get mustChangeNow => isVi ? 'Đổi mật khẩu' : 'Change password';
  String get mustChangeLater => isVi ? 'Để sau' : 'Later';

  String get adminTitle => isVi ? 'Quản trị hệ thống' : 'System Administration';
  String get adminTabDashboard => isVi ? 'Tổng quan' : 'Dashboard';
  String get adminTabUsers => isVi ? 'Người dùng' : 'Users';
  String get adminTabInvites => isVi ? 'Mã mời' : 'Invites';
  String get adminTabStorage => isVi ? 'Thư viện bài hát' : 'Song Library';
  String get adminStatUsers => isVi ? 'Tài khoản' : 'Accounts';
  String get adminStatActive => isVi ? 'Đang hoạt động' : 'Active';
  String get adminStatInvites => isVi ? 'Mã mời' : 'Invites';
  String get adminStatUnused => isVi ? 'Còn hiệu lực' : 'Unused';
  String get adminStatItems => isVi ? 'Bản ghi di sản' : 'Heritage items';
  String get adminStatDerived => isVi ? 'File dẫn xuất' : 'Derived files';
  String get adminStatGenerated => isVi ? 'Bản thu AI đã tạo' : 'AI-generated audio';
  String get adminStatTasks => isVi ? 'Tác vụ theo trạng thái' : 'Tasks by status';
  String get adminStatTasksKind => isVi ? 'Tác vụ theo loại' : 'Tasks by kind';
  String get adminEngineOnline => isVi ? 'Engine AI: ĐANG CHẠY' : 'AI engine: ONLINE';
  String get adminEngineOffline => isVi ? 'Engine AI: NGOẠI TUYẾN' : 'AI engine: OFFLINE';
  String get adminEngineOfflineHint => isVi
      ? 'Engine AI đang ngoại tuyến — tính năng Sáng tạo sẽ bị chặn cho tới khi máy chủ AI hoạt động lại.'
      : 'The AI engine is offline — Creation features will be blocked until the AI server is back.';
  String get adminCreateUserTitle => isVi ? 'Tạo tài khoản mới' : 'Create new account';
  String get adminCreateUserUsername => isVi ? 'Tên tài khoản' : 'Username';
  String get adminCreateUserEmail => isVi ? 'Email (không bắt buộc)' : 'Email (optional)';
  String get adminCreateUserPassword => isVi
      ? 'Mật khẩu (để trống để tự sinh)'
      : 'Password (leave empty to auto-generate)';
  String get adminCreateUserButton => isVi ? 'Tạo tài khoản' : 'Create account';
  String adminCreateUserDone(String username, String pass) => isVi
      ? 'Đã tạo "$username" — mật khẩu tạm: $pass'
      : 'Created "$username" — temporary password: $pass';
  String get adminCreateUserFail => isVi ? 'Không tạo được tài khoản.' : 'Could not create the account.';
  String get adminStorageEmpty => isVi ? 'Kho lưu trữ trống.' : 'Storage is empty.';
  String get adminStorageDeleteConfirm => isVi
      ? 'Xóa bản ghi này cùng toàn bộ file đính kèm (gốc, MIDI, MusicXML, phục dựng)?'
      : 'Delete this item and all attached files (original, MIDI, MusicXML, restored)?';
  String get adminStorageDeleted => isVi ? 'Đã xóa bản ghi.' : 'Item deleted.';
  String get adminStorageOriginalMissing => isVi ? 'Thiếu file gốc' : 'Original file missing';
  String get adminRefresh => isVi ? 'Làm mới' : 'Refresh';
  String get adminSearchHint => isVi ? 'Tìm trong kho...' : 'Search storage...';
  String get adminDelete => isVi ? 'Xóa' : 'Delete';
  String get adminCancel => isVi ? 'Hủy' : 'Cancel';
  String get adminLoadFail => isVi ? 'Không tải được dữ liệu quản trị.' : 'Failed to load admin data.';
  String get adminReauthTitle => isVi ? 'Xác thực quản trị' : 'Admin re-authorization';
  String get navAdmin => isVi ? 'Quản trị' : 'Admin';
  String get adminReauthBody => isVi
      ? 'Hành động này nhạy cảm — nhập lại mật khẩu tài khoản quản trị để tiếp tục (hiệu lực 10 phút).'
      : 'This is a sensitive action — re-enter the admin password to continue (valid for 10 minutes).';
  String get adminReauthPasswordLabel => isVi ? 'Mật khẩu quản trị' : 'Admin password';
  String get adminReauthConfirm => isVi ? 'Xác nhận' : 'Confirm';
  String get adminReauthWrong => isVi ? 'Mật khẩu không đúng' : 'Wrong password';
  String get adminReauthCancelled => isVi ? 'Đã hủy — chưa xác thực quản trị.' : 'Cancelled — admin not re-authorized.';

  String get adminTabSecurity => isVi ? 'Bảo mật' : 'Security';
  String get adminTabCrash => isVi ? 'Crash' : 'Crash';
  String get crashEmpty => isVi ? 'Chưa có báo cáo crash nào.' : 'No crash reports yet.';
  String get crashLoadFail => isVi ? 'Không tải được crash log.' : 'Failed to load crash logs.';
  String get crashDeleteAll => isVi ? 'Xóa tất cả' : 'Delete all';
  String get crashDeleteConfirm => isVi ? 'Xóa toàn bộ báo cáo crash trên máy chủ?' : 'Delete all crash reports on the server?';
  String get crashDeleted => isVi ? 'Đã xóa crash log.' : 'Crash logs deleted.';
  String get crashDetailTitle => isVi ? 'Chi tiết crash' : 'Crash detail';
  String practiceShared(String name) => isVi ? 'Đã chia sẻ: $name' : 'Shared: $name';
  String get adminLoadMore => isVi ? 'Tải thêm' : 'Load more';
  String get loadFailGeneric => isVi ? 'Không tải được dữ liệu.' : 'Failed to load data.';

  String get adminVisibilityPublic => isVi ? 'Công khai' : 'Public';
  String get adminVisibilityAdminOnly => isVi ? 'Chỉ admin' : 'Admin only';
  String get adminVisibilityToggleHint => isVi
      ? 'Bật = chỉ admin thấy (ẩn khỏi người dùng). Tắt = công khai.'
      : 'On = admin only (hidden from users). Off = public.';
  String get adminVisibilityNowAdminOnly => isVi
      ? 'Đã chuyển sang "Chỉ admin" — người dùng thường không còn thấy bản ghi này.'
      : 'Switched to "Admin only" — regular users can no longer see this item.';
  String get adminVisibilityNowPublic => isVi
      ? 'Đã chuyển sang "Công khai" — mọi người dùng đều thấy bản ghi này.'
      : 'Switched to "Public" — all users can see this item.';

  String get adminCleanupTitle => isVi ? 'Dọn dẹp dữ liệu thừa' : 'Cleanup stale data';
  String get adminCleanupHint => isVi
      ? 'Xóa bản thu AI đã tạo, practice MIDI, cache bài học, cache phân tích quá hạn và tác vụ đã xong quá lâu.'
      : 'Delete expired AI-generated audio, practice MIDI, lesson caches, analysis caches and old finished tasks.';
  String get adminCleanupRun => isVi ? 'Dọn dẹp' : 'Clean up';
  String get adminCleanupConfirm => isVi
      ? 'Chạy dọn dẹp ngay? Các file quá hạn sẽ bị xóa vĩnh viễn.'
      : 'Run cleanup now? Expired files will be permanently deleted.';
  String get adminCleanupDonePrefix => isVi ? 'Đã thu hồi' : 'Reclaimed';
  String adminCleanupTasksDeleted(int n) => isVi ? 'đã xóa $n tác vụ cũ' : 'deleted $n old tasks';
  String get adminCleanupFail => isVi ? 'Dọn dẹp thất bại.' : 'Cleanup failed.';
  String get adminCleanupGroupGenerated => isVi ? 'Bản thu AI đã tạo' : 'AI-generated audio';
  String get adminCleanupGroupPracticeMidi => isVi ? 'MIDI luyện tập' : 'Practice MIDI';
  String get adminCleanupGroupLessonCache => isVi ? 'Cache bài học' : 'Lesson caches';
  String get adminCleanupGroupAnalysis => isVi ? 'Cache phân tích' : 'Analysis caches';

  String get securityTitle => isVi ? 'Sự kiện bảo mật' : 'Security events';
  String get securityEmpty => isVi ? 'Chưa có sự kiện bảo mật nào.' : 'No security events yet.';
  String get securityQuietWindow => isVi ? '24 giờ qua: không có sự kiện bất thường.' : 'Last 24h: no notable events.';
  String get securityLastAdminLogin => isVi ? 'Đăng nhập admin gần nhất' : 'Last admin login';
  String get securitySearchHint => isVi ? 'Tìm theo username/IP...' : 'Search by username/IP...';
  String get securityFilterAll => isVi ? 'Tất cả sự kiện' : 'All events';
  String get securityTruncated => isVi
      ? 'Log quá dài — chỉ quét được phần mới nhất (20.000 dòng).'
      : 'Log too long — only the newest part was scanned (20,000 lines).';
  String securityEventLabel(String event) {
    final vi = <String, String>{
      'login_success': 'Đăng nhập thành công',
      'login_failed': 'Đăng nhập sai mật khẩu',
      'login_ip_flood': 'Flood đăng nhập (IP)',
      'login_rate_limited': 'Bị chặn do thử sai nhiều lần',
      'login_blocked_disabled': 'Đăng nhập tài khoản bị khóa',
      'register_success': 'Đăng ký thành công',
      'register_failed': 'Đăng ký bị từ chối',
      'register_ip_flood': 'Flood đăng ký (IP)',
      'register_rate_limited': 'Bị chặn đăng ký',
      'admin_login': 'Admin đăng nhập',
      'admin_unlock': 'Xác thực quản trị thành công',
      'admin_unlock_failed': 'Xác thực quản trị sai mật khẩu',
      'admin_visibility_changed': 'Đổi chế độ hiển thị bản ghi',
      'admin_cleanup_run': 'Chạy dọn dẹp',
      'storage_item_deleted': 'Xóa bản ghi kho lưu trữ',
      'user_created_by_admin': 'Admin tạo tài khoản',
      'user_deleted': 'Xóa tài khoản',
      'user_active_changed': 'Bật/tắt tài khoản',
      'password_changed': 'Đổi mật khẩu',
      'password_rehashed': 'Nâng chuẩn mã hóa mật khẩu',
      'password_reset_by_admin': 'Admin đặt lại mật khẩu',
      'change_password_failed': 'Đổi mật khẩu sai mật khẩu cũ',
      'tokens_revoked': 'Đăng xuất mọi thiết bị',
      'invite_created': 'Tạo mã mời',
      'invite_deleted': 'Xóa mã mời',
      'invite_code_conflict': 'Mã mời bị trùng dùng',
      'heavy_rate_limited': 'Chặn yêu cầu nặng quá hạn mức',
      'admin_features_updated': 'Cập nhật trạng thái bảo trì tính năng',
      'heritage_youtube_created': 'Thêm bài hát di sản từ YouTube',
      'heritage_updated': 'Cập nhật thông tin bài hát di sản',
      'lesson_sections_updated': 'Cập nhật phân đoạn bài học hát',
      'lesson_rebuilt': 'Dựng lại phân đoạn bài học hát',
      'lesson_sample_uploaded': 'Tải câu mẫu bài học hát',
      'lesson_sample_deleted': 'Xóa câu mẫu bài học hát',
    };
    final en = <String, String>{
      'login_success': 'Login success',
      'login_failed': 'Login failed',
      'login_ip_flood': 'Login flood (IP)',
      'login_rate_limited': 'Rate-limited (repeated failures)',
      'login_blocked_disabled': 'Login of disabled account',
      'register_success': 'Registration success',
      'register_failed': 'Registration rejected',
      'register_ip_flood': 'Registration flood (IP)',
      'register_rate_limited': 'Registration rate-limited',
      'admin_login': 'Admin login',
      'admin_unlock': 'Admin unlock success',
      'admin_unlock_failed': 'Admin unlock wrong password',
      'admin_visibility_changed': 'Item visibility changed',
      'admin_cleanup_run': 'Cleanup run',
      'storage_item_deleted': 'Storage item deleted',
      'user_created_by_admin': 'Account created by admin',
      'user_deleted': 'Account deleted',
      'user_active_changed': 'Account enabled/disabled',
      'password_changed': 'Password changed',
      'password_rehashed': 'Password hash upgraded',
      'password_reset_by_admin': 'Password reset by admin',
      'change_password_failed': 'Change password wrong old password',
      'tokens_revoked': 'Logged out everywhere',
      'invite_created': 'Invite created',
      'invite_deleted': 'Invite deleted',
      'invite_code_conflict': 'Invite code reuse conflict',
      'heavy_rate_limited': 'Heavy request rate-limited',
      'admin_features_updated': 'Feature maintenance toggles updated',
      'heritage_youtube_created': 'YouTube heritage track added',
      'heritage_updated': 'Heritage track metadata updated',
      'lesson_sections_updated': 'Lesson sections updated',
      'lesson_rebuilt': 'Lesson sections rebuilt',
      'lesson_sample_uploaded': 'Lesson section sample uploaded',
      'lesson_sample_deleted': 'Lesson section sample deleted',
    };
    if (isVi) {
      return vi[event] ?? event;
    }
    return en[event] ?? event;
  }

  String get authRoleWorker => isVi ? 'Cộng tác viên' : 'Worker';
  String get overlayFoldOctave => isVi ? 'Chuẩn hóa quãng tám' : 'Normalize octave';
  String get overlayShowRaw => isVi ? 'Cao độ gốc' : 'Raw pitch';
  String overlayOctaveShifted(double mult) =>
      isVi ? 'Dịch ${mult.toStringAsFixed(2)}x' : '${mult.toStringAsFixed(2)}x octave';
  String get practiceLiveCoachLabel => isVi ? 'Cao độ trực tiếp' : 'Live pitch';
  String get practiceLiveCoachListening => isVi ? 'Đang lắng nghe giọng hát...' : 'Listening for voice...';
  String get wordOctaveDiffHint => isVi ? 'Lệch 1 quãng tám' : '1 octave offset';
  String practiceLiveCoachInTune(String note, double hz, int cents) => isVi
      ? '$note (${hz.toStringAsFixed(0)} Hz) · ${cents >= 0 ? '+' : ''}${cents}c'
      : '$note (${hz.toStringAsFixed(0)} Hz) · ${cents >= 0 ? '+' : ''}${cents}c';
  String practiceLiveCoachNoteOnly(String note, double hz) =>
      '$note (${hz.toStringAsFixed(0)} Hz)';

  String get featureMaintenanceTitle => isVi ? 'Tính năng đang bảo trì' : 'Feature Under Maintenance';
  String get featureMaintenanceBody => isVi
      ? 'Tính năng này hiện được quản trị viên tạm đóng để bảo trì và nâng cấp. Bạn vẫn có thể khám phá Kho di sản, Học hát Ca Huế và Phân tích âm thanh.'
      : 'This feature is temporarily closed by the administrator for maintenance and upgrades. You can still explore the Heritage Archive, Singing Practice, and Audio Analysis.';
  String get featureMaintenanceCheckBtn => isVi ? 'Kiểm tra lại trạng thái' : 'Check availability';
  String get vocalPreviewAdminTitle => isVi ? 'Máy chấm YIN + AI · GHM Vocal V1 Preview' : 'YIN + AI scoring · GHM Vocal V1 Preview';
  String get vocalPreviewOff => isVi ? 'Đang tắt' : 'Off';
  String get vocalPreviewOn => isVi ? 'Đang bật cho beta, admin và cộng tác viên' : 'On for beta users, admins and staff';
  String get vocalPreviewFailed => isVi ? 'Không thể bật máy chấm. Dịch vụ chưa sẵn sàng.' : 'Cannot enable scoring. The service is not ready.';
  String get featureToggleTitle => isVi ? 'Quản lý bảo trì tính năng' : 'Feature Maintenance Controls';
  String get featureToggleSubtitle => isVi
      ? 'Khi tắt, người dùng thường, tài khoản Khách và cộng tác viên sẽ thấy thông báo "Tính năng đang bảo trì". Chỉ quản trị trưởng được phép truy cập để kiểm tra.'
      : 'When disabled, standard users, guests, and workers will see a maintenance notice. Only the head administrator can still access the feature.';
  String get featureToggleCreationLabel => isVi ? 'Sáng tạo cùng AI' : 'Create with AI';
  String get featureToggleTranscriptionLabel => isVi ? 'Ký âm' : 'Transcription';
  String get featureTogglePublicAudioLabel => isVi ? 'Công khai audio gốc trên Web' : 'Public Server Audio on Web';
  String get featureToggleUpdated => isVi ? 'Đã cập nhật trạng thái tính năng' : 'Feature status updated';
  String get featureStatusActive => isVi ? 'Đang mở' : 'Active';
  String get featureStatusMaintenance => isVi ? 'Đang bảo trì' : 'Maintenance';
  String get featureStatusPublic => isVi ? 'Đang công khai' : 'Public';
  String get featureStatusHiddenCopyright => isVi
      ? 'Đang ẩn trên Web (chỉ phát YouTube & lời bài hát)'
      : 'Hidden on Web (YouTube & lyrics only)';
  String get youtubeTabLabel => isVi ? 'Nghe qua YouTube' : 'Play on YouTube';
  String get localAudioTabLabel => isVi ? 'Bản thu máy chủ' : 'Server Audio';
  String get youtubeOpenBtn => isVi ? 'Mở trên YouTube' : 'Open on YouTube';
  String get youtubeCopyLinkBtn => isVi ? 'Chép liên kết' : 'Copy link';
  String get youtubeCopiedNotice => isVi ? 'Đã sao chép liên kết YouTube' : 'YouTube link copied';
  String get youtubeNoAudioYet => isVi
      ? 'Tác phẩm đã có thông tin & lời bài hát (GHM V1 Preview), đang chờ gắn liên kết YouTube. File âm thanh được lưu nội bộ trên máy chủ và ẩn khỏi Web để bảo vệ bản quyền.'
      : 'Metadata and lyrics are ready (GHM V1 Preview), awaiting a YouTube link. Source audio stays private on the server for copyright protection.';
  String get youtubeAddTitle => isVi ? 'Thêm bài từ YouTube' : 'Add YouTube Track';
  String get youtubeEditTitle => isVi ? 'Gắn / Sửa YouTube & Lời' : 'Edit YouTube & Lyrics';
  String get youtubeUrlLabel => isVi ? 'Đường dẫn YouTube' : 'YouTube URL';
  String get youtubeUrlHint => 'https://www.youtube.com/watch?v=...';
  String get youtubeUrlInvalid => isVi ? 'Liên kết YouTube không hợp lệ.' : 'Invalid YouTube URL.';
  String get youtubeBadgeLabel => 'YouTube';
  String get youtubeWaitingBadge => isVi ? 'Chờ link YouTube' : 'Pending YouTube';
  String get lyricsTabPlain => isVi ? 'Lời bài hát' : 'Standard Lyrics';
  String get lyricsTabOrnament => isVi ? 'Lời luyến láy' : 'Ornamented lyrics';
  String get youtubeTypeLabel => isVi ? 'Thể loại' : 'Category';
  String get youtubeDefaultType => 'Ca Huế';
  String get youtubePresetCaHue => 'Ca Huế';
  String get youtubePresetNhaNhac => isVi ? 'Nhã nhạc cung đình Huế' : 'Hue Royal Court Music';
  String get youtubePresetSolo => isVi ? 'Nhạc cụ truyền thống Huế' : 'Hue Traditional Instruments';
  String youtubePreviewIdValid(String id) => isVi ? 'Hợp lệ · ID: $id' : 'Valid · ID: $id';
  String get libraryFilterAll => isVi ? 'Tất cả' : 'All';
  String get libraryFilterMissingYoutube => isVi ? 'Chưa có YouTube' : 'Missing YouTube';
  String get libraryFilterHasYoutube => isVi ? 'Đã có YouTube' : 'Has YouTube';
  String get libraryFilterHasAudio => isVi ? 'Có file máy chủ' : 'Server Audio';
  String libraryStatsSummary(int total, int withYt, int missingYt) => isVi
      ? '$total bài trong thư viện · $withYt đã gắn YouTube · $missingYt chưa gắn'
      : '$total tracks · $withYt linked to YouTube · $missingYt pending';
  String get libraryAttachYoutubeBtn => isVi ? 'Gắn link YouTube' : 'Attach YouTube';
  String get libraryEditYoutubeBtn => isVi ? 'Sửa YouTube & Lời' : 'Edit YouTube & Lyrics';
  String get librarySavedNotice => isVi ? 'Đã lưu liên kết và thông tin bài hát' : 'Track link and details saved';
  String get libraryHasAudioChip => isVi ? 'Có audio nội bộ máy chủ (ẩn trên Web)' : 'Internal server audio (hidden on Web)';
  String get lyricsCopyBtn => isVi ? 'Sao chép lời' : 'Copy lyrics';
  String get lyricsCopiedNotice => isVi ? 'Đã sao chép lời bài hát' : 'Lyrics copied';
  String get lyricsDownloadBtn => isVi ? 'Tải lời (.txt)' : 'Download lyrics (.txt)';
  String lyricsDownloadedNotice(String name) => isVi ? 'Đã tải lời bài hát: $name' : 'Downloaded lyrics: $name';
  String lyricsSavedNotice(String path) => isVi ? 'Đã lưu lời bài hát tại $path' : 'Saved lyrics to $path';
  String get heritageFilterAll => isVi ? 'Tất cả' : 'All';
  String get heritageFilterAiCreations => isVi ? 'Nhạc AI đã tạo' : 'AI Creations';
  String get heritageFilterCaHue => isVi ? 'Ca Huế' : 'Ca Hue';
  String get heritageFilterNhaNhac => isVi ? 'Nhã nhạc' : 'Nha Nhac';
  String get heritageFilterInstrumental => isVi ? 'Khí nhạc & Độc tấu' : 'Instrumental';
  String get localCreationSavedToLibrary => isVi
      ? 'Đã tự động lưu vào Thư viện để bạn nghe lại bất kỳ lúc nào.'
      : 'Saved to your Library for offline playback anytime.';
  String get localCreationDeleteTitle => isVi ? 'Xóa bản nhạc đã tạo' : 'Delete generated track';
  String localCreationDeleteConfirm(String title) => isVi
      ? 'Xóa "$title" khỏi Thư viện và bộ nhớ máy?'
      : 'Remove "$title" from your Library and device storage?';
  String get localCreationDeleted => isVi ? 'Đã xóa bản nhạc khỏi Thư viện.' : 'Removed track from Library.';
  String get lyricsFontDecrease => isVi ? 'Thu nhỏ chữ' : 'Smaller text';
  String get lyricsFontIncrease => isVi ? 'Phóng to chữ' : 'Larger text';
  String get homeFeaturedTitle => isVi ? 'Nghe thêm' : 'Featured Heritage Works';
  String get homeFeaturedViewAll => isVi ? 'Xem tất cả' : 'View all';
  String homeGreeting(String name) => isVi ? 'Xin chào, $name' : 'Hello, $name';
  String get homeLoginPromptBtn => isVi ? 'Đăng nhập' : 'Sign in';
  String get featureBadgeMaintenance => isVi ? 'Bảo trì' : 'Maintenance';
  String get authEntryBadge => isVi ? 'Di sản Âm nhạc Cố đô Huế' : 'Hue Royal & Folk Music Archive';
  String get heritageLyricsBadge => isVi ? 'Có lời' : 'Lyrics';
  String get analysisMeanF0Label => isVi ? 'Tần số F0 trung bình' : 'Mean F0';
  String get analysisFramesCount => isVi ? 'Số khung phân tích' : 'Frames';
  String get analysisLocalModeBadge => isVi
      ? 'Đang phân tích cao độ trực tiếp trên máy (Offline DSP)'
      : 'Analyzing pitch locally on device (Offline DSP)';
  String get practiceOfflineModeBadge => isVi
      ? 'Ngoại tuyến • Dùng câu đã tải hoặc mẫu mô phỏng và chấm trên máy'
      : 'Offline Singing Practice — built-in/cached guides & on-device pitch scoring';
  String get practiceOfflineScaleNotice => isVi
      ? 'Đang phát thang âm & chấm bám thang 100% trên máy (không cần mạng).'
      : 'Playing scale guide & grading pentatonic adherence 100% on-device (offline).';
  String get practiceDownloadOfflineBtn => isVi
      ? 'Tải audio bài học offline'
      : 'Save lesson audio offline';
  String practiceDownloadingOffline(int done, int total) => isVi
      ? 'Đang tải offline ($done/$total câu)...'
      : 'Saving offline ($done/$total)...';
  String practiceOfflineAudioReady(int count) => isVi
      ? 'Đã tải audio offline ($count câu)'
      : 'Saved offline audio ($count)';
  String get practiceOfflineDownloadDone => isVi
      ? 'Đã lưu audio bài học để luyện hát khi không có mạng.'
      : 'Saved lesson audio for offline singing practice.';
  String get practiceOfflineDownloadFailed => isVi
      ? 'Chưa lưu đủ câu. Kiểm tra mạng và dung lượng trống rồi tải tiếp.'
      : 'Some phrases were not saved. Check your connection and free space, then resume.';
  String get creationTabCover => isVi ? 'Cover AI' : 'AI Cover';
  String get coverSourceSectionTitle => isVi ? 'Nguồn âm thanh gốc để Cover' : 'Source Audio for Cover';
  String get coverSourceHeritage => isVi ? 'Bài bản từ Kho di sản' : 'Archive Heritage Track';
  String get coverSourceFile => isVi ? 'File nhạc từ thiết bị' : 'Audio File from Device';
  String get coverPickAudioBtn => isVi
      ? 'Chọn file âm thanh (WAV / MP3 / M4A)'
      : 'Choose Audio File (WAV / MP3 / M4A)';
  String get coverSelectedFileLabel => isVi ? 'Đã chọn file gốc:' : 'Selected source file:';
  String get coverStyleLabel => isVi ? 'Phong cách phối / nhạc cụ Cover' : 'Cover Arrangement Style';
  String get coverStyleHint => isVi
      ? 'Ví dụ: Ca Huế thính phòng đàn Tranh, đàn Nguyệt, hòa tấu cung đình mộc mạc...'
      : 'e.g. Authentic acoustic Ca Hue chamber with Dan Tranh & Dan Nguyet...';
  String get coverRunBtn => isVi ? 'Tạo bản Cover' : 'Generate Cover';
  String get coverPickFileRequired => isVi
      ? 'Vui lòng chọn file âm thanh gốc trên thiết bị để chạy Cover.'
      : 'Please pick a source audio file on your device to run Cover.';
  String get coverNoHeritageAudioFallback => isVi
      ? 'Bài di sản này chưa có file âm thanh tải sẵn trên máy — hãy chọn "File nhạc từ thiết bị" hoặc chuyển sang Chế độ API có mạng.'
      : 'This archive item has no offline audio cached on device — choose "Audio File from Device" or switch to Online API mode.';
  String get coverLocalAudioFormatUnsupported => isVi
      ? 'Định dạng Cover offline không được hỗ trợ — hãy chọn .wav, .mp3, .m4a, .flac hoặc .ogg.'
      : 'Unsupported offline Cover format — choose .wav, .mp3, .m4a, .flac, or .ogg.';
  String get coverFileUnreadable => isVi
      ? 'Không đọc được tệp âm thanh đã chọn — hãy chọn lại file WAV hoặc MP3 hợp lệ.'
      : 'Selected audio file is unreadable — please pick a valid WAV or MP3 file.';
  String get coverOptionalLyricsLabel => isVi
      ? 'Lời ca cho bản Cover (để trống nếu phối theo lời mặc định / không lời)'
      : 'Lyrics for Cover (leave blank for default lyrics / instrumental)';
  String historyCoverTitle(String title) => isVi ? 'Cover: $title' : 'Cover: $title';
  String get creationDownloadSourceBtn => isVi
      ? 'Tải nguồn audio chạy Local'
      : 'Download source audio for Local';
  String get creationDownloadingSource => isVi
      ? 'Đang tải nguồn audio...'
      : 'Downloading source audio...';
  String get creationSourceCachedBadge => isVi
      ? 'Đã có nguồn audio trên máy (Cover Local)'
      : 'Source audio cached on device (Local Cover)';
  String get creationSourceDownloadDone => isVi
      ? 'Đã tải nguồn audio bài di sản về máy để chạy Cover / Hát nguyên bản Local.'
      : 'Saved heritage audio locally for on-device Cover / Original recreation.';
  String get creationSourceDownloadFailed => isVi
      ? 'Chưa tải được file âm thanh gốc từ server (có thể bài chưa có audio hoặc server chưa cập nhật).'
      : 'Could not download source audio from server (track may have no audio or server needs update).';

  String get infoSubtitle => isVi
      ? 'Tổng quan, mục đích và các chức năng chính'
      : 'Overview, mission, and core features';
  String get infoOverviewHeading => isVi ? 'Về dự án' : 'About the project';
  String get infoOverviewBody => isVi
      ? 'Nền tảng số bảo tồn, học tập và sáng tạo âm nhạc truyền thống Huế — từ Nhã nhạc cung đình, Ca Huế thính phòng đến dân ca và nhạc cụ cổ truyền.'
      : 'A digital platform to preserve, learn, and create traditional Hue music — from Royal Court Music and Ca Hue chamber works to folk songs and heritage instruments.';
  String infoVersionBadge(String version) => isVi ? 'Phiên bản $version' : 'Version $version';

  String get infoPurposeHeading => isVi ? 'Mục đích dự án' : 'Mission & purpose';
  String get infoPurposePreserveTitle => isVi ? 'Bảo tồn nguyên bản' : 'Preserve authentically';
  String get infoPurposePreserveDesc => isVi
      ? 'Lưu giữ bản thu gốc, lời ca và tư liệu của các nghệ nhân Huế.'
      : 'Archive original recordings, lyrics, and documentation from Hue artisans.';
  String get infoPurposeLearnTitle => isVi ? 'Hỗ trợ học tập & nghiên cứu' : 'Support learning & research';
  String get infoPurposeLearnDesc => isVi
      ? 'Giúp người nghe tiếp cận thang âm, cao độ, nhạc cụ và luyện hát theo từng câu.'
      : 'Make scales, pitch contours, instruments, and phrase-by-phrase singing accessible.';
  String get infoPurposeCreateTitle => isVi ? 'Tiếp nối & sáng tạo' : 'Inspire new creation';
  String get infoPurposeCreateDesc => isVi
      ? 'Ứng dụng AI giữ đúng bản sắc Huế để phối khí, cover và phục dựng âm thanh.'
      : 'Apply Hue-aware AI for arrangement, covers, and audio restoration.';

  String get infoFeaturesHeading => isVi ? 'Chức năng chính' : 'Core features';
  String get infoFeatureAboutDesc => isVi
      ? 'Tìm hiểu 6 loại hình âm nhạc, nhạc cụ và nghệ nhân tiêu biểu.'
      : 'Explore 6 traditional music forms, instruments, and artisans.';
  String get infoFeatureHeritageDesc => isVi
      ? 'Nghe, xem video nguồn gốc và tra cứu kho bản thu nguyên bản.'
      : 'Listen, watch original videos, and search authentic archive recordings.';
  String get infoFeatureLearningDesc => isVi
      ? 'Luyện hát từng câu, chấm điểm cao độ và tải bài học ngoại tuyến.'
      : 'Practice phrase by phrase with pitch scoring and offline lesson downloads.';
  String get infoFeatureAnalysisTitle => isVi ? 'Phân tích F0 & Ký âm' : 'Pitch Analysis & Notation';
  String get infoFeatureAnalysisDesc => isVi
      ? 'Đo đường cao độ F0, nhận diện nhạc cụ và chuyển audio sang MIDI / MusicXML.'
      : 'Inspect F0 pitch curves, detect instruments, and transcribe audio to MIDI / MusicXML.';
  String get infoFeatureCreationDesc => isVi
      ? 'Sáng tác lời mới và Cover mang âm hưởng Huế trên máy chủ hoặc trực tiếp trên máy.'
      : 'Compose new lyrics and Hue-styled covers via server or on-device Local AI.';
  String get infoFeatureRestorationDesc => isVi
      ? 'Khử nhiễu, làm sạch và cải thiện chất lượng các bản thu âm cũ.'
      : 'Denoise, clean, and restore archival recordings.';
  String get practiceModeStandard => isVi ? 'Chuẩn' : 'Standard';
  String get practiceModeFreestyle => isVi ? 'Tự do (dịch giọng)' : 'Freestyle (key-shift)';
  String practiceQualityWarning(String status, List<String> issues) {
    final labels = <String>[];
    for (final code in issues) {
      switch (code) {
        case 'clipped':
          labels.add(isVi ? 'vỡ tiếng/clipping (để xa micro hơn)' : 'audio clipping (move back from mic)');
          break;
        case 'too_quiet':
          labels.add(isVi ? 'âm lượng quá nhỏ (hát rõ hơn/gần micro hơn)' : 'too quiet (sing louder or closer)');
          break;
        case 'too_noisy':
          labels.add(isVi ? 'nhiều tạp âm nền' : 'high background noise');
          break;
        case 'low_voiced':
        case 'low_voiced_ratio':
          labels.add(isVi ? 'ít đoạn giọng rõ để chấm' : 'too few voiced frames detected');
          break;
        case 'low_clarity':
          labels.add(isVi ? 'giọng chưa rõ/nhiễu nền cao' : 'low vocal clarity');
          break;
        case 'flat_pitch':
        case 'flat_contour_low_clarity':
          labels.add(isVi ? 'cao độ quá phẳng/đơn điệu' : 'pitch range too narrow');
          break;
        case 'reversed_phrase':
          labels.add(isVi ? 'thứ tự giai điệu bị ngược so với bản mẫu' : 'melody order appears reversed');
          break;
        case 'reference_bleed':
          labels.add(isVi ? 'tiếng nhạc mẫu lọt mic quá lớn' : 'reference playback dominates microphone');
          break;
        default:
          labels.add(code);
      }
    }
    final prefix = status == 'insufficient_evidence'
        ? (isVi ? 'Chưa đủ dữ liệu giọng hát để chấm chính xác' : 'Insufficient singing data to score reliably')
        : (isVi ? 'Nên thu lại để chấm chính xác hơn' : 'Please re-record for accurate scoring');
    return labels.isEmpty ? prefix : '$prefix: ${labels.join(', ')}.';
  }
  String practiceKeyShiftSummary(double keyShiftCents, double? freestyleScore) {
    final st = (keyShiftCents / 100.0).toStringAsFixed(1);
    final sign = keyShiftCents >= 0 ? '+' : '';
    final c = keyShiftCents.toStringAsFixed(0);
    final base = isVi ? 'Độ dịch giọng: $sign$st bán cung ($sign${c}c)' : 'Key shift: $sign$st st ($sign${c}c)';
    if (freestyleScore != null) {
      final fs = freestyleScore.toStringAsFixed(1);
      return isVi ? '$base • Điểm tự do: $fs' : '$base • Freestyle score: $fs';
    }
    return base;
  }

  String get restorePresetGentle => isVi ? 'Nhẹ' : 'Gentle';
  String get restorePresetBalanced => isVi ? 'Cân bằng' : 'Balanced';
  String get restorePresetArchival => isVi ? 'Lưu trữ cổ' : 'Archival';
  String get restoreTruncatedNotice => isVi
      ? 'Bản thu dài hơn 180 giây; đã xử lý 180 giây đầu.'
      : 'Audio exceeds 180 seconds; restored the first 180 seconds.';
  String get restoreSaveShareBtn => isVi ? 'Lưu / Chia sẻ WAV' : 'Save / Share WAV';
  String get restoreCompareModeStandard => isVi ? 'Chuẩn' : 'Standard';
  String get restoreCompareModeFreestyle => isVi ? 'Tự do' : 'Freestyle';
  String get restoreOriginalLabel => isVi ? 'Bản gốc' : 'Original';
  String get restoreProcessedLabel => isVi ? 'Bản phục dựng' : 'Restored';

  String get sheetModePianoRoll => isVi ? 'Cuộn nốt' : 'Piano Roll';
  String get sheetModeStaff => isVi ? 'Khuông nhạc' : 'Staff';
  String get sheetNotationHue => isVi ? 'Ký âm Huế' : 'Hue Scale';
  String get sheetNotationWestern => isVi ? 'Ký âm Tây' : 'Western';
  String get transcribeAutoBpm => isVi ? 'Tự dò nhịp (BPM)' : 'Auto BPM';
  String get transcribeFallbackNotice => isVi
      ? 'Đã chuyển sang bộ phân tích DSP dự phòng'
      : 'Fell back to DSP pitch tracker';
  String get transcribePreviewNotes => isVi ? 'Nghe thử nốt ký âm' : 'Preview transcribed notes';
  String get transcribeFromHeritage => isVi ? 'Chọn từ kho di sản' : 'Pick from heritage';
  String get transcribeNoServer => isVi
      ? 'Chưa cấu hình máy chủ để ký âm.'
      : 'Server not configured for transcription.';

  String get analysisOfflinePitchBadge => isVi
      ? 'Đo cao độ ngoại tuyến trên máy'
      : 'Offline on-device pitch analysis';
  String get analysisInstrumentSummary => isVi ? 'Tổng hợp nhạc cụ' : 'Instrument summary';
  String get analysisTimelineSegments => isVi ? 'Phân đoạn theo thời gian' : 'Timeline segments';
  String get analysisTruncatedNotice => isVi
      ? 'Bản thu dài hơn 60 giây; đã nhận diện 60 giây đầu.'
      : 'Audio exceeds 60 seconds; analyzed the first 60 seconds.';
  String get analysisReplayAudio => isVi ? 'Nghe lại bản thu' : 'Play selected audio';

  String get playerBack10 => isVi ? 'Lùi 10 giây' : 'Back 10s';
  String get playerFwd10 => isVi ? 'Tới 10 giây' : 'Forward 10s';
  String get playerLoopOn => isVi ? 'Tắt lặp lại' : 'Disable loop';
  String get playerLoopOff => isVi ? 'Bật lặp lại' : 'Enable loop';
  String get playerSpeedLabel => isVi ? 'Tốc độ phát' : 'Playback speed';
  String get miniPlayerClose => isVi ? 'Đóng trình phát' : 'Close player';

  String get heritageFavoritesChip => isVi ? 'Yêu thích' : 'Favorites';
  String get heritageFavoriteAdd => isVi ? 'Thêm vào yêu thích' : 'Add to favorites';
  String get heritageFavoriteRemove => isVi ? 'Bỏ yêu thích' : 'Remove from favorites';
  String get heritageSearchClear => isVi ? 'Xóa tìm kiếm' : 'Clear search';
  String get heritageSortNewest => isVi ? 'Mới nhất' : 'Newest';
  String get heritageSortTitle => isVi ? 'Tên A–Z' : 'Title A–Z';
  String get heritageQuickLearn => isVi ? 'Học hát bài này' : 'Practice this song';
  String get heritageQuickCover => isVi ? 'Cover bằng AI' : 'Cover with AI';
  String get heritageDeleteOwnBtn => isVi ? 'Xóa bản đã tải lên' : 'Delete my upload';
  String get heritageDeleteOwnTitle => isVi ? 'Xóa bản thu này?' : 'Delete this upload?';
  String get heritageDeleteOwnBody => isVi
      ? 'Hành động này sẽ xóa vĩnh viễn tệp bạn đã tải lên.'
      : 'This will permanently delete your uploaded recording.';
  String get heritageDeleteOwnDone => isVi ? 'Đã xóa bản thu.' : 'Recording deleted.';
  String get heritageLyricsFileSuffix => isVi ? 'loi_bai_hat' : 'lyrics';
  String get heritageMetaType => isVi ? 'Loại hình' : 'Type';
  String get heritageMetaGenre => isVi ? 'Thể loại' : 'Genre';
  String get heritageMetaMode => isVi ? 'Hơi / Điệu thức' : 'Mode system';
  String get heritageMetaVerse => isVi ? 'Cấu trúc thể thơ' : 'Verse structure';
  String get heritageMetaArtist => isVi ? 'Nghệ nhân / Nghệ sĩ' : 'Artist / Artisan';
  String get heritageMetaComposer => isVi ? 'Tác giả' : 'Composer';
  String get heritageMetaPerformers => isVi ? 'Người biểu diễn' : 'Performers';
  String get heritageMetaInstruments => isVi ? 'Nhạc cụ' : 'Instruments';
  String get heritageMetaRecorded => isVi ? 'Thời gian thu' : 'Recorded';
  String get heritageMetaLocation => isVi ? 'Địa điểm' : 'Location';
  String get heritageMetaSource => isVi ? 'Nguồn' : 'Source';
  String get heritageMetaLicense => isVi ? 'Quyền sử dụng' : 'License';
  String get heritageMetaTonal => isVi ? 'Âm vực / Giọng' : 'Key / Tonal';

  String get homeHealthChecking => isVi ? 'Đang kiểm tra máy chủ...' : 'Checking server...';
  String get homeHealthOk => isVi ? 'Máy chủ hoạt động tốt' : 'Server healthy';
  String get homeHealthWarn => isVi ? 'Máy chủ phản hồi chậm' : 'Server degraded';
  String get homeHealthDown => isVi ? 'Không kết nối được máy chủ' : 'Server unreachable';

  String get historyKindGenerate => isVi ? 'Sáng tác AI' : 'AI Generate';
  String get historyKindCover => isVi ? 'Cover AI' : 'AI Cover';
  String get historyKindCompare => isVi ? 'Đối chiếu' : 'Compare';
  String get historyKindInstruments => isVi ? 'Nhạc cụ' : 'Instruments';
  String get historyDeleteEntry => isVi ? 'Xóa mục này' : 'Delete entry';

  String get adminDefaultModelLabel => isVi ? 'GHM V1 Preview' : 'GHM V1 Preview';
  String get adminCrashUserLabel => isVi ? 'Người dùng' : 'User';

  String get localCreationType => isVi ? 'AI sáng tạo trên máy' : 'On-device AI creation';
  String get localCreationGenre => isVi ? 'Sáng tạo AI' : 'AI Creation';
  String localCreationFallbackTitle(String stamp) =>
      isVi ? 'Bản nhạc AI trên máy ($stamp)' : 'On-device AI track ($stamp)';
  String get serverResetUrl => isVi ? 'Đặt lại máy chủ mặc định' : 'Reset default server';

  String get aboutAddInstrument => isVi ? 'Thêm nhạc cụ' : 'Add instrument';
  String get aboutAddArtisan => isVi ? 'Thêm nghệ nhân' : 'Add artist';
  String get aboutRetrySync => isVi ? 'Đồng bộ lại' : 'Retry sync';
  String get aboutReadOnly => isVi ? 'Chưa tải được dữ liệu từ máy chủ. Đồng bộ lại để chỉnh sửa.' : 'Could not load the server data. Retry sync to edit.';
  String get aboutAddBtn => isVi ? 'Thêm mới' : 'Add entry';
  String get aboutRefreshBtn => isVi ? 'Đồng bộ' : 'Sync';
  String get aboutHistory => isVi ? 'Lịch sử chỉnh sửa' : 'Edit history';
  String get aboutHistoryEmpty => isVi ? 'Chưa có chỉnh sửa nào được ghi nhận.' : 'No recorded changes yet.';
  String aboutHistoryAction(String action) => switch (action) {
    'about_entry_created' => isVi ? 'Thêm mục' : 'Added entry',
    'about_entry_deleted' => isVi ? 'Xóa mục' : 'Deleted entry',
    'about_image_updated' => isVi ? 'Cập nhật ảnh' : 'Updated image',
    'about_image_deleted' => isVi ? 'Xóa ảnh' : 'Deleted image',
    'about_entries_reordered' => isVi ? 'Đổi thứ tự' : 'Reordered entries',
    'about_defaults_restored' => isVi ? 'Khôi phục mục mặc định' : 'Restored defaults',
    _ => isVi ? 'Sửa nội dung' : 'Edited entry',
  };
  String get aboutEditBtn => isVi ? 'Chỉnh sửa' : 'Edit';
  String get aboutDeleteBtn => isVi ? 'Xóa' : 'Delete';
  String get aboutMoveUp => isVi ? 'Chuyển lên' : 'Move up';
  String get aboutMoveDown => isVi ? 'Chuyển xuống' : 'Move down';
  String get aboutDeleteTitle => isVi ? 'Xóa mục giới thiệu?' : 'Delete this entry?';
  String aboutDeleteBody(String title) => isVi
      ? 'Xóa "$title" và ảnh minh họa đính kèm khỏi máy chủ?'
      : 'Delete "$title" and its attached image from the server?';
  String get aboutDeletedDone => isVi ? 'Đã xóa và đồng bộ.' : 'Deleted and synced.';
  String get aboutSavedSynced => isVi ? 'Đã lưu và đồng bộ.' : 'Saved and synced.';
  String get aboutReorderedSynced => isVi ? 'Đã cập nhật thứ tự và đồng bộ.' : 'Order updated and synced.';
  String get aboutEmptyTopic => isVi ? 'Chưa có mục nào trong nhóm này.' : 'No entries in this section yet.';
  String get aboutTopicLabel => isVi ? 'Nhóm nội dung' : 'Section';
  String get aboutTopicTraditions => isVi ? 'Thể loại' : 'Traditions';
  String get aboutTopicInstruments => isVi ? 'Nhạc cụ' : 'Instruments';
  String get aboutTopicArtisans => isVi ? 'Nghệ nhân' : 'Artisans';
  String get aboutEditorAddTitle => isVi ? 'Thêm mục giới thiệu' : 'Add about entry';
  String get aboutEditorEditTitle => isVi ? 'Chỉnh sửa mục giới thiệu' : 'Edit about entry';
  String aboutTitleLabel(String topic) => switch (topic) {
        'instruments' => isVi ? 'Tên nhạc cụ (bắt buộc)' : 'Instrument name (required)',
        'artisans' => isVi ? 'Tên nghệ nhân (bắt buộc)' : 'Artisan name (required)',
        _ => isVi ? 'Tên loại hình / thể loại (bắt buộc)' : 'Tradition / genre name (required)',
      };
  String get aboutTitleRequired => isVi ? 'Vui lòng nhập tên mục (tiếng Việt).' : 'Please enter the Vietnamese name.';
  String get aboutTagLabel => isVi ? 'Nhãn ngắn' : 'Short tag';
  String get aboutSubtitleLabel => isVi ? 'Phụ đề ngắn' : 'Subtitle';
  String get aboutSummaryLabel => isVi ? 'Nội dung giới thiệu' : 'Summary';
  String get aboutHighlightsLabel => isVi ? 'Điểm nổi bật (mỗi dòng 1 ý)' : 'Highlights (one per line)';
  String get aboutHighlightsHint => isVi ? 'Ví dụ:\nNam Ai\nNam Bình' : 'Example:\nNam Ai\nNam Bình';
  String get aboutSourceLabelInput => isVi ? 'Tên nguồn tham khảo' : 'Reference label';
  String get aboutSourceUrlLabel => isVi ? 'Liên kết nguồn (http/https)' : 'Reference URL (http/https)';
  String get aboutSourceUrlInvalid =>
      isVi ? 'Liên kết phải bắt đầu bằng http:// hoặc https://.' : 'URL must start with http:// or https://.';
  String get aboutMotifLabel => isVi ? 'Hình minh họa mặc định' : 'Fallback illustration';
  String get aboutAccentLabel => isVi ? 'Tông màu nhấn' : 'Accent color';
  String aboutMotifName(String motif) => switch (motif) {
        'gate' => isVi ? 'Cổng cung đình' : 'Royal gate',
        'moon' => isVi ? 'Đàn nguyệt' : 'Moon lute',
        'boat' => isVi ? 'Thuyền sông Hương' : 'River boat',
        'incense' => isVi ? 'Lư hương' : 'Incense burner',
        'lotus' => isVi ? 'Hoa sen' : 'Lotus',
        'stage' => isVi ? 'Quạt sân khấu' : 'Stage fan',
        'fiddle' => isVi ? 'Đàn nhị' : 'Fiddle',
        'zither' => isVi ? 'Đàn tranh' : 'Zither',
        'pear' => isVi ? 'Đàn tỳ bà' : 'Pear lute',
        'mono' => isVi ? 'Đàn bầu' : 'Monochord',
        'flute' => isVi ? 'Sáo trúc' : 'Bamboo flute',
        _ => motif,
      };
  String get aboutImageSectionTitle => isVi ? 'Ảnh minh họa (tối đa 1 ảnh)' : 'Cover photo (max 1 image)';
  String aboutImageLimitHint(String mb) =>
      isVi ? 'Hỗ trợ PNG, JPEG, WebP · Tối đa $mb MB.' : 'Supports PNG, JPEG, WebP · Max $mb MB.';
  String get aboutImagePickBtn => isVi ? 'Chọn ảnh' : 'Choose image';
  String get aboutImageChangeBtn => isVi ? 'Đổi ảnh' : 'Replace image';
  String get aboutImageRemoveBtn => isVi ? 'Xóa ảnh' : 'Remove image';
  String aboutImageTooLarge(String mb) =>
      isVi ? 'Ảnh vượt quá giới hạn $mb MB. Vui lòng chọn ảnh nhỏ hơn.' : 'Image exceeds $mb MB. Please choose a smaller file.';
  String get aboutImageInvalidType =>
      isVi ? 'Chỉ hỗ trợ ảnh định dạng PNG, JPEG hoặc WebP.' : 'Only PNG, JPEG, or WebP images are supported.';
  String get aboutImagePickFail => isVi ? 'Không đọc được tệp ảnh đã chọn.' : 'Could not read the selected image.';
  String get aboutImagePending => isVi ? 'Ảnh mới sẽ được tải lên khi lưu.' : 'New image will be uploaded when saved.';
  String get aboutImageWillRemove => isVi ? 'Ảnh hiện tại sẽ bị xóa khi lưu.' : 'Current image will be removed when saved.';
  String get aboutEnglishSectionTitle =>
      isVi ? 'Bản dịch tiếng Anh & ghép bản nhạc (tùy chọn)' : 'English translation & recording match (optional)';
  String get aboutTitleEnLabel => isVi ? 'Tên (tiếng Anh)' : 'Title (English)';
  String get aboutTagEnLabel => isVi ? 'Nhãn ngắn (tiếng Anh)' : 'Short tag (English)';
  String get aboutSubtitleEnLabel => isVi ? 'Phụ đề (tiếng Anh)' : 'Subtitle (English)';
  String get aboutSummaryEnLabel => isVi ? 'Nội dung (tiếng Anh)' : 'Summary (English)';
  String get aboutHighlightsEnLabel =>
      isVi ? 'Điểm nổi bật tiếng Anh (mỗi dòng 1 ý)' : 'Highlights in English (one per line)';
  String get aboutSourceLabelEnInput => isVi ? 'Tên nguồn (tiếng Anh)' : 'Reference label (English)';
  String get aboutMatchTermsLabel =>
      isVi ? 'Từ khóa ghép bản nhạc (phân tách bằng dấu phẩy)' : 'Matching keywords (comma-separated)';
  String get aboutMatchTermsHint => isVi ? 'Ví dụ: nhã nhạc, cung đình' : 'Example: nhã nhạc, court music';
  String get aboutSaveBtn => isVi ? 'Lưu & đồng bộ' : 'Save & sync';
  String get aboutSavedPendingSync => isVi
      ? 'Đã lưu trên máy chủ, đang chờ đồng bộ danh sách.'
      : 'Saved on server, waiting to sync list.';
  String get aboutDeletedPendingSync => isVi
      ? 'Đã xóa trên máy chủ, đang chờ đồng bộ danh sách.'
      : 'Deleted on server, waiting to sync list.';
  String get aboutConflictTitle => isVi
      ? 'Mục này vừa được người khác chỉnh sửa.'
      : 'This entry was just updated by another editor.';
  String get aboutConflictServerLabel => isVi ? 'Bản trên máy chủ' : 'Server version';
  String get aboutConflictDraftLabel => isVi ? 'Bản nháp của bạn' : 'Your draft';
  String get aboutConflictReload => isVi ? 'Tải bản mới' : 'Load latest';
  String get aboutConflictOverwrite => isVi ? 'Ghi đè bằng bản của tôi' : 'Overwrite with mine';
  String get aboutReaderSyncing => isVi ? 'Đang tải quyền chỉnh sửa...' : 'Loading edit permissions...';
  String get aboutSyncFail => isVi ? 'Không thể đồng bộ mục giới thiệu từ máy chủ.' : 'Could not sync about content from server.';
  String aboutUpdatedBy(String name) => isVi ? 'Cập nhật gần nhất: $name' : 'Last updated by: $name';
  String get onboardingInvalidUrl => isVi
      ? 'Địa chỉ máy chủ không hợp lệ (ví dụ: https://example.com hoặc http://192.0.2.10:8000).'
      : 'Invalid server address (e.g. https://example.com or http://192.0.2.10:8000).';
  String get serverChecking => isVi ? 'Đang kiểm tra kết nối...' : 'Checking connection...';
  String get serverConnected => isVi ? 'Đã kết nối máy chủ' : 'Connected to server';
  String get serverUnreachable => isVi ? 'Đã lưu địa chỉ · chưa kết nối được' : 'Address saved · unreachable';
  String get serverCheckBtn => isVi ? 'Kiểm tra kết nối' : 'Check connection';
  String get legacyImportTitle => isVi ? 'Tìm thấy dữ liệu cũ từ bản 0.0.8' : 'Found legacy 0.0.8 data';
  String legacyImportSummary(int historyCount, int creationsCount) {
    final parts = <String>[
      if (historyCount > 0) (isVi ? '$historyCount mục lịch sử' : '$historyCount history entries'),
      if (creationsCount > 0) (isVi ? '$creationsCount bản nhạc Local AI' : '$creationsCount Local AI tracks'),
    ];
    return isVi
        ? 'Có ${parts.join(' và ')} chưa gắn với tài khoản hiện tại. Dữ liệu gốc sẽ được giữ nguyên.'
        : 'Found ${parts.join(' and ')} not linked to the current account. Originals will be kept intact.';
  }
  String legacyImportConfirmBody(String target) => isVi
      ? 'Sao chép dữ liệu cũ (0.0.8) vào "$target"? Bản gốc vẫn được giữ nguyên và không bị trùng lặp.'
      : 'Copy legacy (0.0.8) data into "$target"? Original data remains intact without duplicates.';
  String get legacyImportBtn => isVi ? 'Nhập vào tài khoản này' : 'Import to this account';
  String get legacyDismissBtn => isVi ? 'Bỏ qua' : 'Dismiss';
  String get legacyHistoryFull => isVi
      ? 'Lịch sử đã đủ 200 mục. Các mục chưa nhập vẫn còn trong bản gốc. Bạn có thể nhập tiếp khi còn chỗ.'
      : 'History is full (200 entries). Unimported entries remain in the original. Retry when space is available.';
  String legacyImportDone(int historyCount, int creationsCount) => isVi
      ? 'Đã nhập $historyCount mục lịch sử và $creationsCount bản nhạc Local AI (giữ nguyên bản gốc).'
      : 'Imported $historyCount history entries and $creationsCount Local AI tracks (originals kept).';
  String taskDownloadStarted(String name) => isVi ? 'Đã bắt đầu tải xuống $name' : 'Started downloading $name';
  String get historyLoading => isVi ? 'Đang tải lịch sử...' : 'Loading history...';
  String get historyLoadMore => isVi ? 'Tải thêm' : 'Load more';
  String colabKindLabel(String kind) => switch (kind) {
        'cover' => navCover,
        'sing_original' => isVi ? 'Hát giai điệu di sản' : 'Sing heritage tune',
        'sing_new_lyrics' => isVi ? 'Hát lời mới' : 'Sing new lyrics',
        _ => navCreation,
      };
  String get practiceGradedNotSaved => isVi
      ? 'Đã chấm điểm nhưng chưa lưu được lên máy chủ. Điểm đã xếp hàng đồng bộ lại, không cần gửi lại bản thu.'
      : 'Graded, but saving to server failed. Score queued for sync without re-uploading audio.';
  String get practiceEngineLabel => isVi ? 'Máy chấm' : 'Scoring engine';
  String get practiceEngineClassic => isVi ? 'Máy chấm hiện tại' : 'Classic engine';
  String get practiceEngineAi => 'GHM Vocal V1 Preview · YIN + AI';
  String get practiceEngineAiShort => 'YIN + AI Preview';
  String get practiceAiUnavailable => isVi ? 'Tạm thời không khả dụng' : 'Temporarily unavailable';
  String get practiceCheckEngine => isVi ? 'Kiểm tra lại máy chấm YIN' : 'Check YIN availability again';
  String get practiceEngineAiMeta => isVi
      ? 'Chế độ Freestyle · tốc độ 0,5–1,5× (cần mạng). Nên dùng tai nghe.'
      : 'Freestyle mode · 0.5–1.5× speed (online). Use headphones for best results.';
  String get practiceRegradeWithAi => isVi ? 'Chấm lại bằng YIN + AI' : 'Re-grade with YIN + AI';
  String get practiceRegradeWithClassic => isVi ? 'Chấm lại bằng máy hiện tại' : 'Re-grade with classic';
  String get practiceAiScoreTitle => isVi ? 'Giai điệu Freestyle (YIN)' : 'Freestyle melody (YIN)';
  String practiceAiReview(int quarter, double seconds) {
    final start = (quarter * seconds / 4).toStringAsFixed(1);
    final end = ((quarter + 1) * seconds / 4).toStringAsFixed(1);
    return isVi
        ? 'AI gợi ý nghe lại đoạn $start–$end giây trong bản thu. AI luôn chọn một đoạn, kể cả khi bạn hát đúng. Điểm do YIN + DTW tính.'
        : 'AI suggests replaying $start–$end seconds of your recording. It picks a section even when you sing correctly. YIN + DTW calculates the score.';
  }

  String practiceAiKeyShift(double cents) {
    final st = cents / 100.0;
    final sign = st > 0 ? '+' : '';
    return isVi
        ? 'Đã bù tông $sign${st.toStringAsFixed(1)} bán cung'
        : 'Key shift $sign${st.toStringAsFixed(1)} st';
  }
  String practiceAiCoverage(double coverage) => isVi
      ? 'Độ phủ: ${(coverage * 100).round()}%'
      : 'Coverage: ${(coverage * 100).round()}%';
  String get practiceAiAnchorsTitle => isVi ? 'Mốc nốt trụ' : 'Principal note anchors';
  String get practiceAiAnchorHint => isVi
      ? 'Điểm thử nghiệm dựa trên nốt trụ ước tính. Chọn một mốc để nghe và đối chiếu.'
      : 'Preview score based on estimated principal notes. Select an anchor to listen and compare.';
  String practiceAiAnchorDetail(double refSec, double takeSec, int errCents, String verdict) {
    final assessment = verdict == 'ok'
        ? (isVi ? 'gần đúng cao độ' : 'near target pitch')
        : (errCents > 0
            ? (isVi ? 'cao hơn khoảng ${errCents.abs()} cent' : 'about ${errCents.abs()} cents sharp')
            : (isVi ? 'thấp hơn khoảng ${errCents.abs()} cent' : 'about ${errCents.abs()} cents flat'));
    return isVi
        ? 'Mẫu ${refSec.toStringAsFixed(2)}s · Bạn ${takeSec.toStringAsFixed(2)}s · $assessment'
        : 'Ref ${refSec.toStringAsFixed(2)}s · You ${takeSec.toStringAsFixed(2)}s · $assessment';
  }
  String get practiceAiPlayRef => isVi ? 'Nghe mẫu' : 'Play reference';
  String get practiceAiPlayTake => isVi ? 'Nghe bạn hát' : 'Play your take';
  String get practiceAiRecordAgain => isVi ? 'Thu lại' : 'Record again';
  String practiceAiRetryReason(String status) {
    switch (status) {
      case 'weak':
        return isVi
            ? 'Chưa nghe rõ giọng. Hãy đưa mic gần hơn và hát trọn câu.'
            : 'Voice too faint. Move closer to the mic and sing the full phrase.';
      case 'clipping':
        return isVi
            ? 'Âm thanh bị vỡ. Hãy lùi xa mic và thu lại.'
            : 'Audio clipped. Move back from the mic and record again.';
      case 'bleed':
        return isVi
            ? 'Bản mẫu lọt vào mic. Hãy thử dùng tai nghe rồi hát lại.'
            : 'Reference audio leaked into the mic. Try headphones and sing again.';
      case 'incomplete':
        return isVi
            ? 'Độ dài giọng hát khác nhiều so với mẫu. Kiểm tra câu và tốc độ đã chọn.'
            : 'Singing duration differs sharply from reference. Check the phrase and speed.';
      case 'flat':
        return isVi
            ? 'Đường cao độ gần như phẳng. Hãy thử thu lại rõ giai điệu.'
            : 'Pitch contour is nearly flat. Record again with clear melody.';
      case 'anchors':
        return isVi
            ? 'Chưa ghép được đủ nốt trụ. Hãy thử lại hoặc chọn câu khác.'
            : 'Could not match enough principal notes. Try again or pick another phrase.';
      case 'reversed':
        return isVi
            ? 'Thứ tự giai điệu khác nhiều so với mẫu. Hãy kiểm tra lại câu đã chọn.'
            : 'Melody order differs sharply from reference. Check the selected phrase.';
      case 'reference':
        return isVi
            ? 'Mẫu này thiếu dữ liệu cao độ. Hãy chọn câu khác.'
            : 'Reference lacks usable pitch data. Pick another phrase.';
      default:
        return isVi
            ? 'Chưa đủ dữ liệu. Hãy thu lại.'
            : 'Insufficient evidence. Please record again.';
    }
  }
  String get practiceSwitchToClassic => isVi ? 'Dùng máy chấm hiện tại' : 'Switch to classic engine';
  String get practiceAiBetaRevoked => isVi
      ? 'Quyền users-beta đã thay đổi. Bản thu được giữ lại — bạn có thể chấm bằng máy hiện tại.'
      : 'users-beta access changed. Your recording is kept — you can grade with the classic engine.';
  String get practiceRetryBtn => isVi ? 'Thử lại' : 'Retry';
  String get practiceAiBusy => isVi
      ? 'Máy chấm YIN đang xử lý lượt khác — vui lòng thử lại sau ít giây hoặc dùng máy chấm hiện tại.'
      : 'YIN scoring engine is busy — retry shortly or switch to the classic engine.';
  String get practiceProgressEmptyForEngine => isVi
      ? 'Chưa có lượt chấm hợp lệ cho máy chấm này.'
      : 'No valid scores yet for this scoring engine.';
}
