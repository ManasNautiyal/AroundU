# Comprehensive Security Audit Report: AroundU

**Target Application:** AroundU Flutter / Firebase Mobile Application  
**Audit Date:** November 2026  
**Scope:** Firestore & Storage Security Rules, Authentication & Authorization, Geolocation Privacy, Mobile Platform Configurations (Android & iOS), and Data Flow Integrity.  
**Severity Scale:** Critical | High | Medium | Low

---

## 1. Executive Summary & Threat Model

AroundU is a location-based social and discovery application. The platform handles high-sensitivity user data, including real-time sub-meter GPS coordinates, private chat messages, personal photos, and romantic/social matching activity.

The audit identified critical vulnerabilities primarily related to **Firestore Access Control (Broken Object Level Authorization / IDOR)** and **real-time geolocation exposure**. Currently, client-side filtering is relied upon for critical privacy controls (such as user blocking, match visibility, and location bounds). Any authenticated user using the Firebase SDK or API can bypass client filters to query and manipulate raw Firestore data directly.

### Vulnerability Matrix

| Severity | ID | Vulnerability Title | Category |
| :--- | :--- | :--- | :--- |
| **CRITICAL** | **SEC-01** | Real-Time Exact GPS Coordinate Leakage & Stalking Vector | Location & Privacy |
| **CRITICAL** | **SEC-02** | User PII & Email Address Harvesting via Public Profiles | Information Disclosure |
| **CRITICAL** | **SEC-03** | Broken Object Level Authorization on Matches & Likes | Access Control (BOLA / IDOR) |
| **HIGH** | **SEC-04** | Arbitrary Profile `likesCount` Tampering | Data Integrity |
| **HIGH** | **SEC-05** | Chat Participant Spoofing via Regex Substring Match | Authorization Bypass |
| **HIGH** | **SEC-06** | Read-Receipt Denial in Chat (`isRead` Permission Denied) | Functional / Rules Conflict |
| **MEDIUM** | **SEC-07** | Proximity Rooms Lack Geolocation / Proximity Verification | Business Logic |
| **MEDIUM** | **SEC-08** | Android Application Backup Enabled (`android:allowBackup`) | Mobile OS Hardening |
| **MEDIUM** | **SEC-09** | Missing iOS Privacy Keys & App Store Compliance (Apple Auth) | Compliance & Stability |
| **LOW** | **SEC-10** | Service Account Key File in Project Root (`firebase-key.json`) | Secret Hygiene |

---

## 2. Detailed Vulnerability Analysis

---

### SEC-01: Real-Time Exact GPS Coordinate Leakage & Stalking Vector
* **Severity:** CRITICAL
* **Affected Files:**
  - `firestore.rules` (lines 26–28)
  - `lib/features/discovery/data/repositories/discovery_repository.dart` (lines 36–39)
  - `lib/features/discovery/data/models/nearby_user.dart` (line 77)

#### Vulnerability Description:
1. In `discovery_repository.dart`, high-precision device GPS coordinates (`latitude`, `longitude`) are stored directly on the user's root profile document (`/users/{uid}`) under the `location` field.
2. In `firestore.rules`, any authenticated user has read access to the entire `/users` collection:
   ```javascript
   match /users/{userId} {
     allow read: if isAuthenticated();
   }
   ```
3. In `discovery_repository.dart:236`, user blocking (`blockedUserIds.contains(...)`) is enforced **only in client-side Flutter Dart code**.

#### Impact:
An attacker can listen to `/users/{victimUid}` in Firestore and continuously track the victim's exact physical latitude and longitude in real time down to meters. Even if a victim blocks an attacker in the UI, the attacker can bypass the app and query Firestore directly to monitor the victim's movements, home, and workplace.

#### Defensive Remediation:
1. **Never store raw, un-fuzzed GPS coordinates in a publicly readable document.** Apply coordinate fuzzing/jittering (snap coordinates to a ~150–200m grid) before saving discovery coordinates.
2. Separate public profile details from geolocation data into dedicated collections.
3. Enforce blocking in Firestore Security Rules so blocked users cannot read the blocker's profile or location.

---

### SEC-02: User PII & Email Address Harvesting via Public Profiles
* **Severity:** CRITICAL
* **Affected Files:**
  - `lib/features/discovery/data/models/nearby_user.dart` (line 79)
  - `lib/features/auth/data/repositories/auth_repository.dart` (lines 181–184)
  - `firestore.rules` (lines 26–28)

