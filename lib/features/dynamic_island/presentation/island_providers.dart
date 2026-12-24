import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/di/service_locator.dart';
import '../domain/dynamic_island_controller.dart';

final StateNotifierProvider<DynamicIslandController, DynamicIslandState>
dynamicIslandControllerProvider =
    StateNotifierProvider<DynamicIslandController, DynamicIslandState>((
      Ref ref,
    ) {
      // StateNotifierProvider ya libera el notificador al desmontarse; registrar
      // un segundo onDispose provocaría un doble dispose en modo debug.
      return DynamicIslandController(settings: sl(), engine: sl());
    });
