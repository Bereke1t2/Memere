import 'package:flutter_test/flutter_test.dart';
import 'package:memere_mobile/features/exam/domain/entities/exam_check_entity.dart';
import 'package:memere_mobile/features/exam/presentation/providers/exam_settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('ExamSettings', () {
    test('full exams in exam mode hide topic and unit', () {
      final s = ExamSettings.defaultsFor(chapter: false);
      expect(s.mode, ExamMode.exam);
      expect(s.showTopic, isFalse);
      expect(s.showUnit, isFalse);
      expect(s.includeOld, isTrue);
      expect(s.timed, isTrue);
    });

    test('practice shows topic and unit; chapter exams show the year', () {
      final practice =
          ExamSettings.defaultsFor(chapter: false, mode: ExamMode.practice);
      expect(practice.showTopic, isTrue);
      expect(practice.showUnit, isTrue);
      for (final mode in ExamMode.values) {
        final chapter = ExamSettings.defaultsFor(chapter: true, mode: mode);
        expect(chapter.showTopic, isFalse);
        expect(chapter.showUnit, isFalse);
        expect(chapter.showYear, isTrue);
      }
    });

    test('a chapter exam drops topic and unit from older saves', () {
      final saved = ExamSettings.fullDefaults
          .withMode(ExamMode.practice, chapter: false)
          .forKind(chapter: true);
      expect(saved.showTopic, isFalse);
      expect(saved.showUnit, isFalse);
    });

    test('timer presets scale the recommended time; custom keeps its own', () {
      final s = ExamSettings.fullDefaults.copyWith(timerScale: 1.2);
      expect(s.scale, 1);
      expect(s.copyWith(timerPreset: TimerPreset.fast).scale, 0.75);
      expect(s.copyWith(timerPreset: TimerPreset.relaxed).scale, 1.5);
      expect(s.copyWith(timerPreset: TimerPreset.custom).scale, 1.2);
    });

    test('saves from before presets get the preset their scale matches', () {
      final fallback = ExamSettings.fullDefaults;
      expect(
        ExamSettings.fromJson({'timer_scale': 1.5}, fallback).timerPreset,
        TimerPreset.relaxed,
      );
      final odd = ExamSettings.fromJson({'timer_scale': 1.3}, fallback);
      expect(odd.timerPreset, TimerPreset.custom);
      expect(odd.scale, 1.3);
    });

    test('switching mode resets what questions show, keeps the rest', () {
      final s = ExamSettings.fullDefaults
          .copyWith(timerScale: 1.5, includeOld: false)
          .withMode(ExamMode.practice, chapter: false);
      expect(s.isPractice, isTrue);
      expect(s.showTopic, isTrue);
      expect(s.timerScale, 1.5);
      expect(s.includeOld, isFalse);
    });

    test('only practice can turn the timer off', () {
      final practice = ExamSettings.fullDefaults
          .withMode(ExamMode.practice, chapter: false)
          .copyWith(timerOff: true);
      expect(practice.timed, isFalse);

      final back = practice.withMode(ExamMode.exam, chapter: false);
      expect(back.timerOff, isFalse);
      expect(back.timed, isTrue);
    });

    test('round-trips through json', () {
      const s = ExamSettings(
        mode: ExamMode.practice,
        timerPreset: TimerPreset.custom,
        timerScale: 1.4,
        timerOff: true,
        showTopic: true,
        showUnit: true,
        showYear: false,
        includeOld: false,
        fitTime: false,
      );
      expect(ExamSettings.fromJson(s.toJson(), ExamSettings.fullDefaults), s);
    });

    test('falls back for missing or broken values', () {
      final s = ExamSettings.fromJson(
        {'timer_scale': -2, 'show_year': 'yes', 'timer_off': true},
        ExamSettings.chapterDefaults,
      );
      expect(s.timerScale, 1);
      expect(s.timerPreset, TimerPreset.recommended);
      expect(s.showYear, isTrue);
      expect(s.fitTime, isTrue);
      // A saved exam-mode setting can't turn the timer off.
      expect(s.timed, isTrue);
      expect(
        ExamSettings.fromJson('junk', ExamSettings.fullDefaults),
        ExamSettings.fullDefaults,
      );
    });

    test('ignores the old shuffle setting', () {
      final s = ExamSettings.fromJson(
        {'shuffle': true, 'show_topic': true},
        ExamSettings.fullDefaults,
      );
      expect(s.showTopic, isTrue);
    });
  });

  group('ExamSettingsStore', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('keeps separate defaults for chapter and full exams', () async {
      final store = ExamSettingsStore();
      expect(await store.defaults(chapter: true), ExamSettings.chapterDefaults);

      final mine = ExamSettings.fullDefaults
          .withMode(ExamMode.practice, chapter: false)
          .copyWith(timerScale: 2, includeOld: false);
      await store.saveDefaults(mine, chapter: false);
      // The old-curriculum choice is hub-wide, not per kind.
      expect(
        await store.defaults(chapter: false),
        mine.copyWith(includeOld: true),
      );
      expect(await store.defaults(chapter: true), ExamSettings.chapterDefaults);
    });

    test('the hub-wide old-curriculum choice applies to every exam', () async {
      final store = ExamSettingsStore();
      expect(await store.includeOld(), isTrue);
      await store.setIncludeOld(false);
      expect(await store.includeOld(), isFalse);
      expect((await store.defaults(chapter: false)).includeOld, isFalse);
      expect((await store.defaults(chapter: true)).includeOld, isFalse);
    });

    test('remembers settings per attempt and drops the oldest', () async {
      final store = ExamSettingsStore();
      expect(await store.forAttempt('a0'), isNull);

      final practice =
          ExamSettings.fullDefaults.withMode(ExamMode.practice, chapter: false);
      for (var i = 0; i <= ExamSettingsStore.keptAttempts; i++) {
        await store.saveForAttempt('a$i', practice);
      }
      expect(await store.forAttempt('a0'), isNull);
      expect(await store.forAttempt('a1'), practice);
      expect(
        await store.forAttempt('a${ExamSettingsStore.keptAttempts}'),
        practice,
      );
    });
  });
}
