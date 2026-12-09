import 'package:flutter/material.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_sizes.dart';
import '../../domain/entities/exam_subject_entity.dart';
import '../../domain/entities/mock_exam_entity.dart';
import '../providers/exam_hub_providers.dart';

/// Icon for a subject name; unknown subjects get a neutral book.
IconData subjectIcon(String subject) {
  final s = subject.toLowerCase();
  if (s.contains('math')) return Icons.calculate_outlined;
  if (s.contains('physic')) return Icons.science_outlined;
  if (s.contains('chem')) return Icons.biotech_outlined;
  if (s.contains('bio')) return Icons.eco_outlined;
  if (s.contains('english')) return Icons.menu_book_outlined;
  if (s.contains('history')) return Icons.history_edu_outlined;
  if (s.contains('geo')) return Icons.public_outlined;
  if (s.contains('econ')) return Icons.trending_up_rounded;
  if (s.contains('civic')) return Icons.account_balance_outlined;
  if (s.contains('apt') || s.contains('sat')) return Icons.psychology_outlined;
  return Icons.auto_stories_outlined;
}

String _plural(int n, String one, String many) => '$n ${n == 1 ? one : many}';

/// A subject on the hub home: icon, name, what it holds and how far along the
/// student is. Subjects are not colour-coded; the accent is kept for progress.
class SubjectTile extends StatelessWidget {
  const SubjectTile({super.key, required this.subject, required this.onTap});

  final ExamSubjectEntity subject;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final parts = [
      if (subject.chapterExams > 0)
        _plural(subject.chapterExams, 'chapter', 'chapters'),
      if (subject.fullExams > 0) _plural(subject.fullExams, 'mock', 'mocks'),
    ];
    final pct = (subject.progress * 100).round();

    return Semantics(
      button: true,
      label: '${subject.subject}, ${parts.join(', ')}, $pct percent done',
      child: Material(
        color: AppColors.bgSecondary,
        borderRadius: BorderRadius.circular(AppSizes.radiusMd),
        child: InkWell(
          borderRadius: BorderRadius.circular(AppSizes.radiusMd),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppSizes.radiusMd),
              border: Border.all(color: AppColors.borderStrong),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: AppColors.bgTertiary,
                        borderRadius: BorderRadius.circular(AppSizes.radiusSm),
                      ),
                      child: Icon(
                        subjectIcon(subject.subject),
                        size: 20,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const Spacer(),
                    const Icon(
                      Icons.chevron_right_rounded,
                      color: AppColors.textMuted,
                      size: 20,
                    ),
                  ],
                ),
                const Spacer(),
                Text(
                  subject.subject,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  parts.join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: AppColors.textMuted,
                  ),
                ),
                const SizedBox(height: 10),
                ProgressStrip(value: subject.progress, label: '$pct%'),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A year on the hub's "Years" view: the year, how many subjects and exams
/// it holds, and how many of them the student has finished.
class YearTile extends StatelessWidget {
  const YearTile({
    super.key,
    required this.group,
    required this.done,
    required this.onTap,
  });

  final ExamYearGroup group;
  final int done;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final total = group.exams.length;
    final subjects = group.subjectCount;
    final details = [
      _plural(subjects, 'subject', 'subjects'),
      _plural(total, 'exam', 'exams'),
    ].join(' · ');
    final pct = total == 0 ? 0 : (done * 100 / total).round();

    return Semantics(
      button: true,
      label: '${group.year} E.C. entrance exams, $details, $done done',
      child: Material(
        color: AppColors.bgSecondary,
        borderRadius: BorderRadius.circular(AppSizes.radiusMd),
        child: InkWell(
          borderRadius: BorderRadius.circular(AppSizes.radiusMd),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppSizes.radiusMd),
              border: Border.all(color: AppColors.borderStrong),
            ),
            child: Row(
              children: [
                Container(
                  // No fixed height: the badge grows with the text size the
                  // student picked on their phone.
                  width: 64,
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: AppColors.bgTertiary,
                    borderRadius: BorderRadius.circular(AppSizes.radiusSm),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '${group.year}',
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w900,
                          color: AppColors.textPrimary,
                          letterSpacing: -0.3,
                        ),
                      ),
                      const Text(
                        'E.C.',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${group.year} entrance exams',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        details,
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: AppColors.textMuted,
                        ),
                      ),
                      const SizedBox(height: 8),
                      ProgressStrip(
                        value: total == 0 ? 0 : done / total,
                        label: '$pct%',
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                const Icon(
                  Icons.chevron_right_rounded,
                  color: AppColors.textMuted,
                  size: 20,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Thin progress bar with a trailing label.
class ProgressStrip extends StatelessWidget {
  const ProgressStrip({super.key, required this.value, required this.label});

  final double value;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: value,
              minHeight: 5,
              backgroundColor: AppColors.bgQuaternary,
              valueColor: const AlwaysStoppedAnimation(AppColors.brandEmerald),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          label,
          style: const TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: AppColors.textSecondary,
          ),
        ),
      ],
    );
  }
}

