import 'package:flutter/material.dart';

import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_text_styles.dart';
import '../../../../shared/widgets/math_text.dart';
import '../../domain/entities/exam_answer_entity.dart';

/// How an option looks once a practice answer is checked.
enum ExamOptionFeedback {
  /// The right answer.
  correct,

  /// Picked by the student, but wrong.
  wrong,

  /// Neither: faded out.
  other,
}

/// Modern, luxury answer tile for live exam attempts with A/B/C/D letter badges,
/// glowing selection state, and tactile feedback.
class ExamAnswerOptionTile extends StatelessWidget {
  const ExamAnswerOptionTile({
    super.key,
    required this.answer,
    required this.isSelected,
    required this.onTap,
    this.index = 0,
    this.isMultiSelect = false,
    this.feedback,
  });

  final ExamAnswerEntity answer;
  final bool isSelected;
  final VoidCallback onTap;
  final int index;
  final bool isMultiSelect;

  /// Set once the answer is checked in practice. The tile then shows right
  /// or wrong and can no longer be tapped.
  final ExamOptionFeedback? feedback;

  static const _green = Color(0xFF35A862);
  static const _red = Color(0xFFE5484D);

  String get _letter {
    final letters = ['A', 'B', 'C', 'D', 'E', 'F', 'G', 'H'];
    if (index >= 0 && index < letters.length) {
      return letters[index];
    }
    return '${index + 1}';
  }

  @override
  Widget build(BuildContext context) {
    final fb = feedback;
    if (fb != null) return _checked(fb);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeInOut,
        decoration: BoxDecoration(
          color: isSelected
              ? const Color(0xFF062A1F) // Deep luminous emerald tint
              : const Color(0xFF131318), // Clean obsidian surface
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color:
                isSelected ? AppColors.brandEmerald : const Color(0xFF22222B),
            width: isSelected ? 1.8 : 1.0,
          ),
          boxShadow: isSelected
              ? [
                  BoxShadow(
                    color: AppColors.brandEmerald.withAlpha(40),
                    blurRadius: 12,
                    offset: const Offset(0, 3),
                  ),
                ]
              : null,
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(14),
            splashColor: AppColors.brandEmerald.withAlpha(30),
            highlightColor: AppColors.brandEmerald.withAlpha(15),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  // Letter Badge (A, B, C, D)
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    width: 32,
                    height: 32,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: isSelected
                          ? AppColors.brandEmerald
                          : const Color(0xFF1E1E26),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: isSelected
                            ? AppColors.brandEmerald
                            : const Color(0xFF32323E),
                        width: 1,
                      ),
                    ),
                    child: isSelected && isMultiSelect
                        ? const Icon(
                            Icons.check_rounded,
                            size: 18,
                            color: Colors.black,
                          )
                        : Text(
                            _letter,
                            style: AppTextStyles.labelMedium.copyWith(
                              color: isSelected
                                  ? Colors.black
                                  : AppColors.textSecondary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                  ),
                  const SizedBox(width: 14),
                  // Answer Text
                  Expanded(
                    child: MathText(
                      answer.text,
                      style: AppTextStyles.bodyMedium.copyWith(
                        color:
                            isSelected ? Colors.white : const Color(0xFFE2E4DF),
                        fontWeight:
                            isSelected ? FontWeight.w600 : FontWeight.w400,
                        height: 1.4,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  // Selection Indicator Icon
                  if (isSelected)
                    const Icon(
                      Icons.check_circle_rounded,
                      size: 20,
                      color: AppColors.brandEmerald,
                    )
                  else
                    Container(
                      width: 18,
                      height: 18,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: const Color(0xFF383845),
                          width: 1.5,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// The tile after a practice check: green for the right answer, red for a
  /// wrong pick, faded for the rest.
  Widget _checked(ExamOptionFeedback fb) {
    final accent = switch (fb) {
      ExamOptionFeedback.correct => _green,
      ExamOptionFeedback.wrong => _red,
      ExamOptionFeedback.other => const Color(0xFF32323E),
    };
    final faded = fb == ExamOptionFeedback.other;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Semantics(
        label: switch (fb) {
          ExamOptionFeedback.correct => 'Correct answer',
          ExamOptionFeedback.wrong => 'Your answer, wrong',
          ExamOptionFeedback.other => null,
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          decoration: BoxDecoration(
            color: faded ? const Color(0xFF101014) : accent.withAlpha(28),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: accent, width: faded ? 1 : 1.8),
          ),
          child: Row(
            children: [
              Container(
                width: 32,
                height: 32,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: faded ? const Color(0xFF1E1E26) : accent,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  _letter,
                  style: AppTextStyles.labelMedium.copyWith(
                    color: faded ? AppColors.textMuted : Colors.white,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: MathText(
                  answer.text,
                  style: AppTextStyles.bodyMedium.copyWith(
                    color: faded ? const Color(0xFF8A8F88) : Colors.white,
                    fontWeight: faded ? FontWeight.w400 : FontWeight.w600,
                    height: 1.4,
                  ),
                ),
              ),
              if (!faded) ...[
                const SizedBox(width: 8),
                Icon(
                  fb == ExamOptionFeedback.correct
                      ? Icons.check_circle_rounded
                      : Icons.cancel_rounded,
                  size: 20,
                  color: accent,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
