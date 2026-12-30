{
  lib,
  runCommandCC,
  stdenv,
  blood,
  gitMinimal,
  wasmtime,
  zlib,
}:

let
  # stdenv brings its own SDK and compiler settings, which Blood has to cope with.
  test =
    name: nativeBuildInputs: script:
    runCommandCC "blood-test-${name}"
      {
        nativeBuildInputs = [ blood ] ++ nativeBuildInputs;
        buildInputs = [ zlib ];
        strictDeps = true;
      }
      ''
        export HOME=$TMPDIR
        cp -R --no-preserve=mode ${blood.src} source
        cd source
        ${script}
        touch $out
      '';
in
{
  hello = test "hello" [ ] ''
    cd $TMPDIR
    blood new hello
    cd hello
    blood check
    blood test
    blood build --release -o hello
    [ "$(./hello)" = "hello from hello" ]
  '';

  # C sources in a Blood package.
  c-library = test "c-library" [ ] ''
    cd examples/c-library
    blood test
    blood build stats.main -o stats
    [ "$(./stats)" = "mean 5.0, with 1 of 3 above it" ]
  '';

  # C sources in a dependency, which Blood checks more strictly.
  external = test "external" [ gitMinimal ] ''
    cp -R --no-preserve=mode ${./test-external} $TMPDIR/external
    cd $TMPDIR/external/library
    git init --quiet --initial-branch=main
    git add .
    git -c user.name=test -c user.email=test commit --quiet --message=test
    cd ../program
    substituteInPlace package.blood --replace-fail @library@ file://$TMPDIR/external/library
    blood pkg lock
    blood build program.main -o program
    [ "$(./program)" = 65 ]
  '';

  # A Blood library in a C program, linked in both ways.
  c-host = test "c-host" [ ] ''
    cd examples/c-host
    blood build words --release --emit staticlib --emit-header words.h -o libwords.a
    $CC host.c libwords.a -o static
    ./static | tee static.txt
    grep -q "words counted on 4 threads: 12" static.txt

    library=$PWD/libwords${stdenv.hostPlatform.extensions.sharedLibrary}
    blood build words --release --emit cdylib -o $library
    $CC host.c $library -Wl,-rpath,$PWD -o shared
    ./shared | diff static.txt -
  '';

  # A library from nixpkgs, found through buildInputs.
  zlib = test "zlib" [ ] ''
    cp -R --no-preserve=mode ${./test-zlib} $TMPDIR/deflate
    cd $TMPDIR/deflate
    blood build deflate.main -o deflate
    [ "$(./deflate)" = "adler32 300286872" ]
  '';

  wasm = test "wasm" [ wasmtime ] ''
    cd $TMPDIR
    blood new hello
    cd hello
    blood build hello.main --target wasm32-wasip1 -o hello.wasm
    [ "$(wasmtime hello.wasm)" = "hello from hello" ]
  '';
}
// lib.optionalAttrs stdenv.hostPlatform.isDarwin {
  # Objective-C and Metal, without Xcode.
  ui = test "ui" [ ] ''
    blood build ui.smoke.main -o ui-smoke
  '';
}
