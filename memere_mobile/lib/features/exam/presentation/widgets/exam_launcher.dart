import 'package:dio/dio.dart';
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
import '../providers/exam_local_providers.dart';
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
  await startExamById(context, ref, exam.id, onBusy: onBusy);
}

/// Starts [exam] straight away, without the confirmation sheet (used for
/// "Resume" and "Retake", where the student already chose).
Future<void> startExamNow(
  BuildContext context,
  WidgetRef ref,
  MockExamEntity exam, {
  ValueChanged<bool>? onBusy,
}) =>
    startExamById(context, ref, exam.id, onBusy: onBusy);

/// Starts an exam. Anyone online can take it without downloading:
///   - a signed-in student gets a server attempt (graded on the server);
///   - a guest gets the exam fetched for this session and graded on the device;
///   - offline, the downloaded copy is used, graded on the device.
/// [durationMinutes] is the timer the student picked; null keeps the exam's.
Future<void> startExamById(
  BuildContext context,
  WidgetRef ref,
  String examId, {
  ValueChanged<bool>? onBusy,
  int? durationMinutes,
}) async {
  onBusy?.call(true);

  final downloaded =
      ref.read(downloadStoreProvider).isDownloaded(DownloadType.exam, examId);
  final online = await ref.read(connectivityServiceProvider).isOnline();

  if (!online) {
    if (!context.mounted) return;
    onBusy?.call(false);
    if (!downloaded) {
      _snack(context, "You're offline. Download this exam to take it offline.");
      return;
    }
    _goToLocalExam(context, ref, examId, durationMinutes);
    return;
  }

  // Guests share one server identity, so they are graded on the device. The
  // exam is fetched for this session; nothing is saved.
  if (isGuest(ref)) {
    final failure = await _ensurePackage(ref, examId);
    if (!context.mounted) return;
    onBusy?.call(false);
    if (failure != null) {
      _snack(context, failure.message);
      return;
    }
    _goToLocalExam(context, ref, examId, durationMinutes);
    return;
  }

  final result = await ref.read(startExamUseCaseProvider)(
    examId,
    durationMinutes: durationMinutes,
  );
  if (!context.mounted) return;
  onBusy?.call(false);

  result.fold(
    (failure) {
      // Started online but the network dropped: grade the downloaded copy.
      if (isOfflineFailure(failure) && downloaded) {
        _goToLocalExam(context, ref, examId, durationMinutes);
        return;
      }
      _snack(context, failure.message);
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

/// Makes sure the full exam is on hand for on-device grading: the downloaded
/// copy, the one fetched earlier this session, or a fresh fetch. Returns a
/// [Failure] when it could not be fetched.
Future<Failure?> _ensurePackage(WidgetRef ref, String examId) async {
  final store = ref.read(downloadStoreProvider);
  if (examPackage(store, ref.read(streamedExamsProvider), examId) != null) {
    return null;
  }
  try {
    final exam =
        await ref.read(examRemoteDataSourceProvider).getForDownload(examId);
    final notifier = ref.read(streamedExamsProvider.notifier);
    notifier.state = {...notifier.state, examId: exam};
    return null;
  } on DioException catch (e) {
    return ServerFailure.fromDioError(e);
  } catch (_) {
    return const UnknownFailure('Could not open this exam. Try again.');
  }
}

/// Device-graded branch: synthesize the attempt from the downloaded or
/// session copy and hand it to the notifier's adopt-path via
/// [pendingExamAttemptProvider], then navigate with the `local-…` id.
void _goToLocalExam(
  BuildContext context,
  WidgetRef ref,
  String examId,
  int? durationMinutes,
) {
  final exam = examPackage(
    ref.read(downloadStoreProvider),
    ref.read(streamedExamsProvider),
    examId,
  );
  if (exam == null) {
    _snack(context, 'This exam is not downloaded.');
    return;
  }
  final localId = newLocalAttemptId();
  ref.read(pendingExamAttemptProvider.notifier).state = buildLocalExamAttempt(
    exam,
    attemptId: localId,
    durationMinutes: durationMinutes,
  );
  context.push(
    AppRoutes.examAttemptPath(attemptId: localId, examId: examId),
  );
}

void _snack(BuildContext context, String message) =>
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );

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
