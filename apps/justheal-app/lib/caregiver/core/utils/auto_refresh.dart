import 'dart:async';

import 'package:flutter/widgets.dart';

class _ResumeObserver with WidgetsBindingObserver {
  final VoidCallback onResume;
  _ResumeObserver(this.onResume);

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) onResume();
  }
}

/// Keeps a list screen fresh without the user pulling down: calls [onAutoRefresh] every [every]
/// while the screen is open and whenever the app comes back to the foreground — so a change an
/// admin makes (e.g. a new salary on a job) shows up on its own. Call [startAutoRefresh] in
/// initState and [stopAutoRefresh] in dispose. [onAutoRefresh] should refresh quietly (no spinner)
/// and ignore errors.
mixin AutoRefresh<T extends StatefulWidget> on State<T> {
  Timer? _autoRefreshTimer;
  late final _ResumeObserver _resumeObserver = _ResumeObserver(() {
    if (mounted) onAutoRefresh();
  });

  Future<void> onAutoRefresh();

  void startAutoRefresh({Duration every = const Duration(seconds: 45)}) {
    WidgetsBinding.instance.addObserver(_resumeObserver);
    _autoRefreshTimer = Timer.periodic(every, (_) {
      if (mounted) onAutoRefresh();
    });
  }

  void stopAutoRefresh() {
    _autoRefreshTimer?.cancel();
    WidgetsBinding.instance.removeObserver(_resumeObserver);
  }
}
