import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Global Supabase configuration and client accessor for AroundU.
class SupabaseConfig {
  static const String supabaseUrl = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: 'https://lmbilqgougwqazkdsxaq.supabase.co',
  );

  static const String supabaseAnonKey = String.fromEnvironment(
    'SUPABASE_ANON_KEY',
    defaultValue: 'sb_publishable_cGGOQpoHRFPIiLVB46tM_Q_aeVVdlO6',
  );

  static const String googleClientId = String.fromEnvironment(
    'GOOGLE_CLIENT_ID',
    defaultValue: '243543134711-fmdoujf792lj63nld2af2k210v3ltmuo.apps.googleusercontent.com',
  );

  /// Checks if valid (non-placeholder) Supabase credentials have been supplied.
  static bool get isConfigured =>
      supabaseUrl != 'https://placeholder.supabase.co' &&
      supabaseAnonKey != 'placeholder-anon-key' &&
      supabaseUrl.isNotEmpty &&
      supabaseAnonKey.isNotEmpty;

  /// Initializes the Supabase client.
  static Future<void> initialize() async {
    try {
      await Supabase.initialize(
        url: supabaseUrl,
        publishableKey: supabaseAnonKey,
        debug: kDebugMode,
      );
      debugPrint('[SupabaseConfig] Supabase initialized successfully. Configured: $isConfigured');
    } catch (e) {
      debugPrint('[SupabaseConfig] Failed to initialize Supabase: $e');
    }
  }

  /// Convenience getter for the global SupabaseClient.
  static SupabaseClient get client => Supabase.instance.client;

  /// Returns true when a Supabase RPC call failed because the function has not
  /// yet been deployed in the target database (allowing graceful fallback).
  static bool isMissingRpcError(Object error) {
    if (error is PostgrestException) {
      final msg = error.message.toLowerCase();
      return error.code == 'PGRST202' ||
          error.code == '42883' ||
          error.code == '404' ||
          msg.contains('could not find the function') ||
          msg.contains('does not exist');
    }
    return false;
  }
}
