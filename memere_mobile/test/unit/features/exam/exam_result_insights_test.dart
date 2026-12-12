import 'package:flutter_test/flutter_test.dart';
import 'package:memere_mobile/features/exam/domain/entities/exam_attempt_entity.dart';
import 'package:memere_mobile/features/exam/domain/entities/exam_question_feedback_entity.dart';
import 'package:memere_mobile/features/exam/domain/entities/exam_result_entity.dart';
import 'package:memere_mobile/features/exam/domain/entities/mock_exam_entity.dart';
import 'package:memere_mobile/features/exam/presentation/widgets/exam_result_insights.dart';

ExamQuestionFeedbackEntity q(String? chapter,
        {required bool right, int marks = 1}) =>
    ExamQuestionFeedbackEntity(
      questionId:
          '${chapter ?? 'old'}-$right-${DateTime.now().microsecondsSinceEpoch}',
      chapter: chapter,
      correct: right,
      marksAwarded: right ? marks : 0,
      marksPossible: marks,
      selectedAnswers: const [],
      correctAnswerIds: const [],
    );

const _u1 = 'Grade 12 Unit 1: Sets';
const _u2 = 'Grade 11 Unit 4: Functions';
const _u3 = 'Grade 9 Unit 2: Numbers';

void main() {
  test('scores by grade, lowest first, with old curriculum last', () {
    final scores = scoresByGrade([
      q(_u1, right: true),
      q(_u1, right: false),
      q(null, right: true),
      q(_u2, right: true),
      q(_u3, right: false),
    ]);
    expect(scores.map((s) => s.key), [
      'Grade 9',
      'Grade 11',
      'Grade 12',
      oldCurriculumLabel,
    ]);
    expect(scores[2].earned, 1);
    expect(scores[2].possible, 2);
    expect(scores.last.earned, 1);
  });

  test('old questions count under their old grade when they have one', () {
    ExamQuestionFeedbackEntity old(String? oldChapter, {required bool right}) =>
        ExamQuestionFeedbackEntity(
          questionId: 'old-$oldChapter-$right',
          oldChapter: oldChapter,
          correct: right,
          marksAwarded: right ? 1 : 0,
          marksPossible: 1,
          selectedAnswers: const [],
          correctAnswerIds: const [],
        );
    final scores = scoresByGrade([
      q(_u1, right: true),
      old('Grade 12 Unit 1', right: false),
      old('Grade 10 Unit 2', right: true),
      old(null, right: true),
    ]);
    expect(
        scores.map((s) => s.key), ['Grade 10', 'Grade 12', oldCurriculumLabel]);
    expect(scores[1].earned, 1);
    expect(scores[1].possible, 2);
    expect(scores.last.possible, 1);
  });

  test('weakest units skip perfect ones and single slips', () {
    final units = weakestUnits([
      q(_u1, right: false),
      q(_u1, right: false),
      q(_u1, right: true),
      q(_u2, right: true),
      q(_u2, right: true),
      q(_u3, right: false), // one question only
      q(null, right: false), // old curriculum: no unit
    ]);
    expect(units.map((u) => u.key), [_u1]);
    expect(units.single.earned, 1);
    expect(units.single.possible, 3);
  });

  test('weakest units: lower share first, then more marks lost', () {
    final units = weakestUnits([
      q(_u1, right: false, marks: 2),
      q(_u1, right: true, marks: 2),
      q(_u2, right: false),
      q(_u2, right: true),
      q(_u3, right: false),
      q(_u3, right: false),
    ]);
    expect(units.map((u) => u.key), [_u3, _u1, _u2]);
  });

  test('finds the chapter exam of a unit in the same subject', () {
    const exams = [
      MockExamEntity(
        id: 'chem',
        title: 'Chemistry · Grade 12 · Unit 1',
        subject: 'Chemistry',
        grade: 12,
        durationMinutes: 20,
        totalMarks: 10,
        passMarks: 5,
        isPublished: true,
        chapter: _u1,
      ),
      MockExamEntity(
        id: 'math',
        title: 'Maths · Grade 12 · Unit 1',
        subject: 'Maths',
        grade: 12,
        durationMinutes: 20,
        totalMarks: 10,
        passMarks: 5,
        isPublished: true,
        chapter: 'grade 12  unit 1: sets',
      ),
    ];
    expect(chapterExamFor(_u1, 'Maths', exams)?.id, 'math');
    expect(chapterExamFor(_u2, 'Maths', exams), isNull);
  });

  group('pace', () {
    ExamResultEntity result(DateTime? start, DateTime? end, int questions) =>
        ExamResultEntity(
          attemptId: 'a',
          examId: 'e',
          status: ExamAttemptStatus.graded,
          score: 0,
          totalMarks: questions,
          percentage: 0,
          passMarks: 0,
          passed: false,
          startedAt: start,
          submittedAt: end,
          feedback: [for (var i = 0; i < questions; i++) q(_u1, right: true)],
          subjectBreakdown: const {},
        );
    const exam = MockExamEntity(
      id: 'e',
      title: 'Maths 2015',
      subject: 'Maths',
      grade: 12,
      durationMinutes: 120,
      totalMarks: 100,
      passMarks: 50,
      isPublished: true,
      questionCount: 100,
    );
    final start = DateTime(2026, 12, 1, 9);

    test('per question against the recommended pace', () {
      final p = examPace(
        result(start, start.add(const Duration(minutes: 50)), 50),
        exam,
      )!;
      expect(p.perQuestion, const Duration(minutes: 1));
      expect(p.recommendedPerQuestion, const Duration(seconds: 72));
      expect(p.faster, isTrue);
      expect(paceLabel(p.spent), '50m 00s');
    });

    test('no pace for missing or odd times', () {
      expect(examPace(result(null, start, 5), exam), isNull);
      expect(
        examPace(result(start, start.add(const Duration(days: 2)), 5), exam),
        isNull,
      );
      final noExam = examPace(
          result(start, start.add(const Duration(minutes: 5)), 5), null)!;
      expect(noExam.faster, isNull);
    });
  });
}
