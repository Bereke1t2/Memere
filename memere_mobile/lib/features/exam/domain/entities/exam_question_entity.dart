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

  /// A figure the question refers to, when it has one.
  final String? imageUrl;
  final List<ExamAnswerEntity> answers;

  bool get isChoiceBased =>
      type == ExamQuestionType.multipleChoice ||
      type == ExamQuestionType.multipleSelect ||
      type == ExamQuestionType.trueFalse;
}
