{

  description = "Basic C++ project using Zig as build system with clangd support";

  inputs = {
    flake-utils.url = "github:numtide/flake-utils";
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
  };

  outputs =
    {
      self,
      nixpkgs,
      flake-utils,
      ...
    }:
    flake-utils.lib.eachDefaultSystem (
      system:
      let
        pkgs = import nixpkgs { inherit system; };
        lib = nixpkgs.lib;
        composeLibraryPath =
          packages: lib.concatStringsSep ":" (map (pkg: "${pkg.out or pkg}/lib") packages);
        composeIncludePath =
          packages: lib.concatStringsSep ":" (map (pkg: "${pkg.dev or pkg}/include") packages);
        buildLibraries = [
          pkgs.openssl
          pkgs.hiredis
          pkgs.zlib
          pkgs.pcre2
          pkgs.readline
          pkgs.jemalloc
        ];
        buildShellHook = extraIncludePackages: ''
          unset NIX_CFLAGS_COMPILE
          # Standard compiler env vars, honoured by zig natively, so the
          # build graph carries no pkg-config include/link plumbing:
          # CPATH for headers (mysql.h sits in include/mysql, not include)
          # and LIBRARY_PATH for the final link (mysqlclient has no .pc).
          export CPATH="${
            composeIncludePath (buildLibraries ++ extraIncludePackages)
          }:${pkgs.mysql84}/include/mysql"
          export LIBRARY_PATH="${composeLibraryPath (buildLibraries ++ [ pkgs.mysql84 ])}"
        '';
      in
      {
        devShells = {
          default = pkgs.mkShell.override { stdenv = pkgs.clangStdenv; } {
            nativeBuildInputs = with pkgs; [
              # Dev tools
              zig_0_17 # keep in sync with Dockerfile ZIG_VERSION (libc detection)
              zls
              pkg-config # zig uses this for .linkSystemLibrary()
              clang-tools
              lldb
              python3 # llms love python..
              bun # scripts tooling (seed_db, extract_assets, deploy)
              gdb
              netcat
              skopeo # inspect/copy container images
              zstd # fast image archive compression
              jq # json wrangling for image/manifest inspection

              # Libraries
              zlib
              pcre2
              doctest
              jemalloc
              openssl
              hiredis
              readline
              ncurses
              mysql84

              # Runs from apps/resources-tool regardless of the caller's cwd
              (pkgs.writeShellScriptBin "resources-tool" ''
                root=''${ARENACRAFT_ROOT:-$(${pkgs.git}/bin/git rev-parse --show-toplevel)} || exit 1
                cd "$root/apps/resources-tool" || exit 1
                exec ${pkgs.zig_0_17}/bin/zig build run-resources-tool -- "$@"
              '')
            ];

            # header-only unit testing framework
            shellHook = buildShellHook [ pkgs.doctest ] + ''
              export ARENACRAFT_ROOT=$(${pkgs.git}/bin/git rev-parse --show-toplevel)
              # Share Zig's build cache across Arenacraft worktrees.
              export ZIG_LOCAL_CACHE_DIR="''${ZIG_LOCAL_CACHE_DIR:-''${XDG_CACHE_HOME:-$HOME/.cache}/zig-arenacraft}"
            '';
          };
        };
      }
    );
}
