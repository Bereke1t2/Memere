import 'package:flutter/material.dart';

import '../../../../core/constants/app_text_styles.dart';
import '../../../../shared/widgets/assessment/question_figure.dart';
import '../../../../shared/widgets/math_text.dart';
import '../../domain/entities/exam_check_entity.dart';
import '../../domain/entities/exam_question_entity.dart';
import 'exam_answer_option_tile.dart';

class ExamQuestionCard extends StatelessWidget {
  const ExamQuestionCard({
    super.key,
    required this.question,
    required this.selectedAnswer,
    required this.onSingleAnswerSelected,
    required this.onMultiAnswerToggled,
    required this.onShortAnswerChanged,
    this.showTopic = true,
    this.showUnit = false,
    this.showYear = true,
    this.check,
  });

  final ExamQuestionEntity question;
  final Object? selectedAnswer;
  final void Function(String questionId, String answerId)
      onSingleAnswerSelected;
  final void Function(String questionId, String answerId) onMultiAnswerToggled;
  final void Function(String questionId, String value) onShortAnswerChanged;

  /// Show the topic tag (the student can hide it to make it feel like the
  /// real exam). When hidden, the question type shows instead.
  final bool showTopic;

  /// Show the unit line, like "Grade 12 Unit 3: Ecology", when it is known.
  final bool showUnit;

  /// Show the year a chapter exam's question came from, when it is known.
  final bool showYear;

  /// The practice check for this question, once checked. The answer is then
  /// locked and the right one shows, with the explanation.
  final ExamCheckResult? check;

  /// The tag beside the marks: the source year on a chapter exam, else the
  /// topic. Null shows the question type.
  String? get _tag {
    final year = question.sourceYear;
    if (showYear && year != null) return '$year E.C.';
    final topic = question.topic?.trim();
    if (showTopic && topic != null && topic.isNotEmpty) return topic;
    return null;
  }

  String? get _unit {
    final c = question.chapter?.trim();
    return showUnit && c != null && c.isNotEmpty ? c : null;
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Question Container Box
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: const Color(0xFF101311),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: const Color(0xFF232825)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withAlpha(60),
                blurRadius: 10,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Meta Tag Pills (Subject / Topic / Marks)
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  // Marks Pill
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                    decoration: BoxDecoration(
                      color: const Color(0x2235A862),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: const Color(0xFF35A862).withAlpha(100),
                        width: 1,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.verified_rounded,
                          size: 13,
                          color: Color(0xFF35A862),
                        ),
                        const SizedBox(width: 4),
                        Text(
                          '${question.marks} Mark${question.marks == 1 ? '' : 's'}',
                          style: AppTextStyles.labelSmall.copyWith(
                            color: const Color(0xFF35A862),
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  // Topic / Type Pill
                  if (_tag != null)
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 9, vertical: 4),
                        decoration: BoxDecoration(
                          color: const Color(0xFF191D1A),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: const Color(0xFF2A302C),
                            width: 1,
                          ),
                        ),
                        child: Text(
                          _tag!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.labelSmall.copyWith(
                            color: const Color(0xFFA6ABA4),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    )
                  else
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 9, vertical: 4),
                      decoration: BoxDecoration(
                        color: const Color(0xFF191D1A),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: const Color(0xFF2A302C),
                          width: 1,
                        ),
                      ),
                      child: Text(
                        _questionTypeLabel(question.type),
                        style: AppTextStyles.labelSmall.copyWith(
                          color: const Color(0xFFA6ABA4),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                ],
              ),
              if (_unit != null) ...[
                const SizedBox(height: 10),
                Row(
                  children: [
                    const Icon(
                      Icons.menu_book_rounded,
                      size: 14,
                      color: Color(0xFF7D847E),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        _unit!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.labelSmall.copyWith(
                          color: const Color(0xFF7D847E),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 16),
              // Question Prompt Text
              MathText(
                question.text,
                style: AppTextStyles.titleMedium.copyWith(
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                  height: 1.5,
                  color: Colors.white,
                  letterSpacing: -0.2,
                ),
              ),
              if (question.imageUrl != null &&
                  question.imageUrl!.isNotEmpty) ...[
                const SizedBox(height: 14),
                QuestionFigure(imageUrl: question.imageUrl!),
              ],
            ],
          ),
        ),
        const SizedBox(height: 20),

        // Section Title for Options
        Text(
          question.type == ExamQuestionType.multipleSelect
              ? 'Select all that apply:'
              : question.type == ExamQuestionType.shortAnswer
                  ? 'Your Answer:'
                  : 'Choose one answer:',
          style: AppTextStyles.labelMedium.copyWith(
            color: const Color(0xFF7E847C),
            fontWeight: FontWeight.w600,
            letterSpacing: 0.3,
          ),
        ),
        const SizedBox(height: 10),

        // Options List / Short Answer
        if (question.type == ExamQuestionType.shortAnswer)
          _ShortAnswerField(
            key: ValueKey('short-${question.questionId}-${check != null}'),
            initialValue:
                selectedAnswer is String ? selectedAnswer as String : '',
            readOnly: check != null,
            onChanged: (value) =>
                onShortAnswerChanged(question.questionId, value),
          )
        else
          ...question.answers.asMap().entries.map((entry) {
            final idx = entry.key;
            final answer = entry.value;
            final multi = question.type == ExamQuestionType.multipleSelect;
            // Answers are stored as a list of selected ids (single-choice is a
            // one-element list); tolerate a legacy bare string too.
            final selected = selectedAnswer is List
                ? (selectedAnswer as List).contains(answer.id)
                : selectedAnswer == answer.id;
            final c = check;
            return ExamAnswerOptionTile(
              index: idx,
              answer: answer,
              isSelected: selected,
              isMultiSelect: multi,
              feedback: c == null
                  ? null
                  : c.correctAnswerIds.contains(answer.id)
                      ? ExamOptionFeedback.correct
                      : selected
                          ? ExamOptionFeedback.wrong
                          : ExamOptionFeedback.other,
              onTap: () {
                if (multi) {
                  onMultiAnswerToggled(question.questionId, answer.id);
                } else {
                  onSingleAnswerSelected(question.questionId, answer.id);
                }
              },
            );
          }),
        if (check != null) ...[
          const SizedBox(height: 4),
          PracticeFeedbackPanel(check: check!),
        ],
      ],
    );
  }
}

