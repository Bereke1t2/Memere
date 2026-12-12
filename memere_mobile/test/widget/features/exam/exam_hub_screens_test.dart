import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:memere_mobile/features/auth/presentation/providers/auth_state_provider.dart';
import 'package:memere_mobile/features/exam/domain/entities/exam_attempt_history_entity.dart';
import 'package:memere_mobile/features/exam/domain/entities/exam_subject_entity.dart';
import 'package:memere_mobile/features/exam/domain/entities/mock_exam_entity.dart';
import 'package:memere_mobile/features/exam/presentation/providers/exam_hub_providers.dart';
import 'package:memere_mobile/features/exam/presentation/providers/exam_providers.dart';
import 'package:memere_mobile/features/exam/presentation/screens/mock_exam_catalog_screen.dart';
import 'package:memere_mobile/features/exam/presentation/screens/subject_exams_screen.dart';
import 'package:memere_mobile/features/exam/presentation/screens/year_exams_screen.dart';
import 'package:memere_mobile/features/exam/presentation/widgets/exam_hub_widgets.dart';

class _GuestAuth extends AuthStateNotifier {
  @override
  Future<AuthState> build() async => const AuthState();
}

MockExamEntity _chapter(String id, String chapter) => MockExamEntity(
      id: id,
      title: 'Biology · Grade 12 · $chapter',
      subject: 'Biology',
      grade: 12,
      durationMinutes: 15,
      totalMarks: 10,
      passMarks: 5,
      isPublished: true,
      chapter: chapter,
    );

Widget _wrap(Widget child, List<Override> overrides) => ProviderScope(
      overrides: overrides,
      child: MaterialApp(home: child),
    );

