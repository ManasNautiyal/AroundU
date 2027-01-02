import 'package:material_ui/material_ui.dart';
import '../../../../core/widgets/bottom_padding.dart';
import 'package:forui/forui.dart';
import '../../../../core/theme/app_theme.dart';

class PrivacyPolicyScreen extends StatelessWidget {
  const PrivacyPolicyScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Title(title: 'Terms of Service · AroundU', color: AppTheme.black, child: AppTheme.ensureForuiTheme(
      context,
      FScaffold(
        scaffoldStyle: .delta(backgroundColor: AppTheme.scaffoldBackgroundColor(context)),
        childPad: false,
        header: FHeader.nested(
          titleAlignment: Alignment.centerLeft,
          prefixes: [
            FHeaderAction.back(onPress: () => Navigator.maybePop(context)),
          ],
          title: Text(
            'Privacy Policy',
            style: AppTheme.sora(
              fontWeight: FontWeight.w600,
              color: AppTheme.textPrimaryColor(context),
              fontSize: 19,
            ),
          ),
        ),
        child: SafeArea(
          top: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(
                  16.0,
                  16.0,
                  16.0,
                  BottomPadding.of(context, minimum: 32.0),
                ),
                child: FCard(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Privacy Policy',
                          style: AppTheme.sora(
                            fontWeight: FontWeight.w600,
                            color: AppTheme.textPrimaryColor(context),
                            fontSize: 22,
                          ),
                        ),
                        const SizedBox(height: 14),
                        Text(
                          'Last updated: November 2026\n\nAroundU helps you meet people nearby. This policy explains what we collect and how we use it.\n\nWhat we collect\n• Your account details: email, name, birth date, age, gender, bio, and photos.\n• Your approximate location. We never show your exact spot to others.\n• Your messages, likes, requests, reports, and blocked list.\n\nHow we use it\nWe use this data to show people nearby, run chats and rooms, and keep the community safe.\n\nYour choices\nYou can hide your profile with Go Undercover. You can block or report anyone.\n\nDeleting your account\nYou can delete your account in Settings. This removes your profile, messages, likes, blocks, and photos.\n\nAge limit\nYou must be 13 or older to use AroundU.\n\nContact\nFor privacy questions, use the support contact on the AroundU app store page.',
                          style: AppTheme.sora(
                            color: AppTheme.textSecondaryColor(context),
                            fontSize: 14.5,
                            height: 1.55,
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
      ),
    ));
  }
}

class TermsOfServiceScreen extends StatelessWidget {
  const TermsOfServiceScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Title(title: 'Privacy Policy · AroundU', color: AppTheme.black, child: AppTheme.ensureForuiTheme(
      context,
      FScaffold(
        scaffoldStyle: .delta(backgroundColor: AppTheme.scaffoldBackgroundColor(context)),
        childPad: false,
        header: FHeader.nested(
          titleAlignment: Alignment.centerLeft,
          prefixes: [
            FHeaderAction.back(onPress: () => Navigator.maybePop(context)),
          ],
          title: Text(
            'Terms of Service',
            style: AppTheme.sora(
              fontWeight: FontWeight.w600,
              color: AppTheme.textPrimaryColor(context),
              fontSize: 19,
            ),
          ),
        ),
        child: SafeArea(
          top: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(
                  16.0,
                  16.0,
                  16.0,
                  BottomPadding.of(context, minimum: 32.0),
                ),
                child: FCard(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Terms of Service',
                          style: AppTheme.sora(
                            fontWeight: FontWeight.w600,
                            color: AppTheme.textPrimaryColor(context),
                            fontSize: 22,
                          ),
                        ),
                        const SizedBox(height: 14),
                        Text(
                          'Last updated: November 2026\n\nPlease read these terms before using AroundU.\n\n1. Using the app\nYou must be 13 or older to use AroundU. By using the app, you agree to these terms and our Privacy Policy.\n\n2. Be kind\nDo not post or send illegal content, abuse, threats, hate, or spam. You can block or report anyone. We may remove content and ban accounts that break these rules.\n\n3. Meeting people\nAroundU shows people near you using your approximate location. Be careful when you meet someone new.\n\n4. Your content\nYou own the photos and messages you share. You let us show them in the app. You can delete your account at any time in Settings.\n\n5. Our rights\nAll AroundU names, designs, and code belong to AroundU. The app is provided as is, without liability for indirect or incidental damages.\n\n6. Contact\nFor support or legal questions, use the support contact on the AroundU app store page.',
                          style: AppTheme.sora(
                            color: AppTheme.textSecondaryColor(context),
                            fontSize: 14.5,
                            height: 1.55,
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
      ),
    ));
  }
}


