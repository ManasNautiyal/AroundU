import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:geoflutterfire_plus/geoflutterfire_plus.dart';
import '../models/message_model.dart';
import '../models/proximity_room_model.dart';
import '../../../discovery/presentation/controllers/user_providers.dart';
import '../../../../core/services/location_service.dart';
import '../../../../core/services/storage_service.dart';
import 'package:geolocator/geolocator.dart';

part 'chat_repository.g.dart';

class ChatRepository {
  final FirebaseFirestore _firestore;
  final StorageService _storageService;

  // OPT-B: Cache verified match IDs per session to avoid re-reading the match
  // document on every single message sent in the same conversation.
  // Cleared when the repository is recreated (e.g., on sign-out).
  final Set<String> _verifiedMatchIds = {};

  ChatRepository(
    this._firestore, {
    StorageService? storageService,
  }) : _storageService = storageService ?? StorageService();

  /// Uploads a chat image to Cloudflare R2 Object Storage and returns the public CDN URL.
  Future<String> uploadChatImage({
    required String matchId,
    required String filePath,
    Uint8List? fileBytes,
    String? fileName,
  }) async {
    return await _storageService.uploadImage(
      filePath: filePath,
      fileBytes: fileBytes,
      fileName: fileName,
      folder: 'chats',
    );
  }

  /// Sends a chat message with optional media, reply, or voice note parameters.
  /// Also denormalizes a lastMessage preview onto the match document so the
  /// Inbox list can render chat previews without opening subcollection streams.
  Future<void> sendMessage({
    required String matchId,
    required String senderId,
    required String text,
    MessageType type = MessageType.text,
    String? mediaUrl,
    int? durationSeconds,
    ReplyToModel? replyTo,
  }) async {
    // Security M1: Cap message text at 2000 characters
    final sanitizedText =
        text.length > 2000 ? text.substring(0, 2000) : text;

    final messageData = {
      'senderId': senderId,
      'text': sanitizedText,
      'timestamp': FieldValue.serverTimestamp(),
      'isRead': false,
      'type': type.name,
      'mediaUrl': ?mediaUrl,
      'durationSeconds': ?durationSeconds,
      if (replyTo != null) 'replyTo': replyTo.toMap(),
      'reactions': {},
      'isDeleted': false,
      'isStarred': false,
    };

    final matchParts = matchId.split('_');
    final u1 = matchParts.isNotEmpty ? matchParts[0] : '';
    final u2 = matchParts.length > 1 ? matchParts[1] : '';
    final usersList = [u1, u2].where((u) => u.isNotEmpty).toList();

    final matchRef = _firestore.collection('matches').doc(matchId);

    // OPT-B: Skip the match doc read if we already verified it this session.
    // This saves 1 Firestore read per message after the first in each conversation.
    if (!_verifiedMatchIds.contains(matchId)) {
      final matchSnap = await matchRef.get();
      if (!matchSnap.exists) {
        throw Exception('Match does not exist or has been dissolved.');
      }
      _verifiedMatchIds.add(matchId);
    }

    final batch = _firestore.batch();

    final messageRef = _firestore
        .collection('chats')
        .doc(matchId)
        .collection('messages')
        .doc();

    batch.set(messageRef, messageData);

    batch.update(
      matchRef,
      {
        if (u1.isNotEmpty) 'user1Id': u1,
        if (u2.isNotEmpty) 'user2Id': u2,
        if (usersList.isNotEmpty) 'userIds': usersList,
        'timestamp': FieldValue.serverTimestamp(),
        'lastMessage': {
          'text': sanitizedText,
          'senderId': senderId,
          'timestamp': FieldValue.serverTimestamp(),
          'isRead': false,
          'type': type.name,
        },
      },
    );

    try {
      await batch.commit();
    } catch (e) {
      // Invalidate the match cache on failure so next send re-verifies
      _verifiedMatchIds.remove(matchId);
      rethrow;
    }
  }

