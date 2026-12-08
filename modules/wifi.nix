# The onboard Wi-Fi: a UWE5622 (Unisoc, sold as AW859A) on mmc1 over SDIO.
# Mainline has no driver for it; this runs Armbian's out-of-tree one
# (../pkgs/uwe5622), and ../dts/wifi.dtso turns mmc1 on.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.hardware.orangepi-zero2w;

  uwe5622 = cfg.buildPackages.callPackage ../pkgs/uwe5622 {
    inherit (config.boot.kernelPackages) kernel kernelModuleMakeFlags;
  };

  # The radio's firmware and its board ini, from Armbian's firmware repo
  # (last changed there in 2023). The driver reads both by path, so they
  # have to stay uncompressed.
  firmware =
    let
      fetch =
        name: hash:
        pkgs.fetchurl {
          url = "https://raw.githubusercontent.com/armbian/firmware/612bc7cc0e3539ea89c659049b7d8432e2de8ed7/uwe5622/${name}";
          inherit hash;
        };
    in
    pkgs.runCommand "uwe5622-firmware" { passthru.compressFirmware = false; } ''
      install -Dm444 ${fetch "wcnmodem.bin" "sha256-EZuHzjCHVzSmdGL3KT+4/oWs8ycP6LeMl4riS+dxWoA="} \
        $out/lib/firmware/uwe5622/wcnmodem.bin
      install -Dm444 ${fetch "wifi_2355b001_1ant.ini" "sha256-HzxA7CRajQuZrRwjcGWX1t1QCKuAzvt7zBlW78TpOPc="} \
        $out/lib/firmware/uwe5622/wifi_2355b001_1ant.ini
    '';
in
{
  config = lib.mkIf cfg.wifi.enable {
    boot.kernelPatches = [
      {
        name = "orangepi-zero2w-wifi-config";
        patch = null;
        # RESET_GPIO off, as in Armbian's sunxi64 configs. With it, a device
        # with one reset-gpios entry and no resets property (the radio's
        # mmc-pwrseq-simple, wifi.dtso) gets its reset through an ad-hoc
        # reset-gpio device, which supports only two-cell GPIO specifiers.
        # Allwinner's have three, so the reset core returns -ENOENT,
        # pwrseq_simple fails to probe ("reset control not ready"), and the
        # radio never leaves reset. Without it, pwrseq_simple drives the
        # GPIO itself.
        structuredExtraConfig = with lib.kernel; {
          RESET_GPIO = no;
        };
      }
    ];

    hardware.deviceTree.overlays = [
      {
        name = "wifi";
        dtsFile = ../dts/wifi.dtso;
      }
    ];

    # Nothing matches the Wi-Fi driver to a device: it attaches through the
    # SDIO transport module, which modprobe pulls in as a dependency.
    boot.kernelModules = [ "sprdwl_ng" ];
    boot.extraModulePackages = [ uwe5622 ];
    hardware.firmware = [ firmware ];
    # Armbian's setting: the firmware's power save drops frames and delays
    # the first connection (armbian/uwe5622#28).
    boot.extraModprobeConfig = ''
      options sprdwl_ng disable_powersave=1
    '';
    # cfg80211 wants the regulatory database, or the radio stays in the
    # world domain.
    hardware.wirelessRegulatoryDatabase = lib.mkDefault true;
  };
}
