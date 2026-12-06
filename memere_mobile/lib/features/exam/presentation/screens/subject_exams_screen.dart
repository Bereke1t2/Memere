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
import '../widgets/mock_exam_card.dart';

/// One subject's exams: its chapter exams in reading order, and its full mock
/// exams. Opens on Chapters when the subject has any.
class SubjectExamsScreen extends ConsumerWidget {
  const SubjectExamsScreen({super.key, required this.subject});

  final String subject;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final examsAsync = ref.watch(subjectExamsProvider(subject));

    Future<void> refresh() async {
      ref.invalidate(myAllExamAttemptsProvider);
      ref.invalidate(localExamResultsProvider);
      ref.invalidate(examSubjectsRawProvider);
      await ref
          .refresh(subjectExamsProvider(subject).future)
          .catchError((_) => const SubjectExams(chapters: [], fullMocks: []));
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
            Icon(subjectIcon(subject),
                size: 20, color: AppColors.textSecondary),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                subject,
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
          title: 'Could not load $subject exams',
          body: error is Failure
              ? error.message
              : 'Check your connection and try again.',
          buttonLabel: 'Retry',
          onPressed: () => ref.invalidate(subjectExamsProvider(subject)),
        ),
        data: (exams) => _SubjectTabs(exams: exams, onRefresh: refresh),
      ),
    );
  }
}

class _SubjectTabs extends ConsumerWidget {
  const _SubjectTabs({required this.exams, required this.onRefresh});

  final SubjectExams exams;
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final progress = ref.watch(examProgressByIdProvider);
    final all = [...exams.chapters, ...exams.fullMocks];
    final done = all.where((e) => progress[e.id]?.isCompleted ?? false).length;

    return DefaultTabController(
      length: 2,
      initialIndex:
          exams.chapters.isEmpty && exams.fullMocks.isNotEmpty ? 1 : 0,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSizes.screenPaddingH,
              0,
              AppSizes.screenPaddingH,
              AppSizes.md,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  all.isEmpty
                      ? 'Nothing to practise yet'
                      : '$done of ${all.length} exams completed',
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: AppColors.textMuted,
                  ),
                ),
                const SizedBox(height: 6),
                ProgressStrip(
                  value: all.isEmpty ? 0 : done / all.length,
                  label: all.isEmpty
                      ? '0%'
                      : '${(done * 100 / all.length).round()}%',
                ),
              ],
            ),
          ),
          Container(
            margin: const EdgeInsets.symmetric(
              horizontal: AppSizes.screenPaddingH,
            ),
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: AppColors.bgSecondary,
              borderRadius: BorderRadius.circular(AppSizes.radiusMd),
              border: Border.all(color: AppColors.borderStrong),
            ),
            child: TabBar(
              dividerColor: Colors.transparent,
              indicatorSize: TabBarIndicatorSize.tab,
              indicator: BoxDecoration(
                color: AppColors.bgQuaternary,
                borderRadius: BorderRadius.circular(AppSizes.radiusSm),
              ),
              labelColor: AppColors.textPrimary,
              unselectedLabelColor: AppColors.textMuted,
              labelStyle: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w800,
              ),
              tabs: [
                Tab(height: 36, text: 'Chapters · ${exams.chapters.length}'),
                Tab(height: 36, text: 'Full mocks · ${exams.fullMocks.length}'),
              ],
            ),
          ),
          const SizedBox(height: AppSizes.md),
          Expanded(
            child: TabBarView(
              children: [
                _ChapterList(
                  chapters: exams.chapters,
                  progress: progress,
                  onRefresh: onRefresh,
                ),
                _FullMockGrid(exams: exams.fullMocks, onRefresh: onRefresh),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ChapterList extends ConsumerWidget {
  const _ChapterList({
    required this.chapters,
    required this.progress,
    required this.onRefresh,
  });

  final List<MockExamEntity> chapters;
  final Map<String, ExamProgress> progress;
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return RefreshIndicator(
      color: AppColors.brandEmerald,
      backgroundColor: AppColors.bgSecondary,
      onRefresh: onRefresh,
      child: chapters.isEmpty
          ? ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              children: const [
                SizedBox(height: AppSizes.xxl),
                ExamEmptyState(
                  icon: Icons.bookmark_outline_rounded,
                  title: 'No chapter exams yet',
                  body:
                      'Chapter exams appear once exams for this subject have questions tagged by chapter.',
                ),
              ],
            )
          : ListView.separated(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(
                AppSizes.screenPaddingH,
                0,
                AppSizes.screenPaddingH,
                AppSizes.xl,
              ),
              itemCount: chapters.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (context, i) {
                final exam = chapters[i];
                final p = progress[exam.id];
                return ExamListTile(
                  exam: exam,
                  number: i + 1,
                  progress: p,
                  // An open attempt resumes straight away; otherwise confirm
                  // first, because starting runs the timer.
                  onTap: () => p?.inProgressAttemptId != null
                      ? startExamNow(context, ref, exam)
                      : confirmAndStartExam(context, ref, exam),
                );
              },
            ),
    );
  }
}

class _FullMockGrid extends StatelessWidget {
  const _FullMockGrid({required this.exams, required this.onRefresh});

  final List<MockExamEntity> exams;
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      color: AppColors.brandEmerald,
      backgroundColor: AppColors.bgSecondary,
      onRefresh: onRefresh,
      child: exams.isEmpty
          ? ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              children: const [
                SizedBox(height: AppSizes.xxl),
                ExamEmptyState(
                  icon: Icons.quiz_outlined,
                  title: 'No full mock exams yet',
                  body:
                      'Full-length mock exams for this subject will show up here.',
                ),
              ],
            )
          : GridView.builder(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(
                AppSizes.screenPaddingH,
                0,
                AppSizes.screenPaddingH,
                AppSizes.xl,
              ),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                childAspectRatio: 0.72,
              ),
              itemCount: exams.length,
              itemBuilder: (_, i) => MockExamCard(exam: exams[i], cardIndex: i),
            ),
    );
  }
}
