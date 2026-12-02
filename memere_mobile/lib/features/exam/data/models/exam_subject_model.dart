import '../../domain/entities/exam_subject_entity.dart';
import 'exam_model_helpers.dart';

class ExamSubjectModel extends ExamSubjectEntity {
  const ExamSubjectModel({
    required super.subject,
    required super.fullExams,
    required super.chapterExams,
    required super.completedExams,
  });

  factory ExamSubjectModel.fromJson(Map<String, dynamic> json) {
    return ExamSubjectModel(
      subject: examStringValue(json['subject']),
      fullExams: examIntValue(json['full_exams']),
      chapterExams: examIntValue(json['chapter_exams']),
      completedExams: examIntValue(json['completed_exams']),
    );
  }
}
