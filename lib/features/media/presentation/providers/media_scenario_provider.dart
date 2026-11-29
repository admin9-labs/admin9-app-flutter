import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/startup/startup_provider.dart';
import '../../../../app/startup/startup_state.dart';
import '../../data/models/media_scenario.dart';
import '../../data/repositories/local_media_scenario_repository.dart';
import '../../data/repositories/media_scenario_repository.dart';

final mediaScenarioRepositoryProvider = Provider<MediaScenarioRepository>(
  (ref) => const LocalMediaScenarioRepository(),
);

final mediaScenarioCatalogProvider = Provider<MediaCatalog>((ref) {
  final accessMode = ref.watch(
    startupCoordinatorProvider.select((state) => state.accessMode),
  );
  return ref
      .watch(mediaScenarioRepositoryProvider)
      .load()
      .visibleFor(fullAccess: accessMode == AccessMode.full);
});