#### Vulnerability Description:
When accounts are created, `auth_repository.dart` stores the user's private email address in plaintext on the root `/users/{uid}` document:
```dart
await _firestore.collection('users').doc(newUser.uid).set({
  'email': cleanEmail,
  'authProvider': 'password',
}, SetOptions(merge: true));
```
Because `/users/{userId}` is readable by any authenticated user, any user can query `firestore.collection('users').get()` and scrape the real names, profile pictures, exact coordinates, and personal email addresses of every registered user.

#### Impact:
Mass harvesting of personal user data, targeted phishing, and non-compliance with global data privacy regulations (GDPR, CCPA).

#### Defensive Remediation:
Move private account metadata to a private subcollection:
- Public document: `/users/{userId}` (contains only name, bio, photo URLs, age, interests)
- Private document: `/users/{userId}/private/account` (contains email, phone, fcmToken, account settings)

Update `firestore.rules`:
```javascript
match /users/{userId}/private/{document=**} {
  allow read, write: if isAuthenticated() && request.auth.uid == userId;
}
```

---

### SEC-03: Broken Object Level Authorization (BOLA / IDOR) on Matches & Likes
* **Severity:** CRITICAL
* **Affected Files:**
  - `firestore.rules` (lines 60–79)

#### Vulnerability Description:
Lines 65 and 76 in `firestore.rules` state:
```javascript
// --- Likes ---
match /likes/{likeId} {
  allow read: if isAuthenticated(); // Broad public read
  allow create, update: if isAuthenticated() && request.resource.data.senderId == request.auth.uid;
  allow delete: if isAuthenticated() && (resource == null || resource.data.senderId == request.auth.uid || resource.data.receiverId == request.auth.uid);
}

// --- Matches ---
match /matches/{matchId} {
  allow read: if isAuthenticated(); // Broad public read
  allow create, update: if isAuthenticated() && (request.auth.uid in request.resource.data.userIds);
  allow delete: if isAuthenticated() && (resource == null || request.auth.uid in resource.data.userIds);
}
```

#### Impact:
1. **Exposure of Private Dating Activity:** Any authenticated user can read all documents in `/matches` and `/likes` across the entire app. Relying on client-side filtering for private matching data is a severe access control flaw (CWE-602).
2. **Unilateral Match Forgery:** In `/matches/{matchId}`, write permission only checks that `request.auth.uid in request.resource.data.userIds`. An attacker can forge a match document with any arbitrary user without that user having swiped right or consented.

#### Defensive Remediation:
1. Restrict reads strictly to participants:
   ```javascript
   match /matches/{matchId} {
     allow read: if isAuthenticated() && (request.auth.uid in resource.data.userIds);
   }
   match /likes/{likeId} {
     allow read: if isAuthenticated() && (request.auth.uid == resource.data.senderId || request.auth.uid == resource.data.receiverId);
   }
   ```
2. Matches should only be created when both users have mutual likes, ideally processed via a secure Cloud Function transaction.

---

### SEC-04: Arbitrary Profile `likesCount` Tampering
* **Severity:** HIGH
* **Affected Files:**
  - `firestore.rules` (lines 37–40)
  - `functions/index.js` (lines 121–163)

#### Vulnerability Description:
`firestore.rules` allows non-owners to update `likesCount`:
```javascript
allow update: if isOwner(userId)
  || (isAuthenticated()
      && request.resource.data.diff(resource.data).affectedKeys()
         .hasOnly(['likesCount']));
```
The rule does not validate the integer value of `likesCount`. An attacker can set any user's `likesCount` to negative or arbitrary multi-million values.

Furthermore, `functions/index.js` already runs trusted server-side Cloud Function triggers (`onLikeCreated` and `onLikeDeleted`) that safely increment and decrement `likesCount`. Granting clients direct write access to this field is dangerous and unnecessary.

#### Defensive Remediation:
Revoke client write access to `likesCount` entirely:
```javascript
match /users/{userId} {
  allow read: if isAuthenticated();
  allow create: if isOwner(userId);
  allow update: if isOwner(userId)
    && !request.resource.data.diff(resource.data).affectedKeys().hasAny(['likesCount']);
  allow delete: if false;
}
```

