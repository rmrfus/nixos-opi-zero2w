# U-Boot for the Zero 2W. U-Boot has a defconfig for the board, nixpkgs has
# no attribute for it. Built the way nixpkgs builds ubootOrangePiZero3, on
# the same SoC family; the H616 build of TF-A serves the H618 too.
{ buildUBoot, armTrustedFirmwareAllwinnerH616 }:
let
  # TF-A's system reset enables the watchdog without restarting its
  # counter, so the reboot after a kernel panic, which leaves the watchdog
  # running, failed (HARDWARE.md, "Reboot after a kernel panic").
  # tf-a-watchdog-reload.patch restarts it; not sent upstream yet.
  bl31 = armTrustedFirmwareAllwinnerH616.overrideAttrs (old: {
    patches = (old.patches or [ ]) ++ [ ./tf-a-watchdog-reload.patch ];
  });
in
buildUBoot {
  defconfig = "orangepi_zero2w_defconfig";
  extraMeta.platforms = [ "aarch64-linux" ];
  env.BL31 = "${bl31}/bl31.bin";
  filesToInstall = [ "u-boot-sunxi-with-spl.bin" ];
}
