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

  /// Override via `--dart-define=AUTH_REDIRECT_URL=https://aroundu.app/login-callback`
  /// once Android App Links / iOS Universal Links are hosted on your verified domain.
  static const String authRedirectUrl = String.fromEnvironment(
    'AUTH_REDIRECT_URL',
    defaultValue: 'aroundu://login-callback',
  );

  /// Checks if valid (non-placeholder) Supabase credentials have been supplied.
  static bool get isConfigured =>
      supabaseUrl != 'https://placeholder.supabase.co' &&
      supabaseAnonKey != 'placeholder-anon-key' &&
      supabaseUrl.isNotEmpty &&
      supabaseAnonKey.isNotEmpty;

  /// Initializes the Supabase client with PKCE enabled for mobile/web OAuth.
  static Future<void> initialize() async {
    try {
      await Supabase.initialize(
        url: supabaseUrl,
        publishableKey: supabaseAnonKey,
        debug: kDebugMode,
        authOptions: const FlutterAuthClientOptions(
          authFlowType: AuthFlowType.pkce,
        ),
      );
      if (kDebugMode) {
        debugPrint('[SupabaseConfig] Supabase initialized successfully. Configured: $isConfigured');
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[SupabaseConfig] Failed to initialize Supabase: $e');
      }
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

  /// Returns true when an Edge Function returned 404 (not yet deployed).
  static bool isMissingEdgeFunctionError(Object error) {
    if (error is FunctionException) {
      return error.status == 404;
    }
    return false;
  }
}


