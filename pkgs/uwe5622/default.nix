# The UWE5622 Wi-Fi driver (Unisoc, sold as AW859A on Allwinner boards),
# out of tree: Armbian's port, at the revision Armbian's own sunxi-6.18
# build pins (lib/functions/compilation/patch/drivers_network.sh in
# armbian/build 2f1aac031813). Built as modules against the system's kernel
# with that kernel's toolchain, so a change here never rebuilds the kernel.
#
# Two modules: uwe5622_bsp_sdio (the SDIO transport, firmware download and
# power control) and sprdwl_ng (the cfg80211 driver on top of it). The
# Bluetooth half (tty-sdio) is not built.
{
  lib,
  stdenv,
  fetchFromGitHub,
  kernel,
  kernelModuleMakeFlags,
}:
stdenv.mkDerivation {
  pname = "uwe5622";
  version = "0-unstable-2026-11-30-${kernel.version}";

  src = fetchFromGitHub {
    owner = "armbian";
    repo = "uwe5622";
    rev = "5c07ece40fdb6868fc6e013afb24c9fd02a3fb46";
    hash = "sha256-GDBBB5o409qD1MOwreHc0bdX1GHxfwTyuAPgIJ7FZ5c=";
  };

  # Both are `git format-patch` output of the commits in armbian/uwe5622#41
  # (branch uwe5622-fixes in github.com/rmrfus/uwe5622), byte-identical to
  # what went upstream. cmd-buf-align: command buffers were allocated
  # without the 4-byte padding the SDIO transport sends, which KASAN
  # reported through swiotlb on this 4 GB board. loopcheck-null: a NULL
  # dereference when sprdwl_ng loads after a failed WCN probe. Drop them
  # when the pin moves past the merge.
  patches = [
    ./uwe5622-cmd-buf-align.patch
    ./uwe5622-loopcheck-null.patch
  ];

  # The firmware and the board ini are read by path with filp_open, not
  # through request_firmware, and NixOS has no /lib/firmware. Point both at
  # the system's firmware directory, where modules/wifi.nix installs them
  # uncompressed. The build sandbox has no /bin/pwd either.
  postPatch = ''
    substituteInPlace Makefile \
      --replace-fail '"/lib/firmware/uwe5622/"' '"/run/current-system/firmware/uwe5622/"' \
      --replace-fail '/bin/pwd' 'pwd'
    substituteInPlace unisocwifi/rf_marlin3.c \
      --replace-fail '#define WIFI_BOARD_CFG_PATH "/lib/firmware"' \
                     '#define WIFI_BOARD_CFG_PATH "/run/current-system/firmware/uwe5622"'
  '';

  nativeBuildInputs = kernel.moduleBuildDependencies;

  # The same switches as Armbian's kernel config for sunxi64: the Allwinner
  # board variant, the Wi-Fi driver as a module, and its power-save code.
  makeFlags = kernelModuleMakeFlags ++ [
    "-C"
    "${kernel.dev}/lib/modules/${kernel.modDirVersion}/build"
    "CONFIG_AW_WIFI_DEVICE_UWE5622=y"
    "CONFIG_WLAN_UWE5622=m"
    "CONFIG_UNISOC_WIFI_PS=y"
  ];
  preBuild = ''
    makeFlagsArray+=("M=$PWD")
  '';
  buildFlags = [ "modules" ];

  installPhase = ''
    runHook preInstall
    install -Dm444 -t $out/lib/modules/${kernel.modDirVersion}/extra \
      unisocwcn/uwe5622_bsp_sdio.ko unisocwifi/sprdwl_ng.ko
    runHook postInstall
  '';

  meta = {
    description = "Out-of-tree driver for the Unisoc UWE5622 SDIO Wi-Fi";
    homepage = "https://github.com/armbian/uwe5622";
    license = lib.licenses.gpl2Only;
    platforms = [ "aarch64-linux" ];
  };
}
