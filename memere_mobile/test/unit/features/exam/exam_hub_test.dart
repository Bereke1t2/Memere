import 'package:flutter_test/flutter_test.dart';
import 'package:memere_mobile/features/exam/data/models/exam_subject_model.dart';
import 'package:memere_mobile/features/exam/data/models/mock_exam_model.dart';
import 'package:memere_mobile/features/exam/domain/entities/mock_exam_entity.dart';
import 'package:memere_mobile/features/exam/presentation/screens/mock_exam_catalog_screen.dart';
import 'package:memere_mobile/features/exam/presentation/utils/chapter_order.dart';

MockExamEntity _exam(String title, {String subject = 'Biology', String? chapter}) =>
    MockExamEntity(
      id: title,
      title: title,
      subject: subject,
      grade: 12,
      durationMinutes: 30,
      totalMarks: 10,
      passMarks: 5,
      isPublished: true,
      chapter: chapter,
    );

void main() {
  group('compareChapters', () {
    test('orders numbers by value, not by text', () {
      final chapters = ['Unit 10', 'Unit 2', 'unit 1: Cells', 'Unit 3'];
      chapters.sort(compareChapters);
      expect(chapters, ['unit 1: Cells', 'Unit 2', 'Unit 3', 'Unit 10']);
    });

    test('puts numbered chapters before named ones and ignores case', () {
      final chapters = ['genetics', '2 Ecology', 'Cells', '1 Intro'];
      chapters.sort(compareChapters);
      expect(chapters, ['1 Intro', '2 Ecology', 'Cells', 'genetics']);
    });
  });

  group('searchExams', () {
    final exams = [
      _exam('Biology · Grade 12 · Unit 3', chapter: 'Unit 3: Ecology'),
      _exam('Physics 2015 EUEE', subject: 'Physics'),
      _exam('Biology 2014 EUEE'),
    ];

    test('matches every word across title, subject and chapter', () {
      expect(searchExams(exams, 'bio ecology').map((e) => e.id),
          ['Biology · Grade 12 · Unit 3']);
      expect(searchExams(exams, 'euee').length, 2);
      expect(searchExams(exams, 'chemistry'), isEmpty);
    });

    test('an empty query returns everything', () {
      expect(searchExams(exams, '   ').length, 3);
    });
  });

  test('MockExamModel reads the chapter and exposes the display title', () {
    final chapter = MockExamModel.fromJson({
      'id': 'a',
      'title': 'Biology · Grade 12 · Unit 3',
      'subject': 'Biology',
      'chapter': 'Unit 3',
      'grade': 12,
      'duration_minutes': 15,
      'total_marks': 6,
      'pass_marks': 3,
      'is_published': true,
    });
    expect(chapter.isChapterExam, isTrue);
    expect(chapter.displayTitle, 'Unit 3');

    final full = MockExamModel.fromJson({'id': 'b', 'title': 'Mock 1'});
    expect(full.isChapterExam, isFalse);
    expect(full.displayTitle, 'Mock 1');
  });

  test('ExamSubjectModel parses counts and computes progress', () {
    final s = ExamSubjectModel.fromJson({
      'subject': 'Biology',
      'full_exams': 2,
      'chapter_exams': 6,
      'completed_exams': 2,
    });
    expect(s.totalExams, 8);
    expect(s.progress, 0.25);

    final empty = ExamSubjectModel.fromJson({'subject': 'Civics'});
    expect(empty.progress, 0);
  });
}
