import '../../domain/entities/exam_question_feedback_entity.dart';
import '../../domain/entities/exam_result_entity.dart';
import '../../domain/entities/exam_subject_score_entity.dart';
import '../../domain/entities/mock_exam_entity.dart';

/// The bucket for questions that are only in the old curriculum.
const oldCurriculumLabel = 'Old curriculum';

final _gradePattern = RegExp(r'grade\s*(\d+)', caseSensitive: false);

/// The grade in a unit tag like "Grade 12 Unit 3: Ecology", or null.
int? gradeOfUnit(String? chapter) {
  final m = _gradePattern.firstMatch(chapter ?? '');
  return m == null ? null : int.tryParse(m.group(1)!);
}

/// Marks earned per grade, lowest grade first. Questions with no unit tag
/// are only in the old curriculum and come last, together.
List<ExamSubjectScoreEntity> scoresByGrade(
  List<ExamQuestionFeedbackEntity> feedback,
) {
  final earned = <int?, int>{};
  final possible = <int?, int>{};
  for (final f in feedback) {
    final chapter = f.chapter?.trim();
    // A tagged question whose tag names no grade still counts as new. An old
    // question counts under its old grade when it has one.
    final grade = chapter == null || chapter.isEmpty
        ? gradeOfUnit(f.oldChapter)
        : (gradeOfUnit(chapter) ?? 0);
    earned[grade] = (earned[grade] ?? 0) + f.marksAwarded;
    possible[grade] = (possible[grade] ?? 0) + f.marksPossible;
  }
  final grades = possible.keys.whereType<int>().toList()..sort();
  return [
    for (final g in grades)
      ExamSubjectScoreEntity(
        key: g == 0 ? 'Other units' : 'Grade $g',
        earned: earned[g]!,
        possible: possible[g]!,
      ),
    if (possible.containsKey(null))
      ExamSubjectScoreEntity(
        key: oldCurriculumLabel,
        earned: earned[null]!,
        possible: possible[null]!,
      ),
  ];
}

/// The units the student lost the most on, weakest first: at most [limit],
/// only units with a mark lost. When some unit had two or more questions,
/// units with a single question are left out, since one slip says little.
List<ExamSubjectScoreEntity> weakestUnits(
  List<ExamQuestionFeedbackEntity> feedback, {
  int limit = 3,
}) {
  final earned = <String, int>{};
  final possible = <String, int>{};
  final count = <String, int>{};
  final names = <String, String>{};
  for (final f in feedback) {
    final chapter = f.chapter?.trim();
    if (chapter == null || chapter.isEmpty || f.marksPossible <= 0) continue;
    final key = normalizeUnit(chapter);
    names.putIfAbsent(key, () => chapter);
    earned[key] = (earned[key] ?? 0) + f.marksAwarded;
    possible[key] = (possible[key] ?? 0) + f.marksPossible;
    count[key] = (count[key] ?? 0) + 1;
  }
  final anyRepeated = count.values.any((c) => c >= 2);
  final units = [
    for (final key in possible.keys)
      if (earned[key]! < possible[key]! && (!anyRepeated || count[key]! >= 2))
        ExamSubjectScoreEntity(
          key: names[key]!,
          earned: earned[key]!,
          possible: possible[key]!,
        ),
  ]..sort((a, b) {
      final byPercent = a.percentage.compareTo(b.percentage);
      if (byPercent != 0) return byPercent;
      // Same share: the one that cost more marks first.
      return (b.possible - b.earned).compareTo(a.possible - a.earned);
    });
  return units.take(limit).toList();
}

/// Unit tags compared without case or extra spaces.
String normalizeUnit(String chapter) =>
    chapter.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

/// The chapter exam for [unit] in the same subject, among [exams].
MockExamEntity? chapterExamFor(
  String unit,
  String subject,
  List<MockExamEntity> exams,
) {
  final key = normalizeUnit(unit);
  final s = subject.trim().toLowerCase();
  for (final e in exams) {
    final chapter = e.chapter;
    if (e.isChapterExam &&
        chapter != null &&
        normalizeUnit(chapter) == key &&
        e.subject.trim().toLowerCase() == s) {
      return e;
    }
  }
  return null;
}

/// How long the student took, overall and per question, against the
/// recommended pace.
class ExamPace {
  const ExamPace({
    required this.spent,
    required this.perQuestion,
    this.recommendedPerQuestion,
  });

  final Duration spent;
  final Duration perQuestion;

  /// The exam's time over its question count; null when it has no timer.
  final Duration? recommendedPerQuestion;

  /// Whether the student went faster than recommended.
  bool? get faster => recommendedPerQuestion == null
      ? null
      : perQuestion <= recommendedPerQuestion!;
}

/// The pace of [result], or null when the times are missing or odd (an
/// attempt left open for days says nothing about pace). [exam] gives the
/// recommended pace when known.
ExamPace? examPace(ExamResultEntity result, MockExamEntity? exam) {
  final start = result.startedAt;
  final end = result.submittedAt;
  final count = result.feedback.length;
  if (start == null || end == null || count == 0) return null;
  final spent = end.difference(start);
  if (spent.isNegative || spent.inSeconds < 1 || spent.inHours >= 12) {
    return null;
  }
  Duration? recommended;
  if (exam != null && exam.durationMinutes > 0 && exam.questionCount > 0) {
    recommended = Duration(
      seconds: (exam.durationMinutes * 60 / exam.questionCount).round(),
    );
  }
  return ExamPace(
    spent: spent,
    perQuestion: Duration(seconds: (spent.inSeconds / count).round()),
    recommendedPerQuestion: recommended,
  );
}

/// "1h 05m", "12m 30s" or "45s".
String paceLabel(Duration d) {
  final h = d.inHours;
  final m = d.inMinutes % 60;
  final s = d.inSeconds % 60;
  if (h > 0) return '${h}h ${m.toString().padLeft(2, '0')}m';
  if (m > 0) return '${m}m ${s.toString().padLeft(2, '0')}s';
  return '${s}s';
}
