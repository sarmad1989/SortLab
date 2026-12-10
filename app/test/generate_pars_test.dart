// Regenerates the par table in lib/game_engine/level_pars.dart (only needed if the level
// generator changes). Run by hand:
//   $env:PAR_GEN='1'; flutter test test/generate_pars_test.dart
// then copy build/level_pars.txt into levelPars.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sort_lab/game_engine/level_stars.dart';
import 'package:sort_lab/game_engine/puzzle_generator.dart';

void main() {
  test('generate pars', () {
    final pars = [for (var l = 1; l <= Levels.count; l++) LevelStars.computePar(Levels.build(l), seed: l, runs: 30)];
    File('build/level_pars.txt').writeAsStringSync(pars.join(', '));
  }, skip: Platform.environment['PAR_GEN'] != '1', timeout: const Timeout(Duration(minutes: 30)));
}
