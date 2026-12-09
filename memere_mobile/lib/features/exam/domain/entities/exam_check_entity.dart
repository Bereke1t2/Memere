/// How an exam attempt runs.
enum ExamMode {
  /// Graded at the end. Counts for points and rankings.
  exam,

  /// Each answer is checked as the student goes, with the explanation shown
  /// right away. Counts as done, but never for points or rankings.
  practice;

  static ExamMode parse(Object? value) =>
      value == 'practice' ? ExamMode.practice : ExamMode.exam;

  String get wire => name;
}

/// The feedback for one checked practice answer. The answer is locked once
/// checked.
class ExamCheckResult {
  const ExamCheckResult({
    required this.questionId,
    required this.correct,
    required this.answer,
    this.correctAnswerIds = const [],
    this.correctTexts = const [],
    this.explanation,
  });

  final String questionId;
  final bool correct;

  /// The locked answer, in the same shape as a saved answer.
  final Object? answer;
  final List<String> correctAnswerIds;

  /// The accepted answers of a short-answer question.
  final List<String> correctTexts;
  final String? explanation;

  factory ExamCheckResult.fromJson(Map<String, dynamic> json) {
    List<String> strings(Object? v) =>
        v is List ? v.map((e) => e.toString()).toList() : const [];
    final explanation = json['explanation'];
    return ExamCheckResult(
      questionId: json['question_id']?.toString() ?? '',
      correct: json['correct'] == true,
      answer: json['answer'],
      correctAnswerIds: strings(json['correct_answer_ids']),
      correctTexts: strings(json['correct_texts']),
      explanation: explanation is String && explanation.trim().isNotEmpty
          ? explanation
          : null,
    );
  }

  Map<String, dynamic> toJson() => {
        'question_id': questionId,
        'correct': correct,
        'answer': answer,
        'correct_answer_ids': correctAnswerIds,
        'correct_texts': correctTexts,
        'explanation': explanation,
      };
}
