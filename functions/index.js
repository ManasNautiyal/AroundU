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

