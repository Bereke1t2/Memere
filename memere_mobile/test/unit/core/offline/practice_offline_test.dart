import 'package:flutter_test/flutter_test.dart';
import 'package:memere_mobile/core/grading/offline_grader.dart';
import 'package:memere_mobile/core/offline/offline_attempt_factory.dart';
import 'package:memere_mobile/core/storage/hive/models/offline_exam.dart';
import 'package:memere_mobile/core/storage/hive/models/offline_question.dart';
import 'package:memere_mobile/features/exam/domain/entities/exam_check_entity.dart';
import 'package:memere_mobile/features/exam/presentation/providers/exam_attempt_provider.dart';

OfflineQuestion _mc(String id, int points, {String? chapter, int order = 0}) =>
    OfflineQuestion(
      id: id,
      text: 'Question $id',
      type: OfflineQuestionType.multipleChoice,
      points: points,
      orderIndex: order,
      chapter: chapter,
      explanation: 'Because of $id.',
      answers: [
        OfflineAnswer(
            id: '$id-right', text: 'Right', orderIndex: 0, isCorrect: true),
        OfflineAnswer(
            id: '$id-wrong', text: 'Wrong', orderIndex: 1, isCorrect: false),
      ],
    );

const _short = OfflineQuestion(
  id: 's',
  text: 'Capital of France?',
  type: OfflineQuestionType.shortAnswer,
  points: 2,
  orderIndex: 9,
  answers: [
    OfflineAnswer(id: 's-a', text: 'Paris', orderIndex: 0, isCorrect: true)
  ],
);

OfflineExam _exam() => OfflineExam(
      id: 'exam',
      title: 'Biology 2018 E.C.',
      subject: 'Biology',
      grade: 12,
      durationMinutes: 60,
      totalMarks: 10,
      passMarks: 5,
      questions: [
        _mc('new1', 3, chapter: 'Grade 12 Unit 1: Cells', order: 0),
        _mc('new2', 3, chapter: 'Grade 11 Unit 2: Genes', order: 1),
        _mc('old', 2, order: 2),
        _short,
      ],
      downloadedAt: DateTime(2026, 1, 1),
    );

void main() {
  group('examForSitting', () {
    test('keeps everything when old questions are included', () {
      final exam = _exam();
      expect(identical(examForSitting(exam, includeOld: true), exam), isTrue);
    });

    test('drops untagged questions and shrinks the pass mark', () {
      final sat = examForSitting(_exam(), includeOld: false);
      expect(sat.questions.map((q) => q.id), ['new1', 'new2']);
      expect(sat.totalMarks, 6);
      // 5 of 10 becomes 3 of 6.
      expect(sat.passMarks, 3);
    });
  });

  group('buildLocalExamAttempt', () {
    test('carries the mode and the trimmed question set', () {
      final a = buildLocalExamAttempt(
        _exam(),
        attemptId: 'local-1',
        mode: ExamMode.practice,
        includeOld: false,
      );
      expect(a.isPractice, isTrue);
      expect(a.includeOld, isFalse);
      expect(a.questions.length, 2);
      expect(a.totalMarks, 6);
      expect(a.expiresAt, isNotNull);
    });

    test('an untimed practice sitting has no deadline', () {
      final a = buildLocalExamAttempt(
        _exam(),
        attemptId: 'local-2',
        mode: ExamMode.practice,
        untimed: true,
      );
      expect(a.timed, isFalse);
      expect(a.expiresAt, isNull);
      expect(a.remainingSeconds, isNull);
    });
  });

  group('OfflineGrader.checkExamAnswer', () {
    test('a wrong choice reveals the right one and the explanation', () {
      final q = _mc('q', 1);
      final r = OfflineGrader.checkExamAnswer(q, const ['q-wrong']);
      expect(r.correct, isFalse);
      expect(r.correctAnswerIds, ['q-right']);
      expect(r.explanation, 'Because of q.');
    });

    test('a short answer reveals the accepted text', () {
      final r = OfflineGrader.checkExamAnswer(_short, ' paris ');
      expect(r.correct, isTrue);
      expect(r.correctTexts, ['Paris']);
      expect(r.correctAnswerIds, isEmpty);
    });
  });

  test('grading a trimmed practice sitting marks the result', () {
    final sat = examForSitting(_exam(), includeOld: false);
    final result = OfflineGrader.gradeExam(
      exam: sat,
      submission: offlineSubmissionFromRaw(sat.questions, {
        'new1': ['new1-right'],
        'new2': ['new2-right'],
      }),
      attemptId: 'local-3',
      mode: ExamMode.practice,
      includeOld: false,
    );
    expect(result.totalMarks, 6);
    expect(result.score, 6);
    expect(result.passed, isTrue);
    expect(result.isPractice, isTrue);
    expect(result.includeOld, isFalse);
  });

  group('lockedAnswerValue', () {
    test('reads every shape the server sends back', () {
      expect(
          lockedAnswerValue({
            'selected': ['a']
          }),
          ['a']);
      expect(lockedAnswerValue(['a', 'b']), ['a', 'b']);
      expect(lockedAnswerValue({'text': 'Paris'}), 'Paris');
      expect(lockedAnswerValue('Paris'), 'Paris');
      expect(lockedAnswerValue(''), isNull);
      expect(lockedAnswerValue(null), isNull);
    });
  });
}
