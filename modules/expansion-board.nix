# Orange Pi's expansion board on the 24-pin FPC: 100M Ethernet, two USB-A
# ports, the RJ45 LEDs, the IR receiver, line out, KEY1/KEY2 and PWR_ON.
#
# Mainline 6.18 runs the board itself, but not this Ethernet. The PHY is an
# X-Powers AC300 on a second die inside the H618 package, behind the SoC's
# second EMAC, and mainline has neither a driver for it nor the EMAC1 node.
# The patches in ../patches supply both, taken from Armbian's sunxi-6.18
# series (armbian/build 2f1aac031813, 2026-12-07):
#
#   0301-...-add-emac1-rmii-pins        EMAC1 node, its RMII pins (dtsi)
#   ...-add-pwm-nodes                   PWM nodes, PWM5 pin (dtsi)
#   drv-pwm-...-add-pwm-driver          H616 PWM driver: PWM5 clocks the PHY
#   drv-net-phy-ac300-phy-add           the AC300 PHY driver
#   drv-net-stmmac-dwmac-sun8i-*        three patches: EMAC1's syscon
#                                       register, the internal PHY on H616,
#                                       MAC reset moved from probe to open
#   drv-nvmem-sunxi-*                   SID on H616, plus the chip ID helper
#                                       dwmac-sun8i uses to derive a stable
#                                       MAC address (U-Boot sets none here)
#
# They are byte-identical to Armbian's files except
# drv-net-phy-ac300-phy-add.patch, whose Makefile hunk had the AC200 PHY
# (another Armbian patch, not taken) as context; that line is dropped and
# the hunk header adjusted. Armbian's
# drv-net-stmmac-dwmac-sun8i-make-phy-io-regulator-optional.patch is not
# taken either: it edits a regulator that only megous's opi3-eth patches
# add. To refresh: apply them in the order of Armbian's series.conf (the
# order of the list below) onto the new kernel and diff the result.
#
# input-axp20x-pek-add-axp313a.patch is not Armbian's. The axp20x MFD
# creates an "axp313a-pek" device for the PMIC's power key, which is the
# board's PWR_ON, but no driver matches that name, so the key sends
# nothing. Mainline master has the same gap.
#
# The board-level half (EMAC1 on, the PHY under its MDIO mux, PWM5 in clock
# bypass, USB 2 and 3 on, the LEDs, LRADC keys and IR) is
# ../dts/expansion-board.dtso.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.hardware.orangepi-zero2w;

  patch = name: {
    inherit name;
    patch = ../patches + "/${name}.patch";
  };
in
{
  config = lib.mkIf cfg.expansionBoard.enable {
    boot.kernelPatches =
      map patch [
        "0301-arm64-dts-sun50i-h616-add-emac1-rmii-pins"
        "arm64-dts-sun50i-h616-add-pwm-nodes"
        "drv-net-stmmac-dwmac-sun8i-add-second-emac-clock"
        "drv-net-phy-ac300-phy-add"
        "drv-net-stmmac-dwmac-sun8i-add-h616-internal-phy"
        "drv-net-stmmac-dwmac-sun8i-reset-emac-on-open"
        "drv-nvmem-sunxi-add-chipid-serial-helpers"
        "drv-nvmem-sunxi-add-h616-support"
        "drv-pwm-sun50i-h616-add-pwm-driver"
        "input-axp20x-pek-add-axp313a"
      ]
      ++ [
        {
          name = "orangepi-zero2w-expansion-board-config";
          patch = null;
          # Built in, not modules. The PHY device appears as soon as
          # dwmac-sun8i (a module) registers its MDIO bus; if the AC300
          # driver is not there yet, phylib attaches the generic PHY driver,
          # which never powers the PHY up. The PWM driver is the PHY's clock
          # provider, and built in it is simply there when the PHY probes.
          structuredExtraConfig = with lib.kernel; {
            AC300_PHY = yes;
            PWM_SUNXI_ENHANCE = yes;
          };
        }
      ];

    hardware.deviceTree.overlays = [
      {
        name = "expansion-board";
        dtsFile = ../dts/expansion-board.dtso;
      }
    ];

    # Line out. The codec comes up with its DAC muted, and nothing unmutes
    # it: PipeWire, through the codec's UCM profile in alsa-ucm-conf, sets
    # only the Line Out control. With the DAC muted, DAPM finds no path to
    # an output and keeps the DAC off, so playback stops after the first
    # few frames and the write fails with EIO after a timeout. A browser
    # then shows a video frozen at its first frame, because the audio clock
    # it follows never moves. hardware.alsa without PipeWire unmutes it on
    # its own: its alsactl restore falls back to alsactl init when there is
    # no saved state.
    services.udev.extraRules = ''
      ACTION=="add", SUBSYSTEM=="sound", KERNEL=="controlC*", KERNELS=="5096000.codec", RUN+="${pkgs.alsa-utils}/bin/amixer -q -c %n cset name='DAC Playback Switch' on"
    '';

    # The netdev LED trigger, which nothing loads on demand.
    boot.kernelModules = [ "ledtrig-netdev" ];

    # The RJ45 LEDs are GPIOs, so nothing lights them unless they are put on
    # the netdev trigger: green for link, yellow for traffic. A renamed
    # interface leaves both LEDs dark, nothing else. The condition skips the
    # unit, rather than failing it, on a switch to a generation whose dtb has
    # the LEDs while the running one, until the reboot, does not.
    systemd.services.lan-leds = {
      description = "Tie the RJ45 LEDs to eth0";
      wantedBy = [ "multi-user.target" ];
      after = [ "systemd-modules-load.service" ];
      unitConfig.ConditionPathExists = [
        "/sys/class/leds/green:lan"
        "/sys/class/leds/yellow:lan"
      ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
      };
      script = ''
        cd /sys/class/leds/green:lan
        echo netdev > trigger
        echo eth0 > device_name
        echo 1 > link
        cd /sys/class/leds/yellow:lan
        echo netdev > trigger
        echo eth0 > device_name
        echo 1 > rx
        echo 1 > tx
      '';
    };
  };
}
