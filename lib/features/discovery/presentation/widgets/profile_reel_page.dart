import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/image_helper.dart';
import '../../data/models/nearby_user.dart';
import '../../../connections/data/repositories/interaction_repository.dart';
import '../../../auth/data/repositories/auth_repository.dart';

/// A single full-screen profile "reel" page.
///
/// • Swipe **horizontally** to browse slides:
///   - Slide 0 → main profile photo (with name / bio overlay)
///   - Slide 1+ → gallery / post photos
/// • Right-hand side has Like & Message action buttons.
class ProfileReelPage extends ConsumerStatefulWidget {
  final NearbyUser user;

  const ProfileReelPage({super.key, required this.user});

  @override
  ConsumerState<ProfileReelPage> createState() => _ProfileReelPageState();
}

class _ProfileReelPageState extends ConsumerState<ProfileReelPage> {
  late final PageController _horizontalPageController;
  int _currentSlide = 0;
  bool _isLiked = false;
  bool _isSending = false;
  final _messageController = TextEditingController();

  /// All slides for this profile: main photo first, then gallery photos.
  List<String?> get _slides {
    final slides = <String?>[widget.user.photoURL];
    if (widget.user.photoGallery.isNotEmpty) {
      slides.addAll(widget.user.photoGallery);
    }
    return slides;
  }

  @override
  void initState() {
    super.initState();
    _horizontalPageController = PageController();
  }

  @override
  void dispose() {
    _horizontalPageController.dispose();
    _messageController.dispose();
    super.dispose();
  }

  // ─────────────────────────────────────────────────────────────────────
  // Build
  // ─────────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final slides = _slides;
    final topPadding = MediaQuery.of(context).padding.top;
    final bottomPadding = MediaQuery.of(context).padding.bottom;