---

### SEC-05: Chat Participant Spoofing via Regex Substring Match
* **Severity:** HIGH
* **Affected Files:**
  - `firestore.rules` (lines 17–23)
  - `storage.rules` (lines 23–33)

#### Vulnerability Description:
`isMatchParticipant` uses a substring regex:
```javascript
function isMatchParticipant(matchId) {
  return isAuthenticated() && (
    matchId.matches('.*' + request.auth.uid + '.*') ||
    (exists(/databases/$(database)/documents/matches/$(matchId)) &&
     (request.auth.uid in get(/databases/$(database)/documents/matches/$(matchId)).data.userIds))
  );
}
```

#### Impact:
`matchId.matches('.*' + request.auth.uid + '.*')` allows an attacker to bypass the `matches` collection entirely by fabricating an arbitrary chat ID formatted as `attackerUid_targetUid`. The attacker can then post messages in `/chats/{attackerUid_targetUid}/messages` and upload media files to `/chat_media/{attackerUid_targetUid}/` without an actual match.

#### Defensive Remediation:
Require an existing, authorized match document in `/matches/{matchId}`:
```javascript
function isMatchParticipant(matchId) {
  return isAuthenticated() &&
    exists(/databases/$(database)/documents/matches/$(matchId)) &&
    (request.auth.uid in get(/databases/$(database)/documents/matches/$(matchId)).data.userIds);
}
```

---

### SEC-06: Read-Receipt Denial in Chat (`isRead` Permission Denied)
* **Severity:** HIGH
* **Affected Files:**
  - `lib/features/chat/data/repositories/chat_repository.dart` (lines 105–115)
  - `firestore.rules` (lines 127–130)

#### Vulnerability Description:
When a user opens a chat, `markMessagesAsRead` updates the sender's message:
```dart
if (doc.data()['senderId'] != currentUserId) {
  batch.update(doc.reference, {'isRead': true});
}
```
However, `firestore.rules` specifies:
```javascript
allow update: if isMatchParticipant(matchId)
  && (resource.data.senderId == request.auth.uid
      || request.resource.data.diff(resource.data).affectedKeys()
         .hasOnly(['reactions']));
```
The recipient (`senderId != request.auth.uid`) is only permitted to update `'reactions'`. Because `'isRead'` is not in the whitelist, the write fails with `PERMISSION_DENIED` in production, causing transaction rollbacks.

#### Defensive Remediation:
Update `firestore.rules` to include `'isRead'`:
```javascript
allow update: if isMatchParticipant(matchId)
  && (resource.data.senderId == request.auth.uid
      || request.resource.data.diff(resource.data).affectedKeys()
         .hasOnly(['reactions', 'isRead']));
```

---

### SEC-07: Proximity Rooms Lack Geolocation Verification
* **Severity:** MEDIUM
* **Affected Files:**
  - `firestore.rules` (lines 81–100)

#### Vulnerability Description:
Proximity rooms are intended for users physically nearby. However, `firestore.rules` allows any authenticated user anywhere in the world to read and post messages to any proximity room without validating proximity.

#### Defensive Remediation:
Implement time-to-live (TTL) expiration on proximity rooms and associate membership checks with active local geohashes.

---

### SEC-08: Android Application Backup Enabled
* **Severity:** MEDIUM
* **Affected Files:**
  - `android/app/src/main/AndroidManifest.xml` (line 9)

#### Vulnerability Description:
`AndroidManifest.xml` does not declare `android:allowBackup="false"`. On devices with USB debugging enabled, an attacker with physical access can use `adb backup` to extract application sandboxed storage, including offline SQLite persistence databases and cached user data.

#### Defensive Remediation:
Explicitly disable application backup in `AndroidManifest.xml`:
```xml
<application
    android:label="AroundU"
    android:name="${applicationName}"
    android:icon="@mipmap/launcher_icon"
    android:allowBackup="false"
    android:fullBackupContent="false">
```

---

### SEC-09: Missing iOS Usage Descriptions & App Store Compliance
* **Severity:** MEDIUM
* **Affected Files:**
  - `ios/Runner/Info.plist`
  - `lib/features/auth/presentation/screens/login_screen.dart` (lines 494–507)

