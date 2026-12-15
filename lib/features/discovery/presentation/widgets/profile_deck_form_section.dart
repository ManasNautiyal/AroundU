import 'package:material_ui/material_ui.dart';
import 'package:forui/forui.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/aroundu_ui.dart';
import '../../data/models/nearby_user.dart';
import '../../data/repositories/user_repository.dart';

/// Shared “Make it yours” form section for the profiledeck extras:
/// About me, an icebreaker prompt + answer, Favorite song/movie/food,
/// a “Currently…” line, occupation and a single “looking for” choice.
///
/// All fields are optional. Used by both profile creation (onboarding
/// Step 2) and Edit Profile so the two flows never drift apart. The
/// [TextEditingController]s are owned by the host screen, matching the
/// existing managed-field pattern in those screens.
class ProfileDeckFormSection extends StatelessWidget {
  final TextEditingController aboutMeController;
  final TextEditingController promptAnswerController;
  final TextEditingController favoriteSongController;
  final TextEditingController favoriteMovieController;
  final TextEditingController favoriteFoodController;
  final TextEditingController currentlyController;
  final TextEditingController occupationController;
  final String promptQuestion;
  final String lookingFor;
  final ValueChanged<String?> onPromptQuestionChanged;
  final ValueChanged<String?> onLookingForChanged;

  /// Notified on every keystroke in any text field (value read from the
  /// host-owned controllers). Hosts with separate state (onboarding)
  /// use this to mirror controller text into that state; hosts that
  /// read the controllers at save time (edit profile) can omit it.
  final VoidCallback? onAnyFieldChanged;

  const ProfileDeckFormSection({
    super.key,
    required this.aboutMeController,
    required this.promptAnswerController,
    required this.favoriteSongController,
    required this.favoriteMovieController,
    required this.favoriteFoodController,
    required this.currentlyController,
    required this.occupationController,
    required this.promptQuestion,
    required this.lookingFor,
    required this.onPromptQuestionChanged,
    required this.onLookingForChanged,
    this.onAnyFieldChanged,
  });

  Widget _field({
    required TextEditingController controller,
    required String label,
    required String hint,
    required IconData icon,
    int? maxLength,
    int minLines = 1,
    int maxLines = 1,
  }) {
    final field = minLines > 1
        ? FTextFormField.multiline(
            control: .managed(
              controller: controller,
              onChange: onAnyFieldChanged == null
                  ? null
                  : (_) => onAnyFieldChanged!(),
            ),
            label: Text(label),
            hint: hint,
            textCapitalization: TextCapitalization.sentences,
            minLines: minLines,
            maxLines: maxLines,
            maxLength: maxLength,
          )
        : FTextFormField(
            control: .managed(
              controller: controller,
              onChange: onAnyFieldChanged == null
                  ? null
                  : (_) => onAnyFieldChanged!(),
            ),
            label: Text(label),
            hint: hint,
            textCapitalization: TextCapitalization.sentences,
            maxLength: maxLength,
            prefixBuilder: (ctx, style, variants) =>
                FTextField.prefixIconBuilder(
                  ctx,
                  style,
                  variants,
                  Icon(icon, size: 16),
                ),
          );
    return field;
  }

  Widget _selectableChip({
    required String label,
    required bool selected,
    required VoidCallback? onTap,
  }) {
    return AroundUPressScale(
      enableHaptics: true,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? AppTheme.white : AppTheme.darkGray,
          borderRadius: BorderRadius.circular(AppTheme.radiusFull),
          border: Border.all(
            color: selected ? AppTheme.white : AppTheme.borderGray,
            width: 0.9,
          ),
        ),
        child: Text(
          label,
          style: AppTheme.inter(
            color: selected ? AppTheme.black : AppTheme.textSecondary,
            fontSize: 12.5,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
          ),
        ),
      ),
    );
  }

  Widget _sectionTitle(String title, String subtitle) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: AppTheme.inter(
            fontWeight: FontWeight.w600,
            color: AppTheme.textPrimary,
            fontSize: 15,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          subtitle,
          style: AppTheme.inter(color: AppTheme.textSecondary, fontSize: 13),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sectionTitle(
          'Make it yours',
          'Little details that make your profile feel like you. '
              'Everything here is optional skip whatever you like.',
        ),
        const SizedBox(height: 16),

        _field(
          controller: aboutMeController,
          label: 'About me',
          hint: 'A few sentences about who you are…',
          icon: FLucideIcons.quote,
          maxLength: UserRepository.maxAboutMeLength,
          minLines: 3,
          maxLines: 4,
        ),
        const SizedBox(height: 16),

        _sectionTitle(
          'Icebreaker prompt',
          'Pick a prompt and answer it it shows on your profile '
              'as a conversation starter.',
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: ProfileDeckOptions.promptQuestions
              .map(
                (q) => _selectableChip(
                  label: q,
                  selected: promptQuestion == q,
                  onTap: () =>
                      onPromptQuestionChanged(promptQuestion == q ? null : q),
                ),
              )
              .toList(),
        ),
        const SizedBox(height: 12),
        _field(
          controller: promptAnswerController,
          label: 'Your answer',
          hint: promptQuestion.isEmpty
              ? 'Pick a prompt above, then answer it here…'
              : 'Answer: $promptQuestion',
          icon: FLucideIcons.lightbulb,
          maxLength: UserRepository.maxPromptAnswerLength,
          minLines: 2,
          maxLines: 3,
        ),
        const SizedBox(height: 16),

        _sectionTitle(
          'A few Favorites',
          'The song on repeat, the show you rewatch, the food you never '
              'say no to.',
        ),
        const SizedBox(height: 12),
        _field(
          controller: favoriteSongController,
          label: 'Favorite song',
          hint: 'e.g. Lo fi beats while studying',
          icon: FLucideIcons.music,
          maxLength: UserRepository.maxFavoriteLength,
        ),
        const SizedBox(height: 12),
        _field(
          controller: favoriteMovieController,
          label: 'Favorite movie or show',
          hint: 'e.g. A comfort series I rewatch',
          icon: FLucideIcons.clapperboard,
          maxLength: UserRepository.maxFavoriteLength,
        ),
        const SizedBox(height: 12),
        _field(
          controller: favoriteFoodController,
          label: 'Go-to food',
          hint: 'e.g. Ramen, always ramen',
          icon: FLucideIcons.pizza,
          maxLength: UserRepository.maxFavoriteLength,
        ),
        const SizedBox(height: 16),

        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: _field(
                controller: currentlyController,
                label: 'Currently…',
                hint: 'e.g. training for a 10k',
                icon: FLucideIcons.zap,
                maxLength: UserRepository.maxCurrentlyLength,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _field(
                controller: occupationController,
                label: 'Work / study',
                hint: 'e.g. Student, Designer',
                icon: FLucideIcons.briefcase,
                maxLength: UserRepository.maxOccupationLength,
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),

        _sectionTitle(
          'I’m here for…',
          'Pick one it helps the right people find you.',
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: ProfileDeckOptions.lookingForOptions
              .map(
                (option) => _selectableChip(
                  label: option,
                  selected: lookingFor == option,
                  onTap: () =>
                      onLookingForChanged(lookingFor == option ? null : option),
                ),
              )
              .toList(),
        ),
      ],
    );
  }
}
