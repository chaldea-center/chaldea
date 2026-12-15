import 'package:code_assets/code_assets.dart';
import 'package:hooks/hooks.dart';
import 'package:native_toolchain_c/native_toolchain_c.dart';

void main(List<String> args) async {
  await build(args, (input, output) async {
    if (!input.config.buildCodeAssets) return;

    final targetOS = input.config.code.targetOS;
    final flags = <String>[if (targetOS == OS.linux) '-pthread', if (targetOS == OS.windows) '/EHsc'];

    final cbuilder = CBuilder.library(
      name: 'bond_solver_native',
      assetName: 'bond_solver_native',
      sources: [
        'native/bond_solver/bond_solver_c_api.cpp',
        'native/bond_solver/ce_first_engine.cpp',
        'native/bond_solver/general_engine.cpp',
      ],
      includes: ['native/bond_solver'],
      language: Language.cpp,
      std: 'c++17',
      // Link libc++ statically on Android so the .so is self-contained and
      // does not require bundling libc++_shared.so. Windows does not allow
      // setting cppLinkStdLib in native_toolchain_c.
      cppLinkStdLib: targetOS == OS.android ? 'c++_static' : null,
      optimizationLevel: OptimizationLevel.o3,
      buildMode: BuildMode.release,
      flags: flags,
    );

    await cbuilder.run(input: input, output: output);
  });
}
