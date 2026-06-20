{
  description = "live-lrc — floating Quickshell widget showing time-synced lyrics for the playing track";

  inputs = {
    nixpkgs.url = "nixpkgs/nixos-unstable";

    quickshell = {
      # Pinned to the v0.3.0 release — the API this project is built against.
      # Must use the fully-qualified refs/tags/ form: a bare ?ref=v0.3.0 is
      # treated as a branch (refs/heads/) and fails to resolve.
      # (Bump the tag and re-verify against context7 docs before changing.)
      url = "git+https://git.outfoxxed.me/outfoxxed/quickshell?ref=refs/tags/v0.3.0";
      # MUST follow our nixpkgs to avoid mismatched-Qt crashes.
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs = { self, nixpkgs, quickshell }:
    let
      systems = [ "x86_64-linux" "aarch64-linux" ];
      forAll = f: nixpkgs.lib.genAttrs systems (system: f system);
      pkgsFor = system: import nixpkgs { inherit system; };
      qsFor = system: quickshell.packages.${system}.default;
    in
    {
      packages = forAll (system:
        let
          pkgs = pkgsFor system;
          quickshellPkg = qsFor system;
        in
        {
          default = pkgs.stdenv.mkDerivation {
            pname = "live-lrc";
            version = "0.1.0";
            src = self;

            nativeBuildInputs = [ pkgs.makeWrapper ];

            # No build step: QML is interpreted and the Python backend is pure
            # stdlib. We just stage the files and wrap a launcher.
            dontBuild = true;

            installPhase = ''
              runHook preInstall

              mkdir -p $out/share/live-lrc
              cp -r shell.qml qml live_lrc $out/share/live-lrc/

              # Launcher: run quickshell against our config with python3 on PATH
              # and the live_lrc package importable.
              makeWrapper ${quickshellPkg}/bin/qs $out/bin/live-lrc \
                --add-flags "-p $out/share/live-lrc/shell.qml" \
                --prefix PATH : ${pkgs.python3}/bin \
                --set LIVE_LRC_PYTHON ${pkgs.python3}/bin/python3 \
                --set LIVE_LRC_ROOT $out/share/live-lrc

              runHook postInstall
            '';

            meta = {
              description = "Floating Quickshell widget with time-synced lyrics";
              platforms = pkgs.lib.platforms.linux;
              mainProgram = "live-lrc";
            };
          };
        });

      devShells = forAll (system:
        let pkgs = pkgsFor system; in
        {
          default = pkgs.mkShell {
            packages = [
              (qsFor system)   # quickshell / qs CLI, pinned to v0.3.0
              pkgs.python3     # stdlib-only backend; no venv needed
              pkgs.playerctl   # handy for poking MPRIS while developing
              pkgs.qt6.qtdeclarative  # qml tooling for ad-hoc testing
            ];
            shellHook = ''
              echo "live-lrc dev shell — quickshell $(qs --version 2>/dev/null || echo v0.3.0)"
              echo "  run widget:   qs -p ./shell.qml"
              echo "  test backend: python3 -m live_lrc.fetch --title ... --artist ..."
              export LIVE_LRC_PYTHON=python3
              export LIVE_LRC_ROOT=$PWD
            '';
          };
        });
    };
}
