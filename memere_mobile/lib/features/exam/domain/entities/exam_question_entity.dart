import 'exam_answer_entity.dart';

enum ExamQuestionType {
  multipleChoice,
  multipleSelect,
  trueFalse,
  shortAnswer,
}

class ExamQuestionEntity {
  const ExamQuestionEntity({
    required this.questionId,
    required this.text,
    required this.type,
    required this.marks,
    this.subject,
    this.topic,
    this.chapter,
    this.sourceYear,
    this.imageUrl,
    required this.answers,
  });

  final String questionId;
  final String text;
  final ExamQuestionType type;
  final int marks;
  final String? subject;
  final String? topic;

  /// The unit tag, like "Grade 12 Unit 3: Ecology". Null when untagged.
  final String? chapter;

  /// On a chapter exam, the exam year (E.C.) the question came from.
  final int? sourceYear;

  /// A figure the question refers to, when it has one.
  final String? imageUrl;
  final List<ExamAnswerEntity> answers;

  bool get isChoiceBased =>
      type == ExamQuestionType.multipleChoice ||
      type == ExamQuestionType.multipleSelect ||
      type == ExamQuestionType.trueFalse;
}
