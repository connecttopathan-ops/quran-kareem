import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/quran_data.dart';
import '../l10n/app_localizations.dart';
import '../models/app_state.dart';
import '../models/surah.dart';
import '../models/language.dart';
import '../services/audio_service.dart';
import '../services/quran_service.dart';
import '../services/translation_service.dart';
import '../widgets/q_icons.dart';
import '../widgets/tafsir_sheet.dart';
import '../theme/app_theme.dart';
import 'reading_mode_picker_screen.dart';
import 'text_settings_screen.dart';


// ── Reader Theme Colors helper ─────────────────────────────────────────────
class _RC {
  static Color bg(ReaderTheme t) {
    switch (t) {
      case ReaderTheme.warm:  return const Color(0xFFFFFFFF);
      case ReaderTheme.paper: return const Color(0xFFFDF3E0);
      case ReaderTheme.dark:  return const Color(0xFF111111);
    }
  }
  static Color surface(ReaderTheme t) {
    switch (t) {
      case ReaderTheme.warm:  return const Color(0xFFF9F9F9);
      case ReaderTheme.paper: return const Color(0xFFF5EDD8);
      case ReaderTheme.dark:  return const Color(0xFF1A1A1A);
    }
  }
  static Color surface2(ReaderTheme t) {
    switch (t) {
      case ReaderTheme.warm:  return const Color(0xFFEEEEEE);
      case ReaderTheme.paper: return const Color(0xFFEDE3C8);
      case ReaderTheme.dark:  return const Color(0xFF131313);
    }
  }
  static Color text(ReaderTheme t) {
    switch (t) {
      case ReaderTheme.warm:  return const Color(0xFF1A1208);
      case ReaderTheme.paper: return const Color(0xFF2A1E0E);
      case ReaderTheme.dark:  return const Color(0xFFF5EDD8);
    }
  }
  static Color textDim(ReaderTheme t) {
    switch (t) {
      case ReaderTheme.warm:  return const Color(0xFF9A8060);
      case ReaderTheme.paper: return const Color(0xFF806840);
      case ReaderTheme.dark:  return const Color(0xFF706050);
    }
  }
  static Color arabic(ReaderTheme t) {
    switch (t) {
      case ReaderTheme.warm:  return const Color(0xFF1A0E00);
      case ReaderTheme.paper: return const Color(0xFF1A0E00);
      case ReaderTheme.dark:  return const Color(0xFFF0E8D4);
    }
  }
  static Color translit(ReaderTheme t) {
    switch (t) {
      case ReaderTheme.warm:  return const Color(0xFF5A4A30);
      case ReaderTheme.paper: return const Color(0xFF5A4A30);
      case ReaderTheme.dark:  return const Color(0xFF8A7A60);
    }
  }
  static Color translation(ReaderTheme t) {
    switch (t) {
      case ReaderTheme.warm:  return const Color(0xFF4A3A20);
      case ReaderTheme.paper: return const Color(0xFF4A3A20);
      case ReaderTheme.dark:  return const Color(0xFF908070);
    }
  }
  static Color border(ReaderTheme t) {
    switch (t) {
      case ReaderTheme.warm:  return const Color(0xFFD4C090);
      case ReaderTheme.paper: return const Color(0xFFD4C090);
      case ReaderTheme.dark:  return const Color(0xFF2A2010);
    }
  }
  static bool isDark(ReaderTheme t) => t == ReaderTheme.dark;
}

class ReaderScreen extends StatefulWidget {
  final Surah surah;
  const ReaderScreen({super.key, required this.surah});

  @override
  State<ReaderScreen> createState() => _ReaderScreenState();
}

class _ReaderScreenState extends State<ReaderScreen> {
  bool _isBookmarked = false;
  final ScrollController _scrollController = ScrollController();
  bool _hasRestoredScroll = false;
  final Set<int> _seenVerseNumbers = {};

  void _onVerseSeen(int verseNumber) {
    if (_seenVerseNumbers.add(verseNumber)) {
      context.read<AppState>().recordVerseRead();
    }
  }

  @override
  void initState() {
    super.initState();
    _loadContent();
    _loadBookmark();
    context.read<AppState>().recordSurahOpened(
      widget.surah.number, widget.surah.nameTransliteration);
    // Ages out the first-run labels on the verse action buttons, so a reader
    // who never taps them stops being told after a few visits.
    context.read<AppState>().noteReaderOpened();
    _checkReadingModePicker();
  }

