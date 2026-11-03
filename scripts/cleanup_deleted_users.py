#!/usr/bin/env python3
"""
cleanup_deleted_users.py

Utility script to scan Firestore and delete all data and nested subcollections
for users that have been deleted from Firebase Authentication (e.g. from the
Firebase Console Authentication tab).

Usage:
    python scripts/cleanup_deleted_users.py --dry-run
    python scripts/cleanup_deleted_users.py --execute
    python scripts/cleanup_deleted_users.py --uid <specific_uid> --execute
"""

import argparse
import sys
import os
import firebase_admin
from firebase_admin import credentials, firestore, auth, storage


def init_firebase(key_path=None):
    if not key_path:
        key_path = os.environ.get("GOOGLE_APPLICATION_CREDENTIALS", "firebase-key.json")
    if not os.path.exists(key_path):
        raise FileNotFoundError(
            f"Service account key not found at '{key_path}'. "
            "Please specify via --key <path> or set the GOOGLE_APPLICATION_CREDENTIALS environment variable."
        )
    cred = credentials.Certificate(key_path)
    try:
        app = firebase_admin.get_app()
    except ValueError:
        app = firebase_admin.initialize_app(cred)
    return app


def delete_collection_recursive(db, doc_ref, dry_run=False):
    """
    Recursively deletes a document and all of its nested subcollections.
    """
    if dry_run:
        print(f"  [DRY-RUN] Would recursively delete doc and subcollections: {doc_ref.path}")
        return

    # Use native Firestore recursive delete
    db.recursive_delete(doc_ref)
    print(f"  [DELETED] Recursively deleted: {doc_ref.path}")


def purge_user_data(db, uid, dry_run=False):
    print(f"\n=======================================================")
    print(f"Processing UID: {uid} (dry_run={dry_run})")
    print(f"=======================================================")

    # 1. Root user document & all nested subcollections
    user_doc_ref = db.collection("users").doc(uid)
    delete_collection_recursive(db, user_doc_ref, dry_run=dry_run)

    # 2. Likes (sent and received)
    for role, field in [("sender", "senderId"), ("receiver", "receiverId")]:
        query = db.collection("likes").where(field, "==", uid).stream()
        for doc in query:
            if dry_run:
                print(f"  [DRY-RUN] Would delete like ({role}): {doc.id}")
            else:
                doc.reference.delete()
                print(f"  [DELETED] Like ({role}): {doc.id}")

    # 3. Connection Requests (sent and received)
    for role, field in [("sender", "senderId"), ("receiver", "receiverId")]:
        query = db.collection("connection_requests").where(field, "==", uid).stream()
        for doc in query:
            if dry_run:
                print(f"  [DRY-RUN] Would delete connection_request ({role}): {doc.id}")
            else:
                doc.reference.delete()
                print(f"  [DELETED] Connection request ({role}): {doc.id}")

    # 4. Matches & Chats (with nested messages & typing subcollections)
    matches_query = db.collection("matches").where("userIds", "array_contains", uid).stream()
    for match_doc in matches_query:
        match_id = match_doc.id
        chat_ref = db.collection("chats").doc(match_id)
        # Recursively delete chat document and nested messages/typing
        delete_collection_recursive(db, chat_ref, dry_run=dry_run)
        if dry_run:
            print(f"  [DRY-RUN] Would delete match doc: {match_id}")
        else:
            match_doc.reference.delete()
            print(f"  [DELETED] Match doc: {match_id}")

    # 5. Blocks (blocker and blocked)
    for role, field in [("blocker", "blockerId"), ("blocked", "blockedId")]:
        query = db.collection("blocks").where(field, "==", uid).stream()
        for doc in query:
            if dry_run:
                print(f"  [DRY-RUN] Would delete block ({role}): {doc.id}")
            else:
                doc.reference.delete()
                print(f"  [DELETED] Block ({role}): {doc.id}")

    # 6. Proximity Rooms created by this user
    rooms_query = db.collection("proximity_rooms").where("creatorId", "==", uid).stream()
    for room_doc in rooms_query:
        delete_collection_recursive(db, room_doc.reference, dry_run=dry_run)

    # 7. Firebase Storage files (under users/{uid}/)
    try:
        bucket = storage.bucket()
        blobs = bucket.list_blobs(prefix=f"users/{uid}/")
        for blob in blobs:
            if dry_run:
                print(f"  [DRY-RUN] Would delete storage file: {blob.name}")
            else:
                blob.delete()
                print(f"  [DELETED] Storage file: {blob.name}")
    except Exception as e:
        print(f"  [STORAGE INFO] No storage files or error: {e}")

    print(f"Completed cleanup for UID: {uid}\n")


def main():
    parser = argparse.ArgumentParser(description="Clean up Firestore data for deleted Auth users.")
    parser.add_argument(
        "--key",
        default=os.environ.get("GOOGLE_APPLICATION_CREDENTIALS", "firebase-key.json"),
        help="Path to service account JSON key (or set GOOGLE_APPLICATION_CREDENTIALS env var).",
    )
    parser.add_argument("--uid", default=None, help="Specific UID to purge.")
    parser.add_argument("--execute", action="store_true", help="Perform actual deletion (default is dry-run).")
    parser.add_argument("--dry-run", action="store_true", default=False, help="Simulate without deleting.")

    args = parser.parse_args()
    dry_run = not args.execute or args.dry_run

    if dry_run:
        print("[WARNING] RUNNING IN DRY-RUN MODE: No documents will actually be deleted.")
        print("Pass '--execute' to perform permanent deletion.\n")
    else:
        print("[ALERT] RUNNING IN EXECUTE MODE: Matching documents and nested data WILL be deleted permanently.\n")

    init_firebase(args.key)
    db = firestore.client()

    if args.uid:
        # Purge single specified UID
        print(f"Targeting single UID: {args.uid}")
        purge_user_data(db, args.uid, dry_run=dry_run)
        return

    # Otherwise scan all users in Firestore
    print("Fetching users from Firestore /users collection...")
    try:
        users_stream = db.collection("users").stream()
        firestore_uids = [doc.id for doc in users_stream]
    except Exception as e:
        print(f"\n[ERROR] Error connecting to Firestore: {e}")
        print("Make sure your service account has the 'Cloud Datastore User' or 'Firebase Admin' IAM role in Google Cloud.")
        sys.exit(1)

    print(f"Found {len(firestore_uids)} user documents in Firestore.")

    orphaned_uids = []
    for uid in firestore_uids:
        try:
            auth.get_user(uid)
            # User still exists in Auth
        except auth.UserNotFoundError:
            orphaned_uids.append(uid)
        except Exception as e:
            print(f"Error checking UID {uid} in Auth: {e}")

    print(f"Found {len(orphaned_uids)} orphaned user(s) (present in Firestore but NOT in Authentication tab).")

    if not orphaned_uids:
        print("[SUCCESS] No orphaned user data found. Firestore is in sync with Firebase Authentication!")
        return

    for uid in orphaned_uids:
        purge_user_data(db, uid, dry_run=dry_run)

    if dry_run:
        print("Dry run complete. Use --execute to apply changes.")
    else:
        print("[SUCCESS] All orphaned user data and nested subcollections successfully deleted from Firestore.")


if __name__ == "__main__":
    main()
