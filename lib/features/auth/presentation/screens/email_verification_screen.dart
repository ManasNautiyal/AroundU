import 'dart:async';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../main.dart';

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
    with SingleTickerProviderStateMixin {
  Timer? _pollTimer;
  bool _isVerified = false;
  bool _isResending = false;
  int _resendCooldown = 0;
  Timer? _cooldownTimer;

  late AnimationController _iconPulseController;
  late Animation<double> _iconPulseAnimation;

  @override
  void initState() {
    super.initState();
    _iconPulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2000),
    )..repeat(reverse: true);
    _iconPulseAnimation = Tween<double>(begin: 0.9, end: 1.1).animate(
      CurvedAnimation(parent: _iconPulseController, curve: Curves.easeInOut),
    );

    _startPolling();
    _startResendCooldown();
  }

  void _startPolling() {
    _pollTimer = Timer.periodic(const Duration(seconds: 3), (_) async {
      await _checkVerification();
    });
  }

  Future<void> _checkVerification() async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return;
      await user.reload();
      final refreshedUser = FirebaseAuth.instance.currentUser;
      if (refreshedUser != null && refreshedUser.emailVerified) {
        _pollTimer?.cancel();
        if (mounted) {
          setState(() => _isVerified = true);
          // Brief delay to show success state, then smoothly continue to profile setup
          await Future.delayed(const Duration(milliseconds: 1500));
          if (mounted) {
            if (Navigator.of(context).canPop()) {
              Navigator.of(context).pop(true);
            } else {
              Navigator.of(context).pushAndRemoveUntil(
                MaterialPageRoute(builder: (_) => const OnboardingRouter()),
                (route) => false,
              );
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
      final user = FirebaseAuth.instance.currentUser;
      if (user != null) {
        await user.sendEmailVerification();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'Verification email resent to ${widget.email}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.black,
                  fontWeight: FontWeight.w500,
                ),
              ),
              backgroundColor: Colors.white,
              behavior: SnackBarBehavior.floating,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            ),
          );
          _startResendCooldown();
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text(
              'Could not resend verification email right now. Please wait a moment and try again.',
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w500,
              ),
            ),
            backgroundColor: const Color(0xFFFF6B6B),
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
            margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          ),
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
    _pollTimer?.cancel();
    _cooldownTimer?.cancel();
    _iconPulseController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
          onPressed: () async {
            // Sign out the unverified user before going back
            final navigator = Navigator.of(context);
            await FirebaseAuth.instance.signOut();
            if (mounted) {
              navigator.pop(false);
            }
          },
        ),
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32.0),
          child: Column(
            children: [
              const Spacer(flex: 2),

              // Animated icon
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 500),
                child: _isVerified
                    ? const Icon(
                        Icons.check_circle_rounded,
                        key: ValueKey('verified'),
                        color: Color(0xFF6BCB77),
                        size: 96,
                      )
                    : AnimatedBuilder(
                        key: const ValueKey('pending'),
                        animation: _iconPulseAnimation,
                        builder: (context, child) {
                          return Transform.scale(
                            scale: _iconPulseAnimation.value,
                            child: child,
                          );
                        },
                        child: Container(
                          padding: const EdgeInsets.all(24),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: Colors.white.withValues(alpha: 0.06),
                            border: Border.all(
                              color: AppTheme.borderGray,
                              width: 1,
                            ),
                          ),
                          child: const Icon(
                            Icons.mark_email_unread_rounded,
                            color: Colors.white,
                            size: 48,
                          ),
                        ),
                      ),
              ),
              const SizedBox(height: 40),

              // Title
              Text(
                _isVerified ? 'Email Verified!' : 'Verify Your Email',
                style: GoogleFonts.inter(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                  fontSize: 26,
                  letterSpacing: -0.5,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),

              // Description
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 300),
                child: _isVerified
                    ? Text(
                        'Your account is all set. Continuing to profile setup…',
                        key: const ValueKey('verified_desc'),
                        style: GoogleFonts.inter(
                          color: const Color(0xFF6BCB77),
                          fontSize: 15,
                          height: 1.6,
                        ),
                        textAlign: TextAlign.center,
                      )
                    : Text(
                        'We\'ve sent a verification link to\n${widget.email}\n\nPlease check your inbox and spam folders, then tap the link to activate your account.',
                        key: const ValueKey('pending_desc'),
                        style: GoogleFonts.inter(
                          color: AppTheme.textSecondary,
                          fontSize: 15,
                          height: 1.6,
                        ),
                        textAlign: TextAlign.center,
                      ),
              ),

              const SizedBox(height: 48),

              // Resend button (only show when not yet verified)
              if (!_isVerified) ...[
                SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: OutlinedButton.icon(
                    style: AppButtons.secondary(borderRadius: 16),
                    onPressed: (_resendCooldown > 0 || _isResending)
                        ? null
                        : _resendVerification,
                    icon: _isResending
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.refresh_rounded, size: 20),
                    label: Text(
                      _resendCooldown > 0
                          ? 'Resend in ${_resendCooldown}s'
                          : 'Resend Verification Email',
                      style: GoogleFonts.inter(
                        fontWeight: FontWeight.w600,
                        fontSize: 14,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                // Waiting indicator
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                        strokeWidth: 1.5,
                        color: AppTheme.textTertiary,
                      ),
                    ),
                    const SizedBox(width: 10),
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
                    await FirebaseAuth.instance.signOut();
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

              const Spacer(flex: 3),
            ],
          ),
        ),
      ),
    );
  }
}