    return Stack(
      fit: StackFit.expand,
      children: [
        // ── Horizontal slide PageView ──────────────────────────────
        PageView.builder(
          controller: _horizontalPageController,
          itemCount: slides.length,
          onPageChanged: (i) => setState(() => _currentSlide = i),
          itemBuilder: (context, index) => _buildSlide(slides[index]),
        ),

        // ── Top gradient (status bar readability) ──────────────────
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: topPadding + 60,
          child: const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0xAA000000), Colors.transparent],
              ),
            ),
          ),
        ),

        // ── Slide indicator bars (Instagram-story style) ───────────
        if (slides.length > 1)
          Positioned(
            top: topPadding + 8,
            left: 16,
            right: 16,
            child: _buildSlideIndicators(slides.length),
          ),

        // ── Bottom gradient ────────────────────────────────────────
        const Positioned(
          bottom: 0,
          left: 0,
          right: 0,
          height: 320,
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.bottomCenter,
                end: Alignment.topCenter,
                colors: [
                  Color(0xDD000000),
                  Color(0x66000000),
                  Colors.transparent,
                ],
                stops: [0.0, 0.55, 1.0],
              ),
            ),
          ),
        ),

        // ── Profile info (bottom-left) ─────────────────────────────
        Positioned(
          left: 16,
          right: 76, // room for action buttons
          bottom: bottomPadding + 20,
          child: _buildProfileInfo(),
        ),

        // ── Action buttons (right side) ────────────────────────────
        Positioned(
          right: 12,
          bottom: bottomPadding + 28,
          child: _buildActionButtons(),
        ),
      ],
    );
  }

  // ─────────────────────────────────────────────────────────────────────
  // Slide image
  // ─────────────────────────────────────────────────────────────────────

  Widget _buildSlide(String? imageUrl) {
    return SizedBox.expand(
      child: ImageHelper.profileImage(url: imageUrl, fit: BoxFit.cover),
    );
  }

  // ─────────────────────────────────────────────────────────────────────
  // Slide indicator bars
  // ─────────────────────────────────────────────────────────────────────

  Widget _buildSlideIndicators(int count) {
    return Row(
      children: List.generate(count, (i) {
        return Expanded(
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 250),
            margin: const EdgeInsets.symmetric(horizontal: 2),
            height: 3,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(1.5),
              color: i == _currentSlide
                  ? AppTheme.white
                  : AppTheme.white.withValues(alpha: 0.3),
            ),
          ),
        );
      }),
    );
  }

  // ─────────────────────────────────────────────────────────────────────
  // Profile info overlay
  // ─────────────────────────────────────────────────────────────────────

  Widget _buildProfileInfo() {
    final user = widget.user;
    const shadow = [Shadow(blurRadius: 12, color: Color(0x80000000))];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        // Avatar + name + distance
        Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: AppTheme.white, width: 2),
              ),
              clipBehavior: Clip.antiAlias,
              child: ClipOval(
                child: ImageHelper.profileImage(
                  url: user.photoURL,
                  fit: BoxFit.cover,
                  width: 38,
                  height: 38,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    user.displayName,
                    style:
                        Theme.of(context).textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.w700,
                              shadows: shadow,
                            ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      Icon(
                        Icons.location_on_rounded,
                        size: 12,
                        color: AppTheme.white.withValues(alpha: 0.7),
                      ),
                      const SizedBox(width: 3),
                      Text(
                        _formatDistance(user.distanceKm),
                        style: Theme.of(context)
                            .textTheme
                            .labelSmall
                            ?.copyWith(
                              color: AppTheme.white.withValues(alpha: 0.7),
                              shadows: shadow,
                            ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),

        // Bio
        if (user.bio != null && user.bio!.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(
            user.bio!,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: AppTheme.white.withValues(alpha: 0.9),
                  height: 1.45,
                  shadows: shadow,
                ),
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
          ),
        ],

        // Interest chips
        if (user.interests.isNotEmpty) ...[
          const SizedBox(height: 12),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: user.interests.take(4).map((interest) {
              return Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: AppTheme.white.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: AppTheme.white.withValues(alpha: 0.18),
                    width: 0.5,
                  ),
                ),
                child: Text(
                  interest,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: AppTheme.white.withValues(alpha: 0.9),
                        fontWeight: FontWeight.w500,
                      ),
                ),
              );
            }).toList(),
          ),
        ],
      ],
    );
  }

  // ─────────────────────────────────────────────────────────────────────
  // Right-side action buttons
  // ─────────────────────────────────────────────────────────────────────

  Widget _buildActionButtons() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Like
        _ReelActionButton(
          icon: _isLiked
              ? Icons.favorite_rounded
              : Icons.favorite_border_rounded,
          label: 'Like',
          color: _isLiked ? const Color(0xFFFF6B8A) : AppTheme.white,
          onTap: _handleLike,
        ),
        const SizedBox(height: 24),
        // Message
        _ReelActionButton(
          icon: Icons.chat_bubble_outline_rounded,
          label: 'Text',
          color: AppTheme.white,
          onTap: _showMessageSheet,
        ),
      ],
    );
  }

  // ─────────────────────────────────────────────────────────────────────
  // Like action
  // ─────────────────────────────────────────────────────────────────────

  Future<void> _handleLike() async {
    final currentUser = ref.read(authRepositoryProvider).currentUser;
    if (currentUser == null || _isSending) return;

    setState(() {
      _isLiked = true;
      _isSending = true;
    });
    HapticFeedback.mediumImpact();

    try {
      await ref.read(interactionRepositoryProvider).sendLike(
            fromUserId: currentUser.uid,
            toUserId: widget.user.uid,
          );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Liked ${widget.user.displayName}!')),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLiked = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to send like: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _isSending = false);
    }
  }

  // ─────────────────────────────────────────────────────────────────────
  // Message sheet
  // ─────────────────────────────────────────────────────────────────────

  void _showMessageSheet() {
    HapticFeedback.mediumImpact();
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        final bottomInset = MediaQuery.of(sheetCtx).viewInsets.bottom;
        return Container(
          padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + bottomInset),
          decoration: AppDecorations.bottomSheet(),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppDecorations.dragHandle(),
              Text(
                'Message ${widget.user.displayName}',
                style: Theme.of(sheetCtx).textTheme.titleMedium,
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _messageController,
                      autofocus: true,
                      style: const TextStyle(fontSize: 14),
                      decoration: const InputDecoration(
                        hintText: 'Say something nice...',
                        isDense: true,
                        contentPadding: EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  GestureDetector(
                    onTap: () => _sendMessage(sheetCtx),
                    child: Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppTheme.white,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: _isSending
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: AppTheme.black,
                              ),
                            )
                          : const Icon(
                              Icons.send_rounded,
                              color: AppTheme.black,
                              size: 20,
                            ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _sendMessage(BuildContext sheetCtx) async {
    final text = _messageController.text.trim();
    if (text.isEmpty) return;

    final currentUser = ref.read(authRepositoryProvider).currentUser;
    if (currentUser == null || _isSending) return;

    setState(() => _isSending = true);
    HapticFeedback.mediumImpact();

    try {
      await ref.read(interactionRepositoryProvider).sendMessageRequest(
            fromUserId: currentUser.uid,
            toUserId: widget.user.uid,
            message: text,
          );
      if (mounted) {
        _messageController.clear();
        Navigator.pop(sheetCtx);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Message sent to ${widget.user.displayName}!'),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to send: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _isSending = false);
    }
  }

  // ─────────────────────────────────────────────────────────────────────
  // Helpers
  // ─────────────────────────────────────────────────────────────────────

  String _formatDistance(double km) {
    if (km < 1) return '${(km * 1000).round()}m away';
    return '${km.toStringAsFixed(1)}km away';
  }
}

// ═══════════════════════════════════════════════════════════════════════
// Reusable reel action button (right-hand column)
// ═══════════════════════════════════════════════════════════════════════

class _ReelActionButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  const _ReelActionButton({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: const Color(0x4D000000),
              border: Border.all(
                color: const Color(0x26FFFFFF),
                width: 0.5,
              ),
            ),
            child: Icon(icon, color: color, size: 26),
          ),
          const SizedBox(height: 4),
          Text(
            label,
            style: TextStyle(
              color: color,
              fontSize: 11,
              fontWeight: FontWeight.w600,
              shadows: const [Shadow(blurRadius: 8, color: Color(0x80000000))],
            ),
          ),
        ],
      ),
    );
  }
}