  Future<void> _checkReadingModePicker() async {
    final prefs = await SharedPreferences.getInstance();
    final modeSet = prefs.getBool('reading_mode_set') ?? false;
    if (!modeSet && mounted) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (mounted) {
          await Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => const ReadingModePickerScreen(),
              fullscreenDialog: true,
            ),
          );
        }
      });
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _loadContent() async {
    if (!mounted) return;
    final quranService = context.read<QuranService>();
    final translService = context.read<TranslationService>();
    final appState = context.read<AppState>();
    await Future.wait([
      quranService.loadSurah(widget.surah.number, langCode: appState.langCode),
      translService.loadSurahTranslation(appState.langCode, widget.surah.number),
    ]);
    if (mounted && !_hasRestoredScroll) {
      _hasRestoredScroll = true;
      final offset = appState.lastScrollOffset;
      final savedSurah = appState.lastScrollSurah;
      if (savedSurah == widget.surah.number && offset > 0) {
        WidgetsBinding.instance.addPostFrameCallback((_) async {
          await Future.delayed(const Duration(milliseconds: 50));
          if (mounted && _scrollController.hasClients) {
            _scrollController.jumpTo(offset);
          }
        });
      }
    }
  }

  Future<void> _loadBookmark() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getBool('bookmarked_surah_${widget.surah.number}') ?? false;
    if (mounted) setState(() => _isBookmarked = saved);
  }

  Future<void> _toggleBookmark() async {
    final prefs = await SharedPreferences.getInstance();
    final newValue = !_isBookmarked;
    await prefs.setBool('bookmarked_surah_${widget.surah.number}', newValue);
    if (!mounted) return;
    setState(() => _isBookmarked = newValue);
    if (newValue) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            L.of(context).readerBookmarkSaved,
            style: const TextStyle(fontFamily: 'sans-serif', fontSize: 13),
          ),
          duration: const Duration(seconds: 2),
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        ),
      );
    }
  }

  void _goToNextSurah() {
    if (widget.surah.number >= 114) return;
    final next = kSurahs[widget.surah.number]; // 0-based index of next surah
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(builder: (_) => ReaderScreen(surah: next)),
    );
  }

  void _goToPrevSurah() {
    if (widget.surah.number <= 1) return;
    final prev = kSurahs[widget.surah.number - 2]; // 0-based index of prev surah
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(builder: (_) => ReaderScreen(surah: prev)),
    );
  }

  void _openLanguagePicker(AppState state) {
    final searchCtrl = TextEditingController();
    // Pre-scroll so the current language is roughly centred on open.
    final selIdx = kLanguages.indexWhere((l) => l.code == state.langCode);
    final scrollCtrl = ScrollController(
      initialScrollOffset:
          selIdx > 0 ? (selIdx * 58.0 - 130.0).clamp(0.0, 9999.0) : 0.0,
    );

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final query = searchCtrl.text;
            final filtered = query.isEmpty
                ? kLanguages
                : kLanguages
                    .where((l) =>
                        l.name
                            .toLowerCase()
                            .contains(query.toLowerCase()) ||
                        l.nativeName
                            .toLowerCase()
                            .contains(query.toLowerCase()))
                    .toList();

            return Container(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.of(context).size.height * 0.75,
              ),
              decoration: BoxDecoration(
                color: context.surface,
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(24)),
                border: Border.all(color: context.border),
              ),
              padding: EdgeInsets.fromLTRB(
                  16, 16, 16, MediaQuery.of(context).padding.bottom + 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Drag handle
                  Center(
                    child: Container(
                      width: 36,
                      height: 4,
                      decoration: BoxDecoration(
                        color: context.border,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(L.of(context).translationLanguage,
                      style: TextStyle(
                          color: context.text,
                          fontSize: 17,
                          fontFamily: 'serif',
                          fontWeight: FontWeight.w600)),
                  const SizedBox(height: 12),
                  // Search field
                  TextField(
                    controller: searchCtrl,
                    style: TextStyle(color: context.text, fontSize: 14),
                    decoration: InputDecoration(
                      hintText: L.of(context).readerSearchLanguageHint,
                      hintStyle:
                          TextStyle(color: context.textDim, fontSize: 13),
                      prefixIcon: Padding(
                        padding: const EdgeInsets.all(11),
                        child: QIcon.search(
                            size: 17, color: context.textDim),
                      ),
                      suffixIcon: query.isNotEmpty
                          ? IconButton(
                              icon: QIcon.close(
                                  size: 16, color: context.textDim),
                              onPressed: () {
                                searchCtrl.clear();
                                setModalState(() {});
                              },
                            )
                          : null,
                      filled: true,
                      fillColor: context.surface2,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide(color: context.border),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide(color: context.border),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide:
                            const BorderSide(color: AppColors.gold),
                      ),
                      contentPadding:
                          const EdgeInsets.symmetric(vertical: 10),
                    ),
                    onChanged: (_) => setModalState(() {}),
                  ),
                  const SizedBox(height: 12),
                  // Language list
                  Flexible(
                    child: filtered.isEmpty
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Text(L.of(context).readerNoLanguagesFound,
                                  style: TextStyle(
                                      color: context.textDim,
                                      fontFamily: 'sans-serif')),
                            ),
                          )
                        : ListView.builder(
                            controller:
                                query.isEmpty ? scrollCtrl : null,
                            itemCount: filtered.length,
                            itemBuilder: (_, i) {
                              final lang = filtered[i];
                              final selected =
                                  state.langCode == lang.code;
                              return GestureDetector(
                                onTap: () {
                                  state.setLanguage(lang.code);
                                  context
                                      .read<TranslationService>()
                                      .loadSurahTranslation(
                                          lang.code,
                                          widget.surah.number);
                                  Navigator.pop(sheetCtx);
                                },
                                child: AnimatedContainer(
                                  duration:
                                      const Duration(milliseconds: 150),
                                  margin:
                                      const EdgeInsets.only(bottom: 6),
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 14, vertical: 10),
                                  decoration: BoxDecoration(
                                    color: selected
                                        ? AppColors.goldDim
                                            .withOpacity(0.1)
                                        : context.surface2,
                                    borderRadius:
                                        BorderRadius.circular(10),
                                    border: Border.all(
                                      color: selected
                                          ? AppColors.gold
                                          : context.border,
                                      width: selected ? 1.5 : 1,
                                    ),
                                  ),
                                  child: Row(children: [
                                    Expanded(
                                      child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(lang.name,
                                                style: TextStyle(
                                                    fontSize: 13,
                                                    color: selected
                                                        ? AppColors.gold
                                                        : context.text,
                                                    fontWeight: selected
                                                        ? FontWeight.w600
                                                        : FontWeight
                                                            .normal)),
                                            Text(lang.nativeName,
                                                style: TextStyle(
                                                    fontSize: 11,
                                                    color:
                                                        context.textDim,
                                                    fontFamily:
                                                        'sans-serif')),
                                          ]),
                                    ),
                                    if (selected)
                                      QIcon.check(
                                          size: 16,
                                          color: AppColors.gold),
                                  ]),
                                ),
                              );
                            },
                          ),
                  ),
                ],
              ),
            );
          },
        );
      },
    ).whenComplete(() {
      searchCtrl.dispose();
      scrollCtrl.dispose();
    });
  }

  void _openSettings() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => ChangeNotifierProvider.value(
        value: context.read<AudioService>(),
        child: const _ReaderSettingsSheet(),
      ),
    );
  }

  void _openTextSettings() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => ChangeNotifierProvider.value(
        value: context.read<AppState>(),
        child: const TextSettingsSheet(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<AppState>(builder: (context, state, _) {
      final rt = state.readerTheme;
      return Scaffold(
        backgroundColor: _RC.bg(rt),
        appBar: AppBar(
          backgroundColor: _RC.bg(rt),
          elevation: 0,
          leading: IconButton(
            icon: QIcon.back(size: 22, color: context.textDim),
            onPressed: () => Navigator.pop(context),
          ),
          title: Column(children: [
            Text(widget.surah.nameTransliteration,
                style: TextStyle(color: _RC.text(rt), fontSize: 16,
                    fontFamily: 'serif', fontWeight: FontWeight.w600)),
            Text(widget.surah.nameEnglish,
                style: TextStyle(color: _RC.textDim(rt), fontSize: 11,
                    fontFamily: 'sans-serif')),
          ]),
          centerTitle: true,
          actions: [
            IconButton(
              icon: _isBookmarked
                  ? Icon(Icons.bookmark, size: 22, color: AppColors.gold)
                  : QIcon.bookmark(size: 22, color: context.textDim),
              onPressed: _toggleBookmark,
            ),
            // Language selector
            GestureDetector(
              onTap: () => _openLanguagePicker(state),
              child: Container(
                margin: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
                padding: const EdgeInsets.symmetric(horizontal: 8),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: context.border),
                  color: context.surface2,
                ),
                child: Center(
                  child: Text(
                    state.langCode.toUpperCase(),
                    style: TextStyle(
                      fontSize: 11,
                      fontFamily: 'sans-serif',
                      fontWeight: FontWeight.w700,
                      color: AppColors.gold,
                    ),
                  ),
                ),
              ),
            ),
            // Text settings
            IconButton(
              icon: Text(
                'Aa',
                style: TextStyle(
                  fontSize: 14,
                  fontFamily: 'sans-serif',
                  fontWeight: FontWeight.w700,
                  color: context.textDim,
                ),
              ),
              onPressed: _openTextSettings,
            ),
            IconButton(
              icon: QIcon.tune(size: 22, color: AppColors.gold),
              onPressed: _openSettings,
            ),
          ],
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(1),
            child: Container(height: 1, color: _RC.border(rt)),
          ),
        ),
        body: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragEnd: state.swipeEnabled
              ? (details) {
                  final v = details.primaryVelocity ?? 0;
                  if (v > 300) _goToNextSurah();
                  if (v < -300) _goToPrevSurah();
                }
              : null,
          child: Column(children: [
            if (state.showSurahHints)
              _SurahNavStrip(
                surah: widget.surah,
                readerTheme: rt,
                onPrev: widget.surah.number > 1 ? _goToPrevSurah : null,
                onNext: widget.surah.number < 114 ? _goToNextSurah : null,
              ),
            Expanded(child: _buildBody(state)),
            _ModeChipsBar(state: state, surah: widget.surah),
            _SurahAudioBar(surah: widget.surah, readerTheme: rt),
          ]),
        ),
      );
    });
  }

  Widget _buildBody(AppState state) {
    return Consumer<QuranService>(builder: (context, quranService, _) {
        return Consumer<TranslationService>(builder: (context, translService, _) {
          final verses = quranService.getVerses(widget.surah.number);
          final loading = quranService.isLoading(widget.surah.number);
          return Stack(children: [
            NotificationListener<ScrollEndNotification>(
              onNotification: (n) {
                context.read<AppState>().saveScrollOffset(
                    widget.surah.number, n.metrics.pixels);
                return false;
              },
              child: ListView.builder(
              controller: _scrollController,
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
              itemCount: verses.length + 2, // +1 header, +1 footer
              itemBuilder: (context, index) {
                if (index == 0) return _SurahHeader(surah: widget.surah, readerTheme: state.readerTheme);
                if (index == verses.length + 1) {
                  return _SurahNavFooter(
                    surah: widget.surah,
                    readerTheme: state.readerTheme,
                    onPrev: widget.surah.number > 1 ? _goToPrevSurah : null,
                    onNext: widget.surah.number < 114 ? _goToNextSurah : null,
                  );
                }
                final verse = verses[index - 1];
                return _VerseCard(
                  verse: verse,
                  surah: widget.surah,
                  state: state,
                  translText: translService.getText(
                      state.langCode, widget.surah.number, verse.number),
                  onFirstSeen: () => _onVerseSeen(verse.number),
                );
              },
            ),
            ),
          if (loading)
            Positioned(
              top: 8,
              left: 0,
              right: 0,
              child: Center(
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                  decoration: BoxDecoration(
                    color: context.surface,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: context.border),
                  ),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    SizedBox(
                      width: 12,
                      height: 12,
                      child: CircularProgressIndicator(
                          strokeWidth: 1.5, color: AppColors.gold),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      L.of(context).readerLoadingVerses,
                      style: TextStyle(
                          fontSize: 11,
                          color: context.textDim,
                          fontFamily: 'sans-serif'),
                    ),
                  ]),
                ),
              ),
            ),
          ]);
        });
      });
  }
}

