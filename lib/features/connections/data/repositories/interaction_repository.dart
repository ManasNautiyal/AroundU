import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import 'package:riverpod_annotation/riverpod_annotation.dart';
import '../models/interaction_model.dart';
import '../models/message_request_model.dart';

part 'interaction_repository.g.dart';

class InteractionRepository {
  final FirebaseFirestore _firestore;

  InteractionRepository(this._firestore);

  /// Sends a Like. Returns true if a mutual match occurred.
  Future<bool> sendLike({
    required String currentUserId,
    required String targetUserId,
  }) async {
    // Security: Prevent self-liking and invalid IDs
    if (currentUserId == targetUserId ||
        currentUserId.trim().isEmpty ||
        targetUserId.trim().isEmpty) {
      debugPrint(
        'Security warning: Invalid sendLike parameters ($currentUserId -> $targetUserId)',
      );
      return false;
    }

    // Safety: Prevent interactions if either user has blocked the other
    try {
      final blocks = await Future.wait([
        _firestore.collection('blocks').doc('${currentUserId}_$targetUserId').get(),
        _firestore.collection('blocks').doc('${targetUserId}_$currentUserId').get(),
      ]);
      if (blocks.any((b) => b.exists)) {
        debugPrint('Interaction blocked between $currentUserId and $targetUserId');
        return false;
      }
    } catch (e) {
      debugPrint('[sendLike] Block check error (ignored): $e');
    }

    // 1. Write Like
    final likeRef = _firestore
        .collection('likes')
        .doc('${currentUserId}_$targetUserId');
    await likeRef.set({
      'senderId': currentUserId,
      'receiverId': targetUserId,
      'timestamp': FieldValue.serverTimestamp(),
    });

    // Note: likesCount increment is handled safely by the onLikeCreated Cloud Function trigger
    // to prevent client-side tampering and maintain data integrity.

    // 2. Check if mutual like exists
    try {
      final mutualLikeDoc = await _firestore
          .collection('likes')
          .doc('${targetUserId}_$currentUserId')
          .get();
      if (mutualLikeDoc.exists) {
        // Create Match (B-02: guard against duplicate match documents)
        final matchId = currentUserId.compareTo(targetUserId) < 0
            ? '${currentUserId}_$targetUserId'
            : '${targetUserId}_$currentUserId';

        final matchRef = _firestore.collection('matches').doc(matchId);
        final existingMatch = await matchRef.get();
        if (!existingMatch.exists) {
          await matchRef.set({
            'user1Id': currentUserId,
            'user2Id': targetUserId,
            'userIds': [currentUserId, targetUserId],
            'timestamp': FieldValue.serverTimestamp(),
          });
        }
        return true;
      }
    } catch (e) {
      debugPrint('[sendLike] Mutual like check error (ignored): $e');
    }
    return false;
  }

  /// Streams mutual matches for the user
  Stream<List<MatchModel>> getMatchesStream(String currentUserId) {
    if (currentUserId.trim().isEmpty) {
      return Stream.value(const []);
    }
    return _firestore
        .collection('matches')
        .where('userIds', arrayContains: currentUserId)
        .snapshots()
        .map((snap) {
          final list = snap.docs
              .map((d) => MatchModel.fromMap(d.data(), d.id))
              .toList();
          list.sort((a, b) => b.timestamp.compareTo(a.timestamp));
          return list;
        })
        .handleError((error) {
          debugPrint('matchesStream error (ignored): $error');
          return <MatchModel>[];
        }, test: (e) => e is FirebaseException && e.code == 'permission-denied');
  }

