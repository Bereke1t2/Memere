import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_sizes.dart';
import '../../../../core/errors/failures.dart';
import '../../domain/entities/mock_exam_entity.dart';
import '../providers/exam_hub_providers.dart';
import '../providers/exam_local_providers.dart';
import '../providers/exam_providers.dart';
import '../widgets/exam_empty_state.dart';
import '../widgets/exam_hub_widgets.dart';
import '../widgets/exam_launcher.dart';

/// Every subject's entrance exam from one year (Ethiopian calendar), grouped
/// by subject.
class YearExamsScreen extends ConsumerWidget {
  const YearExamsScreen({super.key, required this.year});

  final int year;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final examsAsync = ref.watch(yearExamsProvider(year));

    Future<void> refresh() async {
      ref
        ..invalidate(myAllExamAttemptsProvider)
        ..invalidate(localExamResultsProvider);
      await ref
          .refresh(examYearsProvider.future)
          .catchError((_) => const <ExamYearGroup>[]);
    }

    return Scaffold(
      backgroundColor: AppColors.bgPrimary,
      appBar: AppBar(
        backgroundColor: AppColors.bgPrimary,
        surfaceTintColor: Colors.transparent,
        foregroundColor: AppColors.textPrimary,
        titleSpacing: 0,
        title: Row(
          children: [
            const Icon(Icons.calendar_month_rounded,
                size: 20, color: AppColors.textSecondary),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                '$year E.C. entrance exams',
                overflow: TextOverflow.ellipsis,
                style:
                    const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ),
      ),
      body: examsAsync.when(
        loading: () => const Center(
          child: CircularProgressIndicator(
            strokeWidth: 2,
            color: AppColors.brandEmerald,
          ),
        ),
        error: (error, _) => ExamEmptyState(
          icon: Icons.wifi_off_rounded,
          title: 'Could not load the $year exams',
          body: error is Failure
              ? error.message
              : 'Check your connection and try again.',
          buttonLabel: 'Retry',
          onPressed: () => ref.invalidate(examYearsProvider),
        ),
        data: (exams) => _YearExamList(
          year: year,
          exams: exams,
          onRefresh: refresh,
        ),
      ),
    );
  }
}

class _YearExamList extends ConsumerWidget {
  const _YearExamList({
    required this.year,
    required this.exams,
    required this.onRefresh,
  });

  final int year;
  final List<MockExamEntity> exams;
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final progress = ref.watch(examProgressByIdProvider);
    final downloaded = ref.watch(downloadedExamIdsProvider);

    if (exams.isEmpty) {
      return RefreshIndicator(
        color: AppColors.brandEmerald,
        backgroundColor: AppColors.bgSecondary,
        onRefresh: onRefresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            const SizedBox(height: AppSizes.xxl),
            ExamEmptyState(
              icon: Icons.calendar_month_rounded,
              title: 'No exams for $year E.C.',
              body: 'Pull down to refresh, or find exams under Subjects.',
            ),
          ],
        ),
      );
    }

    final done =
        exams.where((e) => progress[e.id]?.isCompleted ?? false).length;

    // Rows: a header each time the subject changes, then its exams. The
    // provider already orders the exams by subject.
    final rows = <Object>[];
    String? subject;
    for (final exam in exams) {
      if (exam.subject != subject) {
        subject = exam.subject;
        rows.add(subject);
      }
      rows.add(exam);
    }

    return RefreshIndicator(
      color: AppColors.brandEmerald,
      backgroundColor: AppColors.bgSecondary,
      onRefresh: onRefresh,
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(
          AppSizes.screenPaddingH,
          0,
          AppSizes.screenPaddingH,
          AppSizes.xl,
        ),
        itemCount: rows.length + 1,
        itemBuilder: (context, i) {
          if (i == 0) {
            return Padding(
              padding: const EdgeInsets.only(bottom: AppSizes.sm),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '$done of ${exams.length} exams taken',
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: AppColors.textMuted,
                    ),
                  ),
                  const SizedBox(height: 6),
                  ProgressStrip(
                    value: done / exams.length,
                    label: '${(done * 100 / exams.length).round()}%',
                  ),
                ],
              ),
            );
          }
          final row = rows[i - 1];
          if (row is String) {
            return _SubjectHeader(subject: row, first: i == 1);
          }
          final exam = row as MockExamEntity;
          final p = progress[exam.id];
          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: ExamListTile(
              exam: exam,
              progress: p,
              downloaded: downloaded.contains(exam.id),
              // An open attempt resumes straight away; otherwise confirm
              // first, because starting runs the timer.
              onTap: () => p?.inProgressAttemptId != null
                  ? startExamNow(context, ref, exam)
                  : confirmAndStartExam(context, ref, exam),
            ),
          );
        },
      ),
    );
  }
}

class _SubjectHeader extends StatelessWidget {
  const _SubjectHeader({required this.subject, required this.first});

  final String subject;
  final bool first;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding:
          EdgeInsets.only(top: first ? AppSizes.sm : AppSizes.md, bottom: 8),
      child: Row(
        children: [
          Icon(subjectIcon(subject), size: 16, color: AppColors.textSecondary),
          const SizedBox(width: 6),
          Text(
            subject,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w800,
              color: AppColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}
