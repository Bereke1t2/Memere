import 'exam_hub_providers.dart';
import 'exam_local_providers.dart';
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/errors/failures.dart';
import '../../../../core/grading/offline_grader.dart';
import '../../../../core/offline/offline_attempt_factory.dart';
import '../../../../core/offline/offline_providers.dart';
import '../../../../core/storage/hive/models/downloaded_item.dart';
import '../../../../core/storage/hive/models/pending_submission.dart';
import '../../../auth/presentation/providers/auth_state_provider.dart';
import '../../domain/entities/exam_answer_payload.dart';
import '../../domain/entities/exam_attempt_entity.dart';
import '../../domain/usecases/save_exam_progress_usecase.dart';
import '../../domain/usecases/submit_exam_usecase.dart';
import 'exam_providers.dart';
import 'exam_settings.dart';
import '../../domain/entities/exam_check_entity.dart';

/// Holds a freshly started attempt so the attempt screen can adopt it without
/// starting a second attempt. Set by the catalog card right before navigating.
final pendingExamAttemptProvider =
    StateProvider<ExamAttemptEntity?>((_) => null);

class ExamAttemptParams {
  const ExamAttemptParams({
    required this.attemptId,
    required this.examId,
  });

  final String attemptId;
  final String examId;

  @override
  bool operator ==(Object other) {
    return other is ExamAttemptParams &&
        other.attemptId == attemptId &&
        other.examId == examId;
  }

  @override
  int get hashCode => Object.hash(attemptId, examId);
}

class ExamAttemptState {
  const ExamAttemptState({
    required this.attempt,
    this.currentIndex = 0,
    this.answers = const {},
    this.isSaving = false,
    this.lastSavedAt,
    this.saveError,
    this.isSubmitting = false,
    this.hasUnsavedChanges = false,
    this.settings = const ExamSettings(showTopic: false, showUnit: false),
    this.checking = const {},
    this.checkError,
  });

  final ExamAttemptEntity attempt;

  /// How the student chose to run this attempt (what to show on each
  /// question).
  final ExamSettings settings;

  /// Practice questions whose Check is on its way.
  final Set<String> checking;

  /// Why the last Check failed, if it did.
  final String? checkError;

  /// Practice: how many checked answers were right, out of how many checked.
  int get correctCount =>
      attempt.checked.values.where((c) => c.correct).length;
  int get checkedCount => attempt.checked.length;

  bool isChecked(String questionId) => attempt.checked.containsKey(questionId);
  final int currentIndex;
  final ExamAnswerPayload answers;
  final bool isSaving;
  final DateTime? lastSavedAt;
  final String? saveError;
  final bool isSubmitting;
  final bool hasUnsavedChanges;

  int get questionCount => attempt.questions.length;
  int get answeredCount => answers.values.where(_answerValueHasContent).length;
  int get unansweredCount => questionCount - answeredCount;

  ExamAttemptState copyWith({
    ExamAttemptEntity? attempt,
    int? currentIndex,
    ExamAnswerPayload? answers,
    bool? isSaving,
    DateTime? lastSavedAt,
    String? saveError,
    bool? isSubmitting,
    bool? hasUnsavedChanges,
    bool clearSaveError = false,
    Set<String>? checking,
    String? checkError,
    bool clearCheckError = false,
  }) {
    return ExamAttemptState(
      attempt: attempt ?? this.attempt,
      currentIndex: currentIndex ?? this.currentIndex,
      answers: answers ?? this.answers,
      isSaving: isSaving ?? this.isSaving,
      lastSavedAt: lastSavedAt ?? this.lastSavedAt,
      saveError: clearSaveError ? null : saveError ?? this.saveError,
      isSubmitting: isSubmitting ?? this.isSubmitting,
      hasUnsavedChanges: hasUnsavedChanges ?? this.hasUnsavedChanges,
      settings: settings,
      checking: checking ?? this.checking,
      checkError: clearCheckError ? null : checkError ?? this.checkError,
    );
  }
}

final examAttemptProvider = AsyncNotifierProviderFamily<ExamAttemptNotifier,
    ExamAttemptState, ExamAttemptParams>(ExamAttemptNotifier.new);

