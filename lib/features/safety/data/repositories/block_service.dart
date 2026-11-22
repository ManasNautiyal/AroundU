import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'block_service.g.dart';

class BlockService {
  final FirebaseFirestore _firestore;

  BlockService(this._firestore);

  /// Blocks a user.
  Future<void> blockUser({
    required String blockerId,
    required String blockedId,
  }) async {
    final blockId = '${blockerId}_$blockedId';
    await _firestore.collection('blocks').doc(blockId).set({
      'blockerId': blockerId,
      'blockedId': blockedId,
      'timestamp': FieldValue.serverTimestamp(),
    });

    // Delete existing match between the two users
    final matchQuery = await _firestore
        .collection('matches')
        .where('userIds', arrayContains: blockerId)
        .get();

    final deletedMatchIds = <String>{};

    for (final matchDoc in matchQuery.docs) {
      final userIds = List<String>.from(matchDoc.data()['userIds'] ?? []);
      if (userIds.contains(blockedId)) {
        deletedMatchIds.add(matchDoc.id);
        // Delete the chat room and its subcollections
        final chatRef = _firestore.collection('chats').doc(matchDoc.id);
        // Delete messages subcollection
        final messages = await chatRef.collection('messages').limit(500).get();
        final batch = _firestore.batch();
        for (final msg in messages.docs) {
          batch.delete(msg.reference);
        }
        batch.delete(chatRef);
        batch.delete(matchDoc.reference);
        await batch.commit();
      }
    }

    // Fallback: Check deterministic match doc if not caught by query
    final deterministicMatchId = blockerId.compareTo(blockedId) < 0
        ? '${blockerId}_$blockedId'
        : '${blockedId}_$blockerId';
    if (!deletedMatchIds.contains(deterministicMatchId)) {
      final fallbackMatchRef =
          _firestore.collection('matches').doc(deterministicMatchId);
      final fallbackMatchSnap = await fallbackMatchRef.get();
      if (fallbackMatchSnap.exists) {
        final chatRef =
            _firestore.collection('chats').doc(deterministicMatchId);
        final messages = await chatRef.collection('messages').limit(500).get();
        final batch = _firestore.batch();
        for (final msg in messages.docs) {
          batch.delete(msg.reference);
        }
        batch.delete(chatRef);
        batch.delete(fallbackMatchRef);
        await batch.commit();
      }
    }

    // Delete connection requests between the two users
    final sentRequests = await _firestore
        .collection('connection_requests')
        .where('senderId', isEqualTo: blockerId)
        .where('receiverId', isEqualTo: blockedId)
        .get();
    final receivedRequests = await _firestore
        .collection('connection_requests')
        .where('senderId', isEqualTo: blockedId)
        .where('receiverId', isEqualTo: blockerId)
        .get();

    final crBatch = _firestore.batch();
    for (final doc in [...sentRequests.docs, ...receivedRequests.docs]) {
      crBatch.delete(doc.reference);
    }
    if (sentRequests.docs.isNotEmpty || receivedRequests.docs.isNotEmpty) {
      await crBatch.commit();
    }

    // Delete likes between the two users
    final sentLikes = await _firestore
        .collection('likes')
        .where('senderId', isEqualTo: blockerId)
        .where('receiverId', isEqualTo: blockedId)
        .get();
    final receivedLikes = await _firestore
        .collection('likes')
        .where('senderId', isEqualTo: blockedId)
        .where('receiverId', isEqualTo: blockerId)
        .get();

    final likesDocsToDelete = <DocumentReference>{
      ...sentLikes.docs.map((doc) => doc.reference),
      ...receivedLikes.docs.map((doc) => doc.reference),
      _firestore.collection('likes').doc('${blockerId}_$blockedId'),
      _firestore.collection('likes').doc('${blockedId}_$blockerId'),
    };

    final likesBatch = _firestore.batch();
    for (final ref in likesDocsToDelete) {
      likesBatch.delete(ref);
    }
    await likesBatch.commit();
  }

  /// Unblocks a user by deleting the block document.
  Future<void> unblockUser({
    required String blockerId,
    required String blockedId,
  }) async {
    final blockId = '${blockerId}_$blockedId';
    await _firestore.collection('blocks').doc(blockId).delete();
  }

  /// Streams the list of user IDs that the current user has blocked or has been blocked by.
  Stream<List<String>> getBlockedUsersStream(String blockerId) {
    if (blockerId.trim().isEmpty) return Stream.value(const []);
    return _firestore
        .collection('blocks')
        .where(
          Filter.or(
            Filter('blockerId', isEqualTo: blockerId),
            Filter('blockedId', isEqualTo: blockerId),
          ),
        )
        .snapshots()
        .map(
          (snap) => snap.docs.map((doc) {
            final data = doc.data();
            final bId = data['blockerId'] as String;
            final blId = data['blockedId'] as String;
            return bId == blockerId ? blId : bId;
          }).toList(),
        );
  }

  /// Streams the list of user IDs explicitly blocked by this blocker.
  Stream<List<String>> getExplicitlyBlockedByMeStream(String blockerId) {
    if (blockerId.trim().isEmpty) return Stream.value(const []);
    return _firestore
        .collection('blocks')
        .where('blockerId', isEqualTo: blockerId)
        .snapshots()
        .map(
          (snap) => snap.docs
              .map((doc) => doc.data()['blockedId'] as String)
              .toList(),
        );
  }
}

@riverpod
BlockService blockService(BlockServiceRef ref) {
  return BlockService(FirebaseFirestore.instance);
}

@riverpod
Stream<List<String>> blockedUsersStream(
  BlockedUsersStreamRef ref, {
  required String currentUserId,
}) {
  ref.keepAlive(); // Prevent re-subscribing on tab switches
  final service = ref.watch(blockServiceProvider);
  return service.getBlockedUsersStream(currentUserId);
}