// \u2500\u2500 Surah Header \u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500
// ── Surah Nav Footer ──────────────────────────────────────────────
class _SurahNavFooter extends StatelessWidget {
  final Surah surah;
  final ReaderTheme readerTheme;
  final VoidCallback? onPrev;
  final VoidCallback? onNext;
  const _SurahNavFooter({
    required this.surah,
    required this.readerTheme,
    this.onPrev,
    this.onNext,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = _RC.isDark(readerTheme);
    final prevSurah = surah.number > 1 ? kSurahs[surah.number - 2] : null;
    final nextSurah = surah.number < 114 ? kSurahs[surah.number] : null;

    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 20, 0, 16),
      child: Row(
        children: [
          Expanded(
            child: prevSurah != null
                ? GestureDetector(
                    onTap: onPrev,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                      decoration: BoxDecoration(
                        color: isDark ? const Color(0xFF1A1A1A) : const Color(0xFFF5EDD8),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: _RC.border(readerTheme)),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.chevron_left, size: 20, color: AppColors.gold),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(L.of(context).readerPrevious,
                                    style: TextStyle(fontSize: 10, fontFamily: 'sans-serif',
                                        color: _RC.textDim(readerTheme))),
                                Text(prevSurah.nameTransliteration,
                                    maxLines: 1, overflow: TextOverflow.ellipsis,
                                    style: TextStyle(fontSize: 13, fontFamily: 'serif',
                                        fontWeight: FontWeight.w600, color: _RC.text(readerTheme))),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                : const SizedBox(),
          ),
          if (prevSurah != null && nextSurah != null) const SizedBox(width: 10),
          Expanded(
            child: nextSurah != null
                ? GestureDetector(
                    onTap: onNext,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                      decoration: BoxDecoration(
                        color: isDark ? const Color(0xFF1A1A1A) : const Color(0xFFF5EDD8),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: _RC.border(readerTheme)),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(L.of(context).readerNext,
                                    style: TextStyle(fontSize: 10, fontFamily: 'sans-serif',
                                        color: _RC.textDim(readerTheme))),
                                Text(nextSurah.nameTransliteration,
                                    maxLines: 1, overflow: TextOverflow.ellipsis,
                                    style: TextStyle(fontSize: 13, fontFamily: 'serif',
                                        fontWeight: FontWeight.w600, color: _RC.text(readerTheme))),
                              ],
                            ),
                          ),
                          const SizedBox(width: 6),
                          Icon(Icons.chevron_right, size: 20, color: AppColors.gold),
                        ],
                      ),
                    ),
                  )
                : const SizedBox(),
          ),
        ],
      ),
    );
  }
}

// ── Surah Header ──────────────────────────────────────────────────
class _SurahHeader extends StatelessWidget {
  final Surah surah;
  final ReaderTheme readerTheme;
  const _SurahHeader({required this.surah, required this.readerTheme});

  @override
  Widget build(BuildContext context) {
    final isDark = _RC.isDark(readerTheme);
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: isDark
              ? [const Color(0xFF1a1508), const Color(0xFF0e0b04)]
              : [const Color(0xFFf5e8cc), const Color(0xFFeddba8)],
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: isDark
            ? const Color(0xFF3a2e10) : AppColors.lightBorder2),
      ),
      child: Column(children: [
        Text(surah.nameArabic,
            style: TextStyle(fontFamily: 'Scheherazade', fontSize: 28,
                color: isDark ? AppColors.goldLight : AppColors.goldDark)),
        const SizedBox(height: 6),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          _chip(context, surah.type),
          const SizedBox(width: 8),
          _chip(context, L.of(context).readerAayaatCount(surah.verses)),
          const SizedBox(width: 8),
          _chip(context, surah.nameEnglish),
        ]),
        if (surah.number != 9) ...[
          const SizedBox(height: 12),
          Text('\u0628\u0650\u0633\u0652\u0645\u0650 \u0627\u0644\u0644\u064e\u0651\u0647\u0650 \u0627\u0644\u0631\u064e\u0651\u062d\u0652\u0645\u064e\u0670\u0646\u0650 \u0627\u0644\u0631\u064e\u0651\u062d\u0650\u064a\u0645\u0650',
              style: TextStyle(fontFamily: 'Scheherazade', fontSize: 20,
                  color: AppColors.gold)),
        ],
      ]),
    );
  }

  Widget _chip(BuildContext ctx, String text) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
    decoration: BoxDecoration(
      color: _RC.isDark(readerTheme) ? AppColors.goldDim.withOpacity(0.12) : AppColors.goldFaint.withOpacity(0.5),
      borderRadius: BorderRadius.circular(6),
      border: Border.all(color: _RC.isDark(readerTheme) ? AppColors.goldDim : AppColors.lightBorder2),
    ),
    child: Text(text, style: TextStyle(fontSize: 10, fontFamily: 'sans-serif',
        color: _RC.isDark(readerTheme) ? AppColors.goldDim : AppColors.goldDark)),
  );
}

// \u2500\u2500 Verse Card \u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500
class _VerseCard extends StatefulWidget {
  final Verse verse;
  final Surah surah;
  final AppState state;
  /// Pre-resolved translation text from [TranslationService] (preferred).
  final String? translText;
  /// Called the first time this verse enters the viewport (once per session per verse).
  final VoidCallback? onFirstSeen;
  const _VerseCard({
    required this.verse,
    required this.surah,
    required this.state,
    this.translText,
    this.onFirstSeen,
  });

  @override
  State<_VerseCard> createState() => _VerseCardState();
}