class ExamAttemptNotifier
    extends FamilyAsyncNotifier<ExamAttemptState, ExamAttemptParams> {
  Timer? _autosaveTimer;

  @override
  Future<ExamAttemptState> build(ExamAttemptParams arg) async {
    ref.onDispose(() {
      _autosaveTimer?.cancel();
      unawaited(saveProgress(force: true));
    });

    final pending = ref.read(pendingExamAttemptProvider);
    if (pending != null && pending.attemptId == arg.attemptId) {
      // Adopt the attempt that the catalog already started; clear the handoff.
      // This is also the offline/guest happy path — the start site stashes the
      // locally-synthesized attempt here before navigating.
      ref.read(pendingExamAttemptProvider.notifier).state = null;
      return _withSettings(pending);
    }

    // Local attempt whose handoff was lost (rebuild / deep link): re-synthesize
    // from the downloaded copy instead of hitting the network.
    if (isLocalAttemptId(arg.attemptId)) {
      final exam = examPackage(
        ref.read(downloadStoreProvider),
        ref.read(streamedExamsProvider),
        arg.examId,
      );
      if (exam == null) {
        throw const CacheFailure(
          'This exam is not downloaded. Download it first to take it offline.',
        );
      }
      final saved = await _savedSettings(arg.attemptId);
      return _withSettings(
        buildLocalExamAttempt(
          exam,
          attemptId: arg.attemptId,
          mode: saved?.mode ?? ExamMode.exam,
          includeOld: saved?.includeOld ?? true,
          untimed: !(saved?.timed ?? true),
        ),
      );
    }

    // Fallback (deep link / retry): start a fresh attempt from the exam id.
    final result = await ref.read(startExamUseCaseProvider)(arg.examId);
    final attempt = result.fold((failure) => throw failure, (value) => value);
    return _withSettings(attempt);
  }

  Future<ExamSettings?> _savedSettings(String attemptId) async {
    try {
      return await ref.read(examSettingsStoreProvider).forAttempt(attemptId);
    } catch (_) {
      return null;
    }
  }

  /// Applies the settings this attempt started with. Attempts with no saved
  /// settings (started elsewhere) use the defaults for their mode. Answers
  /// already checked in practice come back locked.
  Future<ExamAttemptState> _withSettings(ExamAttemptEntity attempt) async {
    final settings = await _savedSettings(attempt.attemptId) ??
        ExamSettings.defaultsFor(chapter: false, mode: attempt.mode);
    return ExamAttemptState(
      attempt: attempt,
      settings: settings,
      answers: {
        for (final c in attempt.checked.values)
          if (lockedAnswerValue(c.answer) case final Object v) c.questionId: v,
      },
    );
  }

  /// Checks the current answer to [questionId] in a practice attempt: shows
  /// right or wrong, the correct answer and the explanation, and locks it.
  /// Guests and offline attempts are checked on the device.
  Future<void> check(String questionId) async {
    final current = state.valueOrNull;
    if (current == null ||
        !current.attempt.isPractice ||
        current.isChecked(questionId) ||
        current.checking.contains(questionId)) {
      return;
    }
    final answer = current.answers[questionId];
    if (answer == null || !_answerValueHasContent(answer)) return;

    state = AsyncData(current.copyWith(
      checking: {...current.checking, questionId},
      clearCheckError: true,
    ));

    ExamCheckResult? result;
    String? error;
    if (isLocalAttemptId(current.attempt.attemptId)) {
      final exam = examPackage(
        ref.read(downloadStoreProvider),
        ref.read(streamedExamsProvider),
        current.attempt.examId,
      );
      final question =
          exam?.questions.where((q) => q.id == questionId).firstOrNull;
      if (question == null) {
        error = 'Could not check this answer.';
      } else {
        result = OfflineGrader.checkExamAnswer(question, answer);
      }
    } else {
      final res = await ref.read(examRepositoryProvider).checkAnswer(
            attemptId: current.attempt.attemptId,
            questionId: questionId,
            answer: answer,
          );
      res.fold((f) => error = f.message, (r) => result = r);
    }

    final latest = state.valueOrNull ?? current;
    final checking = {...latest.checking}..remove(questionId);
    if (result == null) {
      state = AsyncData(latest.copyWith(
        checking: checking,
        checkError: error ?? 'Could not check this answer. Try again.',
      ));
      return;
    }
    final locked = lockedAnswerValue(result!.answer) ?? answer;
    state = AsyncData(latest.copyWith(
      attempt: latest.attempt.copyWith(
        checked: {...latest.attempt.checked, questionId: result!},
      ),
      answers: Map<String, Object>.unmodifiable(
        {...latest.answers, questionId: locked},
      ),
      checking: checking,
      clearCheckError: true,
    ));
  }

  /// A checked practice answer is locked.
  bool _locked(String questionId) =>
      state.valueOrNull?.isChecked(questionId) ?? false;

  void selectSingleAnswer(String questionId, String answerId) {
    if (_locked(questionId)) return;
    // Store choice answers as a one-element list so the backend files them as
    // "selected" option IDs (its bare-array shorthand). A bare String is reserved
    // for short_answer text — sending it here made the grader treat the answer as
    // free text, leaving Selected empty and scoring every choice question 0.
    _updateAnswer(questionId, <String>[answerId]);
  }

  void toggleMultiAnswer(String questionId, String answerId) {
    if (_locked(questionId)) return;
    final current = state.valueOrNull;
    if (current == null) return;
    final existing = current.answers[questionId];
    final values = existing is List
        ? existing.map((item) => item.toString()).toList()
        : <String>[];
    if (values.contains(answerId)) {
      values.remove(answerId);
    } else {
      values.add(answerId);
    }
    if (values.isEmpty) {
      _removeAnswer(questionId);
      return;
    }
    _updateAnswer(questionId, List<String>.unmodifiable(values));
  }

  void setShortAnswer(String questionId, String value) {
    if (_locked(questionId)) return;
    final trimmed = value.trim();
    if (trimmed.isEmpty) {
      _removeAnswer(questionId);
      return;
    }
    _updateAnswer(questionId, trimmed);
  }

  void goToQuestion(int index) {
    final current = state.valueOrNull;
    if (current == null || current.questionCount == 0) return;
    final nextIndex = index.clamp(0, current.questionCount - 1).toInt();
    state = AsyncData(current.copyWith(currentIndex: nextIndex));
  }

  void nextQuestion() {
    final current = state.valueOrNull;
    if (current == null) return;
    goToQuestion(current.currentIndex + 1);
  }

  void previousQuestion() {
    final current = state.valueOrNull;
    if (current == null) return;
    goToQuestion(current.currentIndex - 1);
  }

  Future<void> saveProgress({bool force = false}) async {
    final current = state.valueOrNull;
    if (current == null || current.isSaving) return;
    if (!force && !current.hasUnsavedChanges) return;

    // Local attempts keep their answers in memory until submit — there is no
    // server progress endpoint for a `local-…` id, so just mark them saved.
    if (isLocalAttemptId(current.attempt.attemptId)) {
      state = AsyncData(
        current.copyWith(
          lastSavedAt: DateTime.now(),
          hasUnsavedChanges: false,
          clearSaveError: true,
        ),
      );
      return;
    }

    state = AsyncData(current.copyWith(isSaving: true, clearSaveError: true));
    final result = await ref.read(saveExamProgressUseCaseProvider)(
      SaveExamProgressParams(
        attemptId: current.attempt.attemptId,
        answers: current.answers,
      ),
    );
    final latest = state.valueOrNull ?? current;
    result.fold(
      (failure) {
        state = AsyncData(
          latest.copyWith(isSaving: false, saveError: failure.message),
        );
      },
      (_) {
        state = AsyncData(
          latest.copyWith(
            isSaving: false,
            lastSavedAt: DateTime.now(),
            hasUnsavedChanges: false,
            clearSaveError: true,
          ),
        );
      },
    );
  }

  Future<String?> submit() async {
    final current = state.valueOrNull;
    if (current == null || current.isSubmitting) return null;

    await saveProgress(force: true);

    final latestBeforeSubmit = state.valueOrNull ?? current;
    state = AsyncData(
      latestBeforeSubmit.copyWith(isSubmitting: true, clearSaveError: true),
    );

    if (isLocalAttemptId(latestBeforeSubmit.attempt.attemptId)) {
      return _submitLocally(latestBeforeSubmit);
    }

    final result = await ref.read(submitExamUseCaseProvider)(
      SubmitExamParams(
        attemptId: latestBeforeSubmit.attempt.attemptId,
        answers: latestBeforeSubmit.answers,
      ),
    );
    final latest = state.valueOrNull ?? latestBeforeSubmit;
    return result.fold(
      (failure) async {
        // Started on the server but the network dropped at submit time: grade
        // the downloaded copy on-device now, and queue the answers to re-submit
        // to the SAME server attempt on reconnect (no duplicate attempt).
        if (isOfflineFailure(failure) &&
            ref.read(downloadStoreProvider).isDownloaded(
                  DownloadType.exam,
                  latestBeforeSubmit.attempt.examId,
                )) {
          return _submitLocally(
            latest,
            serverAttemptId: latestBeforeSubmit.attempt.attemptId,
          );
        }
        state = AsyncData(
          latest.copyWith(isSubmitting: false, saveError: failure.message),
        );
        return null;
      },
      (examResult) async {
        _refreshHubProgress();
        state = AsyncData(
          latest.copyWith(
            isSubmitting: false,
            hasUnsavedChanges: false,
            clearSaveError: true,
          ),
        );
        return examResult.attemptId;
      },
    );
  }

  /// Grades a downloaded exam on-device, stores the provisional result under the
  /// `local-…` id, and — for signed-in users only — enqueues a [PendingSubmission]
  /// for authoritative server replay on reconnect. Guests never enqueue (no token
  /// to submit with); their on-device score stands as final. Returns the local id
  /// so the result screen resolves it from [OfflineAttemptStore].
  ///
  /// [serverAttemptId] distinguishes the two callers: `null` for the pure
  /// offline/guest path (the attempt id is already a `local-…` id); non-null for
  /// the submit-time fallback (an online attempt whose submit hit the network) —
  /// then a fresh local id anchors the provisional record and the existing server
  /// attempt id rides along so sync skips `start` and re-submits straight to it.
  Future<String?> _submitLocally(
    ExamAttemptState current, {
    String? serverAttemptId,
  }) async {
    final localId = serverAttemptId == null
        ? current.attempt.attemptId
        : newLocalAttemptId();
    final exam = examPackage(
      ref.read(downloadStoreProvider),
      ref.read(streamedExamsProvider),
      current.attempt.examId,
    );
    if (exam == null) {
      final latest = state.valueOrNull ?? current;
      state = AsyncData(
        latest.copyWith(
          isSubmitting: false,
          saveError:
              'This exam is no longer downloaded. Reconnect or re-download to submit.',
        ),
      );
      return null;
    }

    final rawAnswers = Map<String, dynamic>.from(current.answers);
    final attempt = current.attempt;
    final sat = examForSitting(exam, includeOld: attempt.includeOld);
    final result = OfflineGrader.gradeExam(
      exam: sat,
      submission: offlineSubmissionFromRaw(sat.questions, rawAnswers),
      attemptId: localId,
      mode: attempt.mode,
      includeOld: attempt.includeOld,
      startedAt: attempt.startedAt,
    );

    final store = ref.read(offlineAttemptStoreProvider);
    await store.saveResult(localId, {
      ...result.toJson(),
      localResultSubjectKey: exam.subject,
    });
    _refreshHubProgress();

    final isAuthed =
        ref.read(authStateProvider).valueOrNull?.isAuthenticated ?? false;
    // A practice or trimmed sitting taken offline stays on the device: the
    // replay starts a normal exam on the server, which would rank it.
    final replayable = serverAttemptId != null ||
        (!attempt.isPractice && attempt.includeOld);
    if (isAuthed && replayable) {
      await store.enqueue(
        PendingSubmission(
          localId: localId,
          kind: SubmissionKind.exam,
          contentId: exam.id,
          rawAnswers: rawAnswers,
          provisionalScore: result.score.round(),
          provisionalPct: result.percentage,
          takenAt: result.submittedAt ?? DateTime.now(),
          serverAttemptId: serverAttemptId,
        ),
      );
    }

    final latest = state.valueOrNull ?? current;
    state = AsyncData(
      latest.copyWith(
        isSubmitting: false,
        hasUnsavedChanges: false,
        clearSaveError: true,
      ),
    );
    return localId;
  }

  /// The hub's completion counts change once an exam is graded.
  void _refreshHubProgress() {
    ref
      ..invalidate(localExamResultsProvider)
      ..invalidate(myAllExamAttemptsProvider)
      ..invalidate(examSubjectsRawProvider);
  }

  void _updateAnswer(String questionId, Object value) {
    final current = state.valueOrNull;
    if (current == null) return;
    final updated = Map<String, Object>.from(current.answers)
      ..[questionId] = value;
    state = AsyncData(
      current.copyWith(
        answers: Map<String, Object>.unmodifiable(updated),
        hasUnsavedChanges: true,
        clearSaveError: true,
      ),
    );
    _scheduleAutosave();
  }

  void _removeAnswer(String questionId) {
    final current = state.valueOrNull;
    if (current == null) return;
    final updated = Map<String, Object>.from(current.answers)
      ..remove(questionId);
    state = AsyncData(
      current.copyWith(
        answers: Map<String, Object>.unmodifiable(updated),
        hasUnsavedChanges: true,
        clearSaveError: true,
      ),
    );
    _scheduleAutosave();
  }

  void _scheduleAutosave() {
    _autosaveTimer?.cancel();
    _autosaveTimer = Timer(
      const Duration(seconds: AppConstants.examAutoSaveIntervalSeconds),
      () => unawaited(saveProgress()),
    );
  }
}

bool _answerValueHasContent(Object value) {
  if (value is String) return value.trim().isNotEmpty;
  if (value is List) return value.isNotEmpty;
  return true;
}

/// A locked answer in the shape the attempt keeps: a list of option ids, or
/// the short-answer text.
Object? lockedAnswerValue(Object? raw) {
  if (raw is String) return raw.trim().isEmpty ? null : raw;
  if (raw is List) return List<String>.unmodifiable(raw.map((e) => '$e'));
  if (raw is Map) {
    final selected = raw['selected'];
    if (selected is List && selected.isNotEmpty) {
      return List<String>.unmodifiable(selected.map((e) => '$e'));
    }
    final text = raw['text'];
    if (text is String && text.trim().isNotEmpty) return text;
  }
  return null;
}