  /// Sends a connection request with an intro message note.
  Future<void> sendConnectionRequest({
    required String currentUserId,
    required String targetUserId,
    required String introMessage,
  }) async {
    // Security: Prevent self-requests and empty IDs
    if (currentUserId == targetUserId ||
        currentUserId.trim().isEmpty ||
        targetUserId.trim().isEmpty) {
      throw ArgumentError('Cannot send a connection request to yourself.');
    }

    // Security M1: Cap intro message at 500 characters
    final trimmedIntro = introMessage.trim();
    final sanitizedIntro = trimmedIntro.length > 500
        ? trimmedIntro.substring(0, 500)
        : trimmedIntro;
    if (sanitizedIntro.isEmpty) {
      throw ArgumentError('Intro message cannot be empty.');
    }

    // Safety: Prevent interactions if either user has blocked the other
    try {
      final blocks = await Future.wait([
        _firestore.collection('blocks').doc('${currentUserId}_$targetUserId').get(),
        _firestore.collection('blocks').doc('${targetUserId}_$currentUserId').get(),
      ]);
      if (blocks.any((b) => b.exists)) {
        throw Exception('Cannot send connection request to this user.');
      }
    } catch (e) {
      if (e.toString().contains('Cannot send connection request')) rethrow;
      debugPrint('[sendConnectionRequest] Block check error (ignored): $e');
    }

    final requestId = '${currentUserId}_$targetUserId';
    final docRef = _firestore.collection('connection_requests').doc(requestId);
    try {
      final existing = await docRef.get();
      if (existing.exists) {
        throw Exception("You've already sent a text request to this person.");
      }
    } on FirebaseException catch (e) {
      // If the document does not exist yet on the server, security rules that
      // reference resource.data evaluate to false / permission-denied on missing doc.
      // We catch this so the request can proceed with the set() write.
      if (e.code != 'permission-denied') {
        debugPrint('[sendConnectionRequest] Pre-check get error: $e');
      }
    }
    await docRef.set({
      'senderId': currentUserId,
      'receiverId': targetUserId,
      'introMessage': sanitizedIntro,
      'timestamp': FieldValue.serverTimestamp(),
    });
  }

  /// Streams incoming and outgoing connection requests.
  Stream<List<MessageRequestModel>> getConnectionRequestsStream(
    String currentUserId,
  ) {
    if (currentUserId.trim().isEmpty) {
      return Stream.value(const []);
    }

    final controller = StreamController<List<MessageRequestModel>>.broadcast();
    List<MessageRequestModel> incomingList = [];
    List<MessageRequestModel> outgoingList = [];

    void emitCombined() {
      if (controller.isClosed) return;
      final Map<String, MessageRequestModel> requestMap = {};
      for (final req in incomingList) {
        requestMap[req.id] = req;
      }
      for (final req in outgoingList) {
        requestMap[req.id] = req;
      }
      final combined = requestMap.values.toList();
      combined.sort((a, b) => b.timestamp.compareTo(a.timestamp));
      controller.add(combined);
    }

    StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? subIncoming;
    StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? subOutgoing;

    controller.onListen = () {
      subIncoming = _firestore
          .collection('connection_requests')
          .where('receiverId', isEqualTo: currentUserId)
          .snapshots()
          .listen(
            (snap) {
              incomingList = snap.docs
                  .map((d) => MessageRequestModel.fromMap(d.data(), d.id))
                  .toList();
              emitCombined();
            },
            onError: (err) {
              debugPrint('incomingConnectionRequests error: $err');
              emitCombined();
            },
          );

      subOutgoing = _firestore
          .collection('connection_requests')
          .where('senderId', isEqualTo: currentUserId)
          .snapshots()
          .listen(
            (snap) {
              outgoingList = snap.docs
                  .map((d) => MessageRequestModel.fromMap(d.data(), d.id))
                  .toList();
              emitCombined();
            },
            onError: (err) {
              debugPrint('outgoingConnectionRequests error: $err');
              emitCombined();
            },
          );
    };

    controller.onCancel = () async {
      // B-04: Cancel subscriptions BEFORE closing the controller to prevent
      // "sink is closed" errors from in-flight emissions.
      await subIncoming?.cancel();
      await subOutgoing?.cancel();
      if (!controller.isClosed) controller.close();
    };

    return controller.stream;
  }

  /// Accepts a connection request: creates a match, writes the first chat message, and deletes the request.
  Future<void> acceptConnectionRequest(MessageRequestModel request) async {
    final u1 = request.senderId.compareTo(request.receiverId) < 0
        ? request.senderId
        : request.receiverId;
    final u2 = request.senderId.compareTo(request.receiverId) < 0
        ? request.receiverId
        : request.senderId;
    final matchId = '${u1}_$u2';

    final introText = request.introMessage.trim().isNotEmpty
        ? request.introMessage.trim()
        : 'Connected!';

    // 1. Create match first (B-03: use merge to guard against duplicate writes)
    final matchRef = _firestore.collection('matches').doc(matchId);
    await matchRef.set({
      'user1Id': u1,
      'user2Id': u2,
      'userIds': [u1, u2],
      'timestamp': FieldValue.serverTimestamp(),
      'lastMessage': {
        'text': introText,
        'senderId': request.senderId,
        'timestamp': FieldValue.serverTimestamp(),
        'isRead': false,
        'type': 'text',
      },
    }, SetOptions(merge: true));

    // 2. Add intro message as first chat message and delete connection request
    final batch = _firestore.batch();

    final messageRef = _firestore
        .collection('chats')
        .doc(matchId)
        .collection('messages')
        .doc();
    batch.set(messageRef, {
      'senderId': request.senderId,
      'text': introText,
      'timestamp': FieldValue.serverTimestamp(),
      'isRead': false,
      'type': 'text',
      'reactions': {},
      'isDeleted': false,
      'isStarred': false,
    });

    // 3. Delete connection request
    final requestRef = _firestore
        .collection('connection_requests')
        .doc(request.id);
    batch.delete(requestRef);

    // Also clean up reverse request if one exists between the pair
    final reverseRequestId = '${request.receiverId}_${request.senderId}';
    final reverseRef = _firestore
        .collection('connection_requests')
        .doc(reverseRequestId);
    batch.delete(reverseRef);

    await batch.commit();
  }

