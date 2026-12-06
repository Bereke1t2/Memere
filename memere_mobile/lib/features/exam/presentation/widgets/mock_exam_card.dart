import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../shared/widgets/ai_robot_mascot.dart';
import '../../domain/entities/mock_exam_entity.dart';
import '../providers/exam_hub_providers.dart';
import '../providers/exam_local_providers.dart';
import '../providers/exam_providers.dart';
import 'exam_attempt_history_sheet.dart';
import 'exam_launcher.dart';

/// Rich Vibrant Gradient 2-Column Exam Card with attempt tracking and history drawer.
class MockExamCard extends ConsumerStatefulWidget {
  const MockExamCard({
    super.key,
    required this.exam,
    this.cardIndex = 0,
  });

  final MockExamEntity exam;
  final int cardIndex;

  @override
  ConsumerState<MockExamCard> createState() => _MockExamCardState();
}

class _MockExamCardState extends ConsumerState<MockExamCard> {
  bool _isStarting = false;
  bool _isPressed = false;

  static const List<LinearGradient> _cardGradients = [
    LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [Color(0xFF0F261E), Color(0xFF141A14)],
    ),
    LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [Color(0xFF0E2232), Color(0xFF141A14)],
    ),
    LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [Color(0xFF241B12), Color(0xFF141A14)],
    ),
    LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [Color(0xFF1D1B36), Color(0xFF141A14)],
    ),
  ];

  static const List<Color> _borderGlowColors = [
    Color(0xFF5FBF80),
    Color(0xFF5FA8D3),
    Color(0xFFE3B055),
    Color(0xFFA99BD8),
  ];

  @override
  Widget build(BuildContext context) {
    final exam = widget.exam;
    final gradient = _cardGradients[widget.cardIndex % _cardGradients.length];
    final glowColor =
        _borderGlowColors[widget.cardIndex % _borderGlowColors.length];
    final attempts =
        ref.watch(examAttemptsByExamProvider(exam.id)).valueOrNull ?? [];
    final latestAttempt = attempts.isNotEmpty ? attempts.first : null;
    final isTaken = latestAttempt != null && latestAttempt.isGraded;
    final isInProgress = latestAttempt != null && !latestAttempt.isGraded;
    // Graded on this device (guest or offline): no server attempt to show.
    final localBest =
        ref.watch(examProgressByIdProvider)[exam.id]?.bestPercentage;
    final downloaded = ref.watch(downloadedExamIdsProvider).contains(exam.id);

    return GestureDetector(
      onTapDown: (_) => setState(() => _isPressed = true),
      onTapUp: (_) => setState(() => _isPressed = false),
      onTapCancel: () => setState(() => _isPressed = false),
      child: AnimatedScale(
        scale: _isPressed ? 0.96 : 1.0,
        duration: const Duration(milliseconds: 120),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              gradient: gradient,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: _isPressed
                    ? AppColors.borderFocused
                    : glowColor.withAlpha(60),
                width: 1.2,
              ),
              boxShadow: [
                BoxShadow(
                  color: glowColor.withAlpha(20),
                  blurRadius: 8,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                // Top Meta Pill Row: Status / History + Marks
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    if (isTaken)
                      Flexible(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: GestureDetector(
                            onTap: () => showExamAttemptHistorySheet(
                              context: context,
                              examId: exam.id,
                              examTitle: exam.title,
                              onRetake: () => _startExam(context),
                            ),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: (latestAttempt.isPassed
                                        ? const Color(0xFF35A862)
                                        : const Color(0xFFD99A2B))
                                    .withAlpha(90),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                  color: Colors.white.withAlpha(60),
                                  width: 0.8,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    latestAttempt.isPassed
                                        ? Icons.check_circle_rounded
                                        : Icons.refresh_rounded,
                                    size: 11,
                                    color: Colors.white,
                                  ),
                                  const SizedBox(width: 3),
                                  Text(
                                    '${latestAttempt.percentage?.toStringAsFixed(0)}% • ${latestAttempt.isPassed ? "Pass" : "Retry"}',
                                    style: const TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w800,
                                      color: Colors.white,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      )
                    else if (isInProgress)
                      Flexible(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFF3E7FA6).withAlpha(100),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.play_arrow_rounded,
                                  size: 11,
                                  color: Colors.white,
                                ),
                                SizedBox(width: 3),
                                Text(
                                  'In Progress',
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.bold,
                                    color: Colors.white,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      )
                    else
                      Flexible(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.black.withAlpha(75),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  localBest != null
                                      ? Icons.check_circle_rounded
                                      : Icons.star_rounded,
                                  size: 11,
                                  color: localBest != null
                                      ? AppColors.brandEmerald
                                      : AppColors.brandAmber,
                                ),
                                const SizedBox(width: 3),
                                Text(
                                  localBest != null
                                      ? '${localBest.round()}% best'
                                      : 'New Exam',
                                  style: const TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.bold,
                                    color: Colors.white,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    const SizedBox(width: 4),
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerRight,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black.withAlpha(75),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.emoji_events_rounded,
                                size: 11,
                                color: AppColors.brandAmber,
                              ),
                              const SizedBox(width: 3),
                              Text(
                                '${exam.totalMarks} Marks',
                                style: const TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.white,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),

                // Center AI Robot 3D Mascot Graphic
                Expanded(
                  child: Stack(
                    children: [
                      Center(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: SizedBox(
                              width: 82,
                              height: 72,
                              child: AiRobotMascot(
                                size: 64,
                                backgroundColor: glowColor,
                              ),
                            ),
                          ),
                        ),
                      ),
                      Positioned(
                        top: 4,
                        right: 0,
                        child: Tooltip(
                          message: downloaded
                              ? 'Downloaded, works offline'
                              : 'Online, no download needed',
                          child: Icon(
                            downloaded
                                ? Icons.download_done_rounded
                                : Icons.cloud_outlined,
                            size: 15,
                            color: downloaded
                                ? AppColors.brandEmerald
                                : Colors.white.withAlpha(120),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                // Title & Info
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      exam.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                        height: 1.2,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        const Icon(
                          Icons.timer_outlined,
                          size: 11,
                          color: Colors.white70,
                        ),
                        const SizedBox(width: 3),
                        Expanded(
                          child: Text(
                            '${exam.durationMinutes} min',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 10,
                              color: Colors.white70,
                            ),
                          ),
                        ),
                        if (attempts.isNotEmpty)
                          GestureDetector(
                            onTap: () => showExamAttemptHistorySheet(
                              context: context,
                              examId: exam.id,
                              examTitle: exam.title,
                              onRetake: () => _startExam(context),
                            ),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 4, vertical: 1),
                              decoration: BoxDecoration(
                                color: Colors.black.withAlpha(60),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.history_rounded,
                                      size: 10, color: Colors.white70),
                                  const SizedBox(width: 2),
                                  Text(
                                    '${attempts.length}',
                                    style: const TextStyle(
                                      fontSize: 9,
                                      fontWeight: FontWeight.w700,
                                      color: Colors.white,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),

                const SizedBox(height: 6),

                // Bottom CTA Pill Button ("Join" / "Retake" / "Resume")
                SizedBox(
                  width: double.infinity,
                  height: 32,
                  child: ElevatedButton(
                    onPressed:
                        _isStarting ? null : () => _confirmStart(context),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.bgTertiary,
                      foregroundColor: glowColor,
                      elevation: 0,
                      padding: EdgeInsets.zero,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                        side: BorderSide(color: glowColor.withAlpha(80)),
                      ),
                    ),
                    child: _isStarting
                        ? const SizedBox(
                            width: 12,
                            height: 12,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              isInProgress
                                  ? 'Resume'
                                  : isTaken
                                      ? 'Retake'
                                      : 'Join',
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.bold,
                                letterSpacing: 0.2,
                              ),
                            ),
                          ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _setBusy(bool busy) {
    if (mounted) setState(() => _isStarting = busy);
  }

  Future<void> _startExam(BuildContext context) =>
      startExamNow(context, ref, widget.exam, onBusy: _setBusy);

  Future<void> _confirmStart(BuildContext context) =>
      confirmAndStartExam(context, ref, widget.exam, onBusy: _setBusy);
}
