import '../../domain/entities/mock_exam_entity.dart';
import '../providers/exam_hub_providers.dart';
import 'chapter_order.dart';

/// How a list of exams is ordered on the subject screen.
enum ExamSort {
  curriculum('Chapter order'),
  reverse('Reverse order'),
  newest('Newest first'),
  oldest('Oldest first'),
  notTakenFirst('Not taken first'),
  weakestFirst('Lowest score first'),
  bestFirst('Highest score first'),
  name('A to Z');

  const ExamSort(this.label);

  final String label;

  /// Chapter order keeps the grade sections; the other orders are flat.
  bool get groupsByGrade => this == curriculum || this == reverse;

  static const chapterOptions = [
    curriculum,
    reverse,
    notTakenFirst,
    weakestFirst,
    bestFirst,
    name,
  ];

  static const fullMockOptions = [
    newest,
    oldest,
    notTakenFirst,
    weakestFirst,
    bestFirst,
    name,
  ];
}

/// The grade a chapter belongs to: the one its name states, else the exam's.
int chapterGrade(MockExamEntity exam) =>
    parseChapter(exam.chapter ?? '').grade ?? exam.grade;

/// Chapter exams in reading order: by grade, then by chapter name.
int compareCurriculum(MockExamEntity a, MockExamEntity b) {
  final g = chapterGrade(a).compareTo(chapterGrade(b));
  if (g != 0) return g;
  return compareChapters(a.displayTitle, b.displayTitle);
}

/// Returns [exams] ordered by [sort]. Ties keep the order the list came in,
/// and exams not taken yet go last in the score orders.
List<MockExamEntity> sortExams(
  List<MockExamEntity> exams,
  ExamSort sort,
  Map<String, ExamProgress> progress,
) {
  final base = [...exams];
  final index = {for (var i = 0; i < base.length; i++) base[i].id: i};
  int tie(MockExamEntity a, MockExamEntity b) =>
      index[a.id]!.compareTo(index[b.id]!);
  double? best(MockExamEntity e) => progress[e.id]?.bestPercentage;
  int byDate(MockExamEntity a, MockExamEntity b) {
    final x = a.createdAt;
    final y = b.createdAt;
    if (x == null && y == null) return 0;
    if (x == null) return 1;
    if (y == null) return -1;
    return x.compareTo(y);
  }

  int Function(MockExamEntity, MockExamEntity) cmp;
  switch (sort) {
    case ExamSort.curriculum:
      cmp = compareCurriculum;
    case ExamSort.reverse:
      cmp = (a, b) => compareCurriculum(b, a);
    case ExamSort.newest:
      cmp = (a, b) => byDate(b, a);
    case ExamSort.oldest:
      cmp = byDate;
    case ExamSort.notTakenFirst:
      cmp = (a, b) {
        final x = best(a) == null ? 0 : 1;
        final y = best(b) == null ? 0 : 1;
        return x.compareTo(y);
      };
    case ExamSort.weakestFirst:
    case ExamSort.bestFirst:
      final sign = sort == ExamSort.weakestFirst ? 1 : -1;
      cmp = (a, b) {
        final x = best(a);
        final y = best(b);
        if (x == null && y == null) return 0;
        if (x == null) return 1;
        if (y == null) return -1;
        return sign * x.compareTo(y);
      };
    case ExamSort.name:
      cmp = (a, b) => compareChapters(a.displayTitle, b.displayTitle);
  }
  base.sort((a, b) {
    final c = cmp(a, b);
    return c != 0 ? c : tie(a, b);
  });
  return base;
}
