import 'package:fishtactix/features/fishing_session/data/fishing_auto_coordinator.dart';
import 'package:fishtactix/features/fishing_session/presentation/fishing_auto_lifecycle.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _Coordinator extends Fake implements FishingAutoCoordinator {
  final calls = <String>[];
  @override
  Future<void> resume() async => calls.add('resume');
  @override
  void pause() => calls.add('pause');
}

void main() => fishingAutoLifecycleTests();

void fishingAutoLifecycleTests() {
  testWidgets(
    'foreground observation follows app lifecycle independently of tab',
    (tester) async {
      final coordinator = _Coordinator();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            fishingAutoRuntimeEnabledProvider.overrideWithValue(true),
            fishingAutoCoordinatorProvider.overrideWithValue(coordinator),
          ],
          child: const FishingAutoLifecycle(child: SizedBox()),
        ),
      );
      expect(coordinator.calls, ['resume']);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      expect(coordinator.calls.last, 'pause');
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      expect(coordinator.calls.last, 'pause');
      final resumes = coordinator.calls.where((v) => v == 'resume').length;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(coordinator.calls.where((v) => v == 'resume').length, resumes + 1);
      await tester.pumpWidget(const SizedBox());
      expect(coordinator.calls.last, 'pause');
    },
  );

  testWidgets('detached startup cannot start observation until resumed', (
    tester,
  ) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.detached);
    final coordinator = _Coordinator();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          fishingAutoRuntimeEnabledProvider.overrideWithValue(true),
          fishingAutoCoordinatorProvider.overrideWithValue(coordinator),
        ],
        child: const FishingAutoLifecycle(child: SizedBox()),
      ),
    );
    expect(coordinator.calls, isNot(contains('resume')));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(coordinator.calls.last, 'resume');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('test scaffolds and disabled runtime do not construct sensors', (
    tester,
  ) async {
    var constructed = false;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          fishingAutoCoordinatorProvider.overrideWith((ref) {
            constructed = true;
            throw StateError('Disabled runtime constructed sensors.');
          }),
        ],
        child: const FishingAutoLifecycle(child: SizedBox()),
      ),
    );
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(constructed, isFalse);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
