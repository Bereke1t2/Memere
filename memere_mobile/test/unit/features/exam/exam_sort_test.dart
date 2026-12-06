import 'package:flutter_test/flutter_test.dart';
import 'package:memere_mobile/features/exam/domain/entities/mock_exam_entity.dart';
import 'package:memere_mobile/features/exam/presentation/providers/exam_hub_providers.dart';
import 'package:memere_mobile/features/exam/presentation/utils/chapter_order.dart';
import 'package:memere_mobile/features/exam/presentation/utils/exam_sort.dart';

MockExamEntity _chapter(String chapter, {int grade = 12}) => MockExamEntity(
      id: chapter,
      title: chapter,
      subject: 'Mathematics',
      grade: grade,
      durationMinutes: 10,
      totalMarks: 4,
      passMarks: 2,
      isPublished: true,
      chapter: chapter,
    );

void main() {
  group('parseChapter', () {
    test('splits grade, unit and title', () {
      final c = parseChapter('Grade 10 Unit 3: Circles');
      expect(c.grade, 10);
      expect(c.unit, 3);
      expect(c.title, 'Circles');
    });

    test('works without a grade or a title', () {
      expect(parseChapter('Unit 7').title, 'Unit 7');
      expect(parseChapter('Unit 7').grade, isNull);
      expect(parseChapter('Genetics').title, 'Genetics');
      expect(parseChapter('Genetics').unit, isNull);
    });
  });

  group('sortExams', () {
    final exams = [
      _chapter('Grade 11 Unit 2: Limits'),
      _chapter('Grade 9 Unit 10: Stats'),
      _chapter('Grade 9 Unit 2: Sets'),
      _chapter('Unit 1: Intro'), // no grade: uses the exam's (12)
    ];

    test('chapter order goes by grade, then unit number', () {
      final ids =
          sortExams(exams, ExamSort.curriculum, const {}).map((e) => e.id);
      expect(ids, [
        'Grade 9 Unit 2: Sets',
        'Grade 9 Unit 10: Stats',
        'Grade 11 Unit 2: Limits',
        'Unit 1: Intro',
      ]);
    });

    test('score orders put exams not taken last', () {
      final progress = {
        'Grade 9 Unit 2: Sets': const ExamProgress(bestPercentage: 80),
        'Unit 1: Intro': const ExamProgress(bestPercentage: 40),
      };
      final weakest =
          sortExams(exams, ExamSort.weakestFirst, progress).map((e) => e.id);
      expect(weakest.take(2), ['Unit 1: Intro', 'Grade 9 Unit 2: Sets']);
      final notTaken =
          sortExams(exams, ExamSort.notTakenFirst, progress).map((e) => e.id);
      expect(notTaken.take(2),
          ['Grade 11 Unit 2: Limits', 'Grade 9 Unit 10: Stats']);
    });
  });
}
