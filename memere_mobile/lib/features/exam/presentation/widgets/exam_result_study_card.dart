import 'package:flutter/material.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_sizes.dart';
import '../../../../core/constants/app_text_styles.dart';
import '../../domain/entities/exam_subject_score_entity.dart';
import '../../domain/entities/mock_exam_entity.dart';
import 'exam_result_insights.dart';
import 'exam_subject_breakdown.dart';

/// The score broken down by topic or by grade, with a switch between them.
/// The switch only shows when both views have something to show.
class ExamBreakdownTabs extends StatefulWidget {
  const ExamBreakdownTabs({
    super.key,
    required this.byTopic,
    required this.byGrade,
  });

  final List<ExamSubjectScoreEntity> byTopic;
  final List<ExamSubjectScoreEntity> byGrade;

  @override
  State<ExamBreakdownTabs> createState() => _ExamBreakdownTabsState();
}

class _ExamBreakdownTabsState extends State<ExamBreakdownTabs> {
  bool _byGrade = false;

  @override
  Widget build(BuildContext context) {
    final hasTopic = widget.byTopic.isNotEmpty;
    final hasGrade = widget.byGrade.isNotEmpty;
    if (!hasTopic && !hasGrade) return const SizedBox.shrink();
    final showGrade = hasGrade && (_byGrade || !hasTopic);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (hasTopic && hasGrade) ...[
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: false, label: Text('By topic')),
              ButtonSegment(value: true, label: Text('By grade')),
            ],
            selected: {showGrade},
            showSelectedIcon: false,
            onSelectionChanged: (v) => setState(() => _byGrade = v.first),
            style: SegmentedButton.styleFrom(
              selectedBackgroundColor: AppColors.brandEmerald.withAlpha(40),
              selectedForegroundColor: AppColors.brandEmerald,
              foregroundColor: AppColors.textSecondary,
              side: const BorderSide(color: AppColors.borderStrong),
              visualDensity: VisualDensity.compact,
            ),
          ),
          const SizedBox(height: 10),
        ],
        ExamSubjectBreakdown(
          scores: showGrade ? widget.byGrade : widget.byTopic,
          title: showGrade ? 'Score by grade' : 'Score by topic',
        ),
      ],
    );
  }
}

/// One weak unit and, when there is one, its chapter exam to practice.
class WeakUnit {
  const WeakUnit(this.score, this.chapterExam);

  final ExamSubjectScoreEntity score;
  final MockExamEntity? chapterExam;
}

/// "Where to study": the weakest units with a way to practice each, a
/// retry of the missed questions, and how the student's pace compared.
class ExamStudyCard extends StatelessWidget {
  const ExamStudyCard({
    super.key,
    required this.units,
    required this.missed,
    this.pace,
    this.onPractice,
    this.onRetryMissed,
    this.retrying = false,
  });

  final List<WeakUnit> units;
  final int missed;
  final ExamPace? pace;

  /// Opens a unit's chapter exam.
  final ValueChanged<MockExamEntity>? onPractice;

  /// Null when a retry is not possible (offline result, guest, nothing
  /// missed).
  final VoidCallback? onRetryMissed;
  final bool retrying;

  @override
  Widget build(BuildContext context) {
    if (units.isEmpty && onRetryMissed == null && pace == null) {
      return const SizedBox.shrink();
    }
    return Container(
      padding: const EdgeInsets.all(AppSizes.md),
      decoration: BoxDecoration(
        color: AppColors.bgSecondary,
        borderRadius: BorderRadius.circular(AppSizes.radiusMd),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Where to study', style: AppTextStyles.titleMedium),
          if (units.isNotEmpty) ...[
            const SizedBox(height: 4),
            const Text(
              'The units you lost the most marks on',
              style: TextStyle(fontSize: 12, color: AppColors.textMuted),
            ),
            const SizedBox(height: AppSizes.sm),
            for (final u in units) _UnitRow(unit: u, onPractice: onPractice),
          ],
          if (pace != null) ...[
            const SizedBox(height: AppSizes.sm),
            _PaceRow(pace: pace!),
          ],
          if (onRetryMissed != null) ...[
            const SizedBox(height: AppSizes.md),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: retrying ? null : onRetryMissed,
                icon: retrying
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.refresh_rounded, size: 18),
                label: Text(
                  'Retry the $missed you missed',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.brandEmerald,
                  side: const BorderSide(color: AppColors.brandEmerald),
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 4),
            const Text(
              'Practice mode with answers shown. It does not change your score.',
              style: TextStyle(fontSize: 11.5, color: AppColors.textMuted),
            ),
          ],
        ],
      ),
    );
  }
}

class _UnitRow extends StatelessWidget {
  const _UnitRow({required this.unit, this.onPractice});

  final WeakUnit unit;
  final ValueChanged<MockExamEntity>? onPractice;

  @override
  Widget build(BuildContext context) {
    final s = unit.score;
    final exam = unit.chapterExam;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          SizedBox(
            width: 44,
            child: Text(
              '${s.percentage.round()}%',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w800,
                color:
                    s.percentage < 50 ? AppColors.error : AppColors.brandAmber,
              ),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  s.key,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.bodyMedium,
                ),
                Text(
                  '${s.earned}/${s.possible} marks',
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: AppColors.textMuted,
                  ),
                ),
              ],
            ),
          ),
          if (exam != null && onPractice != null)
            TextButton(
              onPressed: () => onPractice!(exam),
              style: TextButton.styleFrom(
                foregroundColor: AppColors.brandEmerald,
                visualDensity: VisualDensity.compact,
              ),
              child: const Text('Practice'),
            ),
        ],
      ),
    );
  }
}

class _PaceRow extends StatelessWidget {
  const _PaceRow({required this.pace});

  final ExamPace pace;

  @override
  Widget build(BuildContext context) {
    final rec = pace.recommendedPerQuestion;
    final faster = pace.faster;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.only(top: 2),
          child: Icon(Icons.timer_outlined,
              size: 18, color: AppColors.textSecondary),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${paceLabel(pace.perQuestion)} per question',
                style: AppTextStyles.bodyMedium,
              ),
              Text(
                [
                  '${paceLabel(pace.spent)} in all',
                  if (rec != null) 'recommended ${paceLabel(rec)}',
                ].join(' · '),
                style: const TextStyle(
                  fontSize: 11.5,
                  color: AppColors.textMuted,
                ),
              ),
              if (faster != null)
                Text(
                  faster
                      ? 'You were within the recommended pace.'
                      : 'You were slower than recommended. Practice with the Fast timer.',
                  style: TextStyle(
                    fontSize: 11.5,
                    color:
                        faster ? AppColors.brandEmerald : AppColors.brandAmber,
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
