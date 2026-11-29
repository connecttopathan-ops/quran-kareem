import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../l10n/ui_locales.dart';
import '../models/language.dart';
import '../services/tafsir_service.dart';

// Reading themes
enum ReaderTheme { warm, paper, dark }

// Reading modes
enum ReadingMode { list, page, focus }

class AppState extends ChangeNotifier {
  // ── Language ────────────────────────────────────────────────────
  /// Which Quran *translation* is shown. One of the 46 codes in `kLanguages`.
  String _langCode = 'en';

  /// Which language the *interface* is in. Deliberately independent of
  /// [_langCode] — reading an Urdu translation with an English interface is a
  /// normal thing to want. Holds either [kSystemUiLocale] or a code from
  /// `kUiLocales`.
  String _uiLangCode = kSystemUiLocale;

  /// Which language *tafsir* is shown in. A third independent choice, because
  /// tafsir exists in far fewer languages than the translations do — there is
  /// no German or Portuguese tafsir at all. Holds either
  /// [kTafsirFollowTranslation] or a code from `kTafsirLangs`.
  String _tafsirLangCode = kTafsirFollowTranslation;

  // ── Display ─────────────────────────────────────────────────────
  bool _isDarkMode = false;        // app-level dark mode
  // The reader theme the user picked in reader settings. Only consulted
  // directly once _readerThemePicked is true; until then the reader follows
  // the app-level dark mode instead. See [readerTheme].
  ReaderTheme _readerTheme = ReaderTheme.warm;
  bool _readerThemePicked = false;

  // ── Text sizes ──────────────────────────────────────────────────
  double _arabicFontSize   = 24.0; // range 16–40
  double _translitFontSize = 13.0; // range 10–22
  double _translationFontSize = 14.0; // range 10–22

  // ── Visibility toggles ──────────────────────────────────────────
  bool _showTranslit    = true;
  bool _showTranslation = true;

  // ── Reading ─────────────────────────────────────────────────────
  ReadingMode _readingMode = ReadingMode.list;
  bool _keepScreenOn = true;

  // ── Display reading mode (1=translation, 2=arabic+trans, 3=arabic+translit+trans)
  int _displayReadingMode = 1;
  bool _displayReadingModeSet = false;
  double _readingFontSize = 14.0;  // translation font size, range 12–20
  bool _swipeEnabled = true;
  bool _showSurahHints = true;

  // ── First-run hints on the verse action row ─────────────────────
  // The tafsir and play buttons are bare icons, so a new reader has no way
  // to tell what they do. Each carries its word until it has been used once,
  // and in any case no longer than [_kVerseHintMaxOpens] openings of the
  // reader, so a reader who never taps them is not nagged forever.
  static const int _kVerseHintMaxOpens = 3;
  bool _verseHintTafsirUsed = false;
  bool _verseHintPlayUsed = false;
  int _verseHintOpens = 0;

  // ── Stats & Continue Reading ────────────────────────────────────
  int _dayStreak = 0;
  int _surahsRead = 0;
  int _versesRead = 0;
  int _lastSurahNumber = 1;
  String _lastSurahName = 'Al-Fatihah';
  double _lastScrollOffset = 0.0;
  int _lastScrollSurah = 0;
  Set<int> _readSurahs = {};

  // ── Getters ─────────────────────────────────────────────────────
  String get langCode           => _langCode;

  /// The stored interface-language choice: either [kSystemUiLocale] or a code
  /// from `kUiLocales`. The picker binds to this; [uiLocale] is what the app
  /// actually renders in.
  String get uiLangCode         => _uiLangCode;

  /// The locale handed to `MaterialApp`, with [kSystemUiLocale] resolved
  /// against the device. Read at build time rather than cached, so a user who
  /// changes their phone's language sees the app follow on the next rebuild.
  Locale get uiLocale => Locale(
        _uiLangCode == kSystemUiLocale ? detectUiLocale() : _uiLangCode,
      );
  /// The stored tafsir-language choice: [kTafsirFollowTranslation] or a code
  /// from `kTafsirLangs`. The picker binds to this; [tafsirLang] is what is
  /// actually shown.
  String get tafsirLangCode     => _tafsirLangCode;

  /// The language tafsir is shown in, with [kTafsirFollowTranslation] resolved
  /// against [langCode] and anything without a tafsir falling back to English.
  String get tafsirLang => resolveTafsirLang(_tafsirLangCode, _langCode);

  bool   get isDarkMode         => _isDarkMode;

