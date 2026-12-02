@Tags(['golden'])
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:memere_mobile/features/auth/presentation/providers/auth_state_provider.dart';
import 'package:memere_mobile/features/exam/domain/entities/exam_attempt_history_entity.dart';
import 'package:memere_mobile/features/exam/domain/entities/exam_subject_entity.dart';
import 'package:memere_mobile/features/exam/domain/entities/mock_exam_entity.dart';
import 'package:memere_mobile/features/exam/presentation/providers/exam_hub_providers.dart';
import 'package:memere_mobile/features/exam/presentation/providers/exam_providers.dart';
import 'package:memere_mobile/features/exam/presentation/screens/mock_exam_catalog_screen.dart';
import 'package:memere_mobile/features/exam/presentation/screens/subject_exams_screen.dart';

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
    List<Override> overrides,
  ) async {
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
}
