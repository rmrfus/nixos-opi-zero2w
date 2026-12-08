# HDMI on the mini-HDMI connector. Mainline 6.18 drives the H616's Display
# Engine 3.3 mixers but has no H616 display engine, TCON TV or HDMI PHY,
# and no display nodes in the SoC dtsi. ../patches/hdmi supplies them:
# Jernej Skrabec's sun4i-drm-refactor series as Armbian carries it in
# sunxi-6.18 (armbian/build 2f1aac031813, patches.drm 0001-0042),
# byte-identical. ../dts/hdmi.dtso connects the board's connector.
{ config, lib, ... }:
let
  cfg = config.hardware.orangepi-zero2w;
  dir = ../patches/hdmi;
in
{
  config = lib.mkIf cfg.hdmi.enable {
    boot.kernelPatches = lib.mkMerge [
      # Before the expansion board's patches: the order of Armbian's
      # series.conf. Both orders apply to 6.18.65; this pins the one
      # Armbian builds, rather than leaving it to the order modules merge
      # in.
      (lib.mkBefore (
        map (file: {
          name = lib.removeSuffix ".patch" file;
          patch = dir + "/${file}";
        }) (lib.sort lib.lessThan (lib.attrNames (builtins.readDir dir)))
      ))
      [
        {
          name = "orangepi-zero2w-hdmi-config";
          patch = null;
          # Built in, not modules. In this revision of the series
          # sun50i_planes builds its layers with two functions of
          # sun8i-mixer that sun8i-mixer does not export, while sun8i-mixer
          # calls sun50i_planes_setup: as modules they fail modpost, and
          # could not load each other anyway. Built in, they link as one.
          # DRM itself is already built in, and DRM_SUN8I_TCON_TOP and
          # DRM_SUN50I_PLANES (no prompt) follow DRM_SUN4I.
          structuredExtraConfig = with lib.kernel; {
            DRM_SUN4I = yes;
            DRM_SUN8I_MIXER = yes;
          };
        }
      ]
    ];

    hardware.deviceTree.overlays = [
      {
        name = "hdmi";
        dtsFile = ../dts/hdmi.dtso;
      }
    ];
  };
}