  /// Declines a connection request: deletes the request.
  Future<void> declineConnectionRequest(String requestId) async {
    await _firestore.collection('connection_requests').doc(requestId).delete();
  }

  /// Unlikes a user.
  Future<void> unlikeUser({
    required String currentUserId,
    required String targetUserId,
  }) async {
    final likeRef = _firestore
        .collection('likes')
        .doc('${currentUserId}_$targetUserId');
    // B-12: Log errors rather than silently swallowing them
    await likeRef.delete().catchError((e) {
      debugPrint('[unlikeUser] Failed to delete like doc: $e');
    });

    // Also delete the match if it exists
    final matchId = currentUserId.compareTo(targetUserId) < 0
        ? '${currentUserId}_$targetUserId'
        : '${targetUserId}_$currentUserId';
    await _firestore
        .collection('matches')
        .doc(matchId)
        .delete()
        .catchError((e) {
      debugPrint('[unlikeUser] Failed to delete match doc: $e');
    });
  }

  /// Streams received likes for a user.
  Stream<List<InteractionModel>> getReceivedLikesStream(String userId) {
    if (userId.trim().isEmpty) {
      return Stream.value(const []);
    }
    return _firestore
        .collection('likes')
        .where('receiverId', isEqualTo: userId)
        .snapshots()
        .map(
          (snap) => snap.docs
              .map((d) => InteractionModel.fromMap(d.data(), d.id))
              .toList(),
        )
        .handleError((error) {
          debugPrint('receivedLikesStream error (ignored): $error');
          return <InteractionModel>[];
        }, test: (e) => e is FirebaseException && e.code == 'permission-denied');
  }

  /// Streams sent likes by a user.
  Stream<List<InteractionModel>> getSentLikesStream(String userId) {
    if (userId.trim().isEmpty) {
      return Stream.value(const []);
    }
    return _firestore
        .collection('likes')
        .where('senderId', isEqualTo: userId)
        .snapshots()
        .map(
          (snap) => snap.docs
              .map((d) => InteractionModel.fromMap(d.data(), d.id))
              .toList(),
        )
        .handleError((error) {
          debugPrint('sentLikesStream error (ignored): $error');
          return <InteractionModel>[];
        }, test: (e) => e is FirebaseException && e.code == 'permission-denied');
  }

  /// Streams the total number of matches (connects) for any user.
  /// Derives from getMatchesStream to avoid a redundant Firestore listener.
  Stream<int> userConnectsCountStream(String userId) {
    if (userId.trim().isEmpty) {
      return Stream.value(0);
    }
    return getMatchesStream(userId).map((matches) => matches.length);
  }

  /// Deletes all likes sent by this user AND all likes received by this user.
  /// (Decrements on target users' likesCount are automatically handled by the onLikeDeleted Cloud Function).
  /// Also cleans up connection requests sent and received, plus matches.
  Future<void> removeAllUserLikesAndLiked(String userId) async {
    // 1. Sent likes (where senderId == userId)
    // Deleting the like doc triggers onLikeDeleted Cloud Function to decrement receiver likesCount safely.
    try {
      final sentLikesSnap = await _firestore
          .collection('likes')
          .where('senderId', isEqualTo: userId)
          .get();

      for (final doc in sentLikesSnap.docs) {
        await doc.reference.delete().catchError((_) {});
      }
    } catch (_) {}

    // 2. Received likes (where receiverId == userId)
    try {
      final receivedLikesSnap = await _firestore
          .collection('likes')
          .where('receiverId', isEqualTo: userId)
          .get();

      for (final doc in receivedLikesSnap.docs) {
        await doc.reference.delete().catchError((_) {});
      }
    } catch (_) {}

    // 3. Sent connection requests
    try {
      final sentReqSnap = await _firestore
          .collection('connection_requests')
          .where('senderId', isEqualTo: userId)
          .get();
      for (final doc in sentReqSnap.docs) {
        await doc.reference.delete().catchError((_) {});
      }
    } catch (_) {}

    // 4. Received connection requests
    try {
      final receivedReqSnap = await _firestore
          .collection('connection_requests')
          .where('receiverId', isEqualTo: userId)
          .get();
      for (final doc in receivedReqSnap.docs) {
        await doc.reference.delete().catchError((_) {});
      }
    } catch (_) {}

    // 5. Matches involving this user (full recursive chat/message purge is finalized by onUserDeleted Cloud Function)
    try {
      final matchesSnap = await _firestore
          .collection('matches')
          .where('userIds', arrayContains: userId)
          .get();
      for (final doc in matchesSnap.docs) {
        await doc.reference.delete().catchError((_) {});
      }
    } catch (_) {}
  }
}

