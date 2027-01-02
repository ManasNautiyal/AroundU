import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import '../../../../core/widgets/bottom_padding.dart';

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
          'Password updated.',
        );
        Navigator.of(context).pop(true);
      }
    } catch (e) {
      if (mounted) {
        String msg = e is AuthException
            ? e.message
            : 'Could not update password. Please try again.';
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
    return Title(title: 'Reset Password · AroundU', color: AppTheme.black, child: AppTheme.ensureForuiTheme(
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
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              physics: const ClampingScrollPhysics(),
              padding: EdgeInsets.only(
                left: 24.0,
                right: 24.0,
                top: 20.0,
                bottom: BottomPadding.of(context, minimum: 20.0),
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: Form(
                  key: _formKey,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        widget.isFromRecovery
                            ? 'Set new password'
                            : 'Change password',
                        style: AppTheme.sora(
                          color: AppTheme.textPrimary,
                          fontWeight: FontWeight.w600,
                          fontSize: 22,
                          letterSpacing: -0.4,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        widget.isFromRecovery
                            ? 'Use at least 6 characters with a capital letter, a lowercase letter, and a number.'
                            : 'Enter your current password, then choose a new one. Use 6+ characters with letters and a number.',
                        style: AppTheme.sora(
                          color: AppTheme.textSecondary,
                          fontSize: 13.5,
                          height: 1.45,
                        ),
                      ),
                      const SizedBox(height: 24),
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
                                  label: const Text('Current password'),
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
                                label: const Text('New password'),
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
                                label: const Text('Confirm new password'),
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
                                      : 'Update password',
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
    ));
  }
}


