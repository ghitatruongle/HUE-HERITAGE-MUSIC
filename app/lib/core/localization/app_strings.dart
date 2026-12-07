class AppStrings {
  final String languageCode;

  const AppStrings(this.languageCode);

  bool get isVi => languageCode == 'vi';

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
  String get navMore => isVi ? 'Danh mục' : 'More';

  String get navGroupListen => isVi ? 'Nghe & Học' : 'Listen & Learn';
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
      ? 'Thu âm giọng hát, so sánh cao độ với bản mẫu của nghệ nhân'
      : 'Record voice, compare pitch contours against master artisans';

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
  String get practiceMicDenied => isVi ? 'Mic bị từ chối' : 'Microphone denied';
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
  String get practiceSilenceStopHint => isVi ? 'Tự dừng khi bạn ngắt giọng ~1.2s' : 'Auto-stops ~1.2s after you pause';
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
  String taskNotice(String reason) => isVi ? 'Thông báo: $reason' : 'Notice: $reason';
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
      ? 'Tính năng đang ở giai đoạn Beta — chưa hỗ trợ chính thức, sẽ ra mắt đầy đủ ở phiên bản kế tiếp (Windows & macOS).'
      : 'Beta preview — not officially supported yet; full support arrives in the next release (Windows & macOS).';
  String get localAiCheckHardwareBtn => isVi ? 'Kiểm tra cấu hình máy' : 'Check hardware';
  String get localAiChecking => isVi ? 'Đang kiểm tra phần cứng...' : 'Probing hardware...';
  String get localAiChipLabel => isVi ? 'Vi xử lý' : 'Processor';
  String get localAiGpuLabel => 'GPU';
  String get localAiRamLabel => isVi ? 'RAM hệ thống' : 'System RAM';
  String get localAiDiskLabel => isVi ? 'Ổ đĩa trống' : 'Free disk';
  String get localAiVramUnknown => isVi ? 'Tự động nhận diện' : 'Auto-detected';
  String get localAiTierOptimal => isVi
      ? 'Đạt chuẩn tối ưu — Khuyên dùng gói Chuẩn (~3.5 GB)'
      : 'Optimal ready — Recommended Q8_0 bundle (~3.5 GB)';
  String get localAiTierMinimum => isVi
      ? 'Đạt mức tối thiểu — Khuyên dùng gói Nhẹ (~2.5 GB)'
      : 'Minimum ready — Recommended Q4_K_M bundle (~2.5 GB)';
  String get localAiTierCpuSlow => isVi
      ? 'Tương thích chậm — Chạy bằng CPU, khuyên dùng gói Nhẹ (~2.5 GB)'
      : 'Slow compatibility — CPU fallback, Q4_K_M bundle (~2.5 GB)';
  String get localAiTierUnsupported => isVi
      ? 'Chưa đạt yêu cầu phần cứng tối thiểu'
      : 'Does not meet minimum hardware requirements';
  String localAiReasonLabel(String code) => switch (code) {
        'low_ram' => isVi ? 'RAM dưới 8 GB' : 'Less than 8 GB RAM',
        'low_disk' => isVi ? 'Dung lượng trống dưới 5 GB' : 'Less than 5 GB free disk space',
        'apple_silicon' => isVi ? 'Apple Silicon (hỗ trợ Metal)' : 'Apple Silicon (Metal ready)',
        'dedicated_gpu' => isVi ? 'Có GPU rời đạt mức VRAM khuyến nghị' : 'Dedicated GPU meets VRAM target',
        'cpu_fallback' => isVi ? 'Chưa thấy GPU rời đủ VRAM — dự kiến chạy CPU' : 'No dedicated GPU with target VRAM — CPU fallback',
        'non_desktop' => isVi ? 'Chỉ hỗ trợ trên máy tính Windows & macOS' : 'Available on Windows & macOS desktops only',
        _ => code,
      };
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
  String get historyPrivacyNote => isVi ? 'Lịch sử được lưu trữ bảo mật cục bộ trên thiết bị của bạn và không gửi lên máy chủ.' : 'Activity history is stored securely on your local device and never sent to any server.';
  String get historyFilterAll => isVi ? 'Tất cả' : 'All';
  String get historyFilterPractice => isVi ? 'Luyện tập' : 'Practice';
  String get historyStatusDone => isVi ? 'Hoàn thành' : 'Done';
  String get historyStatusError => isVi ? 'Lỗi' : 'Error';
  String get historyStatusRunning => isVi ? 'Đang chạy' : 'Running';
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
  String get authTabRegister => isVi ? 'Đăng ký (Mã mời)' : 'Register (Invite Code)';
  String get authLoginIdLabel => isVi ? 'Tên tài khoản hoặc Email' : 'Username or Email';
  String get authLoginIdHint => isVi ? 'user123 hoặc abc@gmail.com' : 'user123 or abc@gmail.com';
  String get authPasswordLabel => isVi ? 'Mật khẩu' : 'Password';
  String get authPasswordMinLabel =>
      isVi ? 'Mật khẩu (tối thiểu 8 ký tự, gồm chữ và số)' : 'Password (min 8 chars, letters & digits)';
  String get authUsernameLabel => isVi ? 'Tên tài khoản' : 'Username';
  String get authGmailLabel => 'Email';
  String get authGmailHint => isVi ? 'vidu@tenmien.vn' : 'you@example.com';
  String get authInviteLabel => isVi ? 'Mã mời tham gia' : 'Invitation code';
  String get authInviteHint => isVi
      ? 'Nhập mã mời do ban quản trị cấp (VD: QHH2026)'
      : 'Enter the invite code issued by the admin (e.g. QHH2026)';
  String get authLoginBtn => isVi ? 'Đăng nhập' : 'Sign In';
  String get authRegisterBtn => isVi ? 'Đăng ký tài khoản' : 'Create Account';
  String get authGuestBtn => isVi ? 'Tiếp tục với tài khoản Khách' : 'Continue as Guest';
  String get authEntrySubtitle => isVi
      ? 'Đăng nhập, đăng ký tài khoản bằng mã mời hoặc trải nghiệm ngay với tài khoản Khách.'
      : 'Sign in, register with an invite code, or explore right away as a Guest.';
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
      ? '* Mỗi email chỉ được tạo 1 tài khoản. Cần mã mời hợp lệ.'
      : '* Each email can create only one account. A valid invite code is required.';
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
      ? 'Chế độ cộng tác viên: chỉ xem danh sách tài khoản đã đăng ký.'
      : 'Worker mode: view registered accounts only.';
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
  String get lyricsTabOrnament => isVi ? 'Lời luyến láy (GHM V1 Preview)' : 'Ornamented Lyrics (GHM V1 Preview)';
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
  String get heritageFilterCaHue => isVi ? 'Ca Huế' : 'Ca Hue';
  String get heritageFilterNhaNhac => isVi ? 'Nhã nhạc' : 'Nha Nhac';
  String get heritageFilterInstrumental => isVi ? 'Khí nhạc & Độc tấu' : 'Instrumental';
  String get lyricsFontDecrease => isVi ? 'Thu nhỏ chữ' : 'Smaller text';
  String get lyricsFontIncrease => isVi ? 'Phóng to chữ' : 'Larger text';
  String get homeFeaturedTitle => isVi ? 'Khám phá nổi bật từ Kho di sản' : 'Featured Heritage Works';
  String get homeFeaturedViewAll => isVi ? 'Xem tất cả' : 'View all';
  String homeGreeting(String name) => isVi ? 'Xin chào, $name' : 'Hello, $name';
  String get homeLoginPromptBtn => isVi ? 'Đăng nhập' : 'Sign in';
  String get featureBadgeMaintenance => isVi ? 'Bảo trì' : 'Maintenance';
  String get authEntryBadge => isVi ? 'Di sản Âm nhạc Cố đô Huế' : 'Hue Royal & Folk Music Archive';
  String get heritageLyricsBadge => isVi ? 'Có lời' : 'Lyrics';
  String get analysisMeanF0Label => isVi ? 'Tần số F0 trung bình' : 'Mean F0';
  String get analysisFramesCount => isVi ? 'Số khung phân tích' : 'Frames';
}