/// Right or wrong, the accepted answer for a short-answer question, and the
/// explanation. Shown under a checked practice question.
class PracticeFeedbackPanel extends StatelessWidget {
  const PracticeFeedbackPanel({super.key, required this.check});

  final ExamCheckResult check;

  @override
  Widget build(BuildContext context) {
    final color =
        check.correct ? const Color(0xFF35A862) : const Color(0xFFE5484D);
    final explanation = check.explanation;
    return Semantics(
      liveRegion: true,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: color.withAlpha(20),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: color.withAlpha(120)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  check.correct
                      ? Icons.check_circle_rounded
                      : Icons.cancel_rounded,
                  size: 20,
                  color: color,
                ),
                const SizedBox(width: 8),
                Text(
                  check.correct ? 'Correct' : 'Not quite',
                  style: AppTextStyles.titleMedium.copyWith(
                    fontSize: 15,
                    color: color,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
            if (check.correctTexts.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                'Answer: ${check.correctTexts.join(' / ')}',
                style: AppTextStyles.bodyMedium.copyWith(
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            const SizedBox(height: 8),
            if (explanation != null)
              MathText(
                explanation,
                style: AppTextStyles.bodyMedium.copyWith(
                  color: const Color(0xFFD5D9D2),
                  height: 1.5,
                ),
              )
            else
              Text(
                'No explanation for this question yet.',
                style: AppTextStyles.bodySmall.copyWith(
                  color: const Color(0xFF8A8F88),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _ShortAnswerField extends StatefulWidget {
  const _ShortAnswerField({
    super.key,
    required this.initialValue,
    required this.onChanged,
    this.readOnly = false,
  });

  final String initialValue;
  final bool readOnly;
  final ValueChanged<String> onChanged;

  @override
  State<_ShortAnswerField> createState() => _ShortAnswerFieldState();
}

class _ShortAnswerFieldState extends State<_ShortAnswerField> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialValue);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF131318),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFF242430)),
      ),
      child: TextField(
        controller: _controller,
        readOnly: widget.readOnly,
        minLines: 3,
        maxLines: 5,
        onChanged: widget.onChanged,
        style: AppTextStyles.bodyMedium.copyWith(color: Colors.white),
        decoration: InputDecoration(
          hintText: 'Type your explanation or answer here...',
          hintStyle: AppTextStyles.bodyMedium.copyWith(
            color: const Color(0xFF515A53),
          ),
          border: InputBorder.none,
          contentPadding: const EdgeInsets.all(16),
        ),
      ),
    );
  }
}

String _questionTypeLabel(ExamQuestionType type) {
  switch (type) {
    case ExamQuestionType.multipleChoice:
      return 'Single Choice';
    case ExamQuestionType.multipleSelect:
      return 'Multi Select';
    case ExamQuestionType.trueFalse:
      return 'True/False';
    case ExamQuestionType.shortAnswer:
      return 'Short Answer';
  }
}
