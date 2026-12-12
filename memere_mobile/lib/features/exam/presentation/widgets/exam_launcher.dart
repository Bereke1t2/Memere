import 'dart:async';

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
import '../../domain/entities/mock_exam_entity.dart';
import '../providers/exam_attempt_provider.dart';
import '../providers/exam_local_providers.dart';
import '../providers/exam_providers.dart';
import '../../domain/entities/exam_check_entity.dart';
import '../providers/exam_settings.dart';
import 'exam_intro_sheet.dart';

/// Shows the exam's intro sheet for [exam] and, if the student taps Start,
/// starts it with the settings they picked. Every place that starts a mock
/// exam (full or chapter) goes through here. [onBusy] is told while the
/// start request runs, so the caller can show a spinner.
Future<void> confirmAndStartExam(
  BuildContext context,
  WidgetRef ref,
  MockExamEntity exam, {
  ValueChanged<bool>? onBusy,
}) async {
  final store = ref.read(examSettingsStoreProvider);
  final chapter = exam.isChapterExam;
  final saved = await _savedDefaults(store, chapter: chapter);
  if (!context.mounted) return;

  final choice = await showModalBottomSheet<ExamStartChoice>(
    context: context,
    backgroundColor: AppColors.bgSecondary,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (_) => ExamIntroSheet(exam: exam, initialSettings: saved),
  );

  if (choice == null || !context.mounted) return;
  // Remembered for the next exam of the same kind.
  unawaited(
    store
        .saveDefaults(choice.settings, chapter: chapter)
        .catchError((Object _) {}),
  );
  final minutes = examTimerMinutes(exam, choice.settings);
  await startExamById(
    context,
    ref,
    exam.id,
    onBusy: onBusy,
    // Only send a timer when it differs from the exam's own.
    durationMinutes:
        minutes == 0 || minutes == exam.durationMinutes ? null : minutes,
    settings: choice.settings,
  );
}

/// Starts [exam] straight away, without the intro sheet (used for "Resume"
/// and "Retake", where the student already chose). A resumed attempt keeps
/// the settings it started with; a new one uses the student's last ones.
Future<void> startExamNow(
  BuildContext context,
  WidgetRef ref,
  MockExamEntity exam, {
  ValueChanged<bool>? onBusy,
}) async {
  final settings = await _savedDefaults(
    ref.read(examSettingsStoreProvider),
    chapter: exam.isChapterExam,
  );
  if (!context.mounted) return;
  await startExamById(
    context,
    ref,
    exam.id,
    onBusy: onBusy,
    settings: settings,
    keepAttemptSettings: true,
  );
}

/// Starts a practice sitting over only the questions the student missed in
/// [attemptId], a graded online attempt of [examId]. It uses the student's
/// usual settings for that kind of exam, in practice mode.
Future<void> retryMissedQuestions(
  BuildContext context,
  WidgetRef ref, {
  required String examId,
  required String attemptId,
  required bool chapter,
  ValueChanged<bool>? onBusy,
}) async {
  final saved = await _savedDefaults(
    ref.read(examSettingsStoreProvider),
    chapter: chapter,
  );
  if (!context.mounted) return;
  await startExamById(
    context,
    ref,
    examId,
    onBusy: onBusy,
    // No timer: a retry is for learning, and its size is not known yet.
    settings: saved
        .withMode(ExamMode.practice, chapter: chapter)
        .copyWith(timerOff: true),
    retryWrongFrom: attemptId,
  );
}

Future<ExamSettings> _savedDefaults(
  ExamSettingsStore store, {
  required bool chapter,
}) async {
  try {
    return await store.defaults(chapter: chapter);
  } catch (_) {
    return ExamSettings.defaultsFor(chapter: chapter);
  }
}

