import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_sizes.dart';
import '../../../../core/constants/app_text_styles.dart';
import '../../../../core/errors/failures.dart';
import '../../../../core/router/app_router.dart';
import '../../../../shared/widgets/app_button.dart';
import '../../../../shared/widgets/assessment/review_filter_tabs.dart';
import '../../domain/entities/exam_subject_score_entity.dart';
import '../providers/exam_result_provider.dart';
import '../../../../core/auth/account_gate.dart';
import '../../../../core/offline/offline_providers.dart';
import '../../domain/entities/exam_result_entity.dart';
import '../../domain/entities/mock_exam_entity.dart';
import '../providers/exam_hub_providers.dart';
import '../widgets/exam_launcher.dart';
import '../widgets/exam_result_insights.dart';
import '../widgets/exam_result_study_card.dart';
import '../widgets/exam_question_feedback_tile.dart';
import '../widgets/exam_result_skeleton.dart';
import '../widgets/exam_score_summary.dart';

class ExamResultScreen extends ConsumerStatefulWidget {
  const ExamResultScreen({
    super.key,
    required this.attemptId,
  });

  final String attemptId;

  @override
  ConsumerState<ExamResultScreen> createState() => _ExamResultScreenState();
}

class _ExamResultScreenState extends ConsumerState<ExamResultScreen> {
  ReviewFilter _filter = ReviewFilter.all;
  bool _isRetaking = false;
  bool _isRetrying = false;

  Future<void> _retryMissed(ExamResultEntity result, bool chapter) async {
    if (_isRetrying) return;
    await retryMissedQuestions(
      context,
      ref,
      examId: result.examId,
      attemptId: result.attemptId,
      chapter: chapter,
      onBusy: (busy) {
        if (mounted) setState(() => _isRetrying = busy);
      },
    );
  }

