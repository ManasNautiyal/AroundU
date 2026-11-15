const functions = require("firebase-functions");
const admin = require("firebase-admin");

admin.initializeApp();
const db = admin.firestore();
const storage = admin.storage();

/**
 * Helper to delete an array of Firestore document references in safe batches (max 400 per batch).
 */
async function deleteInBatches(refs) {
  const chunkSize = 400;
  for (let i = 0; i < refs.length; i += chunkSize) {
    const chunk = refs.slice(i, i + chunkSize);
    const batch = db.batch();
    chunk.forEach((ref) => batch.delete(ref));
    await batch.commit();
  }
}

/**
 * Triggered automatically whenever a user is deleted from Firebase Authentication
 * (e.g., deleted via the Firebase Console 'Authentication' tab, Admin SDK, or in-app delete).
 *
 * Completely deletes the user document, ALL nested subcollections, and all associated
 * relational data across Firestore collections and Firebase Storage.
 */
exports.onUserDeleted = functions.auth.user().onDelete(async (user) => {
  const uid = user.uid;
  console.log(`[onUserDeleted] User ${uid} was deleted from Authentication. Starting comprehensive cleanup...`);

  try {
    // 1. Recursively delete the user's document and ALL nested subcollections
    // (e.g., /users/{uid} and any nested collections under it)
    const userDocRef = db.collection("users").doc(uid);
    await db.recursiveDelete(userDocRef);
    console.log(`[onUserDeleted] Deleted /users/${uid} and all nested subcollections.`);

    // 2. Clean up Likes (where user was sender or receiver)
    const [sentLikes, receivedLikes] = await Promise.all([
      db.collection("likes").where("senderId", "==", uid).get(),
      db.collection("likes").where("receiverId", "==", uid).get(),
    ]);

    const likeDocsToDelete = new Map();
    sentLikes.docs.forEach((doc) => likeDocsToDelete.set(doc.id, doc.ref));
    receivedLikes.docs.forEach((doc) => likeDocsToDelete.set(doc.id, doc.ref));

    if (likeDocsToDelete.size > 0) {
      await deleteInBatches(Array.from(likeDocsToDelete.values()));
      console.log(`[onUserDeleted] Deleted ${likeDocsToDelete.size} like documents.`);
    }

    // 3. Clean up Connection Requests (where user was sender or receiver)
    const [sentRequests, receivedRequests] = await Promise.all([
      db.collection("connection_requests").where("senderId", "==", uid).get(),
      db.collection("connection_requests").where("receiverId", "==", uid).get(),
    ]);

    const reqDocsToDelete = new Map();
    sentRequests.docs.forEach((doc) => reqDocsToDelete.set(doc.id, doc.ref));
    receivedRequests.docs.forEach((doc) => reqDocsToDelete.set(doc.id, doc.ref));

    if (reqDocsToDelete.size > 0) {
      await deleteInBatches(Array.from(reqDocsToDelete.values()));
      console.log(`[onUserDeleted] Deleted ${reqDocsToDelete.size} connection request documents.`);
    }

    // 4. Clean up Matches & Associated Chat Rooms (including nested messages & typing subcollections)
    const matchesSnap = await db.collection("matches").where("userIds", "array-contains", uid).get();
    for (const matchDoc of matchesSnap.docs) {
      const matchId = matchDoc.id;
      // Recursively delete chat doc and all nested subcollections (/chats/{matchId}/messages, /typing, etc.)
      const chatDocRef = db.collection("chats").doc(matchId);
      await db.recursiveDelete(chatDocRef);
      // Delete the match document itself
      await matchDoc.ref.delete();
      console.log(`[onUserDeleted] Deleted match ${matchId} and its chat subcollections.`);
    }

    // 5. Clean up Blocks
    const [sentBlocks, receivedBlocks] = await Promise.all([
      db.collection("blocks").where("blockerId", "==", uid).get(),
      db.collection("blocks").where("blockedId", "==", uid).get(),
    ]);

    const blockDocsToDelete = new Map();
    sentBlocks.docs.forEach((doc) => blockDocsToDelete.set(doc.id, doc.ref));
    receivedBlocks.docs.forEach((doc) => blockDocsToDelete.set(doc.id, doc.ref));

    if (blockDocsToDelete.size > 0) {
      await deleteInBatches(Array.from(blockDocsToDelete.values()));
      console.log(`[onUserDeleted] Deleted ${blockDocsToDelete.size} block documents.`);
    }

    // 6. Clean up Proximity Rooms created by the user (and nested messages)
    const userRoomsSnap = await db.collection("proximity_rooms").where("creatorId", "==", uid).get();
    for (const roomDoc of userRoomsSnap.docs) {
      await db.recursiveDelete(roomDoc.ref);
      console.log(`[onUserDeleted] Deleted user proximity room ${roomDoc.id} and its nested messages.`);
    }

    // 7. Clean up Firebase Storage files under users/{uid}/ and profiles/{uid}/
    try {
      const bucket = storage.bucket();
      await Promise.allSettled([
        bucket.deleteFiles({ prefix: `users/${uid}/` }),
        bucket.deleteFiles({ prefix: `profiles/${uid}/` }),
      ]);
      console.log(`[onUserDeleted] Cleaned up Storage files under users/${uid}/ and profiles/${uid}/.`);
    } catch (storageErr) {
      console.warn(`[onUserDeleted] Note: Storage cleanup error (or no files found):`, storageErr.message);
    }

    // 8. Clean up Cloudflare R2 files under profiles/{uid}/
    if (process.env.R2_ACCOUNT_ID && process.env.R2_ACCESS_KEY_ID && process.env.R2_SECRET_ACCESS_KEY) {
      try {
        const { S3Client, ListObjectsV2Command, DeleteObjectsCommand } = require("@aws-sdk/client-s3");
        const s3 = new S3Client({
          region: "auto",
          endpoint: `https://${process.env.R2_ACCOUNT_ID}.r2.cloudflarestorage.com`,
          credentials: {
            accessKeyId: process.env.R2_ACCESS_KEY_ID,
            secretAccessKey: process.env.R2_SECRET_ACCESS_KEY,
          },
        });
        const bucketName = process.env.R2_BUCKET_NAME || "aroundu-media";
        const listCmd = new ListObjectsV2Command({
          Bucket: bucketName,
          Prefix: `profiles/${uid}/`,
        });
        const listRes = await s3.send(listCmd);
        if (listRes.Contents && listRes.Contents.length > 0) {
          const deleteCmd = new DeleteObjectsCommand({
            Bucket: bucketName,
            Delete: {
              Objects: listRes.Contents.map((obj) => ({ Key: obj.Key })),
            },
          });
          await s3.send(deleteCmd);
          console.log(`[onUserDeleted] Deleted ${listRes.Contents.length} Cloudflare R2 files for user ${uid}.`);
        }
      } catch (r2Err) {
        console.warn(`[onUserDeleted] Cloudflare R2 cleanup notice:`, r2Err.message);
      }
    }

    console.log(`[onUserDeleted] Successfully finished all data cleanup for user ${uid}.`);
  } catch (error) {
    console.error(`[onUserDeleted] Error cleaning up data for user ${uid}:`, error);
  }
});

