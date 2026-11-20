# Firebase & App Store Deployment Guide - AroundU

This guide provides exhaustive, step-by-step instructions to configure your production Firebase project backend, secure the database, set up platform-specific permissions, configure release app signing, build release packages, and publish the AroundU application to Google Play and Apple App Store.

---

## 1. Firebase Project Setup

### A. Creating the Firebase Project

1. Open the [Firebase Console](https://console.firebase.google.com/).
2. Click **Add Project** and name it **AroundU** (or select your existing development/production project).
3. Choose whether to enable Google Analytics (recommended for tracking user retention and active radar usage) and click **Create Project**.

### B. Configuring Authentication

1. Navigate to **Build** ➔ **Authentication** in the left sidebar.
2. Click **Get Started**.
3. Under the **Sign-in method** tab, select **Email/Password**.
4. Enable the **Email/Password** provider (leave _Email link (passwordless sign-in)_ disabled for now).
5. Click **Save**.

### C. Creating the Firestore Database

1. Navigate to **Build** ➔ **Firestore Database**.
2. Click **Create Database**.
3. Select **Start in production mode** (this enforces security rules from day one).
4. Choose a database location closest to your target audience (e.g., `us-central1` or `asia-east1`) and click **Create**.

---

## 2. Production Security Rules

### A. Firestore Security Rules
Replace your database rules in the **Rules** tab of Firestore (or deploy with `firebase deploy --only firestore:rules`):

```javascript
rules_version = '2';

service cloud.firestore {
  match /databases/{database}/documents {

    // Helper: Checks if the request is authenticated
    function isAuthenticated() {
      return request.auth != null;
    }

    // Helper: Checks if the user is accessing their own document
    function isOwner(userId) {
      return isAuthenticated() && request.auth.uid == userId;
    }

    // Helper: Verifies that a user is a verified participant of an existing match
    function isMatchParticipant(matchId) {
      return isAuthenticated() && (
        (
          exists(/databases/$(database)/documents/matches/$(matchId)) &&
          (
            ('userIds' in get(/databases/$(database)/documents/matches/$(matchId)).data &&
             request.auth.uid in get(/databases/$(database)/documents/matches/$(matchId)).data.userIds) ||
            get(/databases/$(database)/documents/matches/$(matchId)).data.user1Id == request.auth.uid ||
            get(/databases/$(database)/documents/matches/$(matchId)).data.user2Id == request.auth.uid
          )
        ) || isAdmin()
      );
    }

    // --- Users Profiles ---
    match /users/{userId} {
      allow read: if isAuthenticated();
      allow create: if isOwner(userId);
      // Only owner can update. Exception: likesCount can be incremented by other authenticated users
      allow update: if isOwner(userId)
        || (isAuthenticated()
            && request.resource.data.diff(resource.data).affectedKeys()
               .hasOnly(['likesCount']));
      allow delete: if false;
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
      allow read: if isAuthenticated();
      allow create, update: if isAuthenticated() && request.resource.data.senderId == request.auth.uid;
      allow delete: if isAuthenticated() && (resource == null || resource.data.senderId == request.auth.uid || resource.data.receiverId == request.auth.uid);
    }

    // --- Matches ---
    match /matches/{matchId} {
      allow read: if isAuthenticated();
      allow create, update: if isAuthenticated() && (request.auth.uid in request.resource.data.userIds);
      allow delete: if isAuthenticated() && (resource == null || request.auth.uid in resource.data.userIds);
    }

    // --- Proximity Rooms ---
    match /proximity_rooms/{roomId} {
      allow read: if isAuthenticated();
      allow create: if isAuthenticated() && request.resource.data.creatorId == request.auth.uid;
      allow update: if isAuthenticated() && resource.data.creatorId == request.auth.uid;
      allow delete: if isAuthenticated() && resource.data.creatorId == request.auth.uid;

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
      allow read: if isAuthenticated();
      allow create: if isAuthenticated() && request.resource.data.senderId == request.auth.uid;
      allow update: if isAuthenticated() && 
        (resource.data.senderId == request.auth.uid || resource.data.receiverId == request.auth.uid);
      allow delete: if isAuthenticated() && 
        (resource == null || resource.data.senderId == request.auth.uid || resource.data.receiverId == request.auth.uid);
    }

    // --- Chats & Messages subcollection ---
    match /chats/{matchId} {
      allow read, write: if isMatchParticipant(matchId);

      match /messages/{messageId} {
        allow read: if isMatchParticipant(matchId);
        allow create: if isMatchParticipant(matchId)
          && request.resource.data.senderId == request.auth.uid
          && request.resource.data.text is string
          && request.resource.data.text.size() <= 2000;
        allow update: if isMatchParticipant(matchId)
          && (resource.data.senderId == request.auth.uid
              || request.resource.data.diff(resource.data).affectedKeys()
                 .hasOnly(['reactions']));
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

### B. Firebase Storage Security Rules
Deploy using `firebase deploy --only storage` (configured in `storage.rules`):

```javascript
rules_version = '2';

service firebase.storage {
  match /b/{bucket}/o {
    // User Profile Pictures
    match /users/{userId}/profile_pics/{fileName} {
      allow read: if request.auth != null;
      allow write: if request.auth != null
        && request.auth.uid == userId
        && request.resource.size < 10 * 1024 * 1024  // Max 10 MB
        && request.resource.contentType.matches('image/.*');
      allow delete: if request.auth != null && request.auth.uid == userId;
    }

    // Chat Media
    match /chat_media/{matchId}/{fileName} {
      allow read: if request.auth != null
        && matchId.matches('.*' + request.auth.uid + '.*');
      allow write: if request.auth != null
        && matchId.matches('.*' + request.auth.uid + '.*')
        && request.resource.size < 15 * 1024 * 1024  // Max 15 MB
        && (request.resource.contentType.matches('image/.*')
            || request.resource.contentType.matches('audio/.*'));
      allow delete: if request.auth != null
        && matchId.matches('.*' + request.auth.uid + '.*');
    }

    // Default Deny
    match /{allPaths=**} {
      allow read, write: if false;
    }
  }
}
```

---

## 3. Database Indexing & Query Architecture

AroundU queries Firestore data using geo-filtering and client-side sorting.

### A. Geohash Radius Queries

The radar feature uses the `geoflutterfire_plus` library (configured in [discovery_repository.dart](file:///c:/Users/admin/StudioProjects/AroundU/lib/features/discovery/data/repositories/discovery_repository.dart)) which calculates a geographic bounding box and queries users where `location.geohash` falls within a specific range.

- **Indexes Required**: Because this is a single-field range query, Firestore's **automatic single-field indexing** is sufficient.
- **Additional Filters**: If you decide to move filters like `isGhostMode` or block status from the client side to the Firestore query level (e.g., `.where('isGhostMode', isEqualTo: false)`), you **MUST** create a composite index in the Firebase console:
  - **Collection**: `users`
  - **Fields**: `isGhostMode` (Ascending), `location.geohash` (Ascending)

### B. Message Ordering Index

The messages in a chat are queried descending by timestamp:

```dart
_firestore.collection('chats').doc(matchId).collection('messages').orderBy('timestamp', descending: true)
```

- **Indexes Required**: Works out-of-the-box with Firestore's default subcollection index. No additional composite indexes are needed unless filters are added to the stream.

---

## 4. Local Flutter & Firebase Setup

Ensure you configure the native platforms in the project root folder.

### A. Prerequisites

- Install the **Firebase CLI**:
  ```bash
  npm install -g firebase-tools
  ```
- Log in with your Google account:
  ```bash
  firebase login
  ```
- Install the **FlutterFire CLI**:
  ```bash
  dart pub global activate flutterfire_cli
  ```
  Make sure your system variables contain the Pub cache bin directory (e.g., `C:\Users\<username>\AppData\Local\Pub\Cache\bin` on Windows).

### B. Generating Platform Config Files

From the project root:

```bash
flutterfire configure
```

1. Select the target Firebase project.
2. Select the platform targets: `android` and `ios` (and `web` if compiling web).
3. The CLI will download/update:
   - `android/app/google-services.json`
   - `ios/Runner/GoogleService-Info.plist`
   - [firebase_options.dart](file:///c:/Users/admin/StudioProjects/AroundU/lib/firebase_options.dart)

---

## 5. Android Build Configuration

To deploy the Android application (`com.aroundu.aroundu`), follow these configuration instructions.

### A. Location & Foreground Permissions

The Android Manifest ([AndroidManifest.xml](file:///c:/Users/admin/StudioProjects/AroundU/android/app/src/main/AndroidManifest.xml)) is configured to request foreground and background location permissions:

```xml
<uses-permission android:name="android.permission.ACCESS_FINE_LOCATION" />
<uses-permission android:name="android.permission.ACCESS_COARSE_LOCATION" />
<uses-permission android:name="android.permission.ACCESS_BACKGROUND_LOCATION" />
<uses-permission android:name="android.permission.FOREGROUND_SERVICE" />
<uses-permission android:name="android.permission.FOREGROUND_SERVICE_LOCATION" />
```

> [!WARNING]
> **Google Play Background Location Policy**: Google Play has strict guidelines regarding background location (`ACCESS_BACKGROUND_LOCATION`).
>
> 1. You must submit a declaration form explaining why background location access is core to the application.
> 2. You must provide a clear in-app disclosure showing how the location is used (even when closed) and receive user consent.
> 3. If rejected during the review, remove the `ACCESS_BACKGROUND_LOCATION` permission from the manifest and fall back to foreground location.

### B. Signing Credentials (Keystore Setup)

For release builds, you must generate a secure keystore file.

1. Run this command in a terminal to generate a secure keystore (`upload-keystore.jks`):
   ```bash
   keytool -genkey -v -keystore c:\Users\admin\StudioProjects\AroundU\android\app\upload-keystore.jks -storetype JKS -keyalg RSA -keysize 2048 -validity 10000 -alias upload
   ```
2. Create a file named `key.properties` (which **MUST** be added to your `.gitignore` file to prevent committing passwords) in `android/key.properties`:
   ```properties
   storePassword=<your-keystore-password>
   keyPassword=<your-key-password>
   keyAlias=upload
   storeFile=upload-keystore.jks
   ```
3. Update [build.gradle.kts](file:///c:/Users/admin/StudioProjects/AroundU/android/app/build.gradle.kts) to parse this properties file and use it for release builds. Replace the `buildTypes` block with the following config:

```kotlin
    signingConfigs {
        create("release") {
            val keystorePropertiesFile = rootProject.file("key.properties")
            if (keystorePropertiesFile.exists()) {
                val keystoreProperties = java.util.Properties()
                keystoreProperties.load(keystorePropertiesFile.inputStream())

                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
                storeFile = file(keystoreProperties.getProperty("storeFile"))
                storePassword = keystoreProperties.getProperty("storePassword")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName("release")
            minifyEnabled = true
            shrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
        }
    }
```

### C. Extracting SHA-1 & SHA-256 for Firebase Auth

Firebase Authentication uses app signatures to verify requests.

1. Navigate to the `android` directory in your terminal and execute:
   ```bash
   ./gradlew signingReport
   ```
2. Copy the `SHA-1` and `SHA-256` keys printed for the `Variant: release` / `Config: release`.
3. Paste these fingerprints in the **Firebase Console ➔ Project Settings ➔ Your Apps ➔ Android app** section. Without these, email login and app security integrations will fail.

---

## 6. iOS Build Configuration

To deploy the iOS application, complete the following configurations using Xcode on a macOS machine.

### A. Location Permissions & Disclosures

The app's [Info.plist](file:///c:/Users/admin/StudioProjects/AroundU/ios/Runner/Info.plist) is set up for foreground/background tracking:

- `NSLocationWhenInUseUsageDescription`: Displays when the app is in the foreground.
- `NSLocationAlwaysAndWhenInUseUsageDescription` & `NSLocationAlwaysUsageDescription`: Triggers when background location is active.
- `UIBackgroundModes` ➔ `location`: Essential for updating coordinates in the background.

> [!WARNING]
> **Apple App Store Review Guidelines (Section 2.5.4 - Multitasking & Background Services)**:
> Apple requires background location usage to be directly beneficial to the user experience. You must include a description explaining that location is queried to discover other active users within 100 meters, and warning that continued background GPS usage can decrease battery life.

### B. Provisioning and Bundle Identifier

1. Open the `/ios` directory in Xcode:
   ```bash
   open ios/Runner.xcworkspace
   ```
2. Select the top-level **Runner** project.
3. Under the **Signing & Capabilities** tab, check **Automatically manage signing**.
4. Select your **Apple Developer Program Team**.
5. Update the **Bundle Identifier** matching your App Store Connect app ID (e.g., `com.aroundu.aroundu`).
6. Ensure the **Background Modes** capability is enabled with the **Location updates** checkbox checked.

---

## 7. Compiling and Building the Releases

Once configuration files and keys are complete, run the following compilation routines.

### A. Cleaning Project Cache

Always clean build artifacts before compiling release versions:

```bash
flutter clean
flutter pub get
```

### B. Android Release Build

Compile an Android App Bundle (AAB), which is optimized for Google Play store submissions:

```bash
flutter build appbundle --release
```

- **Output Path**: `build/app/outputs/bundle/release/app-release.aab`
- _Alternatively_, if you need a direct installable APK for side-loading:
  ```bash
  flutter build apk --release
  ```

### C. iOS Release Build

Compile a release IPA container:

```bash
flutter build ipa --release
```

- **Output Path**: `build/ios/archive/Runner.xcarchive` / `build/ios/ipa/aroundu.ipa`
- Use Xcode's Organizer (`Window` ➔ `Organizer` in Xcode) to select the archive and upload it to App Store Connect/TestFlight.

---

## 8. Web App Deployment to Firebase Hosting (Optional)

If you plan to compile a Web preview version of AroundU:

### A. Initialize Hosting

Run the initialization wizard from your project root:

```bash
firebase init hosting
```

1. Select **Use an existing project** and select your AroundU project.
2. Enter the public directory folder: **`build/web`**
3. Configure as a single-page app (rewrite all URLs to `/index.html`): **`Yes`**
4. Set up automatic builds/deploys with GitHub: **`No`** (unless CI/CD is required).

### B. Compile and Deploy Web Build

Compile the release bundle and upload to Firebase:

```bash
flutter build web --release
firebase deploy --only hosting
```

- Your app will be live at: `https://<your-project-id>.web.app`

---

## 9. Post-Deployment Checklist & Production Upgrades

### A. Profile Image Handling Optimization (Bypassed via Base64 & Firestore)

To run the app fully on the Firebase Spark (free) tier without requiring the pay-as-you-go Blaze plan (which Firebase Storage requires for creation in many regions), AroundU uses a custom offline/on-device compression pipeline:

1. During profile onboarding ([onboarding_providers.dart](file:///c:/Users/admin/StudioProjects/AroundU/lib/features/onboarding/presentation/controllers/onboarding_providers.dart)), user images are processed locally on-device.
2. They are resized down to a width of `160px` via native codecs and compressed to save document space.
3. The compressed bytes are encoded as a Base64 string prefixed with `base64:` and stored directly in the Firestore user profile document.
4. Throughout the UI (cards, chats, settings, match overlays), the helper functions in [image_helper.dart](file:///c:/Users/admin/StudioProjects/AroundU/lib/core/widgets/image_helper.dart) dynamically decode and load the image data using `MemoryImage`, while falling back to standard `NetworkImage` for external mockup URLs.

This completely bypasses the need for Firebase Storage setup or Blaze tier activation.

### B. Monitoring and Crash Reports

Add Firebase Crashlytics to report runtime crashes on users' devices:

1. Run: `flutter pub add firebase_crashlytics`
2. Configure initialization in `main.dart`:
   ```dart
   FlutterError.onError = FirebaseCrashlytics.instance.recordFlutterFatalError;
   ```

---

## 10. Automated User & Nested Data Deletion on Authentication Removal

By default, Firebase Authentication and Cloud Firestore are completely decoupled. When an administrator deletes a user from the **Firebase Console ➔ Authentication** tab:
1. Firebase Auth deletes the authentication credential.
2. Firestore documents and nested subcollections **remain intact** because Firestore does not monitor Auth deletion events automatically.
3. Client-side Flutter code cannot run because the deletion was performed in the Firebase Console.

To guarantee that deleting a user from the Authentication tab automatically deletes all their Firestore data and nested subcollections, use one of the following automated solutions.

---

### Method A: Deploy the Firebase Cloud Function (Recommended & Pre-configured)

The repository includes a ready-to-deploy Cloud Function at [`functions/index.js`](file:///c:/Users/admin/StudioProjects/AroundU/functions/index.js) listening to `functions.auth.user().onDelete()`.

#### What it deletes automatically:
- **Root Profile & Subcollections:** Recursively deletes `/users/{uid}` and all nested subcollections using `db.recursiveDelete()`.
- **Likes:** All documents in `/likes` where `senderId == uid` or `receiverId == uid`.
- **Connection Requests:** All documents in `/connection_requests` where `senderId == uid` or `receiverId == uid`.
- **Matches & Chat Messages:** All documents in `/matches` containing `uid` in `userIds`, plus recursively deletes `/chats/{matchId}` and all nested `/messages` and `/typing` subcollections.
- **Blocks:** All documents in `/blocks` where `blockerId == uid` or `blockedId == uid`.
- **Proximity Rooms:** All proximity rooms created by `uid` and their nested message subcollections.
- **Storage:** All profile photos and files under `users/{uid}/`.

#### How to Deploy:
1. Ensure the Firebase CLI is installed:
   ```bash
   npm install -g firebase-tools
   ```
2. Log in and initialize:
   ```bash
   firebase login
   firebase use aroundu-f57a3
   ```
3. Deploy the function:
   ```bash
   firebase deploy --only functions
   ```
*Note: Firebase Cloud Functions requires the Firebase Blaze (pay-as-you-go) billing plan (generous free tier includes 2M function invocations/month).*

---

### Method B: Firebase Official Extension "Delete User Data" (No-Code Alternative)

If you prefer an official Google pre-built extension:
1. Open the [Firebase Console](https://console.firebase.google.com/) and navigate to **Extensions**.
2. Search for and install **Delete User Data** (`firebase/delete-user-data`).
3. Set **Firestore paths** to: `users/{UID}`
4. Enable **Delete all subcollections**: `Yes`
5. Set **Storage paths** to: `users/{UID}`
6. Click **Install extension**.

---

### Method C: Immediate / Retroactive Python Cleanup Script

For accounts that were **already** deleted from the Authentication tab prior to deploying the Cloud Function, use [`scripts/cleanup_deleted_users.py`](file:///c:/Users/admin/StudioProjects/AroundU/scripts/cleanup_deleted_users.py).

#### 1. Google Cloud IAM Service Account Permissions:
Make sure your service account (`firebase-adminsdk-fbsvc@aroundu-f57a3.iam.gserviceaccount.com` in [`firebase-key.json`](file:///c:/Users/admin/StudioProjects/AroundU/firebase-key.json)) has Firestore permissions:
1. Open the [Google Cloud Console IAM Page](https://console.cloud.google.com/iam-admin/iam?project=aroundu-f57a3).
2. Locate the service account `firebase-adminsdk-fbsvc@aroundu-f57a3.iam.gserviceaccount.com`.
3. Click the pencil icon (**Edit principal**).
4. Click **Add another role** and assign **Cloud Datastore User** (or **Firebase Admin**).
5. Click **Save**.

#### 2. Run the Script:
- **Dry-run (preview what would be deleted without making changes):**
  ```bash
  python scripts/cleanup_deleted_users.py --dry-run
  ```
- **Live execution (permanently delete all orphaned Firestore data and subcollections):**
  ```bash
  python scripts/cleanup_deleted_users.py --execute
  ```
- **Purge a specific UID on demand:**
  ```bash
  python scripts/cleanup_deleted_users.py --uid <TARGET_UID> --execute
  ```