  /// The theme the reader should actually paint itself in.
  ///
  /// Turning on dark mode in Settings used to leave the reader bright, because
  /// the reader has a theme of its own. So app dark mode drives the reader
  /// too, right up until the reader's own theme picker is used; from then on
  /// that choice wins, in both app themes.
  ///
  /// The reader's own theme picker reads this too, so when dark mode has
  /// carried the reader into dark, "Dark" is what shows as selected — which is
  /// the honest answer, and tapping any card there makes the choice explicit.
  ReaderTheme get readerTheme =>
      _readerThemePicked ? _readerTheme : (_isDarkMode ? ReaderTheme.dark : _readerTheme);
  double get arabicFontSize     => _arabicFontSize;
  double get translitFontSize   => _translitFontSize;
  double get translationFontSize => _translationFontSize;
  bool   get showTranslit       => _showTranslit;
  bool   get showTranslation    => _showTranslation;
  ReadingMode get readingMode   => _readingMode;
  bool   get keepScreenOn       => _keepScreenOn;
  int    get displayReadingMode    => _displayReadingMode;
  bool   get displayReadingModeSet => _displayReadingModeSet;
  double get readingFontSize       => _readingFontSize;
  bool   get swipeEnabled          => _swipeEnabled;
  bool   get showSurahHints        => _showSurahHints;

  /// Whether the verse row should spell out "Tafsir" beside its icon.
  bool get showVerseTafsirHint =>
      !_verseHintTafsirUsed && _verseHintOpens <= _kVerseHintMaxOpens;

  /// Whether the verse row should spell out "Play" beside its icon.
  bool get showVersePlayHint =>
      !_verseHintPlayUsed && _verseHintOpens <= _kVerseHintMaxOpens;
  int    get dayStreak          => _dayStreak;
  int    get surahsRead         => _surahsRead;
  int    get versesRead         => _versesRead;
  int    get lastSurahNumber    => _lastSurahNumber;
  String get lastSurahName      => _lastSurahName;
  double get lastScrollOffset   => _lastScrollOffset;
  int    get lastScrollSurah    => _lastScrollSurah;

  ThemeMode get themeMode => _isDarkMode ? ThemeMode.dark : ThemeMode.light;

  Language get currentLanguage =>
      kLanguages.firstWhere((l) => l.code == _langCode,
          orElse: () => kLanguages.first);

  AppState() { _loadPrefs(); }

  Future<void> _loadPrefs() async {
    final p = await SharedPreferences.getInstance();
    _langCode            = p.getString('langCode')     ?? 'en';
    // Fall back to following the device if the stored code names an interface
    // language we no longer ship — otherwise dropping a locale would strand
    // those users on a language the generated bundle has no strings for.
    final storedUiLang   = p.getString('uiLangCode')   ?? kSystemUiLocale;
    _uiLangCode = (storedUiLang == kSystemUiLocale ||
            isSupportedUiLocale(storedUiLang))
        ? storedUiLang
        : kSystemUiLocale;
    final storedTafsir   = p.getString('tafsirLangCode') ?? kTafsirFollowTranslation;
    _tafsirLangCode = kTafsirLangs.contains(storedTafsir)
        ? storedTafsir
        : kTafsirFollowTranslation;
    _isDarkMode          = p.getBool('isDarkMode')     ?? false;
    _readerTheme         = ReaderTheme.values[p.getInt('readerTheme') ?? 0];
    // 'readerTheme' is only ever written by setReaderTheme, so an existing
    // installation that holds the key had the picker used on it at some point:
    // treat that as an explicit choice rather than overriding it on upgrade.
    _readerThemePicked   = p.getBool('readerThemePicked') ?? p.containsKey('readerTheme');
    _arabicFontSize      = p.getDouble('arabicSize')   ?? 24.0;
    _translitFontSize    = p.getDouble('translitSize') ?? 13.0;
    _translationFontSize = p.getDouble('transSize')    ?? 14.0;
    _showTranslit        = p.getBool('showTranslit')   ?? true;
    _showTranslation     = p.getBool('showTranslation')?? true;
    _readingMode         = ReadingMode.values[p.getInt('readingMode') ?? 0];
    _keepScreenOn        = p.getBool('keepScreenOn')   ?? true;
    _displayReadingMode  = p.getInt('reading_mode')    ?? 1;
    _displayReadingModeSet = p.getBool('reading_mode_set') ?? false;
    _readingFontSize     = p.getDouble('font_size')    ?? 14.0;
    _swipeEnabled        = p.getBool('swipe_enabled')  ?? true;
    _showSurahHints      = p.getBool('show_surah_hints') ?? true;
    _verseHintTafsirUsed = p.getBool('verse_hint_tafsir_used') ?? false;
    _verseHintPlayUsed   = p.getBool('verse_hint_play_used')   ?? false;
    _verseHintOpens      = p.getInt('verse_hint_opens')        ?? 0;
    _dayStreak           = p.getInt('dayStreak')       ?? 0;
    _surahsRead          = p.getInt('surahsRead')      ?? 0;
    _versesRead          = p.getInt('versesRead')      ?? 0;
    _lastSurahNumber     = p.getInt('lastSurahNumber') ?? 1;
    _lastSurahName       = p.getString('lastSurahName') ?? 'Al-Fatihah';
    _lastScrollOffset    = p.getDouble('lastScrollOffset') ?? 0.0;
    _lastScrollSurah     = p.getInt('lastScrollSurah') ?? 0;
    final readSurahsList = p.getStringList('readSurahs') ?? [];
    _readSurahs          = readSurahsList.map(int.parse).toSet();
    notifyListeners();
  }

