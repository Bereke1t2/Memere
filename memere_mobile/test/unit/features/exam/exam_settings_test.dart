import 'package:flutter_test/flutter_test.dart';
import 'package:memere_mobile/features/exam/domain/entities/exam_question_entity.dart';
import 'package:memere_mobile/features/exam/presentation/providers/exam_settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

ExamQuestionEntity _q(String id) => ExamQuestionEntity(
      questionId: id,
      text: 'Question $id',
      type: ExamQuestionType.multipleChoice,
      marks: 1,
      answers: const [],
    );

void main() {
  group('ExamSettings', () {
    test('chapter exams show topics, full exams hide them', () {
      expect(ExamSettings.defaultsFor(chapter: true).showTopic, isTrue);
      expect(ExamSettings.defaultsFor(chapter: false).showTopic, isFalse);
      expect(ExamSettings.defaultsFor(chapter: false).showUnit, isFalse);
    });

    test('round-trips through json', () {
      const s = ExamSettings(
        timerScale: 1.5,
        showTopic: true,
        showUnit: true,
        shuffle: true,
      );
      expect(ExamSettings.fromJson(s.toJson(), ExamSettings.fullDefaults), s);
    });

    test('falls back for missing or broken values', () {
      final s = ExamSettings.fromJson(
        {'timer_scale': -2, 'show_topic': 'yes', 'shuffle': true},
        ExamSettings.chapterDefaults,
      );
      expect(s.timerScale, 1);
      expect(s.showTopic, isTrue);
      expect(s.shuffle, isTrue);
      expect(ExamSettings.fromJson('junk', ExamSettings.fullDefaults),
          ExamSettings.fullDefaults);
    });
  });

  group('ExamSettingsStore', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('keeps separate defaults for chapter and full exams', () async {
      final store = ExamSettingsStore();
      expect(await store.defaults(chapter: true), ExamSettings.chapterDefaults);

      const mine = ExamSettings(
        timerScale: 2,
        showTopic: true,
        showUnit: true,
        shuffle: false,
      );
      await store.saveDefaults(mine, chapter: false);
      expect(await store.defaults(chapter: false), mine);
      expect(await store.defaults(chapter: true), ExamSettings.chapterDefaults);
    });

    test('remembers settings per attempt and drops the oldest', () async {
      final store = ExamSettingsStore();
      expect(await store.forAttempt('a0'), isNull);

      final shuffled = ExamSettings.fullDefaults.copyWith(shuffle: true);
      for (var i = 0; i <= ExamSettingsStore.keptAttempts; i++) {
        await store.saveForAttempt('a$i', shuffled);
      }
      expect(await store.forAttempt('a0'), isNull);
      expect(await store.forAttempt('a1'), shuffled);
      expect(await store.forAttempt('a${ExamSettingsStore.keptAttempts}'),
          shuffled);
    });
  });

  group('shuffleForAttempt', () {
    final questions = [for (var i = 0; i < 20; i++) _q('q$i')];
    List<String> ids(List<ExamQuestionEntity> qs) =>
        qs.map((q) => q.questionId).toList();

    test('gives the same order for the same attempt', () {
      expect(ids(shuffleForAttempt(questions, 'attempt-1')),
          ids(shuffleForAttempt(questions, 'attempt-1')));
    });

    test('keeps every question and leaves the input alone', () {
      final mixed = shuffleForAttempt(questions, 'attempt-1');
      expect(ids(mixed).toSet(), ids(questions).toSet());
      expect(ids(mixed), isNot(ids(questions)));
      expect(questions.first.questionId, 'q0');
    });

    test('differs between attempts', () {
      expect(ids(shuffleForAttempt(questions, 'attempt-1')),
          isNot(ids(shuffleForAttempt(questions, 'attempt-2'))));
    });
  });
}
