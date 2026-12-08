# An SD card image for the board, built on nixpkgs' generic aarch64 SD
# image: U-Boot in the gap before the first partition, extlinux.conf on the
# ext4 partition. Imports ./default.nix, so this module alone is enough.
{
  config,
  lib,
  modulesPath,
  ...
}:
let
  cfg = config.hardware.orangepi-zero2w;
  u-boot = cfg.buildPackages.callPackage ../pkgs/u-boot.nix { };
in
{
  imports = [
    "${modulesPath}/installer/sd-card/sd-image-aarch64.nix"
    ./default.nix
  ];

  system.build.u-boot = u-boot;

  # profiles/base.nix, which the generic image imports, turns zfs on. Its
  # module would have to be built against the patched kernel. Override with
  # lib.mkForce to get it back.
  boot.supportedFilesystems.zfs = false;

  sdImage = {
    # The FAT partition exists for the Raspberry Pi firmware, which this
    # board does not use. It stays empty; U-Boot reads extlinux.conf from the
    # bootable ext4 partition.
    populateFirmwareCommands = lib.mkForce "";
    # The H618 boot ROM looks for the SPL at 8 KiB into the card. The image
    # ends well inside the 8M gap before the first partition.
    postBuildCommands = ''
      dd if=${u-boot}/u-boot-sunxi-with-spl.bin of=$img bs=1024 seek=8 conv=fsync,notrunc
    '';
  };
}
