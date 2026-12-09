# The Orange Pi Zero 2W: Allwinner H618 (4x Cortex-A53), AXP313A PMIC,
# microSD, onboard UWE5622 Wi-Fi, and a 24-pin FPC for Orange Pi's
# expansion board. Importing this module is what turns the board support
# on; the options below choose the parts.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.hardware.orangepi-zero2w;
in
{
  imports = [
    ./board.nix
    ./bluetooth.nix
    ./expansion-board.nix
    ./hdmi.nix
    ./video-decode.nix
    ./wifi.nix
  ];

  options.hardware.orangepi-zero2w = {
    expansionBoard.enable = lib.mkEnableOption ''
      Orange Pi's expansion board on the 24-pin FPC: 100M Ethernet, two
      USB-A ports, the RJ45 LEDs, the IR receiver, KEY1/KEY2 and PWR_ON.
      Off by default: it drives PC15 and PC16 as the LED outputs'';

    bluetooth.enable = lib.mkEnableOption ''
      the onboard Bluetooth, on the UWE5622's BT core. Needs wifi.enable,
      whose driver it shares. Turns hardware.bluetooth (BlueZ) on. Off by
      default: it adds two kernel patches (modules/bluetooth.nix)'';

    hdmi.enable = lib.mkEnableOption ''
      HDMI on the mini-HDMI connector. Off by default: it adds 42 kernel
      patches (modules/hdmi.nix)'';

    videoDecode.enable = lib.mkEnableOption ''
      hardware video decode on the video engine (Cedrus): MPEG-2, H.264,
      H.265 and VP8, through the V4L2 request API. Off by default: it adds
      two kernel patches (modules/video-decode.nix)'';

    wifi.enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        The onboard UWE5622 Wi-Fi, on Armbian's out-of-tree driver.
      '';
    };

    kernelBuildPlatform = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      example = "x86_64-linux";
      description = ''
        The platform that builds the kernel, its out-of-tree modules and
        U-Boot. null builds them natively on aarch64. The rest of the system
        stays native either way, so it still comes from the binary cache.

        With the expansion board or the Wi-Fi on, the kernel is patched and
        is not in the binary cache. A cross build on x86_64 takes minutes;
        a native build under qemu emulation takes hours.
      '';
    };

    buildPackages = lib.mkOption {
      type = lib.types.pkgs;
      internal = true;
      readOnly = true;
      description = "nixpkgs that builds for the board from kernelBuildPlatform.";
    };
  };

  # The system's nixpkgs.config and overlays go to the cross build too, so
  # an overlay on the kernel applies whichever platform builds it.
  config.hardware.orangepi-zero2w.buildPackages =
    if cfg.kernelBuildPlatform == null then
      pkgs
    else
      import pkgs.path {
        localSystem = cfg.kernelBuildPlatform;
        crossSystem = pkgs.stdenv.hostPlatform.system;
        inherit (config.nixpkgs) config overlays;
      };
}