/**
 * Triggered automatically when a new like is created.
 * Safely increments the receiver's likesCount in the trusted backend environment.
 */
exports.onLikeCreated = functions.firestore
  .document("likes/{likeId}")
  .onCreate(async (snap) => {
    const data = snap.data();
    if (!data || !data.receiverId) return null;
    const userRef = db.collection("users").doc(data.receiverId);
    try {
      await userRef.update({
        likesCount: admin.firestore.FieldValue.increment(1),
      });
      console.log(`[onLikeCreated] Incremented likesCount for ${data.receiverId}`);
    } catch (err) {
      console.error(`[onLikeCreated] Error incrementing likesCount for ${data.receiverId}:`, err);
    }
    return null;
  });

/**
 * Triggered automatically when a like is removed.
 * Safely decrements the receiver's likesCount without letting it fall below zero.
 */
exports.onLikeDeleted = functions.firestore
  .document("likes/{likeId}")
  .onDelete(async (snap) => {
    const data = snap.data();
    if (!data || !data.receiverId) return null;
    const userRef = db.collection("users").doc(data.receiverId);
    try {
      await db.runTransaction(async (transaction) => {
        const userDoc = await transaction.get(userRef);
        if (userDoc.exists) {
          const currentCount = userDoc.data().likesCount || 0;
          const newCount = Math.max(0, currentCount - 1);
          transaction.update(userRef, { likesCount: newCount });
        }
      });
      console.log(`[onLikeDeleted] Decremented likesCount for ${data.receiverId}`);
    } catch (err) {
      console.error(`[onLikeDeleted] Error decrementing likesCount for ${data.receiverId}:`, err);
    }
    return null;
  });

