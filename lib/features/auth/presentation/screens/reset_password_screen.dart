import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_theme.dart';
import '../../data/repositories/auth_repository.dart';

/// Screen allowing the user to set a new password, either following a
/// password recovery email/link or directly from Settings.
class ResetPasswordScreen extends ConsumerStatefulWidget {
  final bool isFromRecovery;

  const ResetPasswordScreen({
    super.key,
    this.isFromRecovery = false,
  });

  @override
  ConsumerState<ResetPasswordScreen> createState() =>
      _ResetPasswordScreenState();
}

class _ResetPasswordScreenState extends ConsumerState<ResetPasswordScreen> {
  final _formKey = GlobalKey<FormState>();
  final _currentPasswordController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();

  bool _isLoading = false;
  String? _errorMessage;

  @override
  void dispose() {
    _currentPasswordController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  Future<void> _handleUpdatePassword() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final newPass = _passwordController.text.trim();
      final currentPass = widget.isFromRecovery
          ? null
          : _currentPasswordController.text.trim();
      await ref.read(authRepositoryProvider).updatePassword(
            newPass,
            currentPassword: currentPass,
          );

      if (mounted) {
        AppFeedback.showSuccess(
          context,
          'Password updated successfully!',
        );
        Navigator.of(context).pop(true);
      }
    } catch (e) {
      if (mounted) {
        String msg = e is AuthException ? e.message : e.toString();
        if (msg.contains(']')) {
          msg = msg.substring(msg.indexOf(']') + 1).trim();
        }
        setState(() => _errorMessage = msg);
        AppFeedback.showError(context, msg);
      }
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppTheme.ensureForuiTheme(
      context,
      FScaffold(
        childPad: false,
        header: FHeader.nested(
          prefixes: [
            FHeaderAction.back(onPress: () => Navigator.of(context).pop()),
          ],
        ),
        child: SafeArea(
          top: false,
          child: Center(
            child: SingleChildScrollView(
              physics: const ClampingScrollPhysics(),
              padding:
                  const EdgeInsets.symmetric(horizontal: 24.0, vertical: 20.0),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: Form(
                  key: _formKey,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: Container(
                          padding: const EdgeInsets.all(20),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: AppTheme.darkGray,
                            border: Border.all(
                              color: AppTheme.borderGray,
                              width: 0.9,
                            ),
                          ),
                          child: const Icon(
                            FLucideIcons.keyRound,
                            color: AppTheme.white,
                            size: 34,
                          ),
                        ),
                      ),
                      const SizedBox(height: 22),
                      Text(
                        widget.isFromRecovery
                            ? 'Set New Password'
                            : 'Change Password',
                        style: AppTheme.sora(
                          color: AppTheme.textPrimary,
                          fontWeight: FontWeight.w700,
                          fontSize: 22,
                          letterSpacing: -0.4,
                        ),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 10),
                      Text(
                        widget.isFromRecovery
                            ? 'Your new password must be at least 6 characters and include an uppercase letter, lowercase letter, and a number.'
                            : 'Enter your current password first, then choose a new password (6+ characters with uppercase, lowercase, and a number).',
                        style: AppTheme.sora(
                          color: AppTheme.textSecondary,
                          fontSize: 13.5,
                          height: 1.45,
                        ),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 26),
                      if (_errorMessage != null) ...[
                        FAlert(
                          variant: .destructive,
                          icon: const Icon(FLucideIcons.circleAlert),
                          title: Text(_errorMessage!),
                        ),
                        const SizedBox(height: 18),
                      ],
                      FCard(
                        child: Padding(
                          padding: const EdgeInsets.all(20),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (!widget.isFromRecovery) ...[
                                FTextFormField.password(
                                  key: const ValueKey('change_password_current'),
                                  control: .managed(
                                    controller: _currentPasswordController,
                                  ),
                                  label: const Text('Current Password'),
                                  hint: 'Enter current password',
                                  textInputAction: TextInputAction.next,
                                  validator: (val) {
                                    if (val == null || val.trim().isEmpty) {
                                      return 'Please enter your current password';
                                    }
                                    return null;
                                  },
                                ),
                                const SizedBox(height: 18),
                              ],
                              FTextFormField.password(
                                key: const ValueKey('change_password_new'),
                                control: .managed(
                                  controller: _passwordController,
                                  onChange: (_) => setState(() {}),
                                ),
                                label: const Text('New Password'),
                                hint: 'Enter new password',
                                textInputAction: TextInputAction.next,
                                validator: (val) {
                                  final complexityError =
                                      AuthRepository.validatePassword(val);
                                  if (complexityError != null) {
                                    return complexityError;
                                  }
                                  if (!widget.isFromRecovery &&
                                      val != null &&
                                      val.trim() ==
                                          _currentPasswordController.text
                                              .trim()) {
                                    return 'New password must be different from your current password.';
                                  }
                                  return null;
                                },
                              ),
                              const SizedBox(height: 18),
                              FTextFormField.password(
                                key: const ValueKey('change_password_confirm'),
                                control: .managed(
                                  controller: _confirmPasswordController,
                                ),
                                label: const Text('Confirm New Password'),
                                hint: 'Confirm new password',
                                textInputAction: TextInputAction.done,
                                onSubmit: (_) =>
                                    _isLoading ? null : _handleUpdatePassword(),
                                validator: (val) {
                                  if (val == null || val.trim().isEmpty) {
                                    return 'Please confirm your password';
                                  }
                                  if (val.trim() !=
                                      _passwordController.text.trim()) {
                                    return 'Passwords do not match';
                                  }
                                  return null;
                                },
                              ),
                              const SizedBox(height: 24),
                              FButton(
                                onPress:
                                    _isLoading ? null : _handleUpdatePassword,
                                prefix: _isLoading
                                    ? const FCircularProgress(size: .sm)
                                    : null,
                                child: Text(
                                  _isLoading
                                      ? 'Updating...'
                                      : 'Update Password',
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}