class _VerseCardState extends State<_VerseCard> {
  @override
  void initState() {
    super.initState();
    // Post-frame so we don't trigger a provider write during build.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onFirstSeen?.call();
    });
  }

  Verse get verse => widget.verse;
  Surah get surah => widget.surah;
  AppState get state => widget.state;
  String? get translText => widget.translText;

  /// The translation actually on screen, by the same precedence [build] uses.
  String get _translationText => translText?.isNotEmpty == true
      ? translText!
      : (verse.translations[state.langCode]?.translation ??
          verse.translations['en']?.translation ??
          '');

  void _copy(String text, String confirmation) {
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(confirmation),
        backgroundColor: AppColors.goldDark,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  /// The "..." on a verse row. It drew an icon and did nothing at all before
  /// this; copying a verse out was impossible anywhere in the reader.
  void _openVerseMenu() {
    final rt = state.readerTheme;
    final l = L.of(context);
    final reference = '${surah.nameTransliteration} ${surah.number}:${verse.number}';
    final translation = _translationText;

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) => Container(
        decoration: BoxDecoration(
          color: _RC.surface(rt),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          border: Border.all(color: _RC.border(rt)),
        ),
        padding: EdgeInsets.fromLTRB(
            16, 12, 16, MediaQuery.of(sheetCtx).padding.bottom + 12),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Center(
            child: Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: _RC.border(rt),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 14),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Text(reference,
                style: TextStyle(
                    fontFamily: 'sans-serif',
                    fontSize: 12,
                    letterSpacing: 1,
                    color: _RC.textDim(rt))),
          ),
          const SizedBox(height: 10),
          _VerseMenuItem(
            readerTheme: rt,
            icon: QIcon.copy(size: 18, color: _RC.text(rt)),
            label: l.verseCopyAll,
            onTap: () {
              Navigator.pop(sheetCtx);
              // Everything the card shows, in reading order, with the
              // reference last so a pasted verse can be traced back.
              final parts = <String>[
                verse.arabic,
                if (state.showTranslit && verse.transliteration.isNotEmpty)
                  verse.transliteration,
                if (translation.isNotEmpty) translation,
                reference,
              ];
              _copy(parts.join('\n\n'), l.verseCopied);
            },
          ),
          _VerseMenuItem(
            readerTheme: rt,
            icon: QIcon.copy(size: 18, color: _RC.text(rt)),
            label: l.verseCopyArabic,
            onTap: () {
              Navigator.pop(sheetCtx);
              _copy('${verse.arabic}\n\n$reference', l.verseCopied);
            },
          ),
          if (translation.isNotEmpty)
            _VerseMenuItem(
              readerTheme: rt,
              icon: QIcon.copy(size: 18, color: _RC.text(rt)),
              label: l.verseCopyTranslation,
              onTap: () {
                Navigator.pop(sheetCtx);
                _copy('$translation\n\n$reference', l.verseCopied);
              },
            ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // verse.transliteration is always the Roman Arabic (from en.transliteration).
    final translit = verse.transliteration;
    // Prefer TranslationService text (bundled or cached), then QuranService.
    final translation = translText?.isNotEmpty == true
        ? translText!
        : (verse.translations[state.langCode]?.translation ??
            verse.translations['en']?.translation ?? '');

    return Consumer<AudioService>(builder: (context, audio, _) {
      final isThisPlaying = audio.isVersePlayingNow(surah.number, verse.number);
      final isThisLoading = audio.isLoading &&
          audio.nowPlaying?.surahNumber == surah.number &&
          audio.nowPlaying?.verseNumber == verse.number;

      return AnimatedContainer(
        duration: const Duration(milliseconds: 300),
        margin: const EdgeInsets.only(bottom: 10),
        decoration: BoxDecoration(
          color: _RC.surface(state.readerTheme),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: isThisPlaying ? AppColors.gold : _RC.border(state.readerTheme),
            width: isThisPlaying ? 1.5 : 1,
          ),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          // Header row
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            decoration: BoxDecoration(
              color: isThisPlaying
                  ? AppColors.goldDim.withOpacity(_RC.isDark(state.readerTheme) ? 0.15 : 0.1)
                  : _RC.surface2(state.readerTheme),
              borderRadius: const BorderRadius.vertical(top: Radius.circular(14)),
              border: Border(bottom: BorderSide(color: _RC.border(state.readerTheme))),
            ),
            child: Row(children: [
              // Verse number badge
              Container(
                width: 24, height: 24,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: isThisPlaying
                      ? AppColors.gold.withOpacity(0.15)
                      : (_RC.isDark(state.readerTheme)
                          ? AppColors.goldDim.withOpacity(0.15)
                          : AppColors.goldFaint.withOpacity(0.5)),
                  border: Border.all(
                      color: isThisPlaying ? AppColors.gold : (_RC.isDark(state.readerTheme)
                          ? AppColors.goldDim : AppColors.lightBorder2)),
                ),
                child: Center(child: Text('${verse.number}',
                    style: TextStyle(fontSize: 9, color: AppColors.gold,
                        fontWeight: FontWeight.bold, fontFamily: 'sans-serif'))),
              ),
              const SizedBox(width: 8),
              // Flexible so the reference gives way rather than overflowing
              // when the action buttons carry their first-run labels, or when
              // the system text scale is large.
              Flexible(
                child: Text('${surah.number}:${verse.number}',
                    maxLines: 1,
                    overflow: TextOverflow.fade,
                    softWrap: false,
                    style: TextStyle(fontSize: 10, letterSpacing: 1,
                        color: _RC.textDim(state.readerTheme), fontFamily: 'sans-serif')),
              ),

              // Now playing indicator
              if (isThisPlaying) ...[
                const SizedBox(width: 8),
                _NowPlayingDots(),
              ],
              const Spacer(),

              // Tafsir — opens the explanation for this verse in a sheet.
              // Sits left of play so the two audio controls stay adjacent.
              _VerseAction(
                semanticsLabel: L.of(context).tafsirOpenVerse(verse.number),
                label: L.of(context).verseActionTafsir,
                showLabel: state.showVerseTafsirHint,
                icon: QIcon.book(size: 13, color: AppColors.gold),
                background: AppColors.goldFaint
                    .withOpacity(_RC.isDark(state.readerTheme) ? 0.15 : 0.5),
                borderColor: AppColors.gold,
                labelColor: AppColors.gold,
                onTap: () {
                  state.markVerseTafsirUsed();
                  showTafsirSheet(
                    context,
                    surah: surah,
                    verseNumber: verse.number,
                    arabic: verse.arabic,
                  );
                },
              ),
              const SizedBox(width: 8),

              // Play/pause button
              _VerseAction(
                semanticsLabel: isThisPlaying
                    ? L.of(context).versePauseVerse(verse.number)
                    : L.of(context).versePlayVerse(verse.number),
                label: L.of(context).verseActionPlay,
                // Only while it still reads "play": once it is playing the
                // icon is a pause bar, which the word would contradict.
                showLabel: state.showVersePlayHint && !isThisPlaying && !isThisLoading,
                icon: isThisLoading
                    ? const SizedBox(
                        width: 12,
                        height: 12,
                        child: CircularProgressIndicator(
                            strokeWidth: 1.5, color: Colors.white))
                    : isThisPlaying
                        ? QIcon.pause(size: 11, color: Colors.white)
                        : QIcon.play(
                            size: 11, color: _RC.textDim(state.readerTheme)),
                background: isThisPlaying
                    ? AppColors.gold
                    : _RC.surface(state.readerTheme),
                borderColor:
                    isThisPlaying ? AppColors.gold : _RC.border(state.readerTheme),
                labelColor: _RC.text(state.readerTheme),
                onTap: () {
                  state.markVersePlayUsed();
                  if (isThisPlaying) {
                    audio.togglePlayPause();
                  } else {
                    audio.playVerse(
                      surahNumber: surah.number,
                      surahName: surah.nameTransliteration,
                      verseNumber: verse.number,
                      totalVerses: surah.verses,
                    );
                  }
                },
              ),
              const SizedBox(width: 8),
              Semantics(
                button: true,
                label: L.of(context).verseMoreActions(verse.number),
                onTap: _openVerseMenu,
                excludeSemantics: true,
                child: Tooltip(
                  message: L.of(context).verseMoreActions(verse.number),
                  child: GestureDetector(
                    onTap: _openVerseMenu,
                    // Opaque so the whole padded box takes the tap, not just
                    // the three dots themselves.
                    behavior: HitTestBehavior.opaque,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 4, vertical: 6),
                      child: QIcon.more(
                          size: 16, color: _RC.textDim(state.readerTheme)),
                    ),
                  ),
                ),
              ),
            ]),
          ),

          // Arabic text — shown in modes 2 and 3
          if (state.displayReadingMode >= 2)
            Container(
              color: _RC.surface2(state.readerTheme),
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
              child: Text(
                verse.arabic,
                textAlign: TextAlign.right,
                textDirection: TextDirection.rtl,
                style: TextStyle(
                  fontFamily: 'Scheherazade',
                  fontSize: state.arabicFontSize,
                  color: _RC.arabic(state.readerTheme),
                  height: 2.0,
                ),
              ),
            ),

          // Roman Arabic transliteration — shown in mode 3 only
          if (state.displayReadingMode >= 3 && translit.isNotEmpty)
            Container(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
              decoration: BoxDecoration(
                  border: Border(top: BorderSide(color: _RC.border(state.readerTheme)))),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(L.of(context).readerRomanArabicLabel,
                    style: TextStyle(fontSize: 7, letterSpacing: 2,
                        color: AppColors.goldDim, fontFamily: 'sans-serif')),
                const SizedBox(height: 3),
                Text(translit,
                    style: TextStyle(fontFamily: 'serif',
                        fontSize: state.translitFontSize,
                        fontStyle: FontStyle.italic,
                        color: _RC.translit(state.readerTheme), height: 1.6)),
              ]),
            ),

          // Translation — always shown in all reading modes
          Container(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
              decoration: BoxDecoration(
                color: _RC.surface2(state.readerTheme),
                borderRadius: state.displayReadingMode == 1
                    ? BorderRadius.circular(14)
                    : const BorderRadius.vertical(bottom: Radius.circular(14)),
                border: Border(top: BorderSide(color: _RC.border(state.readerTheme))),
              ),
              child: Column(
                crossAxisAlignment: state.currentLanguage.isRtl
                    ? CrossAxisAlignment.end
                    : CrossAxisAlignment.start,
                children: [
                  Text(state.currentLanguage.name.toUpperCase(),
                      style: TextStyle(fontSize: 7, letterSpacing: 2,
                          color: AppColors.goldDim, fontFamily: 'sans-serif')),
                  const SizedBox(height: 3),
                  if (translation.isNotEmpty)
                    Text(translation,
                        textDirection: state.currentLanguage.isRtl
                            ? TextDirection.rtl
                            : TextDirection.ltr,
                        style: TextStyle(fontFamily: 'serif',
                            fontSize: state.readingFontSize,
                            color: _RC.translation(state.readerTheme),
                            height: 1.6)),
                ],
              ),
            ),
        ]),
      );
    });
  }
}

