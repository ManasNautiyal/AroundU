import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/services/location_service.dart';
import '../../../../core/widgets/aroundu_ui.dart';
import '../../../auth/data/repositories/auth_repository.dart';
import '../../data/repositories/chat_repository.dart';

class CreateRoomSheet extends ConsumerStatefulWidget {
  const CreateRoomSheet({super.key});

  @override
  ConsumerState<CreateRoomSheet> createState() => _CreateRoomSheetState();
}

class _CreateRoomSheetState extends ConsumerState<CreateRoomSheet> {
  final _nameController = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  double _radius = 200.0;
  bool _isLoading = false;
  String? _errorMessage;

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _createRoom() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final currentUserId =
          ref.read(authRepositoryProvider).currentUser?.uid ?? 'me';
      final positionAsync = ref.read(userPositionProvider);

      final position = positionAsync.valueOrNull;
      if (position == null) {
        throw Exception('Still finding your location. Try again in a moment.');
      }

      await ref
          .read(chatRepositoryProvider)
          .createProximityRoom(
            name: _nameController.text.trim(),
            creatorId: currentUserId,
            latitude: position.latitude,
            longitude: position.longitude,
            radiusInMeters: _radius,
          );

      if (mounted) {
        Navigator.pop(context);
        AppFeedback.showSuccess(
          context,
          '"${_nameController.text.trim()}" room created!',
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = e.toString().contains('location')
              ? 'Still finding your location. Try again in a moment.'
              : 'Couldn\'t create the room. Please try again.';
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isNarrow = MediaQuery.sizeOf(context).width < 720;
    return AppTheme.ensureForuiTheme(
      context,
      Material(
        color: AppTheme.offBlack,
        child: Padding(
          padding: EdgeInsets.only(
            left: 20,
            right: 20,
            top: 12,
            bottom: MediaQuery.viewInsetsOf(context).bottom + 24,
          ),
          child: SafeArea(
            top: false,
            child: SingleChildScrollView(
              child: Form(
                key: _formKey,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (isNarrow) AppDecorations.dragHandle(context),
                    Row(
                      children: [
                        const SizedBox(width: 40),
                        Expanded(
                          child: Text(
                            'Create Chat Zone',
                            style: AppTheme.sora(
                              fontWeight: FontWeight.w700,
                              color: AppTheme.textPrimaryColor(context),
                              fontSize: 18,
                            ),
                            textAlign: TextAlign.center,
                          ),
                        ),
                        Tooltip(
                          message: 'Close',
                          child: FButton.icon(
                            variant: .ghost,
                            size: .sm,
                            onPress:
                                _isLoading ? null : () => Navigator.pop(context),
                            child: const Icon(
                              FLucideIcons.x,
                              color: AppTheme.textSecondary,
                              size: 18,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'People nearby can see and join this room.',
                      style: AppTheme.sora(
                        color: AppTheme.textSecondary,
                        fontSize: 13,
                      ),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 20),
                    FTextFormField(
                      control: .managed(
                        controller: _nameController,
                        onChange: (_) {
                          if (_errorMessage != null) {
                            setState(() => _errorMessage = null);
                          }
                        },
                      ),
                      autofocus: true,
                      enabled: !_isLoading,
                      maxLength: 50,
                      label: const Text('Room Name'),
                      hint: 'e.g., Library Study Desk, Table 5',
                      prefixBuilder: (ctx, style, variants) =>
                          FTextField.prefixIconBuilder(
                        ctx,
                        style,
                        variants,
                        const Icon(FLucideIcons.store, size: 17),
                      ),
                      validator: (val) {
                        if (val == null || val.trim().isEmpty) {
                          return 'Please enter a name for the chat zone';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 22),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'Active Radius',
                              style: AppTheme.sora(
                                fontWeight: FontWeight.w600,
                                color: AppTheme.textPrimaryColor(context),
                                fontSize: 14,
                              ),
                            ),
                            FBadge(
                              variant: .secondary,
                              child: Text(
                                '${_radius.toInt()} meters',
                                style: AppTheme.sora(
                                  color: AppTheme.textPrimaryColor(context),
                                  fontWeight: FontWeight.w600,
                                  fontSize: 12.5,
                                ),
                              ),
                            ),
                          ],
                        ),
                    const SizedBox(height: 10),
                    FSlider(
                      control: .liftedContinuous(
                        value: FSliderValue(
                          max: ((_radius - 50.0) / 950.0).clamp(0.0, 1.0),
                        ),
                        stepPercentage: 50.0 / 950.0,
                        onChange: (val) {
                          final meters = 50.0 + val.max * 950.0;
                          final snapped = (meters / 50.0).round() * 50.0;
                          setState(() {
                            _radius = snapped.clamp(50.0, 1000.0);
                          });
                        },
                      ),
                      tooltipBuilder: (_, v) =>
                          Text('${((50.0 + v * 950.0) / 50.0).round() * 50}m'),
                      marks: const [
                        FSliderMark(value: 0.0, label: Text('50m')),
                        FSliderMark(value: 0.5, label: Text('525m')),
                        FSliderMark(value: 1.0, label: Text('1km')),
                      ],
                    ),
                    if (_errorMessage != null) ...[
                      const SizedBox(height: 14),
                      FAlert(
                        variant: .destructive,
                        icon: const Icon(FLucideIcons.triangleAlert, size: 16),
                        title: Text(_errorMessage!),
                      ),
                    ],
                    const SizedBox(height: 20),
                    AroundUPressScale(
                      enableHaptics: true,
                      child: FButton(
                        variant: .primary,
                        size: .lg,
                        onPress: _isLoading ? null : _createRoom,
                        prefix: _isLoading
                            ? const FCircularProgress(size: .sm)
                            : const Icon(FLucideIcons.plus, size: 17),
                        child: Text(
                          _isLoading ? 'Creating...' : 'Create Zone',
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
    );
  }
}


