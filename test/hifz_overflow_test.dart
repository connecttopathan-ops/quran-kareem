// Layout regression tests for the Hifz loop screen.
//
// The tap targets here were grown to meet the Material minimum: the transport
// controls gained 8px of padding on each side and the repeat steppers went
// from 26x26 to 40x40. Both sit in Rows, so the risk that change carries is a
// RenderFlex overflow on a small phone — something `flutter build` can never
// catch, because it only happens at layout time.
//
// 320x568 is the narrowest screen worth supporting (iPhone SE 1st gen) and
// 360x640 the most common small Android size. German is included because its
// labels are the longest of the six locales, so they squeeze the Flexible
// label in each settings row hardest.
//
// ── What these tests can and cannot prove ──────────────────────────────────
// `flutter test` renders with a stand-in font whose glyphs are all one width,
// not the fonts the app ships. Any overflow driven by how wide a *string* is
// therefore crosses the threshold at a different screen width here than on a
// device, in either direction. So an overflow seen here is a lead, not a
// proven bug, and the absence of one is not proof either.
//
// What the font cannot distort is the size of a fixed box. The tap-target
// assertions below are therefore exact, and the overflow assertions are
// written as a *baseline*: the screen has two overflows that predate this
// work, and these tests fail if any further one appears. That comparison is
// sound whatever the font does, because both sides of it use the same font.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:quran_kareem/l10n/app_localizations.dart';
import 'package:quran_kareem/screens/hifz_loop_screen.dart';

const kSmallPhone = Size(320, 568);
const kCommonPhone = Size(360, 640);

/// The overflows this screen already had before the tap targets were grown,
/// measured against the file as of 8f7272d and unchanged by that commit.
///
///  * ~108px at 320 wide, ~68px at 360 — the playback-speed row, whose five
///    speed chips do not fit beside their label. Its own source comment
///    already calls it "tightest of the three".
///  * ~3px at 320 only — the verse header, the surah's Arabic name beside the
///    "verse N of M" chip.
///
/// Keyed by rounded pixel amount rather than source line so that editing the
/// file elsewhere does not invalidate the baseline.
const kKnownOverflowPixels = {108, 68, 3};

class _OverflowLog {
  final List<String> raw = [];

  /// Each overflow as (source line, whole pixels over).
  List<(int, int)> get entries => raw
      .map((e) {
        final line =
            RegExp(r'hifz_loop_screen\.dart:(\d+)').firstMatch(e)?.group(1);
        final amount =
            RegExp(r'overflowed by ([\d.]+) pixels').firstMatch(e)?.group(1);
        if (line == null || amount == null) return null;
        return (int.parse(line), double.parse(amount).round());
      })
      .whereType<(int, int)>()
      .toSet()
      .toList();

  /// Overflows that are not one of the known pre-existing ones.
  List<(int, int)> get unexpected =>
      entries.where((e) => !kKnownOverflowPixels.contains(e.$2)).toList();
}

/// Runs [body] with overflow errors diverted into the returned log.
///
/// The handler is restored before this returns, which matters: flutter_test
/// asserts if a test calls expect() while FlutterError.onError is still
/// overridden, and wedges the whole suite when it does.
Future<_OverflowLog> _captureOverflows(Future<void> Function() body) async {
  final log = _OverflowLog();
  final previous = FlutterError.onError;
  FlutterError.onError = (details) {
    if (details.exceptionAsString().contains('overflowed')) {
      log.raw.add(details.toString());
    } else {
      previous?.call(details);
    }
  };
  try {
    await body();
  } finally {
    FlutterError.onError = previous;
  }
  return log;
}