/// One row of the verse "..." sheet.
class _VerseMenuItem extends StatelessWidget {
  const _VerseMenuItem({
    required this.readerTheme,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final ReaderTheme readerTheme;
  final Widget icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 6),
        child: Row(children: [
          icon,
          const SizedBox(width: 14),
          Expanded(
            child: Text(label,
                style: TextStyle(
                    fontSize: 15,
                    fontFamily: 'sans-serif',
                    color: _RC.text(readerTheme))),
          ),
        ]),
      ),
    );
  }
}

/// One action on a verse row: a round icon button that, for a new reader,
/// widens into a pill carrying the word for what it does.
///
/// The icons alone say nothing to someone opening the app for the first time,
/// so [showLabel] spells them out until the button has been used — see
/// `AppState.showVerseTafsirHint`. The label is purely a teaching aid: the tap
/// target, [semanticsLabel] and behaviour are identical either way, so a
/// screen-reader user never hears it twice.
class _VerseAction extends StatelessWidget {
  const _VerseAction({
    required this.icon,
    required this.label,
    required this.showLabel,
    required this.semanticsLabel,
    required this.background,
    required this.borderColor,
    required this.labelColor,
    required this.onTap,
  });

  final Widget icon;
  final String label;
  final bool showLabel;
  final String semanticsLabel;
  final Color background;
  final Color borderColor;
  final Color labelColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: semanticsLabel,
      // Carries the activation itself, because the visible word below is
      // excluded: the label already says the same thing and more precisely
      // ("Play verse 4"), and excluding the child without restating onTap
      // would leave a button a screen reader could not press.
      onTap: onTap,
      excludeSemantics: true,
      child: Tooltip(
        message: semanticsLabel,
        child: GestureDetector(
          onTap: onTap,
          child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOut,
              height: 28,
              padding: showLabel
                  ? const EdgeInsets.symmetric(horizontal: 9)
                  : EdgeInsets.zero,
              width: showLabel ? null : 28,
              decoration: BoxDecoration(
                color: background,
                border: Border.all(color: borderColor),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  icon,
                  if (showLabel) ...[
                    const SizedBox(width: 5),
                    Text(
                      label,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        fontFamily: 'sans-serif',
                        color: labelColor,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
    );
  }
}

// Animated "now playing" dots
class _NowPlayingDots extends StatefulWidget {
  @override
  State<_NowPlayingDots> createState() => _NowPlayingDotsState();
}
class _NowPlayingDotsState extends State<_NowPlayingDots>
    with SingleTickerProviderStateMixin {
  late AnimationController _ctrl;
  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 900))
      ..repeat();
  }
  @override
  void dispose() { _ctrl.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (_, __) {
        return Row(
          children: List.generate(3, (i) {
            final t = (_ctrl.value - i * 0.2).clamp(0.0, 1.0);
            final scale = 0.5 + 0.5 * (t < 0.5 ? 2 * t : 2 * (1 - t));
            return Container(
              width: 4, height: 4 * scale + 4,
              margin: const EdgeInsets.symmetric(horizontal: 1),
              decoration: BoxDecoration(
                color: AppColors.gold,
                borderRadius: BorderRadius.circular(2),
              ),
            );
          }),
        );
      },
    );
  }
}

// \u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550
// READER SETTINGS SHEET
// \u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550\u2550
// ── Surah Nav Strip ────────────────────────────────────────────────────────────

class _SurahNavStrip extends StatelessWidget {
  final Surah surah;
  final ReaderTheme readerTheme;
  final VoidCallback? onPrev;
  final VoidCallback? onNext;

  const _SurahNavStrip({
    required this.surah,
    required this.readerTheme,
    this.onPrev,
    this.onNext,
  });

  @override
  Widget build(BuildContext context) {
    final prevSurah = surah.number > 1 ? kSurahs[surah.number - 2] : null;
    final nextSurah = surah.number < 114 ? kSurahs[surah.number] : null;

    return Container(
      height: 36,
      decoration: BoxDecoration(
        color: _RC.surface2(readerTheme),
        border: Border(bottom: BorderSide(color: _RC.border(readerTheme))),
      ),
      child: Row(children: [
        GestureDetector(
          onTap: prevSurah != null ? onPrev : null,
          child: Opacity(
            opacity: prevSurah != null ? 1.0 : 0.3,
            child: Padding(
              padding: const EdgeInsets.only(left: 8, right: 4),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.chevron_left, size: 18, color: AppColors.gold),
                if (prevSurah != null)
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 80),
                    child: Text(
                      prevSurah.nameTransliteration,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        color: _RC.textDim(readerTheme),
                        fontFamily: 'sans-serif',
                      ),
                    ),
                  ),
              ]),
            ),
          ),
        ),
        Expanded(
          child: Center(
            child: Text(
              surah.nameTransliteration,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                color: _RC.text(readerTheme),
                fontFamily: 'serif',
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
        GestureDetector(
          onTap: nextSurah != null ? onNext : null,
          child: Opacity(
            opacity: nextSurah != null ? 1.0 : 0.3,
            child: Padding(
              padding: const EdgeInsets.only(left: 4, right: 8),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                if (nextSurah != null)
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 80),
                    child: Text(
                      nextSurah.nameTransliteration,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        color: _RC.textDim(readerTheme),
                        fontFamily: 'sans-serif',
                      ),
                    ),
                  ),
                Icon(Icons.chevron_right, size: 18, color: AppColors.gold),
              ]),
            ),
          ),
        ),
      ]),
    );
  }
}

