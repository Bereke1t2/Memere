import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:memere_mobile/core/storage/hive/models/downloaded_item.dart';
import 'package:memere_mobile/features/exam/domain/entities/exam_answer_entity.dart';
import 'package:memere_mobile/features/exam/domain/entities/exam_attempt_history_entity.dart';
import 'package:memere_mobile/features/exam/domain/entities/exam_question_entity.dart';
import 'package:memere_mobile/features/exam/domain/entities/mock_exam_entity.dart';
import 'package:memere_mobile/features/exam/presentation/providers/exam_download_provider.dart';
import 'package:memere_mobile/features/exam/presentation/providers/exam_providers.dart';
import 'package:memere_mobile/features/exam/presentation/providers/exam_settings.dart';
import 'package:memere_mobile/features/exam/presentation/widgets/exam_intro_sheet.dart';
import 'package:memere_mobile/features/exam/presentation/widgets/exam_question_card.dart';

class _NoDownloads extends DownloadedExamsNotifier {
  @override
  Future<List<DownloadedItem>> build() async => const [];
}

const _full = MockExamEntity(
  id: 'bio-2018',
  title: 'Biology EUEE 2018 E.C.',
  subject: 'Biology',
  grade: 12,
  durationMinutes: 120,
  totalMarks: 100,
  passMarks: 50,
  isPublished: true,
  instructions: 'Answer every question. Each one is worth one mark.',
  year: 2018,
  questionCount: 100,
);

const _chapter = MockExamEntity(
  id: 'bio-u3',
  title: 'Biology · Grade 12 · Unit 3',
  subject: 'Biology',
  grade: 12,
  durationMinutes: 30,
  totalMarks: 20,
  passMarks: 10,
  isPublished: true,
  chapter: 'Unit 3: Ecology',
  questionCount: 20,
);

/// Opens the sheet from a button, like the app does, and records what it
/// returns.
Future<List<ExamStartChoice?>> _open(
  WidgetTester tester,
  MockExamEntity exam, {
  ExamSettings? settings,
}) async {
  final results = <ExamStartChoice?>[];
  await tester.binding.setSurfaceSize(const Size(400, 1000));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        downloadedExamsProvider.overrideWith(_NoDownloads.new),
        examAttemptsByExamProvider(exam.id).overrideWith(
          (ref) async => [
            ExamAttemptHistoryEntity(
              attemptId: 'a1',
              examId: exam.id,
              status: 'graded',
              percentage: 72,
              startedAt: DateTime(2026, 11, 1),
            ),
            ExamAttemptHistoryEntity(
              attemptId: 'a2',
              examId: exam.id,
              status: 'graded',
              percentage: 85.4,
              startedAt: DateTime(2026, 11, 2),
            ),
          ],
        ),
      ],
      child: MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async => results.add(
                await showModalBottomSheet<ExamStartChoice>(
                  context: context,
                  isScrollControlled: true,
                  builder: (_) => ExamIntroSheet(
                    exam: exam,
                    initialSettings: settings ??
                        ExamSettings.defaultsFor(chapter: exam.isChapterExam),
                  ),
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return results;
}

void main() {
  testWidgets('shows only the short intro, with Start and Customize',
      (tester) async {
    await _open(tester, _full);

    expect(find.text('BIOLOGY · 2018 E.C.'), findsOneWidget);
    expect(find.text('Biology EUEE 2018 E.C.'), findsOneWidget);
    expect(find.text(_full.instructions!), findsOneWidget);
    expect(find.text('100'), findsOneWidget);
    expect(find.text('2h'), findsOneWidget);
    expect(find.text('50/100'), findsOneWidget);
    expect(find.text('Your best 85%'), findsOneWidget);
    expect(find.text('Timer 2h · Topics hidden'), findsOneWidget);
    expect(find.text('Start'), findsOneWidget);
    expect(find.text('Customize'), findsOneWidget);

    // The options stay hidden until asked for.
    expect(find.text('Your timer'), findsNothing);
    expect(find.text('Shuffle questions'), findsNothing);
  });

  testWidgets('Start returns the settings unchanged', (tester) async {
    final results = await _open(tester, _full);
    await tester.tap(find.text('Start'));
    await tester.pumpAndSettle();
    expect(results.single?.settings, ExamSettings.fullDefaults);
  });

  testWidgets('Customize changes the timer and what each question shows',
      (tester) async {
    final results = await _open(tester, _full);
    await tester.tap(find.text('Customize'));
    await tester.pumpAndSettle();

    expect(find.text('Your timer'), findsOneWidget);
    expect(find.text('Show unit'), findsOneWidget);

    await tester.tap(find.text('Relaxed'));
    await tester.tap(find.text('Show topic'));
    await tester.tap(find.text('Show unit'));
    await tester.tap(find.text('Shuffle questions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();

    expect(
      find.text('Timer 3h · Topics shown · Units shown · Shuffled'),
      findsOneWidget,
    );
    await tester.tap(find.text('Start'));
    await tester.pumpAndSettle();

    final s = results.single!.settings;
    expect(examTimerMinutes(_full, s), 180);
    expect(s.showTopic, isTrue);
    expect(s.showUnit, isTrue);
    expect(s.shuffle, isTrue);
  });

  testWidgets('Reset puts back the defaults', (tester) async {
    final results = await _open(
      tester,
      _full,
      settings: const ExamSettings(
        timerScale: 2,
        showTopic: true,
        showUnit: true,
        shuffle: true,
      ),
    );
    await tester.tap(find.text('Customize'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reset'));
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Start'));
    await tester.pumpAndSettle();
    expect(results.single?.settings, ExamSettings.fullDefaults);
  });

  testWidgets('chapter exams have no unit option', (tester) async {
    await _open(tester, _chapter);
    expect(find.text('BIOLOGY · CHAPTER EXAM'), findsOneWidget);
    expect(find.text('Unit 3: Ecology'), findsOneWidget);
    expect(find.text('Timer 30 min · Topics shown'), findsOneWidget);

    await tester.tap(find.text('Customize'));
    await tester.pumpAndSettle();
    expect(find.text('Show topic'), findsOneWidget);
    expect(find.text('Show unit'), findsNothing);
  });

  group('question card', () {
    const question = ExamQuestionEntity(
      questionId: 'q1',
      text: 'Which organelle makes ATP?',
      type: ExamQuestionType.multipleChoice,
      marks: 1,
      topic: 'Cell biology',
      chapter: 'Grade 11 Unit 2: The cell',
      answers: [
        ExamAnswerEntity(id: 'a', text: 'Mitochondria', orderIndex: 0),
      ],
    );

    Future<void> pump(WidgetTester tester,
        {required bool topic, required bool unit}) {
      return tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: ExamQuestionCard(
                question: question,
                selectedAnswer: null,
                onSingleAnswerSelected: (_, __) {},
                onMultiAnswerToggled: (_, __) {},
                onShortAnswerChanged: (_, __) {},
                showTopic: topic,
                showUnit: unit,
              ),
            ),
          ),
        ),
      );
    }

    testWidgets('hides topic and unit when asked', (tester) async {
      await pump(tester, topic: false, unit: false);
      expect(find.text('Cell biology'), findsNothing);
      expect(find.text('Grade 11 Unit 2: The cell'), findsNothing);
    });

    testWidgets('shows topic and unit when asked', (tester) async {
      await pump(tester, topic: true, unit: true);
      expect(find.text('Cell biology'), findsOneWidget);
      expect(find.text('Grade 11 Unit 2: The cell'), findsOneWidget);
    });
  });
}
