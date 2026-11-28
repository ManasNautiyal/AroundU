import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/input_sanitizer.dart';
import '../../data/models/message_model.dart';
import '../../data/repositories/chat_repository.dart';

/// Shared keyset cursor-pagination state for both direct chats and proximity rooms.
class ChatHistoryPager extends ChangeNotifier {
  static const int pageSize = 50;

  final List<MessageModel> _olderMessages = [];
  bool _isLoadingOlder = false;
  bool _hasMoreHistory = true;

  bool get isLoadingOlder => _isLoadingOlder;
  bool get hasMoreHistory => _hasMoreHistory;

  List<MessageModel> mergeWithLive(
    List<MessageModel> liveMessages, {
    DateTime? minAfter,
  }) {
    final visibleLive = minAfter == null
        ? liveMessages
        : liveMessages.where((m) => m.timestamp.isAfter(minAfter)).toList();
    final visibleOlder = minAfter == null
        ? _olderMessages
        : _olderMessages.where((m) => m.timestamp.isAfter(minAfter)).toList();
    return ChatRepository.mergePaginatedMessages(visibleLive, visibleOlder);
  }

  bool canLoadMore(
    List<MessageModel> liveMessages, {
    DateTime? minAfter,
  }) {
    if (!_hasMoreHistory) return false;
    final visibleLiveCount = minAfter == null
        ? liveMessages.length
        : liveMessages.where((m) => m.timestamp.isAfter(minAfter)).length;
    final visibleOlderCount = minAfter == null
        ? _olderMessages.length
        : _olderMessages.where((m) => m.timestamp.isAfter(minAfter)).length;
    if (visibleOlderCount == 0 && visibleLiveCount < pageSize) {
      return false;
    }
    return true;
  }

  void reset() {
    _olderMessages.clear();
    _hasMoreHistory = true;
    _isLoadingOlder = false;
    notifyListeners();
  }

  void attachScrollTrigger(
    ScrollController controller,
    VoidCallback onLoadMore,
  ) {
    controller.addListener(() {
      if (!controller.hasClients) return;
      final pos = controller.position;
      if (pos.maxScrollExtent > 0 && pos.pixels >= pos.maxScrollExtent - 120) {
        onLoadMore();
      }
    });
  }

  Future<void> loadMore({
    required ChatRepository repository,
    required String targetId,
    required List<MessageModel> liveMessages,
    DateTime? minAfter,
    bool isProximityRoom = false,
  }) async {
    if (_isLoadingOlder || !canLoadMore(liveMessages, minAfter: minAfter)) {
      return;
    }
    final combined = mergeWithLive(liveMessages, minAfter: minAfter);
    if (combined.isEmpty) return;

    _isLoadingOlder = true;
    notifyListeners();
    try {
      final oldestTimestamp = combined.last.timestamp;
      final fetched = await repository.fetchOlderMessages(
        targetId: targetId,
        before: oldestTimestamp,
        after: minAfter,
        limit: pageSize,
        isProximityRoom: isProximityRoom,
      );
      if (fetched.length < pageSize) {
        _hasMoreHistory = false;
      }
      if (fetched.isNotEmpty) {
        final existingIds = <String>{for (final m in combined) m.id};
        for (final msg in fetched) {
          if ((minAfter == null || msg.timestamp.isAfter(minAfter)) &&
              existingIds.add(msg.id)) {
            _olderMessages.add(msg);
          }
        }
      }
    } catch (e) {
      appLog('[ChatHistoryPager] Failed to load older messages: $e');
    } finally {
      _isLoadingOlder = false;
      notifyListeners();
    }
  }

  Widget buildLoadMoreIndicator({required VoidCallback onPressed}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Center(
        child: _isLoadingOlder
            ? const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.white70,
                ),
              )
            : TextButton.icon(
                onPressed: onPressed,
                icon: const Icon(
                  Icons.history_rounded,
                  size: 16,
                  color: AppTheme.textSecondary,
                ),
                label: Text(
                  'Load earlier messages',
                  style: GoogleFonts.inter(
                    fontSize: 12.5,
                    color: AppTheme.textSecondary,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
      ),
    );
  }
}