// ── Surah Audio Bar ────────────────────────────────────────────────────────────

class _SurahAudioBar extends StatelessWidget {
  final Surah surah;
  final ReaderTheme readerTheme;
  const _SurahAudioBar({required this.surah, required this.readerTheme});

  @override
  Widget build(BuildContext context) {
    return Consumer<AudioService>(builder: (context, audio, _) {
      final np = audio.nowPlaying;
      if (np == null) return const SizedBox.shrink();

      return Container(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        decoration: BoxDecoration(
          color: _RC.surface2(readerTheme),
          border: Border(top: BorderSide(color: _RC.border(readerTheme))),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(children: [
              // Previous surah
              GestureDetector(
                onTap: np.surahNumber > 1 ? audio.previousSurah : null,
                child: Opacity(
                  opacity: np.surahNumber > 1 ? 1.0 : 0.3,
                  child: SizedBox(
                    width: 32, height: 32,
                    child: Center(
                        child: QIcon.previousVerse(size: 15, color: AppColors.gold)),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              // Play / pause
              GestureDetector(
                onTap: audio.togglePlayPause,
                child: Container(
                  width: 36, height: 36,
                  decoration: const BoxDecoration(
                      color: AppColors.gold, shape: BoxShape.circle),
                  child: Center(
                    child: audio.isLoading
                        ? const SizedBox(
                            width: 16, height: 16,
                            child: CircularProgressIndicator(
                                strokeWidth: 1.5, color: Colors.white))
                        : (audio.isPlaying
                            ? QIcon.pause(size: 13, color: Colors.white)
                            : QIcon.play(size: 13, color: Colors.white)),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              // Next surah
              GestureDetector(
                onTap: np.surahNumber < 114 ? audio.nextSurah : null,
                child: Opacity(
                  opacity: np.surahNumber < 114 ? 1.0 : 0.3,
                  child: SizedBox(
                    width: 32, height: 32,
                    child: Center(
                        child: QIcon.nextVerse(size: 15, color: AppColors.gold)),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              // Info
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(np.surahName,
                        style: TextStyle(
                            fontSize: 12,
                            fontFamily: 'serif',
                            fontWeight: FontWeight.w500,
                            color: _RC.text(readerTheme))),
                    Text(L.of(context)
                        .readerVerseProgress(np.verseNumber, np.totalVerses),
                        style: TextStyle(
                            fontSize: 9,
                            fontFamily: 'sans-serif',
                            color: _RC.textDim(readerTheme))),
                  ],
                ),
              ),
            ]),
            const SizedBox(height: 6),
            // Progress bar
            StreamBuilder<Duration>(
              stream: audio.positionStream,
              builder: (_, posSnap) => StreamBuilder<Duration?>(
                stream: audio.durationStream,
                builder: (_, durSnap) {
                  final pos = posSnap.data?.inMilliseconds ?? 0;
                  final dur = durSnap.data?.inMilliseconds ?? 0;
                  final progress =
                      dur > 0 ? (pos / dur).clamp(0.0, 1.0) : 0.0;
                  return LinearProgressIndicator(
                    value: progress,
                    backgroundColor: _RC.border(readerTheme),
                    valueColor:
                        const AlwaysStoppedAnimation<Color>(AppColors.gold),
                    minHeight: 2,
                    borderRadius: BorderRadius.circular(1),
                  );
                },
              ),
            ),
          ],
        ),
      );
    });
  }
}

// ── Mode Chips Bar ─────────────────────────────────────────────────────────────

class _ModeChipsBar extends StatelessWidget {
  final AppState state;
  final Surah surah;

  const _ModeChipsBar({required this.state, required this.surah});

  @override
  Widget build(BuildContext context) {
    final rt = state.readerTheme;
    final l = L.of(context);
    final chips = [
      [1, l.readerModeTranslation],
      [2, l.readerModeArabicPlus],
      [3, l.readerModeRoman],
    ];

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: _RC.surface2(rt),
        border: Border(top: BorderSide(color: _RC.border(rt))),
      ),
      child: Row(children: [
        ...chips.map((chip) {
          final mode = chip[0] as int;
          final label = chip[1] as String;
          final sel = state.displayReadingMode == mode;
          return Padding(
            padding: const EdgeInsets.only(right: 7),
            child: GestureDetector(
              onTap: () => state.setDisplayReadingMode(mode),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                decoration: BoxDecoration(
                  color: sel
                      ? AppColors.goldDim.withOpacity(0.12)
                      : _RC.surface(rt),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: sel ? AppColors.gold : _RC.border(rt),
                  ),
                ),
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    fontFamily: 'sans-serif',
                    fontWeight: sel ? FontWeight.w600 : FontWeight.normal,
                    color: sel ? AppColors.gold : _RC.textDim(rt),
                  ),
                ),
              ),
            ),
          );
        }),
        const Spacer(),
        Text(
          l.readerSurahProgress(surah.number, 114),
          style: TextStyle(
            fontSize: 11,
            color: _RC.textDim(rt),
            fontFamily: 'sans-serif',
          ),
        ),
      ]),
    );
  }
}

// ──────────────────────────────────────────────────────────────────────────────

class _ReaderSettingsSheet extends StatefulWidget {
  const _ReaderSettingsSheet();
  @override
  State<_ReaderSettingsSheet> createState() => _ReaderSettingsSheetState();
}

class _ReaderSettingsSheetState extends State<_ReaderSettingsSheet>
    with SingleTickerProviderStateMixin {
  late TabController _tabs;

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 3, vsync: this);
  }

  @override
  void dispose() { _tabs.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    return Consumer<AppState>(builder: (context, state, _) {
      return Container(
        decoration: BoxDecoration(
          color: context.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          border: Border.all(color: context.border),
          boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.3),
              blurRadius: 30, offset: const Offset(0, -8))],
        ),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          // Handle
          Container(width: 36, height: 4,
              margin: const EdgeInsets.only(top: 10),
              decoration: BoxDecoration(color: context.border,
                  borderRadius: BorderRadius.circular(2))),
          // Header
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 14, 4),
            child: Row(children: [
              Text(L.of(context).readerSettingsTitle,
                  style: TextStyle(color: context.text, fontSize: 17,
                      fontFamily: 'serif', fontWeight: FontWeight.w600)),
              const Spacer(),
              IconButton(
                icon: QIcon.close(size: 20, color: context.textDim),
                onPressed: () => Navigator.pop(context),
              ),
            ]),
          ),
          // Tab bar
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                L.of(context).readerTabDisplay,
                L.of(context).readerTabText,
                L.of(context).readerTabAudio,
              ].asMap().entries.map((e) {
                final sel = _tabs.index == e.key;
                return GestureDetector(
                  onTap: () => setState(() => _tabs.index = e.key),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    margin: const EdgeInsets.only(right: 8),
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    decoration: BoxDecoration(
                      color: sel ? AppColors.goldDim.withOpacity(0.12) : context.surface2,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: sel ? AppColors.gold : context.border),
                    ),
                    child: Text(e.value,
                        style: TextStyle(fontSize: 13, fontFamily: 'sans-serif',
                            fontWeight: sel ? FontWeight.w600 : FontWeight.normal,
                            color: sel ? AppColors.gold : context.textDim)),
                  ),
                );
              }).toList(),
            ),
          ),
          const SizedBox(height: 4),
          ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(context).size.height * 0.6,
            ),
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              child: [
                _DisplayTab(state: state),
                _TextTab(state: state),
                const _AudioTab(),
              ][_tabs.index],
            ),
          ),
        ]),
      );
    });
  }
}

