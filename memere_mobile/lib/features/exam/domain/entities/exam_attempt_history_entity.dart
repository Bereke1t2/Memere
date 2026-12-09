import 'exam_check_entity.dart';

class ExamAttemptHistoryEntity {
  const ExamAttemptHistoryEntity({
    required this.attemptId,
    required this.examId,
    required this.status,
    this.score,
    this.percentage,
    required this.startedAt,
    this.mode = ExamMode.exam,
    this.submittedAt,
  });

  final String attemptId;
  final String examId;
  final String status;
  final double? score;
  final double? percentage;
  final DateTime startedAt;
  final DateTime? submittedAt;

  /// Practice attempts count as done, but never for points or rankings.
  final ExamMode mode;

  bool get isPractice => mode == ExamMode.practice;

  bool get isGraded =>
      status == 'graded' || status == 'submitted' || status == 'expired';
  bool get isPassed => (percentage ?? 0) >= 50.0;
}
