class MockExamEntity {
  const MockExamEntity({
    required this.id,
    this.courseId,
    required this.title,
    required this.subject,
    required this.grade,
    required this.durationMinutes,
    required this.totalMarks,
    required this.passMarks,
    this.instructions,
    required this.isPublished,
    this.chapter,
    this.year,
    this.questionCount = 0,
    this.oldQuestionCount = 0,
    this.createdAt,
    this.updatedAt,
  });

  final String id;
  final String? courseId;
  final String title;
  final String subject;
  final int grade;
  final int durationMinutes;
  final int totalMarks;
  final int passMarks;
  final String? instructions;
  final bool isPublished;

  /// Set only on an automatic chapter exam: the platform builds one per
  /// chapter from the chapter-tagged questions of a subject's published exams.
  final String? chapter;

  /// The exam year in the Ethiopian calendar (2018 for "2018 E.C."), set on
  /// past entrance exams. Null when not known.
  final int? year;

  /// How many questions the exam holds. 0 when not known (offline copies).
  final int questionCount;

  /// How many questions are only in the old curriculum (no unit tag).
  final int oldQuestionCount;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  String get durationLabel {
    if (durationMinutes <= 0) return 'Untimed';
    final hours = durationMinutes ~/ 60;
    final minutes = durationMinutes % 60;
    if (hours > 0 && minutes > 0) return '${hours}h ${minutes}m';
    if (hours > 0) return '${hours}h';
    return '${minutes}m';
  }

  bool get isChapterExam => chapter != null && chapter!.trim().isNotEmpty;

  /// The chapter name for a chapter exam, the exam title otherwise.
  String get displayTitle => isChapterExam ? chapter!.trim() : title;

  String get marksLabel => '$totalMarks marks · pass $passMarks';
}
