{
  lib,
  stdenv,
  fetchFromGitHub,
  fetchurl,
  apple-sdk_15,
  callPackage,
  cctools,
  gitMinimal,
  installAgentSkills,
  llvmPackages,
  makeBinaryWrapper,
  patchelf,
  versionCheckHook,
  writeShellScriptBin,
  xcbuild,
}:

let
  inherit (stdenv.hostPlatform) isDarwin isLinux system;

  # Blood is written in Blood, so an earlier release has to compile it. This is
  # upstream's own pin, copied unchanged from .github/release/seed.json.
  seedPin = lib.importJSON ./seed.json;

  archives = {
    aarch64-darwin = "macos-arm64";
    aarch64-linux = "linux-arm64";
    x86_64-linux = "linux-x86_64";
  };

  # Blood compiles for macOS 15 by default, but nixpkgs defaults to an older SDK.
  # On Linux it links with lld, which has to be wrapped to find libraries.
  clang =
    if isDarwin then
      llvmPackages.clang.override {
        apple-sdk = apple-sdk_15;
        bintools = llvmPackages.clang.bintools.override { apple-sdk = apple-sdk_15; };
      }
    else
      llvmPackages.clang.override { inherit (llvmPackages) bintools; };

  # The flags of cc-wrapper are for the host, and clang refuses some of them for
  # WebAssembly.
  cc = writeShellScriptBin "clang" ''
    for arg; do
      case $arg in
        --target=wasm* | wasm32-*) exec ${lib.getExe llvmPackages.clang-unwrapped} "$@" ;;
      esac
    done
    exec ${lib.getExe clang} "$@"
  '';

  wrapperArgs = [
    "--set-default"
    "BLOOD_CC"
    (lib.getExe cc)
    "--suffix"
    "PATH"
    ":"
    (lib.makeBinPath [
      clang
      clang.bintools
      llvmPackages.lld # wasm-ld
      llvmPackages.llvm # llvm-ar, llvm-objcopy, llvm-symbolizer
      gitMinimal # blood pkg
    ])
  ]
  ++ lib.optionals isDarwin [
    "--set-default"
    "DEVELOPER_DIR"
    "${apple-sdk_15}"
  ];