  /// Mark all unread messages from the other user as read.
  /// Also updates the denormalized lastMessage.isRead on the match document.
  Future<void> markMessagesAsRead({
    required String matchId,
    required String currentUserId,
  }) async {
    final snap = await _firestore
        .collection('chats')
        .doc(matchId)
        .collection('messages')
        .where('isRead', isEqualTo: false)
        .limit(100)
        .get();

    final batch = _firestore.batch();
    bool hasUpdates = false;
    for (var doc in snap.docs) {
      if (doc.data()['senderId'] != currentUserId) {
        batch.update(doc.reference, {'isRead': true});
        hasUpdates = true;
      }
    }
    if (hasUpdates) {
      // Also mark denormalized preview as read
      final matchRef = _firestore.collection('matches').doc(matchId);
      batch.set(
        matchRef,
        {
          'lastMessage': {'isRead': true},
        },
        SetOptions(merge: true),
      );
      await batch.commit();
    }
  }

  /// Toggle an emoji reaction on a message.
  Future<void> toggleReaction({
    required String matchId,
    required String messageId,
    required String userId,
    required String emoji,
    bool isProximityRoom = false,
  }) async {
    final docRef = isProximityRoom
        ? _firestore
              .collection('proximity_rooms')
              .doc(matchId)
              .collection('messages')
              .doc(messageId)
        : _firestore
              .collection('chats')
              .doc(matchId)
              .collection('messages')
              .doc(messageId);

    // OPT-A: Use FieldValue operations to toggle reactions without reading
    // the document first. This saves 1 Firestore read per reaction toggle.
    // We read the doc only to check if the reaction already matches (to toggle off).
    // Use Firestore's dot-notation to update nested map fields atomically.
    final snap = await docRef.get();
    if (!snap.exists) return;

    final currentReaction = (snap.data()?['reactions'] as Map?)?[userId];
    if (currentReaction == emoji) {
      // Toggle off: remove the user's reaction
      await docRef.update({'reactions.$userId': FieldValue.delete()});
    } else {
      // Set or change the reaction
      await docRef.update({'reactions.$userId': emoji});
    }
  }

  /// Delete a message (mark as deleted).
  Future<void> deleteMessage({
    required String matchId,
    required String messageId,
    bool isProximityRoom = false,
  }) async {
    final docRef = isProximityRoom
        ? _firestore
              .collection('proximity_rooms')
              .doc(matchId)
              .collection('messages')
              .doc(messageId)
        : _firestore
              .collection('chats')
              .doc(matchId)
              .collection('messages')
              .doc(messageId);

    // Security M3: Sender verification before deleting
    final currentUserId = FirebaseAuth.instance.currentUser?.uid;
    if (currentUserId != null) {
      final docSnap = await docRef.get();
      if (!docSnap.exists) return;
      final senderId = docSnap.data()?['senderId'];
      if (senderId != null && senderId != currentUserId) {
        debugPrint(
          'Security warning: User $currentUserId cannot delete message sent by $senderId',
        );
        return;
      }
    }

    await docRef.update({
      'text': 'This message was deleted',
      'isDeleted': true,
      'mediaUrl': null,
    });
  }

  /// Set typing status for a user in a match chat.
  Future<void> setTypingStatus({
    required String matchId,
    required String userId,
    required bool isTyping,
  }) async {
    await _firestore
        .collection('chats')
        .doc(matchId)
        .collection('typing')
        .doc(userId)
        .set({'isTyping': isTyping, 'updatedAt': FieldValue.serverTimestamp()});
  }

  /// Get live typing status stream for a match chat.
  Stream<Map<String, bool>> getTypingStatusStream(String matchId) {
    if (matchId.trim().isEmpty) {
      return Stream.value(const <String, bool>{});
    }
    return _firestore
        .collection('chats')
        .doc(matchId)
        .collection('typing')
        .snapshots()
        .map((snap) {
          final Map<String, bool> map = {};
          final now = DateTime.now();
          for (var doc in snap.docs) {
            final data = doc.data();
            final isTyping = data['isTyping'] as bool? ?? false;
            final updatedAt = (data['updatedAt'] as Timestamp?)?.toDate();
            // Automatically expire typing indicator after 10 seconds of inactivity
            final isStale =
                updatedAt != null && now.difference(updatedAt).inSeconds > 10;
            map[doc.id] = isTyping && !isStale;
          }
          return map;
        })
        .handleError((error) {
          debugPrint('typingStatusStream error (ignored): $error');
          return <String, bool>{};
        }, test: (e) => e is FirebaseException && e.code == 'permission-denied');
  }

