import 'package:get/get.dart';

/// Bridges a controller's `update()` notifier to a reactive counter.
///
/// `Obx` only rebuilds when its builder reads an observable. A controller that
/// derives its state from a repository still notifies through `update()` (the
/// repositories are converted in a later pass), so this mixin exposes a
/// [revision] counter that is bumped on every notification. A view reads
/// `controller.revision` inside its `Obx` to subscribe to the same changes a
/// `GetBuilder` would have received.
///
/// Remove this once every repository exposes its own observables.
mixin ReactiveRevision on GetxController {
  final RxInt _revision = 0.obs;

  /// Bumped on every [update], so an `Obx` that reads it rebuilds.
  int get revision => _revision.value;

  @override
  void update([List<Object>? ids, bool condition = true]) {
    if (condition) _revision.value++;
    super.update(ids, condition);
  }
}
