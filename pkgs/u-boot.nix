# U-Boot for the Zero 2W. U-Boot has a defconfig for the board, nixpkgs has
# no attribute for it. Built the way nixpkgs builds ubootOrangePiZero3, on
# the same SoC family; the H616 build of TF-A serves the H618 too.
{ buildUBoot, armTrustedFirmwareAllwinnerH616 }:
buildUBoot {
  defconfig = "orangepi_zero2w_defconfig";
  extraMeta.platforms = [ "aarch64-linux" ];
  env.BL31 = "${armTrustedFirmwareAllwinnerH616}/bl31.bin";
  filesToInstall = [ "u-boot-sunxi-with-spl.bin" ];
}
