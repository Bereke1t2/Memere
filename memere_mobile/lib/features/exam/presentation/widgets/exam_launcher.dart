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

/// How the student last scaled the recommended timer (1.0 = as recommended),
/// so the next exam starts from the same pace.
final examTimerScaleProvider = StateProvider<double>((ref) => 1.0);

/// Longest timer a student may pick (the server has the same limit).
const maxExamTimerMinutes = 600;

/// Shows the "Join exam" confirmation sheet for [exam] and, if confirmed,
/// starts it with the timer the student picked. Every place that starts a
/// mock exam (full or chapter) goes through here. [onBusy] is told while the
/// start request runs, so the caller can show a spinner.
Future<void> confirmAndStartExam(
  BuildContext context,
  WidgetRef ref,
  MockExamEntity exam, {
  ValueChanged<bool>? onBusy,
}) async {
  final timed = exam.durationMinutes > 0;
  final scale = ref.read(examTimerScaleProvider);
  final initial = timed
      ? (exam.durationMinutes * scale)
          .round()
          .clamp(1, maxExamTimerMinutes)
          .toInt()
      : 0;

  final choice = await showModalBottomSheet<_StartChoice>(
    context: context,
    backgroundColor: AppColors.bgSecondary,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (_) => _JoinExamSheet(exam: exam, initialMinutes: initial),
  );

  if (choice == null || !context.mounted) return;
  if (timed && choice.minutes != null) {
    ref.read(examTimerScaleProvider.notifier).state =
        choice.minutes! / exam.durationMinutes;
  }
  await startExamById(
    context,
    ref,
    exam.id,
    onBusy: onBusy,
    // Only send a timer when it differs from the exam's own.
    durationMinutes:
        choice.minutes == exam.durationMinutes ? null : choice.minutes,
  );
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

/// What the student chose in the join sheet. [minutes] is null for an
/// untimed exam.
class _StartChoice {
  const _StartChoice(this.minutes);

  final int? minutes;
}

class _JoinExamSheet extends ConsumerStatefulWidget {
  const _JoinExamSheet({required this.exam, required this.initialMinutes});

  final MockExamEntity exam;
  final int initialMinutes;

  @override
  ConsumerState<_JoinExamSheet> createState() => _JoinExamSheetState();
}

class _JoinExamSheetState extends ConsumerState<_JoinExamSheet> {
  late int _minutes = widget.initialMinutes;

  MockExamEntity get exam => widget.exam;
  bool get _timed => exam.durationMinutes > 0;

  void _set(int m) =>
      setState(() => _minutes = m.clamp(1, maxExamTimerMinutes).toInt());

  @override
  Widget build(BuildContext context) {
    final downloaded = ref.watch(downloadedExamIdsProvider).contains(exam.id);

    return SafeArea(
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
            const AiRobotMascot(
              size: 64,
              backgroundColor: AppColors.brandEmerald,
            ),
            const SizedBox(height: 12),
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
            const SizedBox(height: 10),
            OfflineStatusChip(downloaded: downloaded),
            const SizedBox(height: 16),
            _ConfirmRow(label: 'Marks', value: '${exam.totalMarks}'),
            _ConfirmRow(
              label: 'Pass mark',
              value: '${exam.passMarks} of ${exam.totalMarks}',
            ),
            if (!_timed) const _ConfirmRow(label: 'Timer', value: 'Untimed'),
            if (_timed) ...[
              const SizedBox(height: 6),
              _TimerPicker(
                minutes: _minutes,
                recommended: exam.durationMinutes,
                onChanged: _set,
              ),
            ],
            const SizedBox(height: 14),
            ExamDownloadButton(examId: exam.id, title: exam.title),
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 46,
                    child: OutlinedButton(
                      onPressed: () => Navigator.of(context).pop(),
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
                      onPressed: () => Navigator.of(context)
                          .pop(_StartChoice(_timed ? _minutes : null)),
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
                        'Start exam',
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
            const SizedBox(height: 8),
            Text(
              _timed
                  ? 'The countdown starts when you tap Start exam.'
                  : 'Take your time. This exam has no timer.',
              style:
                  const TextStyle(fontSize: 11.5, color: AppColors.textMuted),
            ),
          ],
        ),
      ),
    );
  }
}