in
stdenv.mkDerivation (finalAttrs: {
  pname = "blood";
  version = "0.0.26";

  __structuredAttrs = true;
  strictDeps = true;

  src = fetchFromGitHub {
    owner = "anomalyco";
    repo = "blood";
    tag = "v${finalAttrs.version}";
    hash = "sha256-HQdj0UvUekbx+k2jWiTTFpbZkV0RNyBfunzKDUxFvcw=";
  };

  seed = fetchurl {
    url = "https://github.com/anomalyco/blood/releases/download/${seedPin.tag}/blood-${lib.removePrefix "v" seedPin.tag}-${archives.${system}}.tar.gz";
    sha256 = seedPin.sha256.${archives.${system}};
  };

  patches = [ ./darwin-sandbox.patch ];

  postPatch = ''
    # C code in a dependency may only include headers of the system. That is the
    # Nix store here, as the Cellar is for Homebrew.
    substituteInPlace compiler/emit/native/probe/paths.blood \
      --replace-fail '["/opt/homebrew/Cellar", ' '["${builtins.storeDir}", "/opt/homebrew/Cellar", '
  ''
  # Blood runs Apple's tools by absolute path, which needs Xcode and does not work
  # in the sandbox. nixpkgs' xcrun finds the same tools on PATH and in the SDK.
  + lib.optionalString isDarwin ''
    substituteInPlace compiler/drive_core/toolchain/link_apple.blood \
      --replace-fail '"/usr/bin/xcrun"' '"${lib.getExe' xcbuild "xcrun"}"' \
      --replace-fail '"/usr/bin/libtool"' '"${lib.getExe' cctools.libtool "libtool"}"' \
      --replace-fail '"/usr/bin/ld"' '"${lib.getExe' clang.bintools "ld"}"'
    substituteInPlace compiler/drive_core/toolchain/link_toolchain.blood \
      --replace-fail 'if !(lto is LtoMode.Off) { cc_path.clone() } else { "/usr/bin/clang" }' \
        'if kind is LinkKind.CDylib || !(lto is LtoMode.Off) { cc_path.clone() } else { "/usr/bin/clang" }'
  '';

  # The seed does not have the patch.
  sandboxProfile = ''
    (allow file-read-metadata (literal "/usr/bin/clang"))
  '';

  nativeBuildInputs = [
    clang
    installAgentSkills
    makeBinaryWrapper
  ]
  ++ lib.optionals isLinux [ patchelf ];

  dontConfigure = true;

  env = {
    BLOOD_CC = lib.getExe cc;
    # Compile everything from source, without a cache or a bundled library.
    BLOOD_CALLS = "off";
    BLOOD_DIRECT_LD = "0";
    BLOOD_OBJ_CACHE = "0";
    BLOOD_STD_STORE = "0";
  }
  // lib.optionalAttrs isLinux {
    # Blood compiles for AVX2 or ARMv8.2 by default. The compiler itself has to
    # run on every CPU that nixpkgs supports.
    BLOOD_CPU = "generic";
  };

  # The steps of upstream's .github/workflows/compiler-release.yml, without the
  # profile-guided optimization.
  buildPhase = ''
    runHook preBuild

    export HOME=$TMPDIR/home BLOOD_JOBS=$NIX_BUILD_CORES BLOOD_THREADS=$NIX_BUILD_CORES
    mkdir -p $HOME stage seed

    tar -xzf $seed -C seed blood
  ''
  + lib.optionalString isLinux ''
    patchelf --set-interpreter ${clang.bintools.dynamicLinker} seed/blood
  ''
  + ''

    sh tools/stage-bootstrap-ws.sh $TMPDIR/compiler .
    (cd $TMPDIR/compiler && BLOOD_LTO=thin $NIX_BUILD_TOP/$sourceRoot/seed/blood \
      --db $TMPDIR/compiler-db build blood.drive.main -o $NIX_BUILD_TOP/$sourceRoot/stage/blood)
  ''
  # Blood seals std-store to the exact bytes of the compiler, so nothing may
  # change the binary from here on.
  + lib.optionalString isLinux ''
    $STRIP --strip-all stage/blood
  ''
  + ''
    # std-store has to match the target that Blood uses when these are unset.
    env -u MACOSX_DEPLOYMENT_TARGET -u BLOOD_CPU stage/blood build --std-store stage/std-store

    mkdir -p $TMPDIR/bdev/{apps,pkg}
    cp -R std $TMPDIR/bdev/
    cp -R pkg/{binfmt,tar} $TMPDIR/bdev/pkg/
    cp -R apps/bdev $TMPDIR/bdev/apps/
    echo 'Workspace { members: ["std", "pkg/binfmt", "pkg/tar", "apps/bdev"] }' > $TMPDIR/bdev/workspace.blood
    (cd $TMPDIR/bdev && $NIX_BUILD_TOP/$sourceRoot/stage/blood \
      --db $TMPDIR/bdev-db build bdev.main -o $NIX_BUILD_TOP/$sourceRoot/stage/blood-dev)
  ''
  + lib.optionalString isLinux ''
    $STRIP --strip-all stage/blood-dev
  ''
  + ''
    sh tools/stage-compiler-share.sh --stage --root . --version ${finalAttrs.version} \
      --bdev stage/blood-dev --share-out stage/share --readme-out stage/README.md \
      --epoch $SOURCE_DATE_EPOCH

    runHook postBuild
  '';

  # The skill for coding agents comes from share, where the version is filled in.
  dontInstallAgentSkills = true;

  # Blood looks for std-store and share next to its own executable.
  installPhase = ''
    runHook preInstall

    mkdir -p $out/lib
    cp -R stage $out/lib/blood
    install -Dm644 -t $out/share/doc/blood LICENSE THIRD-PARTY-NOTICES.md UNICODE-LICENSE.txt
    mv $out/lib/blood/README.md $out/share/doc/blood/
    for program in blood blood-dev; do
      makeWrapper $out/lib/blood/$program $out/bin/$program ${lib.escapeShellArgs wrapperArgs}
    done
    cp -R stage/share/skill $TMPDIR/blood
    installSkill $TMPDIR/blood

    runHook postInstall
  '';

  dontStrip = true;
  dontPatchELF = true;

  doInstallCheck = true;
  nativeInstallCheckInputs = [ versionCheckHook ];
  # Fails if Blood does not accept std-store and has to compile the library again.
  postInstallCheck = ''
    env -u BLOOD_STD_STORE -u BLOOD_CPU sh tools/check-packaged-std.sh $out/bin/blood
  '';

  passthru = {
    inherit clang;
    tests = callPackage ./tests.nix { blood = finalAttrs.finalPackage; };
    updateScript = ./update.sh;
  };

  meta = {
    description = "Systems programming language with ownership, effects and incremental checks";
    longDescription = ''
      Blood compiles to native code and WebAssembly. It is a young language: there
      is no backward compatibility before 1.0.

      By default, programs that it builds need macOS 15, a CPU with AVX2 on
      x86_64-linux, or ARMv8.2 on aarch64-linux. Set MACOSX_DEPLOYMENT_TARGET or
      BLOOD_CPU to change that.
    '';
    homepage = "https://blood-lang.org";
    changelog = "https://github.com/anomalyco/blood/releases/tag/v${finalAttrs.version}";
    license = lib.licenses.mit;
    sourceProvenance = with lib.sourceTypes; [
      fromSource
      binaryNativeCode # seed
    ];
    mainProgram = "blood";
    maintainers = [ ];
    platforms = lib.attrNames archives;
  };
})
