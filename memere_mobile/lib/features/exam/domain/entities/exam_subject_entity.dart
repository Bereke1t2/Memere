/// One subject on the exam hub: how many full mock exams and chapter exams are
/// open, and how many of them the student has completed.
class ExamSubjectEntity {
  const ExamSubjectEntity({
    required this.subject,
    required this.fullExams,
    required this.chapterExams,
    required this.completedExams,
  });

  final String subject;
  final int fullExams;
  final int chapterExams;
  final int completedExams;

  int get totalExams => fullExams + chapterExams;

  /// Share of this subject's exams completed, 0..1.
  double get progress => totalExams == 0
      ? 0
      : (completedExams / totalExams).clamp(0, 1).toDouble();
}