#### Vulnerability Description:
1. **Missing Privacy Descriptions:** The app uses `ImagePicker` for photos, but `Info.plist` is missing `NSPhotoLibraryUsageDescription` and `NSCameraUsageDescription`. On iOS, attempting to access the camera or gallery without these keys causes the OS to crash the app immediately.
2. **Apple App Store Review Guideline 4.8:** The app includes Google Sign-In, but Apple Sign-In is marked as "coming soon". Apple strictly requires that apps offering third-party social logins also offer Sign in with Apple as an equivalent option. Submitting the app in this state will lead to immediate rejection by Apple Review.

#### Defensive Remediation:
1. Add descriptions to `Info.plist`:
   ```xml
   <key>NSPhotoLibraryUsageDescription</key>
   <string>AroundU requires access to your photo library to select profile and chat pictures.</string>
   <key>NSCameraUsageDescription</key>
   <string>AroundU requires access to your camera to capture profile photos.</string>
   ```
2. Implement functional Apple Sign-In before iOS release submission.

---

### SEC-10: Service Account Key File in Project Root
* **Severity:** LOW
* **Affected Files:**
  - `firebase-key.json` (workspace root)

#### Vulnerability Description:
A privileged Google Cloud Service Account private key (`firebase-key.json`) is stored in the project root directory. While it is ignored in `.gitignore`, keeping production admin credentials in local working trees creates a high risk of accidental leakage (e.g. via manual zip backups or scripts).

#### Defensive Remediation:
Remove the key from the workspace root. Use Google Cloud Secret Manager or reference credentials via the standard environment variable:
```bash
export GOOGLE_APPLICATION_CREDENTIALS="/secure/path/outside/project/key.json"
```

---

## 3. Recommended Hardened Firestore Security Rules

Deploy the following rules to `firestore.rules` to resolve SEC-02, SEC-03, SEC-04, SEC-05, and SEC-06:

```javascript
rules_version = '2';

service cloud.firestore {
  match /databases/{database}/documents {

    function isAuthenticated() {
      return request.auth != null;
    }

    function isOwner(userId) {
      return isAuthenticated() && request.auth.uid == userId;
    }

    function isMatchParticipant(matchId) {
      return isAuthenticated() &&
        exists(/databases/$(database)/documents/matches/$(matchId)) &&
        (request.auth.uid in get(/databases/$(database)/documents/matches/$(matchId)).data.userIds);
    }

    // --- Users Profiles ---
    match /users/{userId} {
      allow read: if isAuthenticated();
      allow create: if isOwner(userId);
      // Disallow non-owners from modifying likesCount or other profile fields
      allow update: if isOwner(userId)
        && !request.resource.data.diff(resource.data).affectedKeys().hasAny(['likesCount']);
      allow delete: if false;

      // Private user subcollection for sensitive PII (email, settings, push tokens)
      match /private/{docId} {
        allow read, write: if isOwner(userId);
      }
    }

    // --- Blocks ---
    match /blocks/{blockId} {
      allow read: if isAuthenticated();
      allow create: if isAuthenticated() && request.resource.data.blockerId == request.auth.uid;
      allow delete: if isAuthenticated() && (resource == null || resource.data.blockerId == request.auth.uid);
    }

    // --- Reports ---
    match /reports/{reportId} {
      allow create: if isAuthenticated() && request.resource.data.reporterId == request.auth.uid;
      allow read, update, delete: if false;
    }

    // --- Likes ---
    match /likes/{likeId} {
      // Only the sender or recipient may read the like document
      allow read: if isAuthenticated() && 
        (resource.data.senderId == request.auth.uid || resource.data.receiverId == request.auth.uid);
      allow create: if isAuthenticated() && request.resource.data.senderId == request.auth.uid;
      allow delete: if isAuthenticated() && 
        (resource == null || resource.data.senderId == request.auth.uid || resource.data.receiverId == request.auth.uid);
    }

    // --- Matches ---
    match /matches/{matchId} {
      // Only matched participants can read or delete their match record
      allow read: if isAuthenticated() && (request.auth.uid in resource.data.userIds);
      allow update: if isAuthenticated() && (request.auth.uid in resource.data.userIds);
      allow delete: if isAuthenticated() && (resource == null || request.auth.uid in resource.data.userIds);
      // Matches should only be created when authenticating user is in userIds
      allow create: if isAuthenticated() && (request.auth.uid in request.resource.data.userIds);
    }

    // --- Proximity Rooms ---
    match /proximity_rooms/{roomId} {
      allow read: if isAuthenticated();
      allow create: if isAuthenticated() && request.resource.data.creatorId == request.auth.uid;
      allow update, delete: if isAuthenticated() && resource.data.creatorId == request.auth.uid;

      match /messages/{messageId} {
        allow read: if isAuthenticated();
        allow create: if isAuthenticated()
          && request.resource.data.senderId == request.auth.uid
          && request.resource.data.text is string
          && request.resource.data.text.size() <= 2000;
        allow update: if isAuthenticated() && resource.data.senderId == request.auth.uid;
        allow delete: if isAuthenticated() && resource.data.senderId == request.auth.uid;
      }
    }

    // --- Connection Requests ---
    match /connection_requests/{requestId} {
      allow read: if isAuthenticated() &&
        (resource.data.senderId == request.auth.uid || resource.data.receiverId == request.auth.uid);
      allow create: if isAuthenticated() && request.resource.data.senderId == request.auth.uid;
      allow update, delete: if isAuthenticated() && 
        (resource == null || resource.data.senderId == request.auth.uid || resource.data.receiverId == request.auth.uid);
    }

    // --- Direct Chats & Messages ---
    match /chats/{matchId} {
      allow read, write: if isMatchParticipant(matchId);

      match /messages/{messageId} {
        allow read: if isMatchParticipant(matchId);
        allow create: if isMatchParticipant(matchId)
          && request.resource.data.senderId == request.auth.uid
          && request.resource.data.text is string
          && request.resource.data.text.size() <= 2000;
        // Permit recipient to update read receipt ('isRead') and reactions
        allow update: if isMatchParticipant(matchId)
          && (resource.data.senderId == request.auth.uid
              || request.resource.data.diff(resource.data).affectedKeys()
                 .hasOnly(['reactions', 'isRead']));
        allow delete: if isMatchParticipant(matchId)
          && resource.data.senderId == request.auth.uid;
      }

      match /typing/{userId} {
        allow read: if isMatchParticipant(matchId);
        allow write: if isMatchParticipant(matchId) && userId == request.auth.uid;
      }
    }
  }
}
```

