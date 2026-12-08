{
  description = "NixOS on the Orange Pi Zero 2W and its expansion board";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.05";

  outputs =
    { self, nixpkgs }:
    let
      lib = nixpkgs.lib;
      systems = [
        "x86_64-linux"
        "aarch64-linux"
      ];
      forAllSystems = f: lib.genAttrs systems (system: f system nixpkgs.legacyPackages.${system});

      # examples/minimal.nix, with the kernel, its modules and U-Boot built
      # on `system`: natively on aarch64, cross-compiled on x86_64.
      example =
        system:
        lib.nixosSystem {
          modules = [
            self.nixosModules.sd-image
            ./examples/minimal.nix
            {
              nixpkgs.hostPlatform = "aarch64-linux";
              hardware.orangepi-zero2w.kernelBuildPlatform = if system == "aarch64-linux" then null else system;
            }
          ];
        };
    in
    {
      nixosModules = {
        # A file, not the directory: sd-image.nix imports ./default.nix, and
        # NixOS deduplicates a module by its path, so the two must match.
        default = ./modules/default.nix;
        sd-image = ./modules/sd-image.nix;
      };

      # Both systems build the same aarch64 image; x86_64 cross-compiles the
      # kernel, its modules and U-Boot, and needs aarch64 emulation or an
      # aarch64 builder for the rest (README, "Builds").
      packages = forAllSystems (
        system: _: {
          sd-image = (example system).config.system.build.sdImage;
          u-boot = (example system).config.system.build.u-boot;
        }
      );

      formatter = forAllSystems (_: pkgs: pkgs.nixfmt-tree);

      # Linters do not care about the target platform; x86_64 alone covers
      # everything. `nix flake check` builds these and evaluates the
      # packages above for its own system (all systems with --all-systems).
      checks.x86_64-linux =
        let
          pkgs = nixpkgs.legacyPackages.x86_64-linux;

          # The parts the example leaves out: the board alone, the board
          # with the Wi-Fi, and HDMI and Bluetooth. Only evaluated; the
          # context is dropped so that nothing for aarch64 is built.
          variant =
            parts:
            (lib.nixosSystem {
              modules = [
                self.nixosModules.default
                {
                  nixpkgs.hostPlatform = "aarch64-linux";
                  hardware.orangepi-zero2w = parts;
                  boot.loader.grub.enable = false;
                  fileSystems."/" = {
                    device = "/dev/disk/by-label/NIXOS_SD";
                    fsType = "ext4";
                  };
                  system.stateVersion = "26.05";
                }
              ];
            }).config.system.build.toplevel.drvPath;
          lint =
            name: inputs: cmd:
            pkgs.runCommand "check-${name}" { nativeBuildInputs = inputs; } ''
              cd ${self}
              ${cmd}
              touch $out
            '';
        in
        {
          nixfmt = lint "nixfmt" [ pkgs.nixfmt ] "find . -name '*.nix' -exec nixfmt --check {} +";
          deadnix = lint "deadnix" [ pkgs.deadnix ] "deadnix --fail .";
          eval = pkgs.writeText "check-eval" (
            builtins.unsafeDiscardStringContext (toString [
              (variant { wifi.enable = false; })
              (variant { })
              (variant {
                wifi.enable = false;
                kernelBuildPlatform = "x86_64-linux";
              })
              (variant {
                hdmi.enable = true;
                bluetooth.enable = true;
              })
            ])
          );
        };
    };
}
