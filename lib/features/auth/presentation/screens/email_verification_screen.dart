import 'dart:async';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../../core/config/supabase_config.dart';
import '../../../../core/theme/app_theme.dart';
import '../../data/repositories/auth_repository.dart';

/// Screen shown after email sign-up, prompting the user to verify their email.
/// Polls Firebase Auth every 3 seconds to detect verification.
/// Once verified, shows a success message and navigates back to login.
class EmailVerificationScreen extends StatefulWidget {
  final String email;

  const EmailVerificationScreen({super.key, required this.email});

  @override
  State<EmailVerificationScreen> createState() =>
      _EmailVerificationScreenState();
}

class _EmailVerificationScreenState extends State<EmailVerificationScreen>
    with WidgetsBindingObserver {
  Timer? _pollTimer;
  int _pollCount = 0;
  static const int _maxPolls = 100; // ~5 minutes cap to prevent infinite battery drain / rate limits
  bool _isVerified = false;
  bool _isResending = false;
  int _resendCooldown = 0;
  Timer? _cooldownTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _startPolling();
    _startResendCooldown();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _checkVerification();
      if (_pollTimer == null || !_pollTimer!.isActive) {
        _startPolling();
      }
    } else if (state == AppLifecycleState.paused) {
      _pollTimer?.cancel();
    }
  }

  void _startPolling() {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(seconds: 3), (timer) async {
      _pollCount++;
      if (_pollCount > _maxPolls) {
        timer.cancel();
        return;
      }
      await _checkVerification();
    });
  }

  Future<void> _checkVerification() async {
    try {
      final user = SupabaseConfig.client.auth.currentUser;
      if (user == null) return;
      await user.reload();
      final refreshedUser = SupabaseConfig.client.auth.currentUser;
      if (refreshedUser != null && refreshedUser.emailVerified) {
        _pollTimer?.cancel();
        if (mounted) {
          setState(() => _isVerified = true);
          // Brief delay to show success state, then smoothly continue to profile setup
          await Future.delayed(const Duration(milliseconds: 1500));
          if (mounted) {
            if (Navigator.of(context).canPop()) {
              Navigator.of(context).pop(true);
            }
          }
        }
      }
    } catch (_) {
      // Silently retry on next tick
    }
  }

  void _startResendCooldown() {
    setState(() => _resendCooldown = 60);
    _cooldownTimer?.cancel();
    _cooldownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      setState(() {
        _resendCooldown--;
        if (_resendCooldown <= 0) {
          timer.cancel();
        }
      });
    });
  }

  Future<void> _resendVerification() async {
    if (_resendCooldown > 0 || _isResending) return;

    setState(() => _isResending = true);
    try {
      final user = SupabaseConfig.client.auth.currentUser;
      if (user != null) {
        await user.sendEmailVerification();
        if (mounted) {
          AppFeedback.showSuccess(
            context,
            'Verification email resent to ${widget.email}',
          );
          _startResendCooldown();
        }
      }
    } catch (e) {
      if (mounted) {
        AppFeedback.showError(
          context,
          'Could not resend verification email right now. Please wait a moment and try again.',
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isResending = false);
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pollTimer?.cancel();
    _cooldownTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        final navigator = Navigator.of(context);
        await SupabaseConfig.client.auth.signOut();
        if (mounted && navigator.canPop()) {
          navigator.pop(false);
        }
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          leading: IconButton(
            icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
            onPressed: () async {
              final navigator = Navigator.of(context);
              await SupabaseConfig.client.auth.signOut();
              if (mounted && navigator.canPop()) {
                navigator.pop(false);
              }
            },
          ),
        ),
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 32.0, vertical: 24.0),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(height: 20),

              // Status icon
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 300),
                child: _isVerified
                    ? const Icon(
                        Icons.check_circle_rounded,
                        key: ValueKey('verified'),
                        color: AppTheme.activeGreen,
                        size: 72,
                      )
                    : Container(
                        key: const ValueKey('pending'),
                        padding: const EdgeInsets.all(22),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: AppTheme.darkGray,
                          border: Border.all(
                            color: AppTheme.borderGray,
                            width: 0.8,
                          ),
                        ),
                        child: const Icon(
                          Icons.mark_email_unread_rounded,
                          color: Colors.white,
                          size: 40,
                        ),
                      ),
              ),
              const SizedBox(height: 32),

              // Title
              Text(
                _isVerified ? 'Email Verified' : 'Check your inbox',
                style: GoogleFonts.inter(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                  fontSize: 22,
                  letterSpacing: -0.4,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),

              // Description
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 250),
                child: _isVerified
                    ? Text(
                        'Your email has been verified. Continuing to profile setup…',
                        key: const ValueKey('verified_desc'),
                        style: GoogleFonts.inter(
                          color: AppTheme.activeGreen,
                          fontSize: 14,
                          height: 1.5,
                        ),
                        textAlign: TextAlign.center,
                      )
                    : Text(
                        'We sent a verification link to\n${widget.email}\n\nTap the link in your email to confirm your account and get started.',
                        key: const ValueKey('pending_desc'),
                        style: GoogleFonts.inter(
                          color: AppTheme.textSecondary,
                          fontSize: 14,
                          height: 1.5,
                        ),
                        textAlign: TextAlign.center,
                      ),
              ),

              const SizedBox(height: 36),

              // Resend button (only show when not yet verified)
              if (!_isVerified) ...[
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: OutlinedButton.icon(
                    style: AppButtons.secondary(borderRadius: AppTheme.radiusMd),
                    onPressed: (_resendCooldown > 0 || _isResending)
                        ? null
                        : _resendVerification,
                    icon: _isResending
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.refresh_rounded, size: 18),
                    label: Text(
                      _resendCooldown > 0
                          ? 'Resend in ${_resendCooldown}s'
                          : 'Resend Verification Email',
                      style: GoogleFonts.inter(
                        fontWeight: FontWeight.w600,
                        fontSize: 13.5,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                // Waiting indicator
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const SizedBox(
                      width: 12,
                      height: 12,
                      child: CircularProgressIndicator(
                        strokeWidth: 1.5,
                        color: AppTheme.textTertiary,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'Waiting for verification…',
                      style: GoogleFonts.inter(
                        color: AppTheme.textTertiary,
                        fontSize: 12,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 24),
                // Logout option for typos
                TextButton(
                  onPressed: () async {
                    _pollTimer?.cancel();
                    await SupabaseConfig.client.auth.signOut();
                  },
                  child: Text(
                    'Wrong email? Log out',
                    style: GoogleFonts.inter(
                      color: AppTheme.textSecondary,
                      fontSize: 13,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    ),
  ),
),
);
  }
}