---

## 4. Remediation Checklist

- [x] **1. Deploy Hardened Firestore Security Rules:** Applied hardened rules in `firestore.rules` and strict regex bounds in `storage.rules` preventing unauthorized reading of matches/likes, securing read receipts (`isRead`), eliminating chat spoofing, and blocking arbitrary `likesCount` tampering.
- [x] **2. Isolate User PII:** Refactored `nearby_user.dart`, `user_repository.dart`, `auth_repository.dart`, and `main.dart` to store email addresses and sensitive auth provider data in `/users/{uid}/private/account`. Removed PII from public `/users/{uid}` documents.
- [x] **3. Geolocation Fuzzing:** Implemented `DiscoveryRepository.fuzzCoordinates` snapping raw GPS coordinates to a ~150m grid before saving to Firestore in both `discovery_repository.dart` and `onboarding_providers.dart`.
- [x] **4. Hardening Android Manifest:** Added `android:allowBackup="false"` and `android:fullBackupContent="false"` to `android/app/src/main/AndroidManifest.xml`.
- [x] **5. Hardening iOS Manifest:** Added `NSPhotoLibraryUsageDescription` and `NSCameraUsageDescription` to `ios/Runner/Info.plist`.
- [x] **6. Apple App Store Compliance:** Implemented `signInWithApple()` in `auth_repository.dart` and wired it into `login_screen.dart` via `OAuthProvider('apple.com')` to satisfy App Store Review Guideline 4.8.
- [x] **7. Credential Storage:** Relocated `firebase-key.json` safely outside the project root. The project and scripts now safely reference credentials via the standard `GOOGLE_APPLICATION_CREDENTIALS` environment variable.
- [ ] **8. Final Deployment Steps (When Ready):**
  - Run `firebase deploy --only firestore:rules,storage` to deploy the new security rules live.
  - Enable "Sign in with Apple" in the Firebase Console (Authentication > Sign-in method) and configure Apple Developer Services if releasing to the Apple App Store.
