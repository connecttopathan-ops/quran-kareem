import 'dart:async';
import 'dart:convert';
import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../data/quran_data.dart';
import '../l10n/app_localizations.dart';
import '../services/quran_service.dart';
import '../theme/app_theme.dart';
import '../widgets/q_icons.dart';

// ─────────────────────────────────────────────────────────────────────────────
// HIFZ LOOP SCREEN  —  per-verse audio loop player for memorization
// ─────────────────────────────────────────────────────────────────────────────

class HifzLoopScreen extends StatefulWidget {
  final int surahNumber;
  final int initialVerse;
  final String langCode;
  final VoidCallback? onMemorizationChanged;

  const HifzLoopScreen({
    super.key,
    required this.surahNumber,
    this.initialVerse = 1,
    this.langCode = 'en',
    this.onMemorizationChanged,
  });

  @override
  State<HifzLoopScreen> createState() => _HifzLoopScreenState();
}

class _HifzLoopScreenState extends State<HifzLoopScreen>
    with TickerProviderStateMixin {
  late final AudioPlayer _player;
  late final AnimationController _waveController;

  // Feedback animations
  late final AnimationController _checkController;
  late final Animation<double> _checkScale;
  late final Animation<double> _checkOpacity;
  bool _showCheckmark = false;
  bool _showCompletionOverlay = false;

  // Guided walkthrough (one-time, global)
  bool _showWelcomeCard = false;
  int _walkthroughStep = 0; // 0=inactive, 1=mark★ tip, 2=tune⚙ tip
  late final AnimationController _welcomeCtrl;
  late final Animation<Offset> _welcomeSlide;

  // Surah metadata
  late int _surahNumber;
  late int _totalVerses;
  late String _surahName;
  late String _surahArabicName;

  // Current verse
  int _currentVerse = 1;

  // Text content
  Map<int, String> _arabicTexts = {};
  Map<int, String> _transliterationTexts = {};  // Roman Arabic
  Map<int, String> _translationTexts = {};       // User's selected language

  // Word-by-word highlighting
  // verseNumber → list of [wordIndex(1-based), startMs, endMs]
  Map<int, List<List<int>>> _wordTimings = {};
  int _activeWordIndex = -1;   // 1-based; -1 = none
  StreamSubscription<Duration>? _positionSub;

  // Memorization state
  Set<int> _memorized = {};

  // Loop state
  int _loopCount = 0;         // how many times current verse has played
  int _loopsPerVerse = 3;     // setting: 1–10
  bool _autoAdvance = true;

  // Playback state
  bool _isPlaying = false;
  bool _isLoading = false;
  bool _showSettings = false;
  double _speed = 1.0;

  // Data loading
  bool _textLoading = true;

  @override
  void initState() {
    super.initState();
    _surahNumber = widget.surahNumber;
    _currentVerse = widget.initialVerse;

    final surah = kSurahs[_surahNumber - 1];
    _totalVerses = surah.verses;
    _surahName = surah.nameTransliteration;
    _surahArabicName = surah.nameArabic;

    _player = AudioPlayer();
    _waveController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 800),
    );
    _checkController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    _checkScale = Tween<double>(begin: 0.0, end: 1.4).animate(
      CurvedAnimation(parent: _checkController, curve: Curves.elasticOut),
    );
    _checkOpacity = Tween<double>(begin: 1.0, end: 0.0).animate(
      CurvedAnimation(
        parent: _checkController,
        curve: const Interval(0.55, 1.0, curve: Curves.easeOut),
      ),
    );
    _checkController.addStatusListener((status) {
      if (status == AnimationStatus.completed && mounted) {
        setState(() => _showCheckmark = false);
        _checkController.reset();
      }
    });

    _welcomeCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 350),
    );
    _welcomeSlide = Tween<Offset>(
      begin: const Offset(0, 1),
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: _welcomeCtrl, curve: Curves.easeOutCubic));

    _player.playerStateStream.listen(_onPlayerState);
    _positionSub = _player.positionStream.listen(_onPosition);
    _loadPrefs();
    _loadTexts();
    _loadMemorized();
    _checkWalkthrough();
  }

  Future<void> _loadPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    if (mounted) {
      setState(() {
        _loopsPerVerse = prefs.getInt('hifz_loops_per_verse') ?? 3;
        _autoAdvance = prefs.getBool('hifz_auto_advance') ?? true;
        _speed = prefs.getDouble('hifz_speed') ?? 1.0;
      });
    }
  }

  Future<void> _savePrefs() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('hifz_loops_per_verse', _loopsPerVerse);
    await prefs.setBool('hifz_auto_advance', _autoAdvance);
    await prefs.setDouble('hifz_speed', _speed);
  }

  /// Load Arabic text + transliteration from alquran.cloud API,
  /// and translation from the bundled asset for the selected language.
  Future<void> _loadTexts() async {
    if (!mounted) return;
    setState(() => _textLoading = true);

    // Load translation from bundled asset (selected language, fallback 'en')
    final langCode = widget.langCode;
    final assetLang = langCode;
    try {
      final raw =
          await rootBundle.loadString('assets/translations/$assetLang.json');
      final Map<String, dynamic> data = json.decode(raw);
      final surahData = data[_surahNumber.toString()];
      if (surahData is Map) {
        final Map<int, String> trans = {};
        for (final entry in surahData.entries) {
          final v = int.tryParse(entry.key.toString());
          if (v != null) trans[v] = entry.value.toString();
        }
        if (mounted) setState(() => _translationTexts = trans);
      }
    } catch (_) {
      // Fallback to English if the selected language asset is missing
      try {
        final raw =
            await rootBundle.loadString('assets/translations/en.json');
        final Map<String, dynamic> data = json.decode(raw);
        final surahData = data[_surahNumber.toString()];
        if (surahData is Map) {
          final Map<int, String> trans = {};
          for (final entry in surahData.entries) {
            final v = int.tryParse(entry.key.toString());
            if (v != null) trans[v] = entry.value.toString();
          }
          if (mounted) setState(() => _translationTexts = trans);
        }
      } catch (_) {}
    }

    // Load Arabic text + transliteration from alquran.cloud (two editions in one call)
    try {
      final url =
          'https://api.alquran.cloud/v1/surah/$_surahNumber/editions/quran-uthmani,en.transliteration';
      final res = await http
          .get(Uri.parse(url))
          .timeout(const Duration(seconds: 12));
      if (res.statusCode == 200) {
        final decoded = json.decode(res.body);
        final editions = decoded['data'] as List?;
        if (editions != null && editions.length >= 2) {
          final Map<int, String> arabic = {};
          for (final ayah in (editions[0]['ayahs'] as List? ?? [])) {
            final v = ayah['numberInSurah'] as int?;
            final text = ayah['text'] as String?;
            // Same edition as the reader, so it carries the same Basmala
            // prefixed to verse 1 — which is worse here, where a verse is
            // being memorised word for word.
            if (v != null && text != null) {
              arabic[v] = cleanArabic(stripOpeningBasmala(text, v));
            }
          }
          final Map<int, String> translit = {};
          for (final ayah in (editions[1]['ayahs'] as List? ?? [])) {
            final v = ayah['numberInSurah'] as int?;
            final text = ayah['text'] as String?;
            if (v != null && text != null) translit[v] = text;
          }
          if (mounted) {
            setState(() {
              _arabicTexts = arabic;
              _transliterationTexts = translit;
            });
          }
        }
      }
    } catch (_) {}

    // Load word-level timing from qurancdn
    // Response: one entry per surah with verse_timings[].segments
    // Segment format: [wordPos(1-based), absStartMs, absEndMs] — absolute in surah file.
    // Subtract each verse's timestamp_from to get per-verse relative ms.
    try {
      final timingUrl =
          'https://api.qurancdn.com/api/qdc/audio/reciters/7/audio_files?chapter=$_surahNumber&segments=true';
      final timingRes = await http
          .get(Uri.parse(timingUrl))
          .timeout(const Duration(seconds: 10));
      if (timingRes.statusCode == 200) {
        final decoded = json.decode(timingRes.body);
        final audioFiles = decoded['audio_files'] as List?;
        if (audioFiles != null && audioFiles.isNotEmpty) {
          final verseTimings = audioFiles[0]['verse_timings'] as List?;
          if (verseTimings != null) {
            final Map<int, List<List<int>>> timings = {};
            for (final vt in verseTimings) {
              final verseKey = vt['verse_key'] as String?;
              final timestampFrom =
                  (vt['timestamp_from'] as num?)?.toInt() ?? 0;
              final segments = vt['segments'] as List?;
              if (verseKey == null || segments == null) continue;
              final parts = verseKey.split(':');
              if (parts.length != 2) continue;
              final v = int.tryParse(parts[1]);
              if (v == null) continue;
              // Convert absolute → per-verse relative, skip malformed entries
              final List<List<int>> parsed = [];
              for (final s in segments) {
                final seg = s as List;
                if (seg.length < 3) continue; // skip malformed
                final wordPos = (seg[0] as num).toInt();
                final startMs =
                    ((seg[1] as num).toInt() - timestampFrom).clamp(0, 999999);
                final endMs =
                    ((seg[2] as num).toInt() - timestampFrom).clamp(0, 999999);
                parsed.add([wordPos, startMs, endMs]);
              }
              if (parsed.isNotEmpty) timings[v] = parsed;
            }
            if (mounted) setState(() => _wordTimings = timings);
          }
        }
      }
    } catch (e) {
      debugPrint('[Hifz] word timing error: $e');
    }

    if (mounted) {
      setState(() => _textLoading = false);
      // Auto-play first verse once texts are loaded
      await _playCurrentVerse();
    }
  }

  Future<void> _loadMemorized() async {
    final prefs = await SharedPreferences.getInstance();
    final Set<int> mem = {};
    for (int v = 1; v <= _totalVerses; v++) {
      if (prefs.getBool('hifz_ayah_${_surahNumber}_$v') == true) {
        mem.add(v);
      }
    }
    if (mounted) setState(() => _memorized = mem);
  }

  Future<void> _checkWalkthrough() async {
    final prefs = await SharedPreferences.getInstance();
    final done = prefs.getBool('hifz_walkthrough_done') ?? false;
    if (done || !mounted) return;
    await Future.delayed(const Duration(milliseconds: 400));
    if (!mounted) return;
    setState(() => _showWelcomeCard = true);
    _welcomeCtrl.forward();
  }

  Future<void> _onWalkthroughBegin() async {
    await _welcomeCtrl.reverse();
    if (!mounted) return;
    setState(() {
      _showWelcomeCard = false;
      _walkthroughStep = 1;
    });
  }

  Future<void> _nextWalkthroughStep() async {
    if (_walkthroughStep == 1) {
      setState(() => _walkthroughStep = 2);
    } else if (_walkthroughStep == 2) {
      setState(() => _walkthroughStep = 0);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('hifz_walkthrough_done', true);
    }
  }

  void _onPosition(Duration pos) {
    if (!mounted) return;
    final ms = pos.inMilliseconds;
    final timings = _wordTimings[_currentVerse];
    if (timings == null) return;
    int newIndex = -1;
    for (final seg in timings) {
      if (ms >= seg[1] && ms < seg[2]) {
        newIndex = seg[0]; // 1-based
        break;
      }
    }
    if (newIndex != _activeWordIndex) {
      setState(() => _activeWordIndex = newIndex);
    }
  }

  void _onPlayerState(PlayerState state) {
    if (!mounted) return;
    final playing = state.playing;
    final completed = state.processingState == ProcessingState.completed;
    setState(() => _isPlaying = playing);

    if (playing) {
      _waveController.repeat(reverse: true);
    } else {
      _waveController.stop();
    }

    if (completed) {
      _onVerseCompleted();
    }
  }

  Future<void> _onVerseCompleted() async {
    await _recordRep();
    final newLoopCount = _loopCount + 1;
    if (_autoAdvance && newLoopCount >= _loopsPerVerse) {
      setState(() => _loopCount = 0);
      if (_currentVerse < _totalVerses) {
        await _goToVerse(_currentVerse + 1);
      } else {
        // End of surah
        await _player.stop();
        if (mounted) setState(() => _isPlaying = false);
      }
    } else {
      setState(() => _loopCount = newLoopCount);
      // Replay current verse
      await _player.seek(Duration.zero);
      await _player.play();
    }
  }

  Future<void> _recordRep() async {
    final prefs = await SharedPreferences.getInstance();
    final today = _todayKey();
    final key = 'hifz_reps_$today';
    final current = prefs.getInt(key) ?? 0;
    await prefs.setInt(key, current + 1);
  }

  static String _todayKey() {
    final d = DateTime.now();
    return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  }

  /// Compute absolute verse number (1-based within full Quran).
  int _absoluteVerse(int verseNumber) {
    int offset = 0;
    for (final s in kSurahs) {
      if (s.number >= _surahNumber) break;
      offset += s.verses;
    }
    return offset + verseNumber;
  }

  String _audioUrl(int verseNumber) {
    final abs = _absoluteVerse(verseNumber);
    return 'https://cdn.islamic.network/quran/audio/128/ar.alafasy/$abs.mp3';
  }

  Future<void> _playCurrentVerse() async {
    if (!mounted) return;
    setState(() => _isLoading = true);
    try {
      // just_audio_background requires AudioSource.uri with a MediaItem tag;
      // plain setUrl() is silently ignored when JustAudioBackground is active.
      final source = AudioSource.uri(
        Uri.parse(_audioUrl(_currentVerse)),
        tag: MediaItem(
          id: 'hifz_${_surahNumber}_$_currentVerse',
          title: L.of(context).hifzLoopMediaTitle(_surahName, _currentVerse),
          artist: 'Mishary Rashid Alafasy',
          album: L.of(context).hifzLoopMediaAlbum,
        ),
      );
      await _player.setAudioSource(source);
      await _player.setSpeed(_speed);
      await _player.play();
    } catch (e) {
      debugPrint('[Hifz] audio error: $e');
    }
    if (mounted) setState(() => _isLoading = false);
  }

  Future<void> _goToVerse(int verse) async {
    if (verse < 1 || verse > _totalVerses) return;
    setState(() {
      _currentVerse = verse;
      _loopCount = 0;
      _activeWordIndex = -1;
    });
    await _playCurrentVerse();
  }

  Future<void> _togglePlayPause() async {
    if (_isPlaying) {
      await _player.pause();
    } else {
      if (_player.processingState == ProcessingState.completed) {
        await _player.seek(Duration.zero);
      }
      await _player.play();
    }
  }

  Future<void> _toggleMemorized() async {
    final prefs = await SharedPreferences.getInstance();
    final key = 'hifz_ayah_${_surahNumber}_$_currentVerse';
    final newVal = !_memorized.contains(_currentVerse);
    await prefs.setBool(key, newVal);
    setState(() {
      if (newVal) {
        _memorized.add(_currentVerse);
      } else {
        _memorized.remove(_currentVerse);
      }
    });

    if (newVal) {
      // Checkmark burst animation
      setState(() => _showCheckmark = true);
      _checkController.forward(from: 0);

      // Check surah completion
      if (_memorized.length == _totalVerses) {
        await Future.delayed(const Duration(milliseconds: 700));
        if (mounted) setState(() => _showCompletionOverlay = true);
      }
    }

    widget.onMemorizationChanged?.call();
  }

  @override
  void dispose() {
    _positionSub?.cancel();
    _player.dispose();
    _waveController.dispose();
    _checkController.dispose();
    _welcomeCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isMemorized = _memorized.contains(_currentVerse);
    final arabicText = _arabicTexts[_currentVerse];
    final transliterationText = _transliterationTexts[_currentVerse];
    final translationText = _translationTexts[_currentVerse];

    return Scaffold(
      backgroundColor: context.bg,
      appBar: AppBar(
        backgroundColor: context.bg,
        elevation: 0,
        leading: IconButton(
          icon: QIcon.back(size: 22, color: context.textDim),
          onPressed: () => Navigator.pop(context),
        ),
        title: Column(
          children: [
            Text(
              _surahName,
              style: TextStyle(
                color: context.text,
                fontSize: 15,
                fontFamily: 'serif',
                fontWeight: FontWeight.w600,
              ),
            ),
            Text(
              L.of(context)
                  .hifzLoopMemorizedOfTotal(_memorized.length, _totalVerses),
              style: TextStyle(
                color: context.textDim,
                fontSize: 11,
              ),
            ),
          ],
        ),
        centerTitle: true,
        actions: [
          IconButton(
            icon: Icon(
              Icons.tune_rounded,
              color: _showSettings ? AppColors.gold : context.textDim,
              size: 22,
            ),
            onPressed: () => setState(() => _showSettings = !_showSettings),
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Divider(height: 1, color: context.border),
        ),
      ),
      body: Stack(
        children: [
          Column(
            children: [
              if (_showSettings) _buildSettingsPanel(),
              Expanded(child: _buildContent(arabicText, transliterationText, translationText, isMemorized)),
              _buildControls(isMemorized),
            ],
          ),
          if (_showCheckmark) _buildCheckmarkBurst(),
          if (_showWelcomeCard) _buildWelcomeOverlay(),
          if (_walkthroughStep == 1) _buildMarkTooltip(),
          if (_walkthroughStep == 2) _buildRepeatTooltip(),
          if (_showCompletionOverlay) _buildCompletionOverlay(),
        ],
      ),
    );
  }

  // ── Walkthrough: welcome card ─────────────────────────────────────────────────
  Widget _buildWelcomeOverlay() {
    return Positioned.fill(
      child: Material(
        color: Colors.black.withOpacity(0.45),
        child: Align(
          alignment: Alignment.bottomCenter,
          child: SlideTransition(
            position: _welcomeSlide,
            child: Container(
              margin: const EdgeInsets.all(16),
              padding: const EdgeInsets.fromLTRB(22, 18, 22, 20),
              decoration: BoxDecoration(
                color: context.isDark ? const Color(0xFF1E1608) : const Color(0xFFF9F3E8),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: AppColors.gold.withOpacity(0.3)),
                boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 24, offset: Offset(0, -8))],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 36, height: 4,
                      margin: const EdgeInsets.only(bottom: 14),
                      decoration: BoxDecoration(
                        color: AppColors.gold.withOpacity(0.3),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  Text(L.of(context).hifzLoopWalkthroughTitle,
                    style: TextStyle(
                      fontFamily: 'serif', fontSize: 17, fontWeight: FontWeight.w700,
                      color: context.text,
                    ),
                  ),
                  const SizedBox(height: 14),
                  _walkthroughTip(Icons.star_border_rounded,
                      L.of(context).hifzLoopTipMark),
                  const SizedBox(height: 8),
                  _walkthroughTip(Icons.repeat_one_rounded,
                      L.of(context).hifzLoopTipAutoLoop),
                  const SizedBox(height: 8),
                  _walkthroughTip(Icons.tune_rounded,
                      L.of(context).hifzLoopTipTune),
                  const SizedBox(height: 20),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: _textLoading ? context.surface2 : AppColors.gold,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        elevation: 0,
                        disabledBackgroundColor: context.surface2,
                      ),
                      onPressed: _textLoading ? null : _onWalkthroughBegin,
                      child: _textLoading
                          ? Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                SizedBox(
                                  width: 14, height: 14,
                                  child: CircularProgressIndicator(
                                    color: context.textDim, strokeWidth: 2),
                                ),
                                const SizedBox(width: 10),
                                Text(L.of(context).hifzLoopLoadingVerse,
                                  style: TextStyle(fontSize: 14, color: context.textDim,
                                    fontFamily: 'sans-serif'),
                                ),
                              ],
                            )
                          : Text(L.of(context).hifzLoopStartMemorizing,
                              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600,
                                fontFamily: 'sans-serif')),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _walkthroughTip(IconData icon, String text) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 1),
          child: Icon(icon, color: AppColors.gold, size: 16),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(text,
            style: TextStyle(fontSize: 13, color: context.textDim,
              fontFamily: 'sans-serif', height: 1.4),
          ),
        ),
      ],
    );
  }

  // ── Walkthrough: step 1 — mark ★ tooltip ─────────────────────────────────────
  Widget _buildMarkTooltip() {
    return Positioned.fill(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _nextWalkthroughStep,
        child: Stack(
          children: [
            Positioned(
              bottom: 148,
              right: 16,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      color: AppColors.gold,
                      borderRadius: BorderRadius.circular(12),
                      boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 8, offset: Offset(0, 3))],
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        // Dark on gold, not white: white on #CBA830 is a
                        // 2.29:1 contrast ratio and the secondary line was
                        // 1.47:1, well under the 4.5:1 floor. Dark text on the
                        // same gold is 7.13:1.
                        Text(L.of(context).hifzLoopTooltipMark,
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: AppColors.deepText, fontSize: 12,
                            fontWeight: FontWeight.w600, fontFamily: 'sans-serif', height: 1.4),
                        ),
                        const SizedBox(height: 4),
                        Text(L.of(context).hifzLoopTapToContinue,
                          style: TextStyle(color: AppColors.deepText.withOpacity(0.75),
                            fontSize: 10, fontFamily: 'sans-serif'),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(right: 28),
                    child: Icon(Icons.arrow_drop_down_rounded, color: AppColors.gold, size: 30),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── Walkthrough: step 2 — tune ⚙ tooltip ─────────────────────────────────────
  Widget _buildRepeatTooltip() {
    return Positioned.fill(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _nextWalkthroughStep,
        child: Stack(
          children: [
            Positioned(
              top: 4,
              right: 8,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(right: 14),
                    child: Icon(Icons.arrow_drop_up_rounded, color: AppColors.gold, size: 30),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      color: AppColors.gold,
                      borderRadius: BorderRadius.circular(12),
                      boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 8, offset: Offset(0, 3))],
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Text(L.of(context).hifzLoopTooltipRepeats,
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: AppColors.deepText, fontSize: 12,
                            fontWeight: FontWeight.w600, fontFamily: 'sans-serif', height: 1.4),
                        ),
                        const SizedBox(height: 4),
                        Text(L.of(context).hifzLoopTapToDismiss,
                          style: TextStyle(color: AppColors.deepText.withOpacity(0.75),
                            fontSize: 10, fontFamily: 'sans-serif'),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── Checkmark burst ───────────────────────────────────────────────────────────
  Widget _buildCheckmarkBurst() {
    return Positioned.fill(
      child: IgnorePointer(
        child: Center(
          child: AnimatedBuilder(
            animation: _checkController,
            builder: (_, __) => Opacity(
              opacity: _checkOpacity.value,
              child: Transform.scale(
                scale: _checkScale.value,
                child: Container(
                  width: 84,
                  height: 84,
                  decoration: BoxDecoration(
                    color: const Color(0xFF2E9B5E),
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF2E9B5E).withOpacity(0.4),
                        blurRadius: 20,
                        spreadRadius: 4,
                      ),
                    ],
                  ),
                  child: const Icon(Icons.check_rounded,
                      color: Colors.white, size: 48),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ── Surah completion overlay ──────────────────────────────────────────────────
  Widget _buildCompletionOverlay() {
    return Positioned.fill(
      child: GestureDetector(
        onTap: () => setState(() => _showCompletionOverlay = false),
        child: Container(
          color: Colors.black.withOpacity(0.65),
          child: Center(
            child: GestureDetector(
              onTap: () {}, // prevent dismiss on card tap
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 32),
                padding: const EdgeInsets.all(28),
                decoration: BoxDecoration(
                  color: context.surface,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: AppColors.gold.withOpacity(0.4)),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Gold star icon
                    Container(
                      width: 64,
                      height: 64,
                      decoration: BoxDecoration(
                        color: AppColors.gold.withOpacity(0.15),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.star_rounded,
                          color: AppColors.gold, size: 36),
                    ),
                    const SizedBox(height: 16),

                    // Masha Allah in Arabic
                    const Text(
                      'مَا شَاءَ اللَّهُ',
                      style: TextStyle(
                        fontFamily: 'Scheherazade',
                        fontSize: 28,
                        color: AppColors.gold,
                      ),
                      textAlign: TextAlign.center,
                      textDirection: TextDirection.rtl,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      L.of(context).hifzLoopMashaAllah,
                      style: TextStyle(
                        color: context.text,
                        fontSize: 20,
                        fontFamily: 'serif',
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 12),

                    // Surah name
                    Text(
                      L.of(context).hifzLoopYouHaveMemorized,
                      style: TextStyle(color: context.textDim, fontSize: 13),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _surahName,
                      style: TextStyle(
                        color: context.text,
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      _surahArabicName,
                      style: const TextStyle(
                        fontFamily: 'Scheherazade',
                        fontSize: 20,
                        color: AppColors.gold,
                      ),
                      textDirection: TextDirection.rtl,
                    ),
                    const SizedBox(height: 16),

                    // Quran quote
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: context.surface2,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        L.of(context).hifzLoopQuranQuote,
                        style: TextStyle(
                          color: context.textDim,
                          fontSize: 12,
                          fontStyle: FontStyle.italic,
                          height: 1.5,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ),
                    const SizedBox(height: 8),

                    // Stats
                    Text(
                      L.of(context).hifzLoopVersesMemorizedOfTotal(
                          _memorized.length, _totalVerses),
                      style: TextStyle(color: context.textDim, fontSize: 11),
                    ),
                    const SizedBox(height: 20),

                    // Dismiss button
                    GestureDetector(
                      onTap: () =>
                          setState(() => _showCompletionOverlay = false),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 32, vertical: 12),
                        decoration: BoxDecoration(
                          color: AppColors.gold,
                          borderRadius: BorderRadius.circular(24),
                        ),
                        child: Text(
                          L.of(context).hifzLoopAlhamdulillah,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                            fontSize: 14,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSettingsPanel() {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      color: context.surface,
      child: Column(
        children: [
          Divider(height: 1, color: context.border),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            child: Column(
              children: [
                // Loops per verse
                Row(
                  children: [
                    Icon(Icons.repeat_rounded,
                        size: 18, color: context.textDim),
                    const SizedBox(width: 8),
                    // The control group to the right is fixed width, so once
                    // the label outgrows the Spacer the row overflows.
                    // Flexible lets the label give way first.
                    Flexible(
                      child: Text(L.of(context).hifzLoopRepeatsPerVerse,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style:
                              TextStyle(color: context.text, fontSize: 13)),
                    ),
                    const Spacer(),
                    Row(
                      children: [
                        _iconBtn(Icons.remove, L.of(context).hifzLoopFewerRepeats, () {
                          if (_loopsPerVerse > 1) {
                            setState(() => _loopsPerVerse--);
                            _savePrefs();
                          }
                        }),
                        SizedBox(
                          width: 32,
                          child: Text(
                            L.of(context)
                                .hifzLoopRepeatsValue(_loopsPerVerse),
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: AppColors.gold,
                              fontWeight: FontWeight.w700,
                              fontSize: 14,
                            ),
                          ),
                        ),
                        _iconBtn(Icons.add, L.of(context).hifzLoopMoreRepeats, () {
                          if (_loopsPerVerse < 10) {
                            setState(() => _loopsPerVerse++);
                            _savePrefs();
                          }
                        }),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                // Auto-advance
                Row(
                  children: [
                    Icon(Icons.skip_next_rounded,
                        size: 18, color: context.textDim),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(L.of(context).hifzLoopAutoAdvance,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style:
                              TextStyle(color: context.text, fontSize: 13)),
                    ),
                    const Spacer(),
                    Switch(
                      value: _autoAdvance,
                      onChanged: (v) {
                        setState(() => _autoAdvance = v);
                        _savePrefs();
                      },
                      activeColor: AppColors.gold,
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                // Playback speed
                Row(
                  children: [
                    Icon(Icons.speed_rounded,
                        size: 18, color: context.textDim),
                    const SizedBox(width: 8),
                    // Tightest of the three: five speed chips sit to the
                    // right, and "Geschwindigkeit" is three times the width
                    // of "Speed".
                    Flexible(
                      child: Text(L.of(context).hifzLoopSpeed,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style:
                              TextStyle(color: context.text, fontSize: 13)),
                    ),
                    const Spacer(),
                    Wrap(
                      spacing: 6,
                      children: [0.5, 0.75, 1.0, 1.25, 1.5]
                          .map((s) => GestureDetector(
                                onTap: () async {
                                  setState(() => _speed = s);
                                  await _player.setSpeed(s);
                                  _savePrefs();
                                },
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 4),
                                  decoration: BoxDecoration(
                                    color: _speed == s
                                        ? AppColors.gold
                                        : context.surface2,
                                    borderRadius:
                                        BorderRadius.circular(6),
                                    border: Border.all(
                                        color: _speed == s
                                            ? AppColors.gold
                                            : context.border),
                                  ),
                                  child: Text(
                                    L.of(context)
                                        .hifzLoopSpeedValue(s.toString()),
                                    style: TextStyle(
                                      color: _speed == s
                                          ? Colors.white
                                          : context.textDim,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ))
                          .toList(),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Divider(height: 1, color: context.border),
        ],
      ),
    );
  }

  /// A stepper button in the settings panel. The icon stays 18; only the box
  /// around it grows, because 4px of padding left a 26x26 target, well under
  /// the 48x48 Material minimum, and the button carried no label of any kind.
  Widget _iconBtn(IconData icon, String label, VoidCallback onTap) {
    return Semantics(
      button: true,
      label: label,
      onTap: onTap,
      excludeSemantics: true,
      child: Tooltip(
        message: label,
        child: GestureDetector(
          onTap: onTap,
          behavior: HitTestBehavior.opaque,
          child: Container(
            constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
            alignment: Alignment.center,
            child: Icon(icon, size: 18, color: context.textDim),
          ),
        ),
      ),
    );
  }

  Widget _buildSkeleton() {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.3, end: 0.9),
      duration: const Duration(milliseconds: 900),
      curve: Curves.easeInOut,
      builder: (ctx, opacity, _) {
        return TweenAnimationBuilder<double>(
          tween: Tween(begin: 0.9, end: 0.3),
          duration: const Duration(milliseconds: 900),
          curve: Curves.easeInOut,
          builder: (ctx2, _, __) {
            // Use AnimatedOpacity to pulse
            return Column(
              children: [
                _SkeletonBlock(
                  height: 100,
                  opacity: opacity,
                  color: context.surface,
                  borderRadius: 16,
                ),
                const SizedBox(height: 12),
                _SkeletonBlock(
                  height: 60,
                  opacity: opacity,
                  color: context.surface2,
                  borderRadius: 12,
                ),
                const SizedBox(height: 12),
                _SkeletonBlock(
                  height: 60,
                  opacity: opacity,
                  color: context.surface2,
                  borderRadius: 12,
                ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _buildContent(String? arabicText, String? transliterationText,
      String? translationText, bool isMemorized) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 8),
      child: Column(
        children: [
          // Verse number badge + surah arabic name
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                _surahArabicName,
                style: const TextStyle(
                  fontFamily: 'Scheherazade',
                  fontSize: 18,
                  color: AppColors.gold,
                ),
              ),
              const SizedBox(width: 12),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                decoration: BoxDecoration(
                  color: context.surface2,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: context.border),
                ),
                child: Text(
                  L.of(context)
                      .readerVerseOfTotal(_currentVerse, _totalVerses),
                  style: TextStyle(
                    color: context.textDim,
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),

          // Loop counter dots
          _buildLoopDots(),
          const SizedBox(height: 24),

          // Arabic text (word-by-word highlighted when timing data available)
          if (_textLoading)
            _buildSkeleton()
          else if (arabicText != null) ...[
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: context.surface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: context.border),
              ),
              child: _wordTimings.containsKey(_currentVerse)
                  ? _buildHighlightedArabic(arabicText)
                  : Text(
                      arabicText,
                      textAlign: TextAlign.right,
                      style: TextStyle(
                        fontFamily: 'Scheherazade',
                        fontSize: 28,
                        height: 1.8,
                        color: context.text,
                      ),
                    ),
            ),
            const SizedBox(height: 12),
          ],

          // Roman Arabic transliteration
          if (!_textLoading && transliterationText != null) ...[
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: context.surface2,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: context.border),
              ),
              child: Text(
                transliterationText,
                style: TextStyle(
                  color: context.textDim,
                  fontSize: 13,
                  fontStyle: FontStyle.italic,
                  height: 1.6,
                ),
              ),
            ),
            const SizedBox(height: 10),
          ],

          // Translation (selected language)
          if (!_textLoading && translationText != null) ...[
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: context.surface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: context.border),
              ),
              child: Text(
                translationText,
                style: TextStyle(
                  color: context.text,
                  fontSize: 13,
                  height: 1.6,
                ),
              ),
            ),
            const SizedBox(height: 12),
          ],

          // Memorized indicator
          if (isMemorized)
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.star_rounded, color: AppColors.gold, size: 16),
                const SizedBox(width: 4),
                Text(
                  L.of(context).hifzLoopMemorized,
                  style: TextStyle(
                    color: AppColors.gold,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          const SizedBox(height: 16),
        ],
      ),
    );
  }

  /// Renders Arabic verse as a right-aligned Wrap of individually coloured words.
  /// The word at [_activeWordIndex] (1-based) is highlighted in gold.
  Widget _buildHighlightedArabic(String arabicText) {
    final words = arabicText.split(' ');
    return Wrap(
      alignment: WrapAlignment.end,
      textDirection: TextDirection.rtl,
      spacing: 2,
      runSpacing: 6,
      children: words.asMap().entries.map((entry) {
        final wordPos = entry.key + 1; // convert to 1-based
        final word = entry.value;
        final isActive = wordPos == _activeWordIndex;
        return AnimatedDefaultTextStyle(
          duration: const Duration(milliseconds: 120),
          style: TextStyle(
            fontFamily: 'Scheherazade',
            fontSize: 28,
            height: 1.8,
            color: isActive ? AppColors.gold : context.text,
            fontWeight: isActive ? FontWeight.w700 : FontWeight.normal,
          ),
          child: Text(word, textDirection: TextDirection.rtl),
        );
      }).toList(),
    );
  }

  Widget _buildLoopDots() {
    final completed = _loopCount;
    final total = _loopsPerVerse;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: List.generate(total, (i) {
        final done = i < completed;
        final active = i == completed && _isPlaying;
        return AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          margin: const EdgeInsets.symmetric(horizontal: 3),
          width: active ? 18 : 10,
          height: 10,
          decoration: BoxDecoration(
            color: done
                ? AppColors.gold
                : active
                    ? AppColors.gold.withOpacity(0.6)
                    : context.border,
            borderRadius: BorderRadius.circular(5),
          ),
        );
      }),
    );
  }

  Widget _buildControls(bool isMemorized) {
    return Container(
      decoration: BoxDecoration(
        color: context.surface,
        border: Border(top: BorderSide(color: context.border)),
      ),
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Navigation + play
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              // Previous verse
              _controlBtn(
                icon: Icons.skip_previous_rounded,
                size: 32,
                label: L.of(context).hifzLoopPreviousVerse,
                color: _currentVerse > 1 ? context.textDim : context.border,
                onTap: _currentVerse > 1
                    ? () async {
                        setState(() => _loopCount = 0);
                        await _goToVerse(_currentVerse - 1);
                      }
                    : null,
              ),

              // Replay current
              _controlBtn(
                icon: Icons.replay_rounded,
                size: 28,
                label: L.of(context).hifzLoopReplayVerse,
                color: context.textDim,
                onTap: () async {
                  setState(() => _loopCount = 0);
                  await _player.seek(Duration.zero);
                  await _player.play();
                },
              ),

              // Play / pause
              GestureDetector(
                onTap: _isLoading ? null : _togglePlayPause,
                child: Container(
                  width: 64,
                  height: 64,
                  decoration: BoxDecoration(
                    color: AppColors.gold,
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: AppColors.gold.withOpacity(0.3),
                        blurRadius: 12,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: _isLoading
                      ? const Padding(
                          padding: EdgeInsets.all(18),
                          child: CircularProgressIndicator(
                              color: Colors.white, strokeWidth: 2),
                        )
                      : Icon(
                          _isPlaying
                              ? Icons.pause_rounded
                              : Icons.play_arrow_rounded,
                          color: Colors.white,
                          size: 34,
                        ),
                ),
              ),

              // Memorize toggle
              GestureDetector(
                onTap: _toggleMemorized,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      isMemorized
                          ? Icons.star_rounded
                          : Icons.star_border_rounded,
                      color: isMemorized ? AppColors.gold : context.textDim,
                      size: 28,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      isMemorized
                          ? L.of(context).hifzLoopMemorizedShort
                          : L.of(context).hifzLoopMarkShort,
                      style: TextStyle(
                        color: isMemorized
                            ? AppColors.gold
                            : context.textDim,
                        fontSize: 9,
                      ),
                    ),
                  ],
                ),
              ),

              // Next verse
              _controlBtn(
                icon: Icons.skip_next_rounded,
                size: 32,
                label: L.of(context).hifzLoopNextVerse,
                color: _currentVerse < _totalVerses
                    ? context.textDim
                    : context.border,
                onTap: _currentVerse < _totalVerses
                    ? () async {
                        setState(() => _loopCount = 0);
                        await _goToVerse(_currentVerse + 1);
                      }
                    : null,
              ),
            ],
          ),
          const SizedBox(height: 4),
          // Progress bar
          _buildProgressBar(),
        ],
      ),
    );
  }

  Widget _buildProgressBar() {
    final memorizedCount = _memorized.length;
    final pct = _totalVerses > 0 ? memorizedCount / _totalVerses : 0.0;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: pct,
              minHeight: 4,
              backgroundColor: context.border,
              valueColor:
                  const AlwaysStoppedAnimation<Color>(AppColors.gold),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            L.of(context).hifzLoopProgressInSurah(
                memorizedCount, _totalVerses, _surahName),
            style: TextStyle(color: context.textDim, fontSize: 10),
          ),
        ],
      ),
    );
  }

  /// A transport control. These were a bare [Icon] inside a [GestureDetector],
  /// so the tap target was exactly the glyph — 28px for replay — and none of
  /// them announced itself to a screen reader or offered a tooltip.
  Widget _controlBtn({
    required IconData icon,
    required double size,
    required Color color,
    required String label,
    VoidCallback? onTap,
  }) {
    final button = GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Icon(icon, size: size, color: color),
      ),
    );
    // A disabled control is not announced as a button and gets no tooltip:
    // there is nothing to press.
    if (onTap == null) return button;
    return Semantics(
      button: true,
      label: label,
      onTap: onTap,
      excludeSemantics: true,
      child: Tooltip(message: label, child: button),
    );
  }
}

// ── Skeleton shimmer block ────────────────────────────────────────────────────
class _SkeletonBlock extends StatefulWidget {
  final double height;
  final double opacity;
  final Color color;
  final double borderRadius;

  const _SkeletonBlock({
    required this.height,
    required this.opacity,
    required this.color,
    this.borderRadius = 8,
  });

  @override
  State<_SkeletonBlock> createState() => _SkeletonBlockState();
}

class _SkeletonBlockState extends State<_SkeletonBlock>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double> _anim;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..repeat(reverse: true);
    _anim = Tween<double>(begin: 0.3, end: 0.85).animate(
      CurvedAnimation(parent: _ctrl, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _anim,
      builder: (_, __) => Container(
        width: double.infinity,
        height: widget.height,
        decoration: BoxDecoration(
          color: widget.color.withOpacity(_anim.value),
          borderRadius: BorderRadius.circular(widget.borderRadius),
          border: Border.all(
            color: AppColors.gold.withOpacity(_anim.value * 0.2),
          ),
        ),
      ),
    );
  }
}