// \u2500\u2500 DISPLAY TAB \u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500
class _DisplayTab extends StatelessWidget {
  final AppState state;
  const _DisplayTab({required this.state});

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(16, 14, 16,
          MediaQuery.of(context).viewInsets.bottom +
              MediaQuery.of(context).padding.bottom + 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _SheetLabel(L.of(context).readerSectionTheme),
        const SizedBox(height: 8),
        Row(children: [
          _ThemeCard(label: L.of(context).readerThemeWarm, arabic: '\u0628\u0650\u0633\u0652\u0645\u0650',
              bg: const Color(0xFFFFFFFF), textColor: const Color(0xFF2a1e08),
              selected: state.readerTheme == ReaderTheme.warm,
              onTap: () => state.setReaderTheme(ReaderTheme.warm)),
          const SizedBox(width: 8),
          _ThemeCard(label: L.of(context).readerThemePaper, arabic: '\u0628\u0650\u0633\u0652\u0645\u0650',
              bg: const Color(0xFFFDF3E0), textColor: const Color(0xFF3a2a10),
              selected: state.readerTheme == ReaderTheme.paper,
              onTap: () => state.setReaderTheme(ReaderTheme.paper)),
          const SizedBox(width: 8),
          _ThemeCard(label: L.of(context).readerThemeDark, arabic: '\u0628\u0650\u0633\u0652\u0645\u0650',
              bg: const Color(0xFF111111), textColor: AppColors.goldLight,
              selected: state.readerTheme == ReaderTheme.dark,
              onTap: () => state.setReaderTheme(ReaderTheme.dark)),
        ]),
        const SizedBox(height: 18),
        _SheetLabel(L.of(context).readerSectionReadingMode),
        const SizedBox(height: 8),
        Row(children: [
          _ModeCard(qicon: (c) => QIcon.listMode(size: 22, color: c),
              label: L.of(context).readerModeList,
              selected: state.readingMode == ReadingMode.list,
              onTap: () => state.setReadingMode(ReadingMode.list)),
          const SizedBox(width: 8),
          _ModeCard(qicon: (c) => QIcon.pageMode(size: 22, color: c),
              label: L.of(context).readerModePage,
              selected: state.readingMode == ReadingMode.page,
              onTap: () => state.setReadingMode(ReadingMode.page)),
          const SizedBox(width: 8),
          _ModeCard(qicon: (c) => QIcon.focusMode(size: 22, color: c),
              label: L.of(context).readerModeFocus,
              selected: state.readingMode == ReadingMode.focus,
              onTap: () => state.setReadingMode(ReadingMode.focus)),
        ]),
        const SizedBox(height: 18),
        _ToggleRow(
          title: L.of(context).readerKeepScreenOn,
          subtitle: L.of(context).readerKeepScreenOnSubtitle,
          value: state.keepScreenOn,
          onChanged: (_) {
            state.toggleKeepScreenOn();
          },
        ),
      ]),
    );
  }
}

// \u2500\u2500 TEXT TAB \u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500
class _TextTab extends StatelessWidget {
  final AppState state;
  const _TextTab({required this.state});

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(16, 14, 16,
          MediaQuery.of(context).viewInsets.bottom +
              MediaQuery.of(context).padding.bottom + 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _SheetLabel(L.of(context).readerSectionArabicSize),
        const SizedBox(height: 6),
        _SizeRow(
          preview: Text('\u0628\u0650\u0633\u0652\u0645\u0650 \u0627\u0644\u0644\u064e\u0651\u0647\u0650',
              style: TextStyle(fontFamily: 'Scheherazade',
                  fontSize: state.arabicFontSize, color: context.arabic),
              textDirection: TextDirection.rtl),
          value: state.arabicFontSize, min: 16, max: 40,
          onMinus: () => state.setArabicFontSize(state.arabicFontSize - 2),
          onPlus:  () => state.setArabicFontSize(state.arabicFontSize + 2),
          onSlide: state.setArabicFontSize,
        ),
        const SizedBox(height: 18),
        _SheetLabel(L.of(context).readerSectionTransliterationSize),
        const SizedBox(height: 6),
        _SizeRow(
          preview: Text('Alhamdu lillaahi',
              style: TextStyle(fontFamily: 'serif', fontSize: state.translitFontSize,
                  fontStyle: FontStyle.italic, color: context.translit)),
          value: state.translitFontSize, min: 10, max: 22,
          onMinus: () => state.setTranslitFontSize(state.translitFontSize - 1),
          onPlus:  () => state.setTranslitFontSize(state.translitFontSize + 1),
          onSlide: state.setTranslitFontSize,
        ),
        const SizedBox(height: 18),
        _SheetLabel(L.of(context).readerSectionTranslationSize),
        const SizedBox(height: 6),
        _SizeRow(
          preview: Text('Tamam taareefein Allah hi ke liye',
              style: TextStyle(fontFamily: 'serif',
                  fontSize: state.translationFontSize, color: context.urduText)),
          value: state.translationFontSize, min: 10, max: 22,
          onMinus: () => state.setTranslationFontSize(state.translationFontSize - 1),
          onPlus:  () => state.setTranslationFontSize(state.translationFontSize + 1),
          onSlide: state.setTranslationFontSize,
        ),
        const SizedBox(height: 18),
        _ToggleRow(title: L.of(context).showTransliteration,
            subtitle: L.of(context).showTransliterationSubtitle,
            value: state.showTranslit, onChanged: (_) => state.toggleTranslit()),
        const SizedBox(height: 8),
        _ToggleRow(title: L.of(context).showTranslation,
            subtitle: L.of(context).meaningInLanguage(state.currentLanguage.name),
            value: state.showTranslation, onChanged: (_) => state.toggleTranslation()),
      ]),
    );
  }
}

// \u2500\u2500 AUDIO TAB \u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500
class _AudioTab extends StatelessWidget {
  const _AudioTab();

  @override
  Widget build(BuildContext context) {
    return Consumer<AudioService>(builder: (context, audio, _) {
      return SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(16, 14, 16,
            MediaQuery.of(context).viewInsets.bottom +
                MediaQuery.of(context).padding.bottom + 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          // Now playing card
          if (audio.nowPlaying != null) ...[
            _SheetLabel(L.of(context).readerSectionNowPlaying),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                gradient: LinearGradient(colors: context.isDark
                    ? [const Color(0xFF1a1508), const Color(0xFF0e0b04)]
                    : [const Color(0xFFf5e8cc), const Color(0xFFefdba8)]),
                borderRadius: BorderRadius.circular(13),
                border: Border.all(color: context.isDark
                    ? const Color(0xFF3a2e10) : AppColors.lightBorder2),
              ),
              child: Column(children: [
                Text(audio.nowPlaying!.surahName,
                    style: TextStyle(fontFamily: 'serif', fontSize: 16, color: context.text)),
                Text(L.of(context).readerVerseOfTotal(
                        audio.nowPlaying!.verseNumber,
                        audio.nowPlaying!.totalVerses),
                    style: TextStyle(fontSize: 11, color: context.textDim,
                        fontFamily: 'sans-serif')),
                const SizedBox(height: 14),
                // Playback controls
                Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  _AudioBtn(
                    icon: QIcon.previousVerse(size: 18, color: context.textDim),
                    onTap: audio.previousVerse,
                  ),
                  const SizedBox(width: 16),
                  GestureDetector(
                    onTap: audio.togglePlayPause,
                    child: Container(
                      width: 52, height: 52,
                      decoration: BoxDecoration(
                          color: AppColors.gold, shape: BoxShape.circle),
                      child: Center(
                        child: audio.isLoading
                            ? const SizedBox(width: 20, height: 20,
                                child: CircularProgressIndicator(
                                    strokeWidth: 2, color: Colors.white))
                            : (audio.isPlaying
                                ? QIcon.pause(size: 20, color: Colors.white)
                                : QIcon.play(size: 20, color: Colors.white)),
                      ),
                    ),
                  ),
                  const SizedBox(width: 16),
                  _AudioBtn(
                    icon: QIcon.nextVerse(size: 18, color: context.textDim),
                    onTap: audio.nextVerse,
                  ),
                ]),
                const SizedBox(height: 10),
                // Stop button
                GestureDetector(
                  onTap: audio.stop,
                  child: Text(L.of(context).readerStop, style: TextStyle(
                      fontSize: 11, color: context.textDim,
                      fontFamily: 'sans-serif',
                      decoration: TextDecoration.underline)),
                ),
              ]),
            ),
            const SizedBox(height: 18),
          ],

