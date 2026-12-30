{
  description = "The traffic of a network, live from Grafana";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs =
    { nixpkgs, ... }:
    let
      inherit (nixpkgs) lib;
      systems = [
        "aarch64-darwin"
        "aarch64-linux"
        "x86_64-linux"
      ];
      each = f: lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});
      # Blood is not in nixpkgs yet, so its package is in this repository.
      blood = pkgs: pkgs.callPackage ./nix/blood/package.nix { };
      # What the window needs on Linux. Blood compiles its window code with the app.
      window =
        pkgs: with pkgs; [
          fontconfig
          freetype
          harfbuzz
          libxcb
          libxkbcommon
          vulkan-loader
          wayland
          wgpu-native
        ];
      # Blood starts the C compiler without our environment, so a file tells it where to look.
      clang =
        pkgs:
        let
          paths =
            package: "-isystem ${lib.getDev package}/include\n-L${lib.getLib package}/lib";
          config = pkgs.writeText "window.cfg" ''
            -isystem ${pkgs.freetype.dev}/include/freetype2
            -isystem ${pkgs.harfbuzz.dev}/include/harfbuzz
            ${lib.concatMapStringsSep "\n" paths (window pkgs)}
          '';
        in
        pkgs.writeShellScriptBin "clang" ''
          exec ${lib.getExe (blood pkgs).clang} --config=${config} "$@"
        '';
    in
    {
      packages = each (pkgs: {
        blood = blood pkgs;
      });
      devShells = each (pkgs: {
        default = pkgs.mkShellNoCC (
          {
            packages = [
              (blood pkgs)
              pkgs.curl
            ];
            # Blood brings its own SDK.
            shellHook = "unset SDKROOT DEVELOPER_DIR MACOSX_DEPLOYMENT_TARGET";
          }
          // lib.optionalAttrs pkgs.stdenv.hostPlatform.isLinux {
            BLOOD_CC = lib.getExe (clang pkgs);
            LD_LIBRARY_PATH = lib.makeLibraryPath (window pkgs);
          }
        );
      });
    };
}