/// One exam as a list row: a chapter on the subject screen, or a search hit.
/// The leading badge carries the state at a glance: the chapter number, a tick
/// once passed, or a dot while an attempt is open.
class ExamListTile extends StatelessWidget {
  const ExamListTile({
    super.key,
    required this.exam,
    required this.progress,
    required this.onTap,
    this.number,
    this.showSubject = false,
    this.title,
    this.badgeText,
    this.caption,
    this.downloaded = false,
  });

  final MockExamEntity exam;
  final ExamProgress? progress;
  final VoidCallback onTap;

  /// Position in the chapter list, shown in the badge.
  final int? number;

  /// Search results mix subjects, so they name it.
  final bool showSubject;

  /// Overrides the exam's display title (a chapter's name without its grade
  /// and unit).
  final String? title;

  /// Short text for the badge, such as "U3" for a unit. Wins over [number].
  final String? badgeText;

  /// Comes first in the subtitle, such as "Grade 10 · Unit 3".
  final String? caption;

  /// Saved on the device for offline use.
  final bool downloaded;

  @override
  Widget build(BuildContext context) {
    final best = progress?.bestPercentage;
    final passPct =
        exam.totalMarks > 0 ? exam.passMarks * 100 / exam.totalMarks : 50.0;
    final passed = best != null && best >= passPct;
    final inProgress = progress?.inProgressAttemptId != null;

    final subtitle = [
      if (caption != null && caption!.isNotEmpty) caption!,
      if (showSubject) exam.subject,
      if (showSubject && !exam.isChapterExam) 'Full mock',
      '${exam.totalMarks} marks',
      exam.durationLabel,
    ].join(' · ');

    final Widget badge;
    if (passed) {
      badge = const Icon(Icons.check_rounded, size: 18, color: Colors.white);
    } else if (badgeText != null || number != null) {
      badge = Text(
        badgeText ?? '$number',
        style: const TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w800,
          color: AppColors.textSecondary,
        ),
      );
    } else {
      badge = Icon(
        exam.isChapterExam
            ? Icons.bookmark_outline_rounded
            : Icons.quiz_outlined,
        size: 17,
        color: AppColors.textSecondary,
      );
    }

    return Material(
      color: AppColors.bgSecondary,
      borderRadius: BorderRadius.circular(AppSizes.radiusMd),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppSizes.radiusMd),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppSizes.radiusMd),
            border: Border.all(
              color: inProgress ? AppColors.brandAmber : AppColors.borderStrong,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: passed ? AppColors.brandEmerald : AppColors.bgTertiary,
                  border: Border.all(
                    color: passed
                        ? AppColors.brandEmerald
                        : AppColors.borderStrong,
                  ),
                ),
                child: badge,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title ?? exam.displayTitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        if (downloaded) ...[
                          const Tooltip(
                            message: 'Downloaded, works offline',
                            child: Icon(
                              Icons.download_done_rounded,
                              size: 13,
                              color: AppColors.brandEmerald,
                            ),
                          ),
                          const SizedBox(width: 4),
                        ],
                        Expanded(
                          child: Text(
                            subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 11.5,
                              color: AppColors.textMuted,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (inProgress)
                const _Pill(text: 'Resume', color: AppColors.brandAmber)
              else if (best != null)
                _Pill(
                  text: '${best.round()}%',
                  color: passed ? AppColors.brandEmerald : AppColors.textMuted,
                )
              else
                const Icon(
                  Icons.play_circle_outline_rounded,
                  color: AppColors.textMuted,
                  size: 22,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({required this.text, required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withAlpha(30),
        borderRadius: BorderRadius.circular(AppSizes.radiusFull),
        border: Border.all(color: color.withAlpha(110)),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w800,
          color: color,
        ),
      ),
    );
  }
}

/// "Continue where you left off" for an unfinished attempt.
class ContinueExamCard extends StatelessWidget {
  const ContinueExamCard({super.key, required this.exam, required this.onTap});

  final MockExamEntity exam;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final where = exam.isChapterExam
        ? '${exam.subject} · ${exam.displayTitle}'
        : exam.displayTitle;
    return Material(
      color: AppColors.warningSurface,
      borderRadius: BorderRadius.circular(AppSizes.radiusMd),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppSizes.radiusMd),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppSizes.radiusMd),
            border: Border.all(color: AppColors.brandAmber.withAlpha(120)),
          ),
          child: Row(
            children: [
              const Icon(
                Icons.play_circle_fill_rounded,
                color: AppColors.brandAmber,
                size: 30,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Continue where you left off',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.brandAmber,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      where,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(
                Icons.chevron_right_rounded,
                color: AppColors.textMuted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