          // Playback speed
          _SheetLabel(L.of(context).readerSectionPlaybackSpeed),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [0.75, 1.0, 1.25, 1.5].map((speed) {
                final sel = audio.playbackSpeed == speed;
                return GestureDetector(
                  onTap: () => audio.setSpeed(speed),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                    decoration: BoxDecoration(
                      color: sel ? AppColors.goldDim.withOpacity(0.12) : context.surface2,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                          color: sel ? AppColors.gold : context.border,
                          width: sel ? 1.5 : 1),
                    ),
                    child: Text(
                        L.of(context).readerPlaybackSpeedValue(speed.toString()),
                        style: TextStyle(fontSize: 13, fontFamily: 'sans-serif',
                            fontWeight: sel ? FontWeight.w700 : FontWeight.normal,
                            color: sel ? AppColors.gold : context.textDim)),
                  ),
                );
              }).toList(),
            ),
          ),
          const SizedBox(height: 18),

          // Reciter selector
          _SheetLabel(L.of(context).readerSectionReciter),
          const SizedBox(height: 8),
          ...Reciter.all.map((r) {
            final sel = audio.reciterId == r.id;
            return GestureDetector(
              onTap: () => audio.setReciter(r.id),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                margin: const EdgeInsets.only(bottom: 7),
                padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
                decoration: BoxDecoration(
                  color: sel ? AppColors.goldDim.withOpacity(0.1) : context.surface2,
                  borderRadius: BorderRadius.circular(11),
                  border: Border.all(
                      color: sel ? AppColors.gold : context.border,
                      width: sel ? 1.5 : 1),
                ),
                child: Row(children: [
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(r.name, style: TextStyle(fontSize: 13,
                        color: sel ? AppColors.gold : context.text,
                        fontWeight: sel ? FontWeight.w600 : FontWeight.normal)),
                    Row(children: [
                      Text(r.arabicName,
                          style: TextStyle(fontFamily: 'Scheherazade', fontSize: 13,
                              color: context.isDark ? AppColors.goldDim : AppColors.goldDark)),
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                        decoration: BoxDecoration(
                          color: context.border,
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(r.style, style: TextStyle(fontSize: 8,
                            fontFamily: 'sans-serif', color: context.textDim)),
                      ),
                    ]),
                  ])),
                  if (sel) QIcon.check(size: 16, color: AppColors.gold),
                ]),
              ),
            );
          }),
        ]),
      );
    });
  }
}

class _AudioBtn extends StatelessWidget {
  final Widget icon;
  final VoidCallback onTap;
  const _AudioBtn({required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 40, height: 40,
        decoration: BoxDecoration(shape: BoxShape.circle,
            color: context.surface2,
            border: Border.all(color: context.border)),
        child: Center(child: icon),
      ),
    );
  }
}

// \u2500\u2500 SHARED WIDGETS \u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500\u2500
class _SheetLabel extends StatelessWidget {
  final String text;
  const _SheetLabel(this.text);
  @override
  Widget build(BuildContext ctx) => Text(text,
      style: TextStyle(fontSize: 9, letterSpacing: 2.5,
          color: ctx.textDim, fontFamily: 'sans-serif', fontWeight: FontWeight.w600));
}

class _ThemeCard extends StatelessWidget {
  final String label, arabic;
  final Color bg, textColor;
  final bool selected;
  final VoidCallback onTap;
  const _ThemeCard({required this.label, required this.arabic, required this.bg,
      required this.textColor, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) => Expanded(
    child: GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(color: bg,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: selected ? AppColors.gold : context.border,
                width: selected ? 1.5 : 1)),
        child: Column(children: [
          Text(arabic, style: TextStyle(fontFamily: 'Scheherazade',
              fontSize: 18, color: textColor)),
          const SizedBox(height: 4),
          Text(label, style: TextStyle(fontSize: 10, fontFamily: 'sans-serif',
              color: selected ? AppColors.gold : context.textDim,
              fontWeight: selected ? FontWeight.w600 : FontWeight.normal)),
        ]),
      ),
    ),
  );
}

class _ModeCard extends StatelessWidget {
  final Widget Function(Color) qicon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const _ModeCard({required this.qicon, required this.label,
      required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = selected ? AppColors.gold : context.textDim;
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(
            color: selected ? AppColors.goldDim.withOpacity(0.08) : context.surface2,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: selected ? AppColors.gold : context.border,
                width: selected ? 1.5 : 1),
          ),
          child: Column(children: [
            qicon(c),
            const SizedBox(height: 5),
            Text(label, style: TextStyle(fontSize: 11, fontFamily: 'sans-serif',
                color: c, fontWeight: selected ? FontWeight.w600 : FontWeight.normal)),
          ]),
        ),
      ),
    );
  }
}

class _SizeRow extends StatelessWidget {
  final Widget preview;
  final double value, min, max;
  final VoidCallback onMinus, onPlus;
  final ValueChanged<double> onSlide;
  const _SizeRow({required this.preview, required this.value, required this.min,
      required this.max, required this.onMinus, required this.onPlus, required this.onSlide});

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      Row(children: [
        _CircleBtn(qicon: (c) => QIcon.minus(size: 16, color: c), onTap: onMinus),
        Expanded(child: Container(height: 44,
            margin: const EdgeInsets.symmetric(horizontal: 12),
            alignment: Alignment.center, child: preview)),
        _CircleBtn(qicon: (c) => QIcon.plus(size: 16, color: c), onTap: onPlus),
      ]),
      const SizedBox(height: 10),
      SliderTheme(
        data: SliderTheme.of(context).copyWith(
          activeTrackColor: AppColors.gold,
          inactiveTrackColor: context.border,
          thumbColor: AppColors.gold,
          overlayColor: AppColors.gold.withOpacity(0.1),
          trackHeight: 3,
          thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 9),
        ),
        child: Slider(value: value, min: min, max: max, onChanged: onSlide),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Text('A', style: TextStyle(fontSize: 11, color: context.textDim, fontFamily: 'sans-serif')),
          Text('A', style: TextStyle(fontSize: 17, color: context.textDim, fontFamily: 'sans-serif')),
        ]),
      ),
    ]);
  }
}

class _CircleBtn extends StatelessWidget {
  final Widget Function(Color) qicon;
  final VoidCallback onTap;
  const _CircleBtn({required this.qicon, required this.onTap});

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    child: Container(
      width: 34, height: 34,
      decoration: BoxDecoration(shape: BoxShape.circle,
          color: context.surface2, border: Border.all(color: context.border)),
      child: Center(child: qicon(AppColors.goldDim)),
    ),
  );
}

class _ToggleRow extends StatelessWidget {
  final String title, subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;
  const _ToggleRow({required this.title, required this.subtitle,
      required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
    decoration: BoxDecoration(color: context.surface2,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: context.border)),
    child: Row(children: [
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: TextStyle(color: context.text2, fontSize: 13)),
        const SizedBox(height: 2),
        Text(subtitle, style: TextStyle(color: context.textDim, fontSize: 10,
            fontFamily: 'sans-serif')),
      ])),
      Switch(value: value, onChanged: onChanged,
          activeColor: AppColors.gold, activeTrackColor: AppColors.goldDim.withOpacity(0.4)),
    ]),
  );
}