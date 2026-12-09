import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/errors/failures.dart';
import '../../../../core/offline/offline_providers.dart';
import '../../../../core/storage/hive/models/downloaded_item.dart';
import '../../../../core/storage/hive/models/offline_exam.dart';
import '../../domain/entities/exam_attempt_history_entity.dart';
import '../../domain/entities/exam_subject_entity.dart';
import '../../domain/entities/mock_exam_entity.dart';
import '../../domain/usecases/list_mock_exams_usecase.dart';
import '../utils/exam_sort.dart';
import 'exam_local_providers.dart';
import 'exam_providers.dart';

/// The grade the exam hub shows. The platform targets Grade 12 national exam
/// preparation, which is what the catalog has always defaulted to.
const examHubGrade = 12;

/// Upper bound on pages fetched when a screen needs a whole list (100 exams
/// per page), so a runaway cursor can never loop forever.
const _maxPages = 10;

/// Subject counts as the server reports them, from a single
/// `GET /mock-exams/subjects` call. Offline, the downloaded exams are
/// summarized instead so the hub still opens. Use [examSubjectsProvider].
final examSubjectsRawProvider =
    FutureProvider.autoDispose<List<ExamSubjectEntity>>((ref) async {
  final result = await ref
      .watch(examRepositoryProvider)
      .listExamSubjects(grade: examHubGrade);
  return result.fold(
    (failure) {
      final offline = _summarize(_downloadedExams(ref));
      if (offline.isNotEmpty) return offline;
      throw failure;
    },
    (subjects) => subjects.where((s) => s.totalExams > 0).toList(),
  );
});

/// Subject tiles for the hub home. Completion counts the exams the server
/// graded plus the ones graded on this device (as a guest or offline), each
/// exam once.
final examSubjectsProvider =
    FutureProvider.autoDispose<List<ExamSubjectEntity>>((ref) async {
  final subjects = await ref.watch(examSubjectsRawProvider.future);
  final serverDone = {
    for (final a in ref.watch(myAllExamAttemptsProvider).valueOrNull ??
        const <ExamAttemptHistoryEntity>[])
      if (a.isGraded) a.examId,
  };
  final localDone = <String, Set<String>>{};
  for (final r in ref.watch(localExamResultsProvider)) {
    if (serverDone.contains(r.examId)) continue;
    localDone
        .putIfAbsent(r.subject.trim().toLowerCase(), () => {})
        .add(r.examId);
  }
  if (localDone.isEmpty) return subjects;
  return [
    for (final s in subjects)
      ExamSubjectEntity(
        subject: s.subject,
        fullExams: s.fullExams,
        chapterExams: s.chapterExams,
        completedExams: (s.completedExams +
                (localDone[s.subject.trim().toLowerCase()]?.length ?? 0))
            .clamp(0, s.totalExams)
            .toInt(),
      ),
  ];
});

/// The exams of one subject, split the way the subject screen shows them.
class SubjectExams {
  const SubjectExams({required this.chapters, required this.fullMocks});

  /// Chapter exams in reading order: by grade, then "Unit 1", "Unit 2",
  /// ... "Unit 10".
  final List<MockExamEntity> chapters;

  /// Full mock exams, newest first.
  final List<MockExamEntity> fullMocks;
}

/// Everything for one subject screen. Chapter exams and full mocks are fetched
/// in parallel with the server-side `kind` filter, so neither list has to be
/// dug out of a mixed, paginated feed.
final subjectExamsProvider = FutureProvider.autoDispose
    .family<SubjectExams, String>((ref, subject) async {
  final results = await Future.wait([
    _fetchAll(ref, subject: subject, kind: 'chapter'),
    _fetchAll(ref, subject: subject, kind: 'full'),
  ]);
  final chapters = results[0]
      .where((e) => e.isChapterExam && e.totalMarks > 0)
      .toList()
    ..sort(compareCurriculum);
  final fullMocks = results[1].where((e) => !e.isChapterExam).toList();
  return SubjectExams(chapters: chapters, fullMocks: fullMocks);
});

/// One year of past entrance exams on the hub's "Years" view.
class ExamYearGroup {
  const ExamYearGroup({required this.year, required this.exams});

  /// Ethiopian-calendar year, e.g. 2018.
  final int year;

  /// That year's full exams, ordered by subject then title.
  final List<MockExamEntity> exams;

  /// Number of different subjects with an exam this year.
  int get subjectCount =>
      exams.map((e) => e.subject.trim().toLowerCase()).toSet().length;
}

/// Full exams that have a year, grouped by year, newest year first. Chapter
/// exams never have a year: they mix questions from many years.
final examYearsProvider =
    FutureProvider.autoDispose<List<ExamYearGroup>>((ref) async {
  final exams = await _fetchAll(ref, kind: 'full');
  return groupExamsByYear(exams);
});

/// The exams of one year, for the year screen.
final yearExamsProvider = FutureProvider.autoDispose
    .family<List<MockExamEntity>, int>((ref, year) async {
  final groups = await ref.watch(examYearsProvider.future);
  for (final g in groups) {
    if (g.year == year) return g.exams;
  }
  return const [];
});

/// Groups full exams with a year by that year, newest first, each year's
/// exams ordered by subject and then title.
List<ExamYearGroup> groupExamsByYear(List<MockExamEntity> exams) {
  final byYear = <int, List<MockExamEntity>>{};
  for (final e in exams) {
    final year = e.year;
    if (year == null || e.isChapterExam) continue;
    byYear.putIfAbsent(year, () => []).add(e);
  }
  final years = byYear.keys.toList()..sort((a, b) => b.compareTo(a));
  return [
    for (final y in years)
      ExamYearGroup(
        year: y,
        exams: byYear[y]!
          ..sort((a, b) {
            final s =
                a.subject.toLowerCase().compareTo(b.subject.toLowerCase());
            return s != 0 ? s : a.title.compareTo(b.title);
          }),
      ),
  ];
}

