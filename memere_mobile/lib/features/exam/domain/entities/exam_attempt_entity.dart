import 'exam_check_entity.dart';
import 'exam_question_entity.dart';

enum ExamAttemptStatus { inProgress, submitted, expired, graded }

class ExamAttemptEntity {
  const ExamAttemptEntity({
    required this.attemptId,
    required this.examId,
    required this.status,
    this.startedAt,
    this.expiresAt,
    this.remainingSeconds,
    required this.totalMarks,
    required this.questions,
    this.mode = ExamMode.exam,
    this.includeOld = true,
    this.timed = true,
    this.checked = const {},
  });

  final String attemptId;
  final String examId;
  final ExamAttemptStatus status;
  final DateTime? startedAt;
  final DateTime? expiresAt;
  final int? remainingSeconds;
  final int totalMarks;
  final List<ExamQuestionEntity> questions;

  /// Exam (graded at the end) or practice (checked as you go).
  final ExamMode mode;

  /// False when old-curriculum questions were left out.
  final bool includeOld;

  /// False for a practice sitting with no timer.
  final bool timed;

  /// Practice answers already checked, by question id.
  final Map<String, ExamCheckResult> checked;

  bool get isPractice => mode == ExamMode.practice;

  ExamAttemptEntity copyWith({
    List<ExamQuestionEntity>? questions,
    Map<String, ExamCheckResult>? checked,
  }) =>
      ExamAttemptEntity(
        attemptId: attemptId,
        examId: examId,
        status: status,
        startedAt: startedAt,
        expiresAt: expiresAt,
        remainingSeconds: remainingSeconds,
        totalMarks: totalMarks,
        questions: questions ?? this.questions,
        mode: mode,
        includeOld: includeOld,
        timed: timed,
        checked: checked ?? this.checked,
      );

  bool get hasTimer => expiresAt != null || remainingSeconds != null;
  bool get isInProgress => status == ExamAttemptStatus.inProgress;
}
