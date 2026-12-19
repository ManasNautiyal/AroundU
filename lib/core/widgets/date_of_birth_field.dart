import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';
import '../utils/date_time_utils.dart';
import 'aroundu_ui.dart';

/// Tappable date-of-birth field used in profile setup and edit profile.
///
/// When [locked] is true the value cannot be changed (date of birth is
/// immutable once entered).
class DateOfBirthField extends StatelessWidget {
  final DateTime? value;
  final VoidCallback? onTap;
  final bool locked;
  final String? errorText;
  final String? helperText;
  final String label;
  final String hint;

  const DateOfBirthField({
    super.key,
    required this.value,
    this.onTap,
    this.locked = false,
    this.errorText,
    this.helperText,
    this.label = 'Date of Birth',
    this.hint = 'Select your date of birth',
  });

  @override
  Widget build(BuildContext context) {
    final borderColor = errorText != null
        ? AppTheme.errorRed
        : AppTheme.borderColor(context);
    final valueText = value != null ? formatDateOnly(value!) : hint;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: AppTheme.sora(
            color: AppTheme.textSecondaryColor(context),
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 8),
        AroundUPressScale(
          onTap: locked ? null : onTap,
          enableHaptics: !locked,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
            decoration: BoxDecoration(
              color: Colors.transparent,
              borderRadius: BorderRadius.circular(AppTheme.radiusMd),
              border: Border.all(color: borderColor, width: 1.0),
            ),
            child: Row(
              children: [
                Icon(
                  FLucideIcons.cake,
                  size: 17,
                  color: AppTheme.textSecondaryColor(context),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    valueText,
                    overflow: TextOverflow.ellipsis,
                    style: AppTheme.sora(
                      color: value != null
                          ? AppTheme.textPrimaryColor(context)
                          : AppTheme.textSecondaryColor(context),
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                if (locked)
                  Icon(
                    FLucideIcons.lock,
                    size: 16,
                    color: AppTheme.textSecondaryColor(context),
                  )
                else if (value != null)
                  const Icon(
                    FLucideIcons.check,
                    size: 16,
                    color: AppTheme.activeGreen,
                  ),
              ],
            ),
          ),
        ),
        if (errorText != null) ...[
          const SizedBox(height: 6),
          Text(
            errorText!,
            style: AppTheme.sora(
              color: AppTheme.errorRed,
              fontSize: 12.5,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
        if (helperText != null) ...[
          const SizedBox(height: 6),
          Text(
            helperText!,
            style: AppTheme.sora(
              color: AppTheme.textSecondaryColor(context),
              fontSize: 12.5,
            ),
          ),
        ],
      ],
    );
  }
}

/// Opens the calendar picker for a date of birth (up to today).
Future<DateTime?> showDateOfBirthPicker(
  BuildContext context, {
  DateTime? initialDate,
}) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final firstDate = DateTime(now.year - 100, now.month, now.day);
  final initial = initialDate ?? DateTime(now.year - 20, now.month, now.day);
  final safeInitial = initial.isAfter(today)
      ? today
      : (initial.isBefore(firstDate) ? firstDate : initial);
  return showDatePicker(
    context: context,
    initialDate: safeInitial,
    firstDate: firstDate,
    lastDate: today,
    initialEntryMode: DatePickerEntryMode.calendar,
  );
}
