const functions = require("firebase-functions");
const admin = require("firebase-admin");

admin.initializeApp();
const db = admin.firestore();
const storage = admin.storage();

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
      const batch = db.batch();
      for (const ref of likeDocsToDelete.values()) {
        batch.delete(ref);
      }
      await batch.commit();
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
      const batch = db.batch();
      for (const ref of reqDocsToDelete.values()) {
        batch.delete(ref);
      }
      await batch.commit();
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
      const batch = db.batch();
      for (const ref of blockDocsToDelete.values()) {
        batch.delete(ref);
      }
      await batch.commit();
      console.log(`[onUserDeleted] Deleted ${blockDocsToDelete.size} block documents.`);
    }

    // 6. Clean up Proximity Rooms created by the user (and nested messages)
    const userRoomsSnap = await db.collection("proximity_rooms").where("creatorId", "==", uid).get();
    for (const roomDoc of userRoomsSnap.docs) {
      await db.recursiveDelete(roomDoc.ref);
      console.log(`[onUserDeleted] Deleted user proximity room ${roomDoc.id} and its nested messages.`);
    }

    // 7. Clean up Firebase Storage files under users/{uid}/
    try {
      const bucket = storage.bucket();
      await bucket.deleteFiles({ prefix: `users/${uid}/` });
      console.log(`[onUserDeleted] Cleaned up Storage files under users/${uid}/.`);
    } catch (storageErr) {
      console.warn(`[onUserDeleted] Note: Storage cleanup error (or no files found):`, storageErr.message);
    }

    console.log(`[onUserDeleted] Successfully finished all data cleanup for user ${uid}.`);
  } catch (error) {
    console.error(`[onUserDeleted] Error cleaning up data for user ${uid}:`, error);
  }
});