Future<void> _pumpHifz(
  WidgetTester tester,
  Size size, {
  Locale locale = const Locale('en'),
  Brightness brightness = Brightness.light,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(MaterialApp(
    locale: locale,
    localizationsDelegates: L.localizationsDelegates,
    supportedLocales: L.supportedLocales,
    theme: ThemeData(brightness: brightness),
    home: const HifzLoopScreen(surahNumber: 110),
  ));

  // The screen schedules a 400ms timer before showing its walkthrough, and the
  // harness fails any test that leaves a timer outliving the widget tree.
  // pumpAndSettle is not an option: a looping wave animation means it would
  // never return.
  await tester.pump(const Duration(milliseconds: 600));
}

/// Opens the ⚙ panel holding the repeat steppers.
///
/// Qualified by IconButton: the same ⚙ glyph also appears, smaller, in the
/// walkthrough's "Tap ⚙ to change repeats" tip, and a bare byIcon finds both.
Future<void> _openSettings(WidgetTester tester) async {
  await tester.tap(find.widgetWithIcon(IconButton, Icons.tune_rounded),
      warnIfMissed: false);
  await tester.pump(const Duration(milliseconds: 300));
}

/// The box that actually takes the tap — the point of the change — rather than
/// the icon drawn inside it.
Size _hitBoxOf(WidgetTester tester, IconData icon, Type wrapper) {
  return tester.getSize(
    find.ancestor(of: find.byIcon(icon), matching: find.byType(wrapper)).first,
  );
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('the grown tap targets add no overflow', () {
    for (final size in [kSmallPhone, kCommonPhone]) {
      testWidgets('with the controls visible at '
          '${size.width.toInt()}x${size.height.toInt()}', (tester) async {
        final log = await _captureOverflows(() => _pumpHifz(tester, size));
        expect(log.unexpected, isEmpty,
            reason: 'a new overflow appeared beyond the known baseline');
      });

      testWidgets('with the settings panel open at '
          '${size.width.toInt()}x${size.height.toInt()}', (tester) async {
        final log = await _captureOverflows(() async {
          await _pumpHifz(tester, size);
          await _openSettings(tester);
        });
        expect(log.unexpected, isEmpty,
            reason: 'the 40x40 steppers overflowed a settings row');
      });
    }

    testWidgets('in German, whose labels are the longest', (tester) async {
      final log = await _captureOverflows(() async {
        await _pumpHifz(tester, kSmallPhone, locale: const Locale('de'));
        await _openSettings(tester);
      });
      expect(log.unexpected, isEmpty);
    });

    testWidgets('in dark mode', (tester) async {
      final log = await _captureOverflows(() =>
          _pumpHifz(tester, kSmallPhone, brightness: Brightness.dark));
      expect(log.unexpected, isEmpty);
    });
  });

  group('tap targets are big enough to hit', () {
    testWidgets('the repeat steppers are at least 40x40', (tester) async {
      await _captureOverflows(() async {
        await _pumpHifz(tester, kCommonPhone);
        await _openSettings(tester);
      });

      for (final icon in [Icons.remove, Icons.add]) {
        final box = _hitBoxOf(tester, icon, Container);
        expect(box.width, greaterThanOrEqualTo(40.0),
            reason: '$icon stepper is too narrow to hit reliably');
        expect(box.height, greaterThanOrEqualTo(40.0),
            reason: '$icon stepper is too short to hit reliably');
      }
    });

    testWidgets('the next-verse skip is at least 48x48', (tester) async {
      // Surah 110 verse 1: "next" is enabled and "previous" is not, so this
      // also exercises the branch where _controlBtn returns the bare,
      // deliberately unannounced button.
      await _captureOverflows(() => _pumpHifz(tester, kCommonPhone));
      final box = _hitBoxOf(tester, Icons.skip_next_rounded, Padding);
      expect(box.width, greaterThanOrEqualTo(48.0));
      expect(box.height, greaterThanOrEqualTo(48.0));
    });

    testWidgets('the replay button is at least 44x44', (tester) async {
      await _captureOverflows(() => _pumpHifz(tester, kCommonPhone));
      final box = _hitBoxOf(tester, Icons.replay_rounded, Padding);
      expect(box.width, greaterThanOrEqualTo(44.0));
      expect(box.height, greaterThanOrEqualTo(44.0));
    });
  });

  // Guards the baseline itself: if the playback-speed row is ever fixed, this
  // fails and kKnownOverflowPixels should shrink rather than silently keep
  // excusing an overflow that no longer exists.
  testWidgets('the known playback-speed overflow is still there',
      (tester) async {
    final log = await _captureOverflows(() async {
      await _pumpHifz(tester, kCommonPhone);
      await _openSettings(tester);
    });
    expect(log.entries.map((e) => e.$2), contains(68),
        reason: 'the speed row no longer overflows — tighten the baseline');
  });
}
