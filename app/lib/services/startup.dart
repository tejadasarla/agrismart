import 'dart:async';

/// Completes once Supabase is set up. It can take a moment (it may refresh the login
/// over the network), so the app draws the splash screen first and waits for this.
final supabaseReady = Completer<void>();