/**
 * Callable Cloud Function: getR2UploadUrl
 * Generates an S3-compatible presigned PUT URL for Cloudflare R2 object storage.
 * Eliminates all Google Cloud Storage egress fees ($0 egress on R2).
 *
 * Configured via environment variables:
 * - R2_ACCOUNT_ID
 * - R2_ACCESS_KEY_ID
 * - R2_SECRET_ACCESS_KEY
 * - R2_BUCKET_NAME (default: 'aroundu-media')
 * - R2_PUBLIC_DOMAIN (e.g. 'media.aroundu.app' or 'pub-<hash>.r2.dev')
 */
exports.getR2UploadUrl = functions.https.onCall(async (data, context) => {
  if (!context.auth) {
    throw new functions.https.HttpsError(
      "unauthenticated",
      "Authentication is required to request upload credentials."
    );
  }

  const accountId = process.env.R2_ACCOUNT_ID;
  const accessKeyId = process.env.R2_ACCESS_KEY_ID;
  const secretAccessKey = process.env.R2_SECRET_ACCESS_KEY;
  const bucketName = process.env.R2_BUCKET_NAME || "aroundu-media";
  const publicDomain = process.env.R2_PUBLIC_DOMAIN;

  // If R2 credentials are not set, inform client to use Firebase Storage fallback
  if (!accountId || !accessKeyId || !secretAccessKey) {
    return {
      storageProvider: "firebase_storage",
      message: "R2 credentials not configured. Use Firebase Storage fallback.",
    };
  }

  const uid = context.auth.uid;
  const folder = (data.folder || "profiles").replace(/[^a-zA-Z0-9_-]/g, "");
  const rawFileName = (data.fileName || `${Date.now()}.jpg`).replace(/[^a-zA-Z0-9_.-]/g, "");
  const key = `${folder}/${uid}/${rawFileName}`;
  const contentType = data.contentType || "image/jpeg";

  try {
    const { S3Client, PutObjectCommand } = require("@aws-sdk/client-s3");
    const { getSignedUrl } = require("@aws-sdk/s3-request-presigner");

    const s3 = new S3Client({
      region: "auto",
      endpoint: `https://${accountId}.r2.cloudflarestorage.com`,
      credentials: {
        accessKeyId: accessKeyId,
        secretAccessKey: secretAccessKey,
      },
    });

    const command = new PutObjectCommand({
      Bucket: bucketName,
      Key: key,
      ContentType: contentType,
    });

    // 10-minute expiry for upload window
    const uploadUrl = await getSignedUrl(s3, command, { expiresIn: 600 });
    const cleanDomain = publicDomain
      ? publicDomain.split("#")[0].trim().replace(/^https?:\/\//, "").replace(/\/+$/, "")
      : null;
    const publicUrl = cleanDomain
      ? `https://${cleanDomain}/${key}`
      : `https://${bucketName}.${accountId}.r2.cloudflarestorage.com/${key}`;

    return {
      storageProvider: "cloudflare_r2",
      uploadUrl,
      publicUrl,
      key,
    };
  } catch (error) {
    console.error("[getR2UploadUrl] Error generating presigned URL:", error);
    return {
      storageProvider: "firebase_storage",
      error: error.message,
    };
  }
});

/**
 * Triggered automatically when a proximity room document is deleted.
 * Recursively deletes any remaining messages subcollections to avoid orphaned documents.
 */
exports.onProximityRoomDeleted = functions.firestore
  .document("proximity_rooms/{roomId}")
  .onDelete(async (snap, context) => {
    const roomId = context.params.roomId;
    console.log(`[onProximityRoomDeleted] Proximity room ${roomId} deleted. Cleaning up messages...`);
    try {
      await db.recursiveDelete(snap.ref);
      console.log(`[onProximityRoomDeleted] Successfully cleaned up messages for room ${roomId}.`);
    } catch (err) {
      console.error(`[onProximityRoomDeleted] Error cleaning up messages for room ${roomId}:`, err);
    }
    return null;
  });

/**
 * Helper to fetch a target user's FCM token from their private account document.
 */
async function getUserFcmToken(userId) {
  try {
    const doc = await db.collection("users").doc(userId).collection("private").doc("account").get();
    if (doc.exists) {
      const data = doc.data();
      return (data && data.fcmToken) ? data.fcmToken : null;
    }
  } catch (err) {
    console.warn(`[getUserFcmToken] Failed to fetch token for ${userId}:`, err.message);
  }
  return null;
}

/**
 * Helper to get a user's display name from their public profile.
 */
async function getUserDisplayName(userId) {
  try {
    const doc = await db.collection("users").doc(userId).get();
    if (doc.exists) {
      const data = doc.data();
      return (data && data.name) ? data.name : "Someone";
    }
  } catch (err) {
    console.warn(`[getUserDisplayName] Failed to fetch name for ${userId}:`, err.message);
  }
  return "Someone";
}

/**
 * Helper to send an FCM notification with error handling for stale tokens.
 * Strict constraint: NO EMOJIS in title or body.
 */
async function sendPushNotification(targetUserId, { title, body, data }) {
  const token = await getUserFcmToken(targetUserId);
  if (!token) {
    console.log(`[sendPushNotification] No FCM token found for user ${targetUserId}. Skipping push.`);
    return null;
  }

  // Ensure title and body contain NO emojis
  const sanitizedTitle = (title || "").replace(/[\u{1F600}-\u{1F64F}\u{1F300}-\u{1F5FF}\u{1F680}-\u{1F6FF}\u{1F1E0}-\u{1F1FF}\u{2600}-\u{26FF}\u{2700}-\u{27BF}\u{FE00}-\u{FE0F}\u{1F900}-\u{1F9FF}\u{1FA00}-\u{1FA6F}\u{1FA70}-\u{1FAFF}]/gu, "").trim();
  const sanitizedBody = (body || "").replace(/[\u{1F600}-\u{1F64F}\u{1F300}-\u{1F5FF}\u{1F680}-\u{1F6FF}\u{1F1E0}-\u{1F1FF}\u{2600}-\u{26FF}\u{2700}-\u{27BF}\u{FE00}-\u{FE0F}\u{1F900}-\u{1F9FF}\u{1FA00}-\u{1FA6F}\u{1FA70}-\u{1FAFF}]/gu, "").trim();

  const message = {
    token: token,
    notification: {
      title: sanitizedTitle,
      body: sanitizedBody,
    },
    data: data || {},
    android: {
      priority: "high",
      notification: {
        channelId: "aroundu_interactions",
        sound: "default",
        priority: "max",
      },
    },
    apns: {
      payload: {
        aps: {
          sound: "default",
          badge: 1,
        },
      },
    },
  };

  try {
    const response = await admin.messaging().send(message);
    console.log(`[sendPushNotification] Notification sent to ${targetUserId}: ${response}`);
    return response;
  } catch (err) {
    console.error(`[sendPushNotification] Error sending push to ${targetUserId}:`, err);
    if (
      err.code === "messaging/registration-token-not-registered" ||
      err.code === "messaging/invalid-registration-token"
    ) {
      console.log(`[sendPushNotification] Invalid or stale token. Removing from /users/${targetUserId}/private/account`);
      await db.collection("users").doc(targetUserId).collection("private").doc("account").update({
        fcmToken: admin.firestore.FieldValue.delete(),
      }).catch(() => {});
    }
    return null;
  }
}

/**
 * Triggered automatically when a new chat message is created.
 * Sends an FCM push notification to the other match participant.
 * Condition: NO EMOJIS in title or body.
 */
exports.onChatMessageCreated = functions.firestore
  .document("chats/{matchId}/messages/{messageId}")
  .onCreate(async (snap, context) => {
    const data = snap.data();
    if (!data || !data.senderId) return null;

    const matchId = context.params.matchId;
    const senderId = data.senderId;

    try {
      const matchDoc = await db.collection("matches").doc(matchId).get();
      if (!matchDoc.exists) return null;

      const userIds = matchDoc.data().userIds || [];
      const recipientId = userIds.find((uid) => uid !== senderId);
      if (!recipientId) return null;

      const senderName = await getUserDisplayName(senderId);

      let bodyText = "Sent a message";
      if (data.type === "image") {
        bodyText = "Sent a photo";
      } else if (data.type === "voiceNote") {
        bodyText = "Sent a voice note";
      } else if (data.text && typeof data.text === "string" && data.text.trim().length > 0) {
        const trimmed = data.text.trim();
        bodyText = trimmed.length > 100 ? `${trimmed.slice(0, 97)}...` : trimmed;
      }

      await sendPushNotification(recipientId, {
        title: senderName,
        body: bodyText,
        data: {
          type: "chat_message",
          matchId: matchId,
          senderId: senderId,
        },
      });
    } catch (err) {
      console.error(`[onChatMessageCreated] Failed to process message notification:`, err);
    }
    return null;
  });

/**
 * Triggered automatically when a new connection request (text request) is created.
 * Sends an FCM push notification to the receiver.
 * Condition: NO EMOJIS in title or body.
 */
exports.onConnectionRequestCreated = functions.firestore
  .document("connection_requests/{requestId}")
  .onCreate(async (snap, context) => {
    const data = snap.data();
    if (!data || !data.senderId || !data.receiverId) return null;

    const requestId = context.params.requestId;
    const senderId = data.senderId;
    const receiverId = data.receiverId;

    try {
      const senderName = await getUserDisplayName(senderId);

      let bodyText = `${senderName} sent you a connection request.`;
      if (data.introMessage && typeof data.introMessage === "string" && data.introMessage.trim().length > 0) {
        const trimmedIntro = data.introMessage.trim();
        const preview = trimmedIntro.length > 80 ? `${trimmedIntro.slice(0, 77)}...` : trimmedIntro;
        bodyText = `${senderName}: "${preview}"`;
      }

      await sendPushNotification(receiverId, {
        title: "New Connection Request",
        body: bodyText,
        data: {
          type: "connection_request",
          requestId: requestId,
          senderId: senderId,
        },
      });
    } catch (err) {
      console.error(`[onConnectionRequestCreated] Failed to send connection request notification:`, err);
    }
    return null;
  });

/**
 * Triggered automatically when a mutual match is formed.
 * Sends an FCM push notification to both users.
 * Condition: NO EMOJIS in title or body.
 */
exports.onMatchCreated = functions.firestore
  .document("matches/{matchId}")
  .onCreate(async (snap, context) => {
    const data = snap.data();
    if (!data) return null;

    const matchId = context.params.matchId;
    const user1Id = data.user1Id;
    const user2Id = data.user2Id;

    if (!user1Id || !user2Id) return null;

    try {
      const [name1, name2] = await Promise.all([
        getUserDisplayName(user1Id),
        getUserDisplayName(user2Id),
      ]);

      // Send to user1
      await sendPushNotification(user1Id, {
        title: "New Match",
        body: `You and ${name2} matched! Start chatting now.`,
        data: {
          type: "new_match",
          matchId: matchId,
          targetUserId: user2Id,
        },
      });

      // Send to user2
      await sendPushNotification(user2Id, {
        title: "New Match",
        body: `You and ${name1} matched! Start chatting now.`,
        data: {
          type: "new_match",
          matchId: matchId,
          targetUserId: user1Id,
        },
      });
    } catch (err) {
      console.error(`[onMatchCreated] Failed to send match notification:`, err);
    }
    return null;
  });

/**
 * Callable Cloud Function to assign or revoke admin roles.
 * Protected: can only be invoked by an existing admin.
 */
exports.setAdminRole = functions.https.onCall(async (data, context) => {
  if (!context.auth) {
    throw new functions.https.HttpsError(
      "unauthenticated",
      "Must be authenticated to manage admin roles."
    );
  }

  const callerUid = context.auth.uid;
  const callerDoc = await db.collection("admins").doc(callerUid).get();
  const isCallerAdmin = callerDoc.exists || context.auth.token.admin === true;

  if (!isCallerAdmin) {
    throw new functions.https.HttpsError(
      "permission-denied",
      "Only existing administrators can assign admin privileges."
    );
  }

  const { targetUid, isAdmin } = data;
  if (!targetUid) {
    throw new functions.https.HttpsError("invalid-argument", "Target UID is required.");
  }

  await admin.auth().setCustomUserClaims(targetUid, { admin: !!isAdmin });

  if (isAdmin) {
    await db.collection("admins").doc(targetUid).set({
      grantedAt: admin.firestore.FieldValue.serverTimestamp(),
      grantedBy: callerUid,
    }, { merge: true });
    await db.collection("users").doc(targetUid).set({ isAdmin: true }, { merge: true });
  } else {
    await db.collection("admins").doc(targetUid).delete();
    await db.collection("users").doc(targetUid).set({ isAdmin: false }, { merge: true });
  }

  return { success: true, targetUid, isAdmin: !!isAdmin };
});

