@Tags(['golden'])
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:memere_mobile/features/auth/presentation/providers/auth_state_provider.dart';
import 'package:memere_mobile/features/exam/domain/entities/exam_attempt_history_entity.dart';
import 'package:memere_mobile/features/exam/domain/entities/exam_answer_entity.dart';
import 'package:memere_mobile/features/exam/domain/entities/exam_check_entity.dart';
import 'package:memere_mobile/features/exam/domain/entities/exam_question_entity.dart';
import 'package:memere_mobile/features/exam/domain/entities/exam_subject_score_entity.dart';
import 'package:memere_mobile/features/exam/presentation/widgets/exam_result_insights.dart';
import 'package:memere_mobile/features/exam/presentation/widgets/exam_result_study_card.dart';
import 'package:memere_mobile/features/exam/domain/entities/exam_subject_entity.dart';
import 'package:memere_mobile/features/exam/domain/entities/mock_exam_entity.dart';
import 'package:memere_mobile/features/exam/presentation/providers/exam_hub_providers.dart';
import 'package:memere_mobile/features/exam/presentation/providers/exam_providers.dart';
import 'package:memere_mobile/features/exam/presentation/screens/mock_exam_catalog_screen.dart';
import 'package:memere_mobile/features/exam/presentation/screens/subject_exams_screen.dart';
import 'package:memere_mobile/features/exam/presentation/screens/year_exams_screen.dart';
import 'package:memere_mobile/core/constants/app_colors.dart';
import 'package:memere_mobile/core/storage/hive/models/downloaded_item.dart';
import 'package:memere_mobile/features/exam/presentation/providers/exam_download_provider.dart';
import 'package:memere_mobile/features/exam/presentation/providers/exam_settings.dart';
import 'package:memere_mobile/features/exam/presentation/widgets/exam_intro_sheet.dart';
import 'package:memere_mobile/features/exam/presentation/widgets/exam_question_card.dart';

class _NoDownloads extends DownloadedExamsNotifier {
  @override
  Future<List<DownloadedItem>> build() async => const [];
}

class _GuestAuth extends AuthStateNotifier {
  @override
  Future<AuthState> build() async => const AuthState();
}

MockExamEntity _exam(String id, String subject, {String? chapter, int marks = 20}) =>
    MockExamEntity(
      id: id,
      title: chapter == null ? id : '$subject · Grade 12 · $chapter',
      subject: subject,
      grade: 12,
      durationMinutes: chapter == null ? 120 : 30,
      totalMarks: marks,
      passMarks: marks ~/ 2,
      isPublished: true,
      chapter: chapter,
    );

