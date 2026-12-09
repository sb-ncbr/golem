import 'dart:convert';

import 'package:web/web.dart' as web;

/// Remembers the colors the user picked for motifs (motif id -> ARGB) in the
/// browser's local storage, so they survive a page reload.
///
/// Failures (storage disabled, quota, corrupt value) are silently ignored:
/// the colors are a convenience, never a reason to break the analysis.
class MotifColorStore {
  static const _key = 'golem.motifColors.v1';

  static Map<String, int> load() {
    try {
      final raw = web.window.localStorage.getItem(_key);
      if (raw == null) return {};
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      return {
        for (final entry in decoded.entries)
          if (entry.value is int) entry.key: entry.value as int,
      };
    } catch (_) {
      return {};
    }
  }

  static void save(Map<String, int> colors) {
    try {
      web.window.localStorage.setItem(_key, jsonEncode(colors));
    } catch (_) {
      // see above
    }
  }
}
