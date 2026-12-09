import 'package:flutter_test/flutter_test.dart';
import 'package:memere_mobile/features/exam/data/models/mock_exam_model.dart';
import 'package:memere_mobile/features/exam/domain/entities/mock_exam_entity.dart';
import 'package:memere_mobile/features/exam/presentation/providers/exam_hub_providers.dart';

MockExamEntity _exam(
  String title, {
  String subject = 'Mathematics',
  int? year,
  String? chapter,
}) =>
    MockExamEntity(
      id: title,
      title: title,
      subject: subject,
      grade: 12,
      durationMinutes: 120,
      totalMarks: 100,
      passMarks: 50,
      isPublished: true,
      year: year,
      chapter: chapter,
    );

void main() {
  group('groupExamsByYear', () {
    test('groups by year, newest first, subjects in order', () {
      final groups = groupExamsByYear([
        _exam('Maths 2015 NS', year: 2015),
        _exam('Physics 2018', subject: 'Physics', year: 2018),
        _exam('Biology 2018', subject: 'Biology', year: 2018),
        _exam('Maths 2018 R3', year: 2018),
        _exam('Maths 2018 R1', year: 2018),
        _exam('No year'),
        _exam('Unit 1', year: 2018, chapter: 'Unit 1'),
      ]);

      expect(groups.map((g) => g.year), [2018, 2015]);
      expect(groups.first.exams.map((e) => e.title), [
        'Biology 2018',
        'Maths 2018 R1',
        'Maths 2018 R3',
        'Physics 2018',
      ]);
      expect(groups.first.subjectCount, 3);
      expect(groups.last.exams.single.title, 'Maths 2015 NS');
    });

    test('is empty when no exam has a year', () {
      expect(groupExamsByYear([_exam('A'), _exam('B')]), isEmpty);
    });
  });

  test('the model reads and writes the year', () {
    final model = MockExamModel.fromJson(const {
      'id': 'e1',
      'title': 'Mathematics EUEE 2018 E.C.',
      'subject': 'Mathematics',
      'grade': 12,
      'year': 2018,
    });
    expect(model.year, 2018);
    expect(model.toJson()['year'], 2018);
    expect(MockExamModel.fromJson(const {'id': 'e2'}).year, isNull);
  });
}