/// Every published exam of the hub's grade, for search and for naming the
/// exam behind an unfinished attempt. Only loaded when one of those needs it.
final allHubExamsProvider =
    FutureProvider.autoDispose<List<MockExamEntity>>((ref) async {
  return _fetchAll(ref);
});

/// The student's results per exam id, derived from the one attempts call the
/// app already makes, so chapter rows don't each fetch their own history.
class ExamProgress {
  const ExamProgress({this.bestPercentage, this.inProgressAttemptId});

  /// Best graded percentage, or null if never finished.
  final double? bestPercentage;

  /// Set when an attempt is still open.
  final String? inProgressAttemptId;

  bool get isCompleted => bestPercentage != null;
}

final examProgressByIdProvider =
    Provider.autoDispose<Map<String, ExamProgress>>((ref) {
  final attempts = ref.watch(myAllExamAttemptsProvider).valueOrNull ??
      const <ExamAttemptHistoryEntity>[];
  final best = <String, double>{};
  final open = <String, String>{};
  // Results graded on this device count too: a guest has no server attempts.
  for (final r in ref.watch(localExamResultsProvider)) {
    if (r.percentage > (best[r.examId] ?? -1)) best[r.examId] = r.percentage;
  }
  for (final a in attempts) {
    if (a.isGraded) {
      final pct = a.percentage ?? 0;
      if (pct > (best[a.examId] ?? -1)) best[a.examId] = pct;
    } else if (a.status == 'in_progress') {
      open.putIfAbsent(a.examId, () => a.attemptId);
    }
  }
  return {
    for (final id in {...best.keys, ...open.keys})
      id: ExamProgress(bestPercentage: best[id], inProgressAttemptId: open[id]),
  };
});

/// The most recent unfinished attempt with its exam, for the hub's
/// "Continue" card. Null when there is nothing to continue.
final continueExamProvider =
    FutureProvider.autoDispose<(MockExamEntity, ExamAttemptHistoryEntity)?>(
        (ref) async {
  final attempts = await ref.watch(myAllExamAttemptsProvider.future);
  final open = attempts.where((a) => a.status == 'in_progress').toList()
    ..sort((a, b) => b.startedAt.compareTo(a.startedAt));
  if (open.isEmpty) return null;
  final exams = await ref.watch(allHubExamsProvider.future);
  for (final attempt in open) {
    for (final exam in exams) {
      if (exam.id == attempt.examId) return (exam, attempt);
    }
  }
  return null;
});

Future<List<MockExamEntity>> _fetchAll(
  Ref ref, {
  String? subject,
  String? kind,
}) async {
  final useCase = ref.read(listMockExamsUseCaseProvider);
  final out = <MockExamEntity>[];
  final seen = <String>{};
  String? cursor;
  for (var page = 0; page < _maxPages; page++) {
    final result = await useCase(
      ListMockExamsParams(
        limit: 100,
        after: cursor,
        subject: subject,
        grade: examHubGrade,
        kind: kind,
      ),
    );
    final Failure? failure = result.fold((f) => f, (_) => null);
    if (failure != null) {
      // Offline on the first page: fall back to downloaded exams. A failure
      // after the first page keeps what was already loaded.
      if (page > 0) break;
      final offline = _downloadedExams(ref).where((e) {
        if (subject != null && e.subject != subject) return false;
        // Downloads don't record a chapter, so offline they all count as
        // full mocks.
        return kind != 'chapter';
      }).toList();
      if (offline.isNotEmpty || kind == 'chapter') return offline;
      throw failure;
    }
    final pageData = result.getOrElse((_) => throw StateError('unreachable'));
    for (final exam in pageData.exams) {
      if (seen.add(exam.id)) out.add(exam);
    }
    cursor = pageData.nextCursor;
    if (cursor == null || cursor.isEmpty) break;
  }
  return out;
}

/// Downloaded exams as catalog entries (answer keys are never part of these),
/// so the hub stays usable offline.
List<MockExamEntity> _downloadedExams(Ref ref) {
  final store = ref.read(downloadStoreProvider);
  return store
      .listDownloads()
      .where((item) => item.type == DownloadType.exam)
      .map((item) => store.getOfflineExam(item.id))
      .whereType<OfflineExam>()
      .map(
        (exam) => MockExamEntity(
          id: exam.id,
          courseId: exam.courseId,
          title: exam.title,
          subject: exam.subject,
          grade: exam.grade,
          durationMinutes: exam.durationMinutes,
          totalMarks: exam.totalMarks,
          passMarks: exam.passMarks,
          instructions: exam.instructions,
          isPublished: true,
        ),
      )
      .toList();
}

List<ExamSubjectEntity> _summarize(List<MockExamEntity> exams) {
  final bySubject = <String, int>{};
  for (final e in exams) {
    if (e.subject.isEmpty) continue;
    bySubject[e.subject] = (bySubject[e.subject] ?? 0) + 1;
  }
  final out = bySubject.entries
      .map(
        (e) => ExamSubjectEntity(
          subject: e.key,
          fullExams: e.value,
          chapterExams: 0,
          completedExams: 0,
        ),
      )
      .toList()
    ..sort((a, b) => a.subject.compareTo(b.subject));
  return out;
}
