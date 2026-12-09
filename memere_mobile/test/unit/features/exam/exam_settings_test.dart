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

    test('practice shows topic and unit; chapter exams show the topic', () {
      final practice =
          ExamSettings.defaultsFor(chapter: false, mode: ExamMode.practice);
      expect(practice.showTopic, isTrue);
      expect(practice.showUnit, isTrue);
      expect(ExamSettings.defaultsFor(chapter: true).showTopic, isTrue);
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
        timerScale: 1.5,
        timerOff: true,
        showTopic: true,
        showUnit: true,
        includeOld: false,
      );
      expect(ExamSettings.fromJson(s.toJson(), ExamSettings.fullDefaults), s);
    });

    test('falls back for missing or broken values', () {
      final s = ExamSettings.fromJson(
        {'timer_scale': -2, 'show_topic': 'yes', 'timer_off': true},
        ExamSettings.chapterDefaults,
      );
      expect(s.timerScale, 1);
      expect(s.showTopic, isTrue);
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
      expect(await store.defaults(chapter: false), mine);
      expect(await store.defaults(chapter: true), ExamSettings.chapterDefaults);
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