void main() {
  MockExamEntity full(String id, String subject, int year) => MockExamEntity(
        id: id,
        title: '$subject EUEE $year E.C.',
        subject: subject,
        grade: 12,
        durationMinutes: 120,
        totalMarks: 100,
        passMarks: 50,
        isPublished: true,
        year: year,
      );

  testWidgets('Years view lists each year with its subject and exam counts',
      (tester) async {
    await tester.pumpWidget(_wrap(const MockExamCatalogScreen(), [
      authStateProvider.overrideWith(_GuestAuth.new),
      examSubjectsProvider.overrideWith((ref) async => const []),
      continueExamProvider.overrideWith((ref) async => null),
      examYearsProvider.overrideWith(
        (ref) async => groupExamsByYear([
          full('m18', 'Mathematics', 2018),
          full('b18', 'Biology', 2018),
          full('m15', 'Mathematics', 2015),
        ]),
      ),
    ]));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Years'));
    await tester.pumpAndSettle();

    expect(find.byType(YearTile), findsNWidgets(2));
    expect(find.text('2018 entrance exams'), findsOneWidget);
    expect(find.text('2 subjects · 2 exams'), findsOneWidget);
    expect(find.text('1 subject · 1 exam'), findsOneWidget);
  });

  testWidgets('year screen groups that year\'s exams by subject',
      (tester) async {
    await tester.pumpWidget(_wrap(const YearExamsScreen(year: 2018), [
      authStateProvider.overrideWith(_GuestAuth.new),
      myAllExamAttemptsProvider.overrideWith((ref) async => const []),
      yearExamsProvider(2018).overrideWith(
        (ref) async => [
          full('b18', 'Biology', 2018),
          full('m18', 'Mathematics', 2018),
        ],
      ),
    ]));
    await tester.pumpAndSettle();

    expect(find.text('2018 E.C. entrance exams'), findsOneWidget);
    expect(find.text('0 of 2 exams taken'), findsOneWidget);
    expect(find.text('Biology'), findsOneWidget);
    expect(find.text('Mathematics'), findsOneWidget);
    expect(find.byType(ExamListTile), findsNWidgets(2));
  });

  testWidgets('hub lists subjects with their chapter and mock counts',
      (tester) async {
    await tester.pumpWidget(_wrap(const MockExamCatalogScreen(), [
      authStateProvider.overrideWith(_GuestAuth.new),
      examSubjectsProvider.overrideWith((ref) async => const [
            ExamSubjectEntity(
              subject: 'Biology',
              fullExams: 2,
              chapterExams: 6,
              completedExams: 2,
            ),
            ExamSubjectEntity(
              subject: 'Physics',
              fullExams: 1,
              chapterExams: 0,
              completedExams: 0,
            ),
          ]),
      continueExamProvider.overrideWith((ref) async => null),
    ]));
    await tester.pumpAndSettle();

    expect(find.byType(SubjectTile), findsNWidgets(2));
    expect(find.text('6 chapters · 2 mocks'), findsOneWidget);
    expect(find.text('25%'), findsOneWidget);
    expect(find.text('1 mock'), findsOneWidget);
  });

  testWidgets('chapters fold by grade and open on tap', (tester) async {
    MockExamEntity graded(String id, int grade, int unit) => MockExamEntity(
          id: id,
          title: 'Biology · Grade $grade Unit $unit',
          subject: 'Biology',
          grade: 12,
          durationMinutes: 15,
          totalMarks: 10,
          passMarks: 5,
          isPublished: true,
          chapter: 'Grade $grade Unit $unit: Topic $grade.$unit',
        );
    final exams = SubjectExams(
      chapters: [
        graded('g11u1', 11, 1),
        graded('g11u2', 11, 2),
        graded('g12u1', 12, 1),
      ],
      fullMocks: const [],
    );
    await tester.pumpWidget(_wrap(const SubjectExamsScreen(subject: 'Biology'), [
      subjectExamsProvider('Biology').overrideWith((ref) async => exams),
      myAllExamAttemptsProvider.overrideWith((ref) async => const []),
    ]));
    await tester.pumpAndSettle();

    // Closed: only the grades show.
    expect(find.text('Grade 11'), findsOneWidget);
    expect(find.text('Grade 12'), findsOneWidget);
    expect(find.text('2 units'), findsOneWidget);
    expect(find.byType(ExamListTile), findsNothing);

    await tester.tap(find.text('Grade 11'));
    await tester.pumpAndSettle();
    expect(
      tester.widgetList<ExamListTile>(find.byType(ExamListTile)).map((t) => t.title),
      ['Topic 11.1', 'Topic 11.2'],
    );

    await tester.tap(find.text('Grade 11'));
    await tester.pumpAndSettle();
    expect(find.byType(ExamListTile), findsNothing);
  });

  testWidgets(
      'old-curriculum chapters get their own section and follow the switch',
      (tester) async {
    final exams = SubjectExams(
      chapters: [
        _chapter('new', 'Grade 12 Unit 1: Sets'),
        _chapter('old1', 'Old curriculum · Grade 11 Unit 2'),
        _chapter('old2', 'Old curriculum · Grade 12 Unit 1'),
      ],
      fullMocks: const [],
    );
    Future<void> pump(bool includeOld) async {
      SharedPreferences.setMockInitialValues({'exam_include_old': includeOld});
      await tester.pumpWidget(Container());
      await tester
          .pumpWidget(_wrap(const SubjectExamsScreen(subject: 'Biology'), [
        subjectExamsProvider('Biology').overrideWith((ref) async => exams),
        myAllExamAttemptsProvider.overrideWith((ref) async => const []),
      ]));
      await tester.pumpAndSettle();
    }

    await pump(true);
    expect(find.text('Chapters · 3'), findsOneWidget);
    expect(find.text('Old curriculum'), findsOneWidget);
    expect(find.byType(ExamListTile), findsNothing);
    await tester.tap(find.text('Old curriculum'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widgetList<ExamListTile>(find.byType(ExamListTile))
          .map((t) => t.title),
      ['Grade 11 Unit 2', 'Grade 12 Unit 1'],
    );

    // With the hub switch off they are gone, and one grade needs no folding.
    await pump(false);
    expect(find.text('Chapters · 1'), findsOneWidget);
    expect(find.text('Old curriculum'), findsNothing);
    expect(
      tester
          .widgetList<ExamListTile>(find.byType(ExamListTile))
          .map((t) => t.title),
      ['Sets'],
    );
  });

  testWidgets('subject screen lists chapters in order with results',
      (tester) async {
    final exams = SubjectExams(
      chapters: [
        _chapter('c1', 'Unit 1: Cells'),
        _chapter('c2', 'Unit 2: Genetics'),
        _chapter('c10', 'Unit 10: Ecology'),
      ],
      fullMocks: const [],
    );
    await tester.pumpWidget(_wrap(const SubjectExamsScreen(subject: 'Biology'), [
      subjectExamsProvider('Biology').overrideWith((ref) async => exams),
      myAllExamAttemptsProvider.overrideWith(
        (ref) async => [
          ExamAttemptHistoryEntity(
            attemptId: 'a1',
            examId: 'c1',
            status: 'graded',
            percentage: 85,
            startedAt: DateTime(2026, 1, 1),
          ),
          ExamAttemptHistoryEntity(
            attemptId: 'a2',
            examId: 'c2',
            status: 'in_progress',
            startedAt: DateTime(2026, 1, 2),
          ),
        ],
      ),
    ]));
    await tester.pumpAndSettle();

    expect(find.text('Chapters · 3'), findsOneWidget);
    expect(find.text('Full mocks · 0'), findsOneWidget);
    expect(
      find.text('1 of 3 exams taken · average best score 85%'),
      findsOneWidget,
    );

    final titles = tester
        .widgetList<ExamListTile>(find.byType(ExamListTile))
        .map((t) => t.title)
        .toList();
    expect(titles, ['Cells', 'Genetics', 'Ecology']);
    expect(find.text('Grade 12'), findsOneWidget); // grade section header
    expect(find.text('Chapter order'), findsOneWidget); // sort menu
    expect(find.text('85%'), findsOneWidget); // passed chapter shows its best
    expect(find.text('Resume'), findsOneWidget); // open attempt
    expect(find.text('U10'), findsOneWidget); // untouched chapter shows its unit

    await tester.tap(find.text('Full mocks · 0'));
    await tester.pumpAndSettle();
    expect(find.text('No full mock exams yet'), findsOneWidget);
  });
}
