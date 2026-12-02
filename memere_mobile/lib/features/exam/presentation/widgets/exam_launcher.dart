import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/auth/account_gate.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/errors/failures.dart';
import '../../../../core/network/connectivity_service.dart';
import '../../../../core/offline/offline_attempt_factory.dart';
import '../../../../core/offline/offline_providers.dart';
import '../../../../core/router/app_router.dart';
import '../../../../core/storage/hive/models/downloaded_item.dart';
import '../../../../shared/widgets/ai_robot_mascot.dart';
import '../../domain/entities/mock_exam_entity.dart';
import '../providers/exam_attempt_provider.dart';
import '../providers/exam_providers.dart';
import 'exam_download_button.dart';

/// Shows the "Join exam" confirmation sheet for [exam] and, if confirmed,
/// starts it: on the server for a signed-in, online student, otherwise from the
/// downloaded copy graded on-device. [onBusy] is told while the start request
/// runs, so the caller can show a spinner. Every place that starts a mock exam
/// (full or chapter) goes through here.
Future<void> confirmAndStartExam(
  BuildContext context,
  WidgetRef ref,
  MockExamEntity exam, {
  ValueChanged<bool>? onBusy,
}) async {
  final start = await showModalBottomSheet<bool>(
    context: context,
    backgroundColor: AppColors.bgSecondary,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (sheetContext) => SafeArea(
      child: SingleChildScrollView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.all(22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Container(
              width: 44,
              height: 4,
              decoration: BoxDecoration(
                color: AppColors.borderStrong,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 16),

            // Animated Mascot
            const AiRobotMascot(
              size: 72,
              backgroundColor: AppColors.brandEmerald,
            ),
            const SizedBox(height: 14),

            Text(
              exam.displayTitle,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              exam.isChapterExam
                  ? '${exam.subject} • Chapter exam'
                  : '${exam.subject} • Grade ${exam.grade}',
              style: const TextStyle(
                fontSize: 13,
                color: AppColors.brandEmerald,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 18),

            _ConfirmRow(label: 'Exam Duration', value: exam.durationLabel),
            _ConfirmRow(
              label: 'Total Questions / Marks',
              value: '${exam.totalMarks} Marks',
            ),
            _ConfirmRow(
              label: 'Passing Standard',
              value: 'Pass ${exam.passMarks} Marks',
            ),
            const SizedBox(height: 14),

            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.bgTertiary,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.borderStrong),
              ),
              child: const Row(
                children: [
                  AiRobotMascot(size: 26),
                  SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'The countdown starts as soon as you tap Join Exam. Good luck!',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            ExamDownloadButton(
              examId: exam.id,
              title: exam.title,
            ),
            const SizedBox(height: 22),

            Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 46,
                    child: OutlinedButton(
                      onPressed: () => Navigator.of(sheetContext).pop(false),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.textSecondary,
                        side: const BorderSide(color: AppColors.borderStrong),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      child: const Text('Cancel'),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: SizedBox(
                    height: 46,
                    child: ElevatedButton.icon(
                      onPressed: () => Navigator.of(sheetContext).pop(true),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.brandEmerald,
                        foregroundColor: Colors.white,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      icon: const Icon(Icons.play_arrow_rounded, size: 20),
                      label: const Text(
                        'Join Exam',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );

  if (start != true || !context.mounted) return;
  await startExamNow(context, ref, exam, onBusy: onBusy);
}

/// Starts [exam] straight away, without the confirmation sheet (used for
/// "Retake" from the attempt history, where the student already chose).
Future<void> startExamNow(
  BuildContext context,
  WidgetRef ref,
  MockExamEntity exam, {
  ValueChanged<bool>? onBusy,
}) async {
  onBusy?.call(true);

  final examId = exam.id;
  final downloaded =
      ref.read(downloadStoreProvider).isDownloaded(DownloadType.exam, examId);
  final online = await ref.read(connectivityServiceProvider).isOnline();
  // Guests are always graded on-device; so is anyone currently offline. Only
  // an online, signed-in user takes the authoritative server path.
  final wantLocal = isGuest(ref) || !online;

  if (wantLocal) {
    if (!context.mounted) return;
    onBusy?.call(false);
    if (!downloaded) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            online
                ? 'Download this exam first to take it as a guest.'
                : "You're offline. Download this exam first to take it.",
          ),
        ),
      );
      return;
    }
    _goToLocalExam(context, ref, exam);
    return;
  }

  final result = await ref.read(startExamUseCaseProvider)(examId);
  if (!context.mounted) return;
  onBusy?.call(false);

  result.fold(
    (failure) {
      // Started online but the network dropped — grade the downloaded copy.
      if (isOfflineFailure(failure) && downloaded) {
        _goToLocalExam(context, ref, exam);
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(failure.message)),
      );
    },
    (attempt) {
      ref.read(pendingExamAttemptProvider.notifier).state = attempt;
      ref.invalidate(myAllExamAttemptsProvider);
      ref.invalidate(examAttemptsByExamProvider(examId));
      context.push(
        AppRoutes.examAttemptPath(
          attemptId: attempt.attemptId,
          examId: attempt.examId,
        ),
      );
    },
  );
}

/// Offline / guest branch: synthesize the attempt from the downloaded copy and
/// hand it to the notifier's adopt-path via [pendingExamAttemptProvider] — the
/// same seam the server flow uses — then navigate with the `local-…` id.
void _goToLocalExam(
    BuildContext context, WidgetRef ref, MockExamEntity entity) {
  final exam = ref.read(downloadStoreProvider).getOfflineExam(entity.id);
  if (exam == null) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('This exam is not downloaded.')),
    );
    return;
  }
  final localId = newLocalAttemptId();
  ref.read(pendingExamAttemptProvider.notifier).state =
      buildLocalExamAttempt(exam, attemptId: localId);
  context.push(
    AppRoutes.examAttemptPath(attemptId: localId, examId: entity.id),
  );
}

class _ConfirmRow extends StatelessWidget {
  const _ConfirmRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: const TextStyle(fontSize: 13, color: AppColors.textMuted),
          ),
          Text(
            value,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.bold,
              color: AppColors.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}