/// Lets the student set the timer: step it by a minute or by five, or pick a
/// quick pace relative to the recommended time.
class _TimerPicker extends StatelessWidget {
  const _TimerPicker({
    required this.minutes,
    required this.recommended,
    required this.onChanged,
  });

  final int minutes;
  final int recommended;
  final ValueChanged<int> onChanged;

  String _label(int m) {
    final h = m ~/ 60;
    final r = m % 60;
    if (h > 0 && r > 0) return '${h}h ${r}m';
    if (h > 0) return '${h}h';
    return '$m min';
  }

  @override
  Widget build(BuildContext context) {
    final presets = <(String, int)>[
      ('Faster', (recommended * 0.75).round()),
      ('Recommended', recommended),
      ('Relaxed', (recommended * 1.5).round()),
      ('Double', recommended * 2),
    ];

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: AppColors.bgTertiary,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.borderStrong),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.timer_outlined,
                  size: 18, color: AppColors.textSecondary),
              const SizedBox(width: 6),
              const Text(
                'Your timer',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
              const Spacer(),
              Text(
                'Recommended ${_label(recommended)}',
                style: const TextStyle(
                  fontSize: 11.5,
                  color: AppColors.textMuted,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              _StepButton(
                icon: Icons.remove_rounded,
                tooltip: 'Less time',
                onTap: minutes > 1 ? () => onChanged(minutes - 1) : null,
                onLongPress: () => onChanged(minutes - 5),
              ),
              Expanded(
                child: Text(
                  _label(minutes),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
              _StepButton(
                icon: Icons.add_rounded,
                tooltip: 'More time',
                onTap: minutes < maxExamTimerMinutes
                    ? () => onChanged(minutes + 1)
                    : null,
                onLongPress: () => onChanged(minutes + 5),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final (label, value) in presets)
                if (value >= 1)
                  ChoiceChip(
                    label: Text(label),
                    selected: minutes == value,
                    onSelected: (_) => onChanged(value),
                    labelStyle: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: minutes == value
                          ? Colors.white
                          : AppColors.textSecondary,
                    ),
                    selectedColor: AppColors.brandEmerald,
                    backgroundColor: AppColors.bgSecondary,
                    side: const BorderSide(color: AppColors.borderStrong),
                    showCheckmark: false,
                    visualDensity: VisualDensity.compact,
                  ),
            ],
          ),
          const SizedBox(height: 6),
          const Text(
            'Hold - or + to change by 5 minutes.',
            style: TextStyle(fontSize: 11, color: AppColors.textMuted),
          ),
        ],
      ),
    );
  }
}

class _StepButton extends StatelessWidget {
  const _StepButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    required this.onLongPress,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: AppColors.bgSecondary,
        shape: const CircleBorder(
          side: BorderSide(color: AppColors.borderStrong),
        ),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          onLongPress: onLongPress,
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Icon(
              icon,
              size: 20,
              color:
                  onTap == null ? AppColors.textMuted : AppColors.textPrimary,
            ),
          ),
        ),
      ),
    );
  }
}

/// Says whether an exam is saved on the device or taken online.
class OfflineStatusChip extends StatelessWidget {
  const OfflineStatusChip({super.key, required this.downloaded});

  final bool downloaded;

  @override
  Widget build(BuildContext context) {
    final color = downloaded ? AppColors.brandEmerald : AppColors.textSecondary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withAlpha(24),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withAlpha(90)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            downloaded ? Icons.download_done_rounded : Icons.cloud_outlined,
            size: 15,
            color: color,
          ),
          const SizedBox(width: 6),
          Text(
            downloaded
                ? 'Downloaded · works offline'
                : 'Online · no download needed',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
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
