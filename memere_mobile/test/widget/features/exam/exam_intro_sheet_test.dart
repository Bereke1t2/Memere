import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:memere_mobile/core/storage/hive/models/downloaded_item.dart';
import 'package:memere_mobile/features/exam/domain/entities/exam_answer_entity.dart';
import 'package:memere_mobile/features/exam/domain/entities/exam_attempt_history_entity.dart';
import 'package:memere_mobile/features/exam/domain/entities/exam_check_entity.dart';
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
  oldQuestionCount: 30,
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
  await tester.binding.setSurfaceSize(const Size(400, 1700));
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
    expect(find.text('Exam mode · Timer 2h · Topics hidden'), findsOneWidget);
    expect(find.text('Start'), findsOneWidget);
    expect(find.text('Customize'), findsOneWidget);

    // The options stay hidden until asked for.
    expect(find.text('Time in minutes'), findsNothing);
    expect(find.text('Practice'), findsNothing);
  });

  testWidgets('Start returns the settings unchanged', (tester) async {
    final results = await _open(tester, _full);
    await tester.tap(find.text('Start'));
    await tester.pumpAndSettle();
    expect(results.single?.settings, ExamSettings.fullDefaults);
  });

  testWidgets('the timer is typed in minutes', (tester) async {
    final results = await _open(tester, _full);
    await tester.tap(find.text('Customize'));
    await tester.pumpAndSettle();

    // The typed field only shows for Custom.
    expect(find.byType(TextField), findsNothing);
    await tester.tap(find.text('Custom'));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.add_rounded), findsNothing);
    await tester.enterText(find.byType(TextField), '95');
    await tester.pump();
    expect(find.text('Use recommended'), findsOneWidget);

    // A bad value shows an error and keeps the last good one.
    await tester.enterText(find.byType(TextField), '0');
    await tester.pump();
    expect(find.text('Enter at least 1 minute'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '95');
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.text('Exam mode · Timer 1h 35m (custom) · Topics hidden'),
        findsOneWidget);
    await tester.tap(find.text('Start'));
    await tester.pumpAndSettle();
    expect(examTimerMinutes(_full, results.single!.settings), 95);
  });

  testWidgets('timer presets show their minutes and set the timer',
      (tester) async {
    final results = await _open(tester, _full);
    await tester.tap(find.text('Customize'));
    await tester.pumpAndSettle();

    expect(find.text('Fast'), findsOneWidget);
    expect(find.text('1h 30m'), findsOneWidget);
    expect(find.text('Relaxed'), findsOneWidget);
    expect(find.text('3h'), findsOneWidget);
    await tester.tap(find.text('Fast'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.text('Exam mode · Timer 1h 30m (fast) · Topics hidden'),
        findsOneWidget);
    await tester.tap(find.text('Start'));
    await tester.pumpAndSettle();
    expect(results.single!.settings.timerPreset, TimerPreset.fast);
    expect(examTimerMinutes(_full, results.single!.settings), 90);
  });

  testWidgets('practice shows topic and unit, and can drop the timer',
      (tester) async {
    final results = await _open(tester, _full);
    await tester.tap(find.text('Customize'));
    await tester.pumpAndSettle();

    // Only practice can turn the timer off.
    expect(find.text('No timer'), findsNothing);
    await tester.tap(find.text('Practice'));
    await tester.pumpAndSettle();
    expect(find.text('No timer'), findsOneWidget);
    await tester.tap(find.text('No timer'));
    await tester.pumpAndSettle();
    expect(find.text('Time in minutes'), findsNothing);

    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(
      find.text('Practice · No timer · Topics shown · Units shown'),
      findsOneWidget,
    );
    // The main button says what it starts.
    await tester.tap(find.widgetWithText(ElevatedButton, 'Practice'));
    await tester.pumpAndSettle();

    final s = results.single!.settings;
    expect(s.mode, ExamMode.practice);
    expect(s.timed, isFalse);
    expect(s.showTopic, isTrue);
    expect(s.showUnit, isTrue);
  });

  testWidgets('old curriculum questions can be left out', (tester) async {
    final results = await _open(tester, _full);
    await tester.tap(find.text('Customize'));
    await tester.pumpAndSettle();

    expect(
      find.text('30 of 100 questions are only in the old curriculum'),
      findsOneWidget,
    );
    await tester.tap(find.text('Include old curriculum'));
    await tester.pumpAndSettle();
    // The time shrinks with the question count: 120 min for 100 questions
    // is 84 min for 70.
    expect(find.text('Recommended 1h 24m for 70 questions'), findsOneWidget);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();

    // 70 questions are left.
    expect(find.text('70'), findsOneWidget);
    expect(
      find.text(
          'Exam mode · Timer 1h 24m · Topics hidden · New curriculum only'),
      findsOneWidget,
    );
    await tester.tap(find.text('Start'));
    await tester.pumpAndSettle();
    expect(results.single!.settings.includeOld, isFalse);
    expect(examTimerMinutes(_full, results.single!.settings), 84);
  });

  testWidgets('the full time can be kept without the old questions',
      (tester) async {
    final results = await _open(
      tester,
      _full,
      settings: ExamSettings.fullDefaults.copyWith(includeOld: false),
    );
    await tester.tap(find.text('Customize'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fit time to question count'));
    await tester.pumpAndSettle();
    expect(find.text('Keep the full 2h'), findsOneWidget);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Start'));
    await tester.pumpAndSettle();
    expect(examTimerMinutes(_full, results.single!.settings), 120);
  });

  testWidgets('Reset puts back the defaults', (tester) async {
    final results = await _open(
      tester,
      _full,
      settings: const ExamSettings(
        mode: ExamMode.practice,
        timerScale: 2,
        showTopic: true,
        showUnit: true,
        includeOld: false,
      ),
    );
    await tester.tap(find.text('Customize'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reset'));
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Start'));
    await tester.pumpAndSettle();
    // Reset keeps the hub-wide old-curriculum choice it started with.
    expect(
      results.single?.settings,
      ExamSettings.fullDefaults.copyWith(includeOld: false),
    );
  });

  testWidgets('chapter exams have no unit or old-curriculum option',
      (tester) async {
    await _open(tester, _chapter);
    expect(find.text('BIOLOGY · CHAPTER EXAM'), findsOneWidget);
    expect(find.text('Unit 3: Ecology'), findsOneWidget);
    expect(find.text('Exam mode · Timer 30 min · Years shown'), findsOneWidget);

    await tester.tap(find.text('Customize'));
    await tester.pumpAndSettle();
    // A chapter exam is one unit: it offers the source year instead.
    expect(find.text('Show year'), findsOneWidget);
    expect(find.text('Show topic'), findsNothing);
    expect(find.text('Show unit'), findsNothing);
    expect(find.text('Include old curriculum'), findsNothing);
    expect(find.text('Chapter exams only have new curriculum questions.'),
        findsOneWidget);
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

    testWidgets('a chapter question shows the year it came from',
        (tester) async {
      Future<void> card({required bool year}) => tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: SingleChildScrollView(
                  child: ExamQuestionCard(
                    question: const ExamQuestionEntity(
                      questionId: 'q3',
                      text: 'Which organelle makes ATP?',
                      type: ExamQuestionType.multipleChoice,
                      marks: 1,
                      sourceYear: 2015,
                      answers: [
                        ExamAnswerEntity(
                            id: 'a', text: 'Mitochondria', orderIndex: 0),
                      ],
                    ),
                    selectedAnswer: null,
                    onSingleAnswerSelected: (_, __) {},
                    onMultiAnswerToggled: (_, __) {},
                    onShortAnswerChanged: (_, __) {},
                    showTopic: false,
                    showYear: year,
                  ),
                ),
              ),
            ),
          );
      await card(year: true);
      expect(find.text('2015 E.C.'), findsOneWidget);
      await card(year: false);
      expect(find.text('2015 E.C.'), findsNothing);
    });

    testWidgets('a checked practice answer shows the key and is locked',
        (tester) async {
      const two = ExamQuestionEntity(
        questionId: 'q2',
        text: 'Which organelle makes ATP?',
        type: ExamQuestionType.multipleChoice,
        marks: 1,
        answers: [
          ExamAnswerEntity(id: 'a', text: 'Mitochondria', orderIndex: 0),
          ExamAnswerEntity(id: 'b', text: 'Ribosome', orderIndex: 1),
        ],
      );
      var taps = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: ExamQuestionCard(
                question: two,
                selectedAnswer: const ['b'],
                onSingleAnswerSelected: (_, __) => taps++,
                onMultiAnswerToggled: (_, __) {},
                onShortAnswerChanged: (_, __) {},
                check: const ExamCheckResult(
                  questionId: 'q2',
                  correct: false,
                  answer: ['b'],
                  correctAnswerIds: ['a'],
                  explanation: 'The mitochondria make ATP.',
                ),
              ),
            ),
          ),
        ),
      );
      expect(find.text('Not quite'), findsOneWidget);
      expect(find.text('The mitochondria make ATP.'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('^Correct answer')), findsOneWidget);
      expect(
          find.bySemanticsLabel(RegExp('^Your answer, wrong')), findsOneWidget);

      await tester.tap(find.text('Mitochondria'));
      expect(taps, 0);
    });
  });
}
