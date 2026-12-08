# The board itself: the kernel, the device tree, CPU frequency scaling and
# a fix for the CPU supply. Nothing here patches the kernel, so with the
# expansion board and the Wi-Fi both off and a native build, the kernel
# comes from the binary cache.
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
  # 6.18 is the LTS series the patches in ../patches are taken from.
  boot.kernelPackages = lib.mkDefault (pkgs.linuxPackagesFor cfg.buildPackages.linux_6_18);

  hardware.deviceTree = {
    # U-Boot's fdtfile for this board; set so extlinux.conf names it
    # instead of relying on FDTDIR lookup.
    name = "allwinner/sun50i-h618-orangepi-zero2w.dtb";
    filter = "sun50i-h618-orangepi-zero2w.dtb";
    overlays = [
      {
        # The CPU supply, dcdc2 of the AXP313A PMIC, has no ramp rate: its
        # driver gives none and the board dts sets none. So on a step up the
        # regulator core does not wait for the voltage to rise before
        # cpufreq raises the clock. Wi-Fi traffic is bursty load that moves
        # the cores between the lowest and the highest OPP (0.9 and 1.1 V)
        # all the time, and under it the board crashed after a few hundred
        # MB: oopses with register contents that made no sense, a worker
        # left with a preempt count of -1, hard lockups. With the rate below,
        # 200 uV/us, the value the vendor's Android dts gives dcdc2, 11 GB
        # went through in both directions without a fault, over 270,000
        # frequency changes (2026-12-07). The mechanism is not fully known:
        # stress-ng with the clock cycled 480 <-> 1416 MHz, without Wi-Fi
        # traffic, never failed even before this change.
        name = "vdd-cpu-ramp";
        dtsText = ''
          /dts-v1/;
          /plugin/;

          / {
            compatible = "xunlong,orangepi-zero2w";
          };

          &reg_dcdc2 {
            regulator-ramp-delay = <200>;
          };
        '';
      }
      {
        # The CPU thermal zone has two passive trips, at 60 and 70 degC, but
        # no cooling map, so nothing ever slows the CPU down: the trips only
        # make the kernel poll the sensor more often, and the next
        # protection is the shutdown at 110 degC. Under four threads of
        # video decode the board, with a small heatsink, reached 81 degC at
        # 1416 MHz, and the CPU's cooling device stayed at state 0
        # (2026-12-08). This moves the 70 degC trip to 85 degC and maps it
        # to the CPUs, so cpufreq lowers the clock above it. 85 degC is the
        # value mainline uses for the H6, which has the same cores and the
        # same sensor, and the value Armbian uses for the H616
        # (armbian/build#11311).
        name = "cpu-cooling";
        dtsText = ''
          /dts-v1/;
          /plugin/;

          #include <dt-bindings/thermal/thermal.h>

          / {
            compatible = "xunlong,orangepi-zero2w";
          };

          &cpu_target {
            temperature = <85000>;
            hysteresis = <2000>;
          };

          &{/thermal-zones/cpu-thermal} {
            cooling-maps {
              map0 {
                trip = <&cpu_target>;
                cooling-device = <&cpu0 THERMAL_NO_LIMIT THERMAL_NO_LIMIT>,
                                 <&cpu1 THERMAL_NO_LIMIT THERMAL_NO_LIMIT>,
                                 <&cpu2 THERMAL_NO_LIMIT THERMAL_NO_LIMIT>,
                                 <&cpu3 THERMAL_NO_LIMIT THERMAL_NO_LIMIT>;
              };
            };
          };
        '';
      }
    ];
  };

  # CPU frequency scaling. The board dts carries the OPP table and the CPU
  # supply, but this driver, which reads the speed bin from the SID and
  # starts cpufreq-dt, matches on the machine compatible rather than a DT
  # node, so udev never loads it. Without it the cores stay at whatever
  # U-Boot set.
  boot.kernelModules = [ "sun50i-cpufreq-nvmem" ];

  # The GPU sits in a power domain of the PRCM, and the domain's driver,
  # sun50i-h6-prcm-ppu, is a module. udev loads it and panfrost together
  # after the switch to the root filesystem, about 30 s into a boot from SD,
  # when the kernel's deferred-probe timeout has run out (at 19 s). If
  # panfrost probes first, the missing domain fails it at once with
  # -ETIMEDOUT instead of deferring it, and the board has no GPU. Loaded
  # from the initrd, the domain exists long before panfrost probes.
  boot.initrd.kernelModules = [ "sun50i-h6-prcm-ppu" ];
}