/// Saves [settings] for [attemptId] before the exam screen opens, since the
/// screen reads them when it builds. With [keep], an attempt that already
/// has settings (a resume) keeps them.
Future<void> _rememberSettings(
  WidgetRef ref,
  String attemptId,
  ExamSettings? settings, {
  bool keep = false,
}) async {
  if (settings == null) return;
  final store = ref.read(examSettingsStoreProvider);
  try {
    if (keep && await store.forAttempt(attemptId) != null) return;
    await store.saveForAttempt(attemptId, settings);
  } catch (_) {
    // Settings are a nicety: the exam still runs with the defaults.
  }
}

/// Starts an exam. Anyone online can take it without downloading:
///   - a signed-in student gets a server attempt (graded on the server);
///   - a guest gets the exam fetched for this session and graded on the device;
///   - offline, the downloaded copy is used, graded on the device.
/// [durationMinutes] is the timer the student picked; null keeps the exam's.
/// [settings] are saved for the new attempt (see [_rememberSettings]).
Future<void> startExamById(
  BuildContext context,
  WidgetRef ref,
  String examId, {
  ValueChanged<bool>? onBusy,
  int? durationMinutes,
  ExamSettings? settings,
  bool keepAttemptSettings = false,
  String? retryWrongFrom,
}) async {
  onBusy?.call(true);

  final downloaded =
      ref.read(downloadStoreProvider).isDownloaded(DownloadType.exam, examId);
  final online = await ref.read(connectivityServiceProvider).isOnline();

  // A retry needs the earlier attempt, which only the server has.
  if (retryWrongFrom != null && (!online || isGuest(ref))) {
    if (!context.mounted) return;
    onBusy?.call(false);
    _snack(context, 'Go online and sign in to retry the questions you missed.');
    return;
  }

  if (!online) {
    if (!context.mounted) return;
    onBusy?.call(false);
    if (!downloaded) {
      _snack(context, "You're offline. Download this exam to take it offline.");
      return;
    }
    await _goToLocalExam(context, ref, examId, durationMinutes, settings);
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
    await _goToLocalExam(context, ref, examId, durationMinutes, settings);
    return;
  }

  final result = await ref.read(startExamUseCaseProvider)(
    examId,
    durationMinutes: durationMinutes,
    mode: settings?.mode ?? ExamMode.exam,
    includeOld: settings?.includeOld ?? true,
    untimed: !(settings?.timed ?? true),
    retryWrongFrom: retryWrongFrom,
  );
  if (!context.mounted) return;
  onBusy?.call(false);

  final failure = result.fold((f) => f, (_) => null);
  if (failure != null) {
    // Started online but the network dropped: grade the downloaded copy.
    if (isOfflineFailure(failure) && downloaded) {
      await _goToLocalExam(context, ref, examId, durationMinutes, settings);
      return;
    }
    _snack(context, failure.message);
    return;
  }
  final attempt = result.getOrElse((_) => throw StateError('no attempt'));
  await _rememberSettings(
    ref,
    attempt.attemptId,
    settings,
    keep: keepAttemptSettings,
  );
  if (!context.mounted) return;
  ref.read(pendingExamAttemptProvider.notifier).state = attempt;
  ref.invalidate(myAllExamAttemptsProvider);
  ref.invalidate(examAttemptsByExamProvider(examId));
  context.push(
    AppRoutes.examAttemptPath(
      attemptId: attempt.attemptId,
      examId: attempt.examId,
    ),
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
Future<void> _goToLocalExam(
  BuildContext context,
  WidgetRef ref,
  String examId,
  int? durationMinutes,
  ExamSettings? settings,
) async {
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
  await _rememberSettings(ref, localId, settings);
  if (!context.mounted) return;
  ref.read(pendingExamAttemptProvider.notifier).state = buildLocalExamAttempt(
    exam,
    attemptId: localId,
    durationMinutes: durationMinutes,
    mode: settings?.mode ?? ExamMode.exam,
    includeOld: settings?.includeOld ?? true,
    untimed: !(settings?.timed ?? true),
  );
  context.push(
    AppRoutes.examAttemptPath(attemptId: localId, examId: examId),
  );
}

void _snack(BuildContext context, String message) =>
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