  // ── Setters ─────────────────────────────────────────────────────
  Future<void> setLanguage(String code) async {
    _langCode = code;
    final p = await SharedPreferences.getInstance();
    await p.setString('langCode', code);
    notifyListeners();
  }

  /// Sets the interface language. Pass [kSystemUiLocale] to follow the device.
  ///
  /// Does not touch [setLanguage] — the Quran translation is a separate
  /// choice and changing one must never silently change the other.
  Future<void> setUiLanguage(String code) async {
    if (code != kSystemUiLocale && !isSupportedUiLocale(code)) return;
    _uiLangCode = code;
    final p = await SharedPreferences.getInstance();
    await p.setString('uiLangCode', code);
    notifyListeners();
  }

  /// Sets the tafsir language. Pass [kTafsirFollowTranslation] to follow the
  /// Quran translation language.
  ///
  /// Like [setUiLanguage], deliberately independent of [setLanguage]: a reader
  /// on the German translation needs a tafsir language that exists, and must
  /// not have their translation changed out from under them to get one.
  Future<void> setTafsirLanguage(String code) async {
    if (code != kTafsirFollowTranslation && !kTafsirLangs.contains(code)) return;
    _tafsirLangCode = code;
    final p = await SharedPreferences.getInstance();
    await p.setString('tafsirLangCode', code);
    notifyListeners();
  }

  Future<void> toggleDarkMode() async {
    _isDarkMode = !_isDarkMode;
    final p = await SharedPreferences.getInstance();
    await p.setBool('isDarkMode', _isDarkMode);
    notifyListeners();
  }

  Future<void> setReaderTheme(ReaderTheme theme) async {
    _readerTheme = theme;
    _readerThemePicked = true;
    final p = await SharedPreferences.getInstance();
    await p.setInt('readerTheme', theme.index);
    await p.setBool('readerThemePicked', true);
    notifyListeners();
  }

  Future<void> setArabicFontSize(double size) async {
    _arabicFontSize = size.clamp(16.0, 40.0);
    final p = await SharedPreferences.getInstance();
    await p.setDouble('arabicSize', _arabicFontSize);
    notifyListeners();
  }

  Future<void> setTranslitFontSize(double size) async {
    _translitFontSize = size.clamp(10.0, 22.0);
    final p = await SharedPreferences.getInstance();
    await p.setDouble('translitSize', _translitFontSize);
    notifyListeners();
  }

  Future<void> setTranslationFontSize(double size) async {
    _translationFontSize = size.clamp(10.0, 22.0);
    final p = await SharedPreferences.getInstance();
    await p.setDouble('transSize', _translationFontSize);
    notifyListeners();
  }

  Future<void> toggleTranslit() async {
    _showTranslit = !_showTranslit;
    final p = await SharedPreferences.getInstance();
    await p.setBool('showTranslit', _showTranslit);
    notifyListeners();
  }

  Future<void> toggleTranslation() async {
    _showTranslation = !_showTranslation;
    final p = await SharedPreferences.getInstance();
    await p.setBool('showTranslation', _showTranslation);
    notifyListeners();
  }

  Future<void> setReadingMode(ReadingMode mode) async {
    _readingMode = mode;
    final p = await SharedPreferences.getInstance();
    await p.setInt('readingMode', mode.index);
    notifyListeners();
  }

  Future<void> toggleKeepScreenOn() async {
    _keepScreenOn = !_keepScreenOn;
    final p = await SharedPreferences.getInstance();
    await p.setBool('keepScreenOn', _keepScreenOn);
    notifyListeners();
  }

  Future<void> setDisplayReadingMode(int mode) async {
    _displayReadingMode = mode.clamp(1, 3);
    final p = await SharedPreferences.getInstance();
    await p.setInt('reading_mode', _displayReadingMode);
    notifyListeners();
  }