@riverpod
InteractionRepository interactionRepository(InteractionRepositoryRef ref) {
  return InteractionRepository(FirebaseFirestore.instance);
}

@riverpod
Stream<List<MatchModel>> matchesStream(
  MatchesStreamRef ref, {
  required String currentUserId,
}) {
  ref.keepAlive(); // Prevent re-subscribing on tab switches
  final repo = ref.watch(interactionRepositoryProvider);
  return repo.getMatchesStream(currentUserId);
}

@riverpod
Stream<List<MessageRequestModel>> connectionRequestsStream(
  ConnectionRequestsStreamRef ref, {
  required String currentUserId,
}) {
  ref.keepAlive(); // Prevent re-subscribing on tab switches
  final repo = ref.watch(interactionRepositoryProvider);
  return repo.getConnectionRequestsStream(currentUserId);
}

@riverpod
Stream<List<InteractionModel>> receivedLikesStream(
  ReceivedLikesStreamRef ref, {
  required String currentUserId,
}) {
  ref.keepAlive(); // Prevent re-subscribing on tab switches
  final repo = ref.watch(interactionRepositoryProvider);
  return repo.getReceivedLikesStream(currentUserId);
}

@riverpod
Stream<List<InteractionModel>> sentLikesStream(
  SentLikesStreamRef ref, {
  required String currentUserId,
}) {
  // OPT-D: Use keepAlive with auto-dispose timer instead of permanent keepAlive.
  // The "Liked" tab is rarely viewed — no need for a permanent Firestore listener.
  // Auto-disposes after 2 minutes of no watchers (tab switch away).
  final link = ref.keepAlive();
  Timer? timer;
  ref.onDispose(() => timer?.cancel());
  ref.onCancel(() {
    timer = Timer(const Duration(minutes: 2), () => link.close());
  });
  ref.onResume(() => timer?.cancel());

  final repo = ref.watch(interactionRepositoryProvider);
  return repo.getSentLikesStream(currentUserId);
}

@riverpod
Stream<int> userConnectsCount(
  UserConnectsCountRef ref, {
  required String userId,
}) {
  final repo = ref.watch(interactionRepositoryProvider);
  return repo.userConnectsCountStream(userId);
}

/// Helper function to combine two streams cleanly without race conditions or missing updates.
Stream<R> combineLatest2<T1, T2, R>(
  Stream<T1> stream1,
  Stream<T2> stream2,
  R Function(T1 a, T2 b) combiner,
) {
  late StreamController<R> controller;
  T1? last1;
  T2? last2;
  bool has1 = false;
  bool has2 = false;

  StreamSubscription<T1>? sub1;
  StreamSubscription<T2>? sub2;

  controller = StreamController<R>(
    onListen: () {
      sub1 = stream1.listen(
        (val1) {
          last1 = val1;
          has1 = true;
          if (has2 && !controller.isClosed) {
            controller.add(combiner(last1 as T1, last2 as T2));
          }
        },
        onError: (err, stack) {
          if (!controller.isClosed) controller.addError(err, stack);
        },
      );

      sub2 = stream2.listen(
        (val2) {
          last2 = val2;
          has2 = true;
          if (has1 && !controller.isClosed) {
            controller.add(combiner(last1 as T1, last2 as T2));
          }
        },
        onError: (err, stack) {
          if (!controller.isClosed) controller.addError(err, stack);
        },
      );
    },
    onCancel: () async {
      await sub1?.cancel();
      await sub2?.cancel();
    },
  );

  return controller.stream;
}