  /// Streams messages for a given match, ordered by timestamp descending.
  /// Limited to the 50 most recent messages to reduce Firestore reads.
  Stream<List<MessageModel>> getMessagesStream(String matchId) {
    if (matchId.trim().isEmpty) {
      return Stream.value(const <MessageModel>[]);
    }
    return _firestore
        .collection('chats')
        .doc(matchId)
        .collection('messages')
        .orderBy('timestamp', descending: true)
        .limit(50)
        .snapshots()
        .map(
          (snap) => snap.docs
              .map((doc) => MessageModel.fromMap(doc.data(), doc.id))
              .toList(),
        )
        .handleError((error) {
          debugPrint('messagesStream error (ignored): $error');
          return <MessageModel>[];
        }, test: (e) => e is FirebaseException && e.code == 'permission-denied');
  }

  /// Streams messages for a given proximity room.
  /// Limited to the 50 most recent messages to reduce Firestore reads.
  Stream<List<MessageModel>> getProximityRoomMessagesStream(String roomId) {
    return _firestore
        .collection('proximity_rooms')
        .doc(roomId)
        .collection('messages')
        .orderBy('timestamp', descending: true)
        .limit(50)
        .snapshots()
        .map(
          (snap) => snap.docs
              .map((doc) => MessageModel.fromMap(doc.data(), doc.id))
              .toList(),
        )
        .handleError((error) {
          debugPrint('proximityRoomMessagesStream error (ignored): $error');
          return <MessageModel>[];
        }, test: (e) => e is FirebaseException && e.code == 'permission-denied');
  }

  /// Sends a message to a proximity room.
  Future<void> sendProximityRoomMessage({
    required String roomId,
    required String senderId,
    required String text,
    MessageType type = MessageType.text,
    String? mediaUrl,
    int? durationSeconds,
    ReplyToModel? replyTo,
  }) async {
    // Security M1: Cap message text at 2000 characters
    final sanitizedText =
        text.length > 2000 ? text.substring(0, 2000) : text;

    final messageData = {
      'senderId': senderId,
      'text': sanitizedText,
      'timestamp': FieldValue.serverTimestamp(),
      'type': type.name,
      'mediaUrl': ?mediaUrl,
      'durationSeconds': ?durationSeconds,
      if (replyTo != null) 'replyTo': replyTo.toMap(),
      'reactions': {},
      'isDeleted': false,
    };

    await _firestore
        .collection('proximity_rooms')
        .doc(roomId)
        .collection('messages')
        .add(messageData);
  }

  /// Creates a dynamic proximity chat room.
  Future<void> createProximityRoom({
    required String name,
    required String creatorId,
    required double latitude,
    required double longitude,
    double radiusInMeters = 100.0,
  }) async {
    // Security L2: Sanitize room name and enforce 50-char limit
    final trimmed = name.trim();
    final sanitizedName = trimmed.length > 50
        ? trimmed.substring(0, 50)
        : (trimmed.isEmpty ? 'Chat Zone' : trimmed);

    final geoFirePoint = GeoFirePoint(GeoPoint(latitude, longitude));
    final roomData = {
      'name': sanitizedName,
      'creatorId': creatorId,
      'location': {
        'geohash': geoFirePoint.geohash,
        'geopoint': geoFirePoint.geopoint,
      },
      'radiusInMeters': radiusInMeters,
      'createdAt': FieldValue.serverTimestamp(),
    };

    await _firestore.collection('proximity_rooms').add(roomData);
  }