  Future<void> setDisplayReadingModeSet(bool value) async {
    _displayReadingModeSet = value;
    final p = await SharedPreferences.getInstance();
    await p.setBool('reading_mode_set', value);
    notifyListeners();
  }

  Future<void> setReadingFontSize(double size) async {
    _readingFontSize = size.clamp(12.0, 20.0);
    final p = await SharedPreferences.getInstance();
    await p.setDouble('font_size', _readingFontSize);
    notifyListeners();
  }

  Future<void> toggleSwipeEnabled() async {
    _swipeEnabled = !_swipeEnabled;
    final p = await SharedPreferences.getInstance();
    await p.setBool('swipe_enabled', _swipeEnabled);
    notifyListeners();
  }

  Future<void> toggleShowSurahHints() async {
    _showSurahHints = !_showSurahHints;
    final p = await SharedPreferences.getInstance();
    await p.setBool('show_surah_hints', _showSurahHints);
    notifyListeners();
  }

  // ── First-run hints on the verse action row ─────────────────────

  /// Counts one opening of the reader, for ageing out the verse-row hints.
  ///
  /// Called from `ReaderScreen.initState`. Stops counting once both labels
  /// are done with, so the stored number cannot run away, and returns early
  /// rather than notifying when nothing changed.
  Future<void> noteReaderOpened() async {
    if (_verseHintTafsirUsed && _verseHintPlayUsed) return;
    if (_verseHintOpens > _kVerseHintMaxOpens) return;
    _verseHintOpens++;
    final p = await SharedPreferences.getInstance();
    await p.setInt('verse_hint_opens', _verseHintOpens);
    notifyListeners();
  }

  /// The reader has used the tafsir button, so it no longer needs its label.
  Future<void> markVerseTafsirUsed() async {
    if (_verseHintTafsirUsed) return;
    _verseHintTafsirUsed = true;
    final p = await SharedPreferences.getInstance();
    await p.setBool('verse_hint_tafsir_used', true);
    notifyListeners();
  }

  /// The reader has used the play button, so it no longer needs its label.
  Future<void> markVersePlayUsed() async {
    if (_verseHintPlayUsed) return;
    _verseHintPlayUsed = true;
    final p = await SharedPreferences.getInstance();
    await p.setBool('verse_hint_play_used', true);
    notifyListeners();
  }

  // ── Stats tracking ──────────────────────────────────────────────
  Future<void> recordAppOpen() async {
    final p = await SharedPreferences.getInstance();
    final lastOpenStr = p.getString('lastOpenDate');
    final today = DateTime.now();
    final todayStr = '${today.year}-${today.month.toString().padLeft(2, '0')}-${today.day.toString().padLeft(2, '0')}';

    if (lastOpenStr == null) {
      _dayStreak = 1;
    } else if (lastOpenStr == todayStr) {
      // Already recorded today, no change
      return;
    } else {
      final lastOpen = DateTime.tryParse(lastOpenStr);
      if (lastOpen != null) {
        final diff = today.difference(lastOpen).inDays;
        if (diff == 1) {
          _dayStreak = (_dayStreak + 1);
        } else {
          _dayStreak = 1;
        }
      } else {
        _dayStreak = 1;
      }
    }

    await p.setString('lastOpenDate', todayStr);
    await p.setInt('dayStreak', _dayStreak);
    notifyListeners();
  }

  Future<void> recordSurahOpened(int surahNumber, String surahName) async {
    _lastSurahNumber = surahNumber;
    _lastSurahName = surahName;
    if (!_readSurahs.contains(surahNumber)) {
      _readSurahs.add(surahNumber);
      _surahsRead = _readSurahs.length;
    }
    final p = await SharedPreferences.getInstance();
    await p.setInt('lastSurahNumber', surahNumber);
    await p.setString('lastSurahName', surahName);
    await p.setStringList('readSurahs', _readSurahs.map((n) => n.toString()).toList());
    await p.setInt('surahsRead', _surahsRead);
    notifyListeners();
  }

  Future<void> saveScrollOffset(int surahNumber, double offset) async {
    _lastScrollOffset = offset;
    _lastScrollSurah = surahNumber;
    final p = await SharedPreferences.getInstance();
    await p.setDouble('lastScrollOffset', offset);
    await p.setInt('lastScrollSurah', surahNumber);
  }

  Future<void> recordVerseRead() async {
    _versesRead++;
    final p = await SharedPreferences.getInstance();
    await p.setInt('versesRead', _versesRead);
    notifyListeners();
  }
}
