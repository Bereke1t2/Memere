import 'exam_feedback_answer_entity.dart';

class ExamQuestionFeedbackEntity {
  const ExamQuestionFeedbackEntity({
    required this.questionId,
    this.questionText,
    this.type,
    this.subject,
    this.topic,
    this.chapter,
    this.sourceYear,
    this.oldChapter,
    required this.correct,
    required this.marksAwarded,
    required this.marksPossible,
    required this.selectedAnswers,
    required this.correctAnswerIds,
    this.explanation,
    this.imageUrl,
    this.answers = const [],
  });

  final String questionId;
  final String? questionText;
  final String? type;
  final String? subject;
  final String? topic;

  /// The unit tag, like "Grade 12 Unit 3: Ecology". Null for a question only
  /// in the old curriculum.
  final String? chapter;

  /// On a chapter exam, the exam year (E.C.) the question came from.
  final int? sourceYear;

  /// For a question only in the old curriculum, its old grade and unit, like
  /// "Grade 12 Unit 1". Null otherwise.
  final String? oldChapter;
  final bool correct;
  final int marksAwarded;
  final int marksPossible;
  final List<String> selectedAnswers;
  final List<String> correctAnswerIds;
  final String? explanation;
  final String? imageUrl;
  final List<ExamFeedbackAnswerEntity> answers;
}