/// Image previews of the exam hub and a subject screen with realistic data.
void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    Future<void> load(String family, List<String> paths) async {
      final found = paths.where((p) => File(p).existsSync()).toList();
      if (found.isEmpty) return;
      final loader = FontLoader(family);
      for (final path in found) {
        loader.addFont(
          File(path).readAsBytes().then((b) => ByteData.view(Uint8List.fromList(b).buffer)),
        );
      }
      await loader.load();
    }

    const substitute = [
      '/usr/share/fonts/noto/NotoSans-Regular.ttf',
      '/usr/share/fonts/noto/NotoSans-Bold.ttf',
    ];
    for (final f in const ['Roboto', 'Sora', 'DM_Sans', 'Noto Sans', 'Noto Sans Ethiopic']) {
      await load(f, substitute);
    }

    // Icons render as boxes without this. The font ships with the SDK but its
    // location varies by install, so every candidate is tried and a miss is
    // simply skipped.
    await load('MaterialIcons', [
      '${Platform.environment['HOME']}/fvm/versions/3.44.4/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
      '/usr/lib/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
      '${Platform.environment['HOME']}/.pub-cache/hosted/pub.dev/provider-6.1.2/extension/devtools/build/assets/fonts/MaterialIcons-Regular.otf',
    ]);
  });

  Future<void> shoot(
    WidgetTester tester,
    String name,
    Widget screen,
    List<Override> overrides, {
    String? tap,
  }) async {
    await tester.binding.setSurfaceSize(const Size(400, 860));
    await tester.pumpWidget(
      ProviderScope(
        overrides: overrides,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ThemeData.dark(useMaterial3: true),
          home: screen,
        ),
      ),
    );
    await tester.pumpAndSettle();
    if (tap != null) {
      await tester.tap(find.text(tap));
      await tester.pumpAndSettle();
    }
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('previews/$name.png'),
    );
  }

  final attempts = [
    ExamAttemptHistoryEntity(
      attemptId: 'a1',
      examId: 'bio-1',
      status: 'graded',
      percentage: 85,
      startedAt: DateTime(2026, 11, 1),
    ),
    ExamAttemptHistoryEntity(
      attemptId: 'a2',
      examId: 'bio-2',
      status: 'graded',
      percentage: 40,
      startedAt: DateTime(2026, 11, 2),
    ),
    ExamAttemptHistoryEntity(
      attemptId: 'a3',
      examId: 'bio-3',
      status: 'in_progress',
      startedAt: DateTime(2026, 11, 3),
    ),
  ];

  testWidgets('exam hub', (tester) async {
    await shoot(tester, 'exam_hub', const MockExamCatalogScreen(), [
      authStateProvider.overrideWith(_GuestAuth.new),
      examSubjectsProvider.overrideWith(
        (ref) async => const [
          ExamSubjectEntity(subject: 'Biology', fullExams: 4, chapterExams: 8, completedExams: 7),
          ExamSubjectEntity(subject: 'Chemistry', fullExams: 3, chapterExams: 6, completedExams: 2),
          ExamSubjectEntity(subject: 'English', fullExams: 5, chapterExams: 0, completedExams: 0),
          ExamSubjectEntity(subject: 'Mathematics', fullExams: 4, chapterExams: 10, completedExams: 1),
          ExamSubjectEntity(subject: 'Physics', fullExams: 3, chapterExams: 7, completedExams: 0),
          ExamSubjectEntity(subject: 'Scholastic Aptitude', fullExams: 2, chapterExams: 0, completedExams: 2),
        ],
      ),
      continueExamProvider.overrideWith(
        (ref) async => (_exam('bio-3', 'Biology', chapter: 'Unit 3: Ecology'), attempts[2]),
      ),
    ]);
  });

  testWidgets('subject chapters', (tester) async {
    await shoot(tester, 'subject_chapters', const SubjectExamsScreen(subject: 'Biology'), [
      subjectExamsProvider('Biology').overrideWith(
        (ref) async => SubjectExams(
          chapters: [
            _exam('bio-1', 'Biology', chapter: 'Unit 1: Cell Biology'),
            _exam('bio-2', 'Biology', chapter: 'Unit 2: Microorganisms'),
            _exam('bio-3', 'Biology', chapter: 'Unit 3: Ecology'),
            _exam('bio-4', 'Biology', chapter: 'Unit 4: Genetics'),
            _exam('bio-5', 'Biology', chapter: 'Unit 5: Evolution'),
            _exam('bio-6', 'Biology', chapter: 'Unit 6: Human Body Systems'),
          ],
          fullMocks: [_exam('EUEE 2015 Biology', 'Biology', marks: 100)],
        ),
      ),
      myAllExamAttemptsProvider.overrideWith((ref) async => attempts),
    ]);
  });

  testWidgets('subject chapters by grade', (tester) async {
    MockExamEntity unit(int grade, int n, String name) => _exam(
          'g$grade-u$n',
          'Biology',
          chapter: 'Grade $grade Unit $n: $name',
        );
    await shoot(tester, 'subject_chapters_grades', const SubjectExamsScreen(subject: 'Biology'), [
      subjectExamsProvider('Biology').overrideWith(
        (ref) async => SubjectExams(
          chapters: [
            unit(9, 1, 'Introduction to Biology'),
            unit(9, 2, 'Cell Biology'),
            unit(10, 1, 'Plant Biology'),
            unit(10, 2, 'Biotechnology'),
            unit(11, 1, 'Biochemical Molecules'),
            unit(12, 1, 'Microorganisms'),
            unit(12, 2, 'Ecology'),
            unit(12, 3, 'Genetics'),
          ],
          fullMocks: const [],
        ),
      ),
      myAllExamAttemptsProvider.overrideWith((ref) async => attempts),
    ], tap: 'Grade 12');
  });

  MockExamEntity full(String id, String subject, int year, String title) => MockExamEntity(
        id: id,
        title: title,
        subject: subject,
        grade: 12,
        durationMinutes: 180,
        totalMarks: 100,
        passMarks: 50,
        isPublished: true,
        year: year,
      );

  final yearExams = [
    full('bio-18', 'Biology', 2018, '2018 Biology First Round ESSLCE Online Exam'),
    full('chem-18', 'Chemistry', 2018, 'Chemistry EUEE 2018 E.C.'),
    full('m18-1', 'Mathematics', 2018, 'Mathematics EUEE 2018 E.C. — Round 1'),
    full('m18-3', 'Mathematics', 2018, 'Mathematics EUEE 2018 E.C. — Round 3'),
    full('phy-18', 'Physics', 2018, 'Physics EUEE 2018 E.C.'),
    full('eng-16', 'English', 2016, 'ESSLCE English 2016 E.C. / 2024 G.C.'),
    full('his-16', 'History', 2016, 'History 2016 E.C. / 2024 G.C.'),
    full('m16', 'Mathematics', 2016, 'Mathematics EUEE 2016 E.C.'),
    full('m15-ns', 'Mathematics', 2015, 'Mathematics EUEE 2015 E.C. — Natural Science'),
    full('m15-ss', 'Mathematics', 2015, 'Mathematics EUEE 2015 E.C. — Social Science'),
    full('geo-15', 'Geography', 2015, 'Geography EUEE 2015 E.C.'),
    full('m14', 'Mathematics', 2014, 'Mathematics EUEE 2014 E.C.'),
  ];
  final yearAttempts = [
    ExamAttemptHistoryEntity(
      attemptId: 'y1',
      examId: 'm18-1',
      status: 'graded',
      percentage: 72,
      startedAt: DateTime(2026, 11, 1),
    ),
    ExamAttemptHistoryEntity(
      attemptId: 'y2',
      examId: 'bio-18',
      status: 'graded',
      percentage: 38,
      startedAt: DateTime(2026, 11, 2),
    ),
  ];

  testWidgets('exam hub years', (tester) async {
    await shoot(tester, 'exam_hub_years', const MockExamCatalogScreen(), [
      authStateProvider.overrideWith(_GuestAuth.new),
      examHubViewProvider.overrideWith((ref) => ExamHubView.years),
      examSubjectsProvider.overrideWith((ref) async => const []),
      continueExamProvider.overrideWith((ref) async => null),
      myAllExamAttemptsProvider.overrideWith((ref) async => yearAttempts),
      examYearsProvider.overrideWith((ref) async => groupExamsByYear(yearExams)),
    ]);
  });

  testWidgets('year exams', (tester) async {
    await shoot(tester, 'year_exams', const YearExamsScreen(year: 2018), [
      authStateProvider.overrideWith(_GuestAuth.new),
      myAllExamAttemptsProvider.overrideWith((ref) async => yearAttempts),
      yearExamsProvider(2018).overrideWith(
        (ref) async => groupExamsByYear(yearExams).first.exams,
      ),
    ]);
  });

  const introExam = MockExamEntity(
    id: 'bio-2018',
    title: 'Biology EUEE 2018 E.C.',
    subject: 'Biology',
    grade: 12,
    durationMinutes: 150,
    totalMarks: 100,
    passMarks: 50,
    isPublished: true,
    instructions:
        'The national entrance exam as it was given. Each question is worth one mark. Choose the best answer.',
    year: 2018,
    questionCount: 100,
    oldQuestionCount: 22,
  );

  Widget sheet({required bool customizing}) => Scaffold(
        backgroundColor: AppColors.bgPrimary,
        body: Align(
          alignment: Alignment.bottomCenter,
          child: Material(
            color: AppColors.bgSecondary,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
            child: ExamIntroSheet(
              exam: introExam,
              initialSettings: ExamSettings.fullDefaults,
              startCustomizing: customizing,
            ),
          ),
        ),
      );

  final sheetOverrides = <Override>[
    downloadedExamsProvider.overrideWith(_NoDownloads.new),
    examAttemptsByExamProvider('bio-2018').overrideWith(
      (ref) async => [
        ExamAttemptHistoryEntity(
          attemptId: 'b1',
          examId: 'bio-2018',
          status: 'graded',
          percentage: 78,
          startedAt: DateTime(2026, 11, 1),
        ),
      ],
    ),
  ];

  testWidgets('exam intro', (tester) async {
    await shoot(tester, 'exam_intro', sheet(customizing: false), sheetOverrides);
  });

  testWidgets('exam customize', (tester) async {
    await shoot(tester, 'exam_customize', sheet(customizing: true), sheetOverrides);
  });

  testWidgets('practice check', (tester) async {
    await shoot(
      tester,
      'practice_check',
      const Scaffold(
        backgroundColor: AppColors.bgPrimary,
        body: SingleChildScrollView(
          padding: EdgeInsets.all(18),
          child: ExamQuestionCard(
            question: ExamQuestionEntity(
              questionId: 'q1',
              text: 'Which organelle is the main site of ATP production in a cell?',
              type: ExamQuestionType.multipleChoice,
              marks: 1,
              topic: 'Cell biology',
              chapter: 'Grade 11 Unit 2: The cell',
              answers: [
                ExamAnswerEntity(id: 'a', text: 'Ribosome', orderIndex: 0),
                ExamAnswerEntity(id: 'b', text: 'Mitochondrion', orderIndex: 1),
                ExamAnswerEntity(id: 'c', text: 'Golgi body', orderIndex: 2),
                ExamAnswerEntity(id: 'd', text: 'Lysosome', orderIndex: 3),
              ],
            ),
            selectedAnswer: ['a'],
            onSingleAnswerSelected: _noAnswer,
            onMultiAnswerToggled: _noAnswer,
            onShortAnswerChanged: _noText,
            showUnit: true,
            check: ExamCheckResult(
              questionId: 'q1',
              correct: false,
              answer: ['a'],
              correctAnswerIds: ['b'],
              explanation:
                  'Mitochondria make most of the cell\'s ATP through cellular '
                  'respiration. Ribosomes build proteins.',
            ),
          ),
        ),
      ),
      const [],
    );
  });

  testWidgets('result study card', (tester) async {
    const chapterExam = MockExamEntity(
      id: 'bio-u3',
      title: 'Biology · Grade 12 · Unit 3',
      subject: 'Biology',
      grade: 12,
      durationMinutes: 30,
      totalMarks: 20,
      passMarks: 10,
      isPublished: true,
      chapter: 'Grade 12 Unit 3: Ecology',
    );
    await shoot(
      tester,
      'result_study_card',
      Scaffold(
        body: ListView(
          padding: const EdgeInsets.all(18),
          children: const [
            ExamBreakdownTabs(
              byTopic: [
                ExamSubjectScoreEntity(key: 'Ecology', earned: 3, possible: 8),
                ExamSubjectScoreEntity(key: 'Genetics', earned: 9, possible: 12),
              ],
              byGrade: [
                ExamSubjectScoreEntity(key: 'Grade 11', earned: 9, possible: 12),
                ExamSubjectScoreEntity(key: 'Grade 12', earned: 3, possible: 8),
                ExamSubjectScoreEntity(
                    key: 'Old curriculum', earned: 4, possible: 5),
              ],
            ),
            SizedBox(height: 16),
            ExamStudyCard(
              units: [
                WeakUnit(
                  ExamSubjectScoreEntity(
                      key: 'Grade 12 Unit 3: Ecology', earned: 3, possible: 8),
                  chapterExam,
                ),
                WeakUnit(
                  ExamSubjectScoreEntity(
                      key: 'Grade 11 Unit 2: Genetics', earned: 9, possible: 12),
                  null,
                ),
              ],
              missed: 13,
              pace: ExamPace(
                spent: Duration(minutes: 41, seconds: 20),
                perQuestion: Duration(seconds: 83),
                recommendedPerQuestion: Duration(seconds: 72),
              ),
              onPractice: _noExam,
              onRetryMissed: _noop,
            ),
          ],
        ),
      ),
      const [],
      tap: 'By grade',
    );
  });
}

void _noExam(MockExamEntity _) {}
void _noop() {}

void _noAnswer(String _, String __) {}
void _noText(String _, String __) {}