  Future<void> _handleRetake(String examId) async {
    if (_isRetaking) return;
    // Same start path as the hub: online for everyone, device-graded for
    // guests and offline.
    await startExamById(
      context,
      ref,
      examId,
      onBusy: (busy) {
        if (mounted) setState(() => _isRetaking = busy);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final resultAsync = ref.watch(examResultProvider(widget.attemptId));

    return Scaffold(
      backgroundColor: const Color(0xFF070709),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0B0E0C),
        elevation: 0,
        scrolledUnderElevation: 0,
        title: const Text(
          'Exam Results & Review',
          style: TextStyle(
              fontSize: 17, fontWeight: FontWeight.w700, color: Colors.white),
        ),
        leading: IconButton(
          tooltip: 'Back to Mock Exams',
          onPressed: () {
            if (context.canPop()) {
              context.pop();
            } else {
              context.go(AppRoutes.mockExams);
            }
          },
          icon: const Icon(Icons.arrow_back_rounded, color: Color(0xFFD7D9D4)),
        ),
        actions: [
          resultAsync.maybeWhen(
            data: (result) => TextButton.icon(
              onPressed:
                  _isRetaking ? null : () => _handleRetake(result.examId),
              icon: _isRetaking
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: Color(0xFF35A862)),
                    )
                  : const Icon(Icons.replay_rounded,
                      size: 16, color: Color(0xFF35A862)),
              label: const Text(
                'Retake',
                style: TextStyle(
                    color: Color(0xFF35A862), fontWeight: FontWeight.w700),
              ),
            ),
            orElse: () => const SizedBox.shrink(),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: resultAsync.when(
          loading: () => const ExamResultSkeleton(),
          error: (error, _) => _ResultErrorState(
            message: error is Failure
                ? error.message
                : 'Could not load exam result. Please try again.',
            onRetry: () => ref.invalidate(examResultProvider(widget.attemptId)),
          ),
          data: (result) {
            final breakdown = result.subjectBreakdown.entries
                .map(
                  (entry) => ExamSubjectScoreEntity(
                    key: entry.key,
                    earned: entry.value.earned,
                    possible: entry.value.possible,
                  ),
                )
                .toList();

            final correctCount = result.feedback.where((f) => f.correct).length;
            final missedCount = result.feedback.length - correctCount;
            final byGrade = scoresByGrade(result.feedback);
            // The hub's exam list gives the recommended pace and the chapter
            // exams to practice; without it (offline) those parts hide.
            final hubExams =
                ref.watch(allHubExamsProvider).valueOrNull ?? const [];
            MockExamEntity? exam;
            for (final e in hubExams) {
              if (e.id == result.examId) exam = e;
            }
            // A retry needs the attempt on the server and a signed-in student.
            final canRetry = missedCount > 0 &&
                !isLocalAttemptId(result.attemptId) &&
                !isGuest(ref);

            // The index is taken before filtering so a question keeps the
            // number it had in the exam — renumbering a filtered list would stop
            // it matching the paper the student just sat.
            final filteredFeedback = result.feedback
                .asMap()
                .entries
                .where((entry) => _filter.matches(entry.value.correct))
                .toList();

            return ListView(
              physics: const BouncingScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(18, 16, 18, 40),
              children: [
                if (result.isPractice || !result.includeOld) ...[
                  _SittingNote(
                    practice: result.isPractice,
                    includeOld: result.includeOld,
                    retry: result.retry,
                  ),
                  const SizedBox(height: 12),
                ],
                // Top Score Summary Card
                ExamScoreSummary(result: result),
                const SizedBox(height: 14),

                // Performance Overview Chips
                Row(
                  children: [
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 12),
                        decoration: BoxDecoration(
                          color: const Color(0x1835A862),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                              color: const Color(0xFF35A862).withAlpha(60)),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.check_circle_rounded,
                                size: 18, color: Color(0xFF35A862)),
                            const SizedBox(width: 8),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '$correctCount Correct',
                                  style: const TextStyle(
                                    color: Color(0xFF35A862),
                                    fontWeight: FontWeight.w800,
                                    fontSize: 14,
                                  ),
                                ),
                                Text(
                                  '${result.totalMarks > 0 ? (correctCount / result.feedback.length * 100).toStringAsFixed(0) : 0}% Accuracy',
                                  style: const TextStyle(
                                      color: Color(0xFFA6ABA4), fontSize: 11),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 12),
                        decoration: BoxDecoration(
                          color: missedCount > 0
                              ? const Color(0x18DD5F55)
                              : const Color(0xFF141814),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: missedCount > 0
                                ? const Color(0xFFDD5F55).withAlpha(60)
                                : const Color(0xFF262633),
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.cancel_rounded,
                              size: 18,
                              color: missedCount > 0
                                  ? const Color(0xFFDD5F55)
                                  : const Color(0xFFA6ABA4),
                            ),
                            const SizedBox(width: 8),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '$missedCount Missed',
                                  style: TextStyle(
                                    color: missedCount > 0
                                        ? const Color(0xFFDD5F55)
                                        : const Color(0xFFA6ABA4),
                                    fontWeight: FontWeight.w800,
                                    fontSize: 14,
                                  ),
                                ),
                                const Text(
                                  'Review below',
                                  style: TextStyle(
                                      color: Color(0xFFA6ABA4), fontSize: 11),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),

                // Score by topic or by grade
                if (breakdown.isNotEmpty || byGrade.isNotEmpty) ...[
                  ExamBreakdownTabs(byTopic: breakdown, byGrade: byGrade),
                  const SizedBox(height: 16),
                ],

                // Where to study: weak units, pace, retry of the missed ones
                ExamStudyCard(
                  units: [
                    for (final u in weakestUnits(result.feedback))
                      WeakUnit(
                        u,
                        exam == null
                            ? null
                            : chapterExamFor(u.key, exam.subject, hubExams),
                      ),
                  ],
                  missed: missedCount,
                  pace: examPace(result, exam),
                  onPractice: (chapterExam) =>
                      confirmAndStartExam(context, ref, chapterExam),
                  onRetryMissed: canRetry
                      ? () => _retryMissed(result, exam?.isChapterExam ?? false)
                      : null,
                  retrying: _isRetrying,
                ),
                const SizedBox(height: 16),

                // Filter Tabs: All, Correct, Missed
                ReviewFilterTabs(
                  selected: _filter,
                  total: result.feedback.length,
                  correct: correctCount,
                  onChanged: (f) => setState(() => _filter = f),
                ),
                const SizedBox(height: 16),

                // Question Feedback Tiles List
                if (filteredFeedback.isEmpty)
                  Container(
                    padding: const EdgeInsets.symmetric(vertical: 40),
                    alignment: Alignment.center,
                    child: Column(
                      children: [
                        Icon(
                          _filter == ReviewFilter.correct
                              ? Icons.sentiment_dissatisfied_rounded
                              : Icons.celebration_rounded,
                          size: 40,
                          color: const Color(0xFF515A53),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          _filter == ReviewFilter.correct
                              ? 'No correct answers yet.'
                              : 'Awesome! No missed questions in this section.',
                          style: const TextStyle(
                              color: Color(0xFFA6ABA4), fontSize: 14),
                        ),
                      ],
                    ),
                  )
                else
                  ...filteredFeedback.map(
                    (entry) => ExamQuestionFeedbackTile(
                      feedback: entry.value,
                      index: entry.key,
                    ),
                  ),

                const SizedBox(height: 20),

                // Bottom Action Buttons
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => context.go(AppRoutes.mockExams),
                        icon: const Icon(Icons.arrow_back_rounded, size: 16),
                        label: const Text('Back to Exams',
                            style: TextStyle(fontWeight: FontWeight.w700)),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFFA6ABA4),
                          side: const BorderSide(color: Color(0xFF2C2C3A)),
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14)),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: _isRetaking
                            ? null
                            : () => _handleRetake(result.examId),
                        icon: const Icon(Icons.replay_rounded, size: 16),
                        label: const Text(
                          'Retake Exam',
                          style: TextStyle(
                              fontWeight: FontWeight.w800, fontSize: 14),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF35A862),
                          foregroundColor: Colors.black,
                          elevation: 0,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14)),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _ResultErrorState extends StatelessWidget {
  const _ResultErrorState({
    required this.message,
    required this.onRetry,
  });

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSizes.screenPaddingH),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.assignment_late_outlined,
              color: AppColors.textSecondary,
              size: AppSizes.iconXl,
            ),
            const SizedBox(height: AppSizes.md),
            Text(
              message,
              textAlign: TextAlign.center,
              style: AppTextStyles.bodyMedium,
            ),
            const SizedBox(height: AppSizes.lg),
            AppButton(
              label: 'Retry',
              onPressed: onRetry,
              variant: AppButtonVariant.secondary,
              width: 120,
              height: AppSizes.buttonHeightSm,
            ),
          ],
        ),
      ),
    );
  }
}

/// Says the result came from practice or a sitting without the old
/// curriculum, so it does not count for points or the leaderboard.
class _SittingNote extends StatelessWidget {
  const _SittingNote({
    required this.practice,
    required this.includeOld,
    this.retry = false,
  });

  final bool practice;
  final bool includeOld;
  final bool retry;

  @override
  Widget build(BuildContext context) {
    final what = [
      if (retry) 'Retry of missed questions' else if (practice) 'Practice',
      if (!includeOld) 'New curriculum only',
    ].join(' · ');
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0x1FD99A2B),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0x66D99A2B)),
      ),
      child: Row(
        children: [
          const Icon(Icons.school_outlined, size: 18, color: Color(0xFFD99A2B)),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '$what. Counts as done, but not for points or the leaderboard.',
              style: const TextStyle(
                color: Color(0xFFE8C27A),
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
