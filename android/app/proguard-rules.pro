# Flutter ProGuard / R8 rules
-keepattributes *Annotation*,Signature,InnerClasses,EnclosingMethod

# flutter_local_notifications
-keep class com.dexterous.flutterlocalnotifications.** { *; }

# Google Sign-In & Play Services Auth
-keep class com.google.android.gms.auth.** { *; }
-keep class com.google.android.libraries.identity.googleid.** { *; }
-dontwarn com.google.errorprone.annotations.**
-dontwarn javax.annotation.**
