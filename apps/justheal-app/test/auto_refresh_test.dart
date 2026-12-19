import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nursenow_app/caregiver/core/utils/auto_refresh.dart';

class _Probe extends StatefulWidget {
  final void Function() onRefresh;
  const _Probe(this.onRefresh);
  @override
  State<_Probe> createState() => _ProbeState();
}

class _ProbeState extends State<_Probe> with AutoRefresh<_Probe> {
  @override
  void initState() {
    super.initState();
    startAutoRefresh(every: const Duration(seconds: 10));
  }

  @override
  void dispose() {
    stopAutoRefresh();
    super.dispose();
  }

  @override
  Future<void> onAutoRefresh() async => widget.onRefresh();

  @override
  Widget build(BuildContext context) => const SizedBox();
}

void main() {
  testWidgets('refreshes on a timer and when the app returns to the foreground, and stops once disposed',
      (tester) async {
    var calls = 0;
    await tester.pumpWidget(MaterialApp(home: _Probe(() => calls++)));

    await tester.pump(const Duration(seconds: 25));
    expect(calls, 2);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    expect(calls, 3);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 30));
    expect(calls, 3);
  });
}
