# Hardware video decode on the H616's video engine, with the mainline
# Cedrus driver (staging): a stateless V4L2 decoder for MPEG-2, H.264, H.265
# and VP8, used through the V4L2 request API, which GStreamer's v4l2codecs
# decoders use and FFmpeg does not. Mainline 6.18 has the driver and the
# H6's variant of it, but not the H616's compatible, its SRAM C1 or a video
# engine node. ../patches/cedrus adds the first two from Armbian's
# sunxi-6.18 (armbian/build 2f1aac031813, patches.armbian), and
# ../dts/video-engine.dtso the node.
#
# drv-staging-media-sunxi-cedrus-add-H616-variant.patch is not
# byte-identical: Armbian's hunk has the A523's entry, from an earlier
# Armbian patch, as its context; here the context is the H6's entry before
# it. The lines it adds are the same.
{ config, lib, ... }:
let
  cfg = config.hardware.orangepi-zero2w;
  dir = ../patches/cedrus;
in
{
  config = lib.mkIf cfg.videoDecode.enable {
    boot.kernelPatches =
      map (file: {
        name = lib.removeSuffix ".patch" file;
        patch = dir + "/${file}";
      }) (lib.sort lib.lessThan (lib.attrNames (builtins.readDir dir)))
      ++ [
        {
          name = "orangepi-zero2w-cedrus-config";
          patch = null;
          structuredExtraConfig = with lib.kernel; {
            VIDEO_SUNXI = yes;
            VIDEO_SUNXI_CEDRUS = module;
          };
        }
      ];

    # The decoder's buffers come from CMA. With the default 32 MB, 2160p
    # failed to allocate; 2160p H.264 used up to 193 MB of these 256.
    boot.kernelParams = [ "cma=256M" ];

    hardware.deviceTree.overlays = [
      {
        name = "video-engine";
        dtsFile = ../dts/video-engine.dtso;
      }
    ];
  };
}
