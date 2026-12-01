{
  inputs = {
    nixpkgs.url = "https://channels.nixos.org/nixos-unstable/nixexprs.tar.zst";

    upsilon = {
      url = "git+https://github.com/UpsilonNumworks/Upsilon.git?submodules=1";
      flake = false;
    };
  };

  outputs =
    {
      self,
      nixpkgs,
      upsilon,
      ...
    }:
    let
      inherit (nixpkgs) lib;

      systems = [
        "x86_64-linux"
        "aarch64-linux"
        "aarch64-darwin"
      ];
      forAllSystems = f: lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});

      package = import ./package.nix;
    in
    {
      devShells = forAllSystems (pkgs: {
        default = pkgs.mkShell {
          packages = with pkgs; [
            dfu-util
          ];

          nativeBuildInputs = with pkgs; [
            gcc-arm-embedded-13
            pkg-config
            python3
            freetype
          ];

          buildInputs = with pkgs; [
            libpng
            libjpeg
            libX11
            libxext
          ];
        };
      });

      packages =
        let
          version = self.shortRev or self.dirtyShortRev or "unknown";
          src = upsilon;
          models = [
            "n0100"
            "n0110"
            "n0110-bootloader"
            # "n0115"
            "n0115-bootloader"
          ];
          formats = [
            "dfu"
            "bin"
          ];
        in
        forAllSystems (
          pkgs:
          rec {
            simulator = pkgs.callPackage package { inherit src version; };
            default = simulator;
          }
          //
            lib.genAttrs'
              (lib.cartesianProduct {
                model = models;
                format = formats;
              })
              (
                { model, format }:
                lib.nameValuePair "device-${model}-${format}" (
                  pkgs.callPackage package {
                    platform = "device";
                    inherit
                      version
                      src
                      model
                      format
                      ;
                  }
                )
              )
        );
    };
}