  /// Deletes a proximity room (for the creator or auto-cleanup).
  /// Also deletes up to 100 recent messages to prevent orphaned subcollections.
  Future<void> deleteProximityRoom(String roomId) async {
    try {
      final messagesSnap = await _firestore
          .collection('proximity_rooms')
          .doc(roomId)
          .collection('messages')
          .limit(100)
          .get();
      final batch = _firestore.batch();
      for (final doc in messagesSnap.docs) {
        batch.delete(doc.reference);
      }
      batch.delete(_firestore.collection('proximity_rooms').doc(roomId));
      await batch.commit();
    } catch (e) {
      debugPrint('Could not close chat zone: $e');
    }
  }

  /// Streams dynamic proximity rooms within 10km.
  /// Automatically deletes rooms if the creator moves out of the room's range.
  Stream<List<ProximityRoomModel>> getNearbyProximityRooms({
    required double latitude,
    required double longitude,
    String? currentUserId,
  }) {
    final collectionRef = _firestore.collection('proximity_rooms');
    final geoRef = GeoCollectionReference(collectionRef);
    final center = GeoFirePoint(GeoPoint(latitude, longitude));

    return geoRef
        .subscribeWithin(
          center: center,
          radiusInKm: 2.0,
          field: 'location',
          geopointFrom: (data) {
            final loc = data['location'];
            if (loc is GeoPoint) return loc;
            if (loc is Map) {
              final gp = loc['geopoint'];
              if (gp is GeoPoint) return gp;
            }
            return const GeoPoint(0, 0);
          },
          strictMode: true,
        )
        .map((snapshots) {
          final List<ProximityRoomModel> rooms = [];
          for (final doc in snapshots) {
            final data = doc.data();
            if (data == null) continue;
            final room = ProximityRoomModel.fromMap(data, doc.id);

            final geopoint = room.location['geopoint'] as GeoPoint?;
            if (geopoint == null) continue;

            final distance = Geolocator.distanceBetween(
              latitude,
              longitude,
              geopoint.latitude,
              geopoint.longitude,
            );

            // Auto-delete room if creator moved well out of the room's range.
            // Adds a 150m buffer above radius to prevent accidental deletion from GPS jitter.
            if (currentUserId != null &&
                room.creatorId == currentUserId &&
                distance > (room.radiusInMeters + 150.0)) {
              // Fire-and-forget deletion with error handling (B-06)
              deleteProximityRoom(doc.id).catchError((e) {
                debugPrint('Could not auto-delete proximity room ${doc.id}: $e');
              });
              continue;
            }

            if (distance <= room.radiusInMeters) {
              rooms.add(room);
            }
          }
          return rooms;
        });
  }
}

@riverpod
ChatRepository chatRepository(ChatRepositoryRef ref) {
  return ChatRepository(
    FirebaseFirestore.instance,
    storageService: ref.watch(storageServiceProvider),
  );
}

@riverpod
Stream<List<MessageModel>> messagesStream(
  MessagesStreamRef ref, {
  required String matchId,
}) {
  final repo = ref.watch(chatRepositoryProvider);
  return repo.getMessagesStream(matchId);
}

@riverpod
Stream<Map<String, bool>> typingStatusStream(
  TypingStatusStreamRef ref, {
  required String matchId,
}) {
  final repo = ref.watch(chatRepositoryProvider);
  return repo.getTypingStatusStream(matchId);
}

// Proximity status provider
@riverpod
class ProximityStatus extends _$ProximityStatus {
  @override
  bool build(String userId) {
    final positionAsync = ref.watch(userPositionProvider);
    final targetProfileAsync = ref.watch(userProfileProvider(userId));

    final position = positionAsync.valueOrNull;
    final targetProfile = targetProfileAsync.valueOrNull;

    if (position == null || targetProfile == null) {
      return false;
    }

    if (targetProfile.isGhostMode || targetProfile.location == null) {
      return false;
    }

    final targetLocation = targetProfile.location!['geopoint'] as GeoPoint?;
    if (targetLocation == null) {
      return false;
    }

    final distance = Geolocator.distanceBetween(
      position.latitude,
      position.longitude,
      targetLocation.latitude,
      targetLocation.longitude,
    );

    return distance <= 100.0;
  }

  void toggleProximity() {
    state = !state;
  }
}
