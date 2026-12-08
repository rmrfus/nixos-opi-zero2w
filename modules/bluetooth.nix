# The onboard Bluetooth: the BT core of the UWE5622, behind the same SDIO
# transport as the Wi-Fi. sprdbt_tty (../pkgs/uwe5622) exposes it as
# /dev/ttyBT0, an H:4 UART; BlueZ's btattach turns that into hci0. The
# unit uwe5622-bt-load loads the driver, with this board's address.
#
# The core starts powered off behind an rfkill switch. Unblocking it powers
# the core and runs the driver's vendor initialisation, which sends the
# PSKEY and RF settings from the two ini files below. Only then can
# btattach talk to it.
#
# The firmware reports Park state among its LMP features, and then rejects
# the default link policy that the kernel builds from them (Write Default
# Link Policy Settings, opcode 0x080f: "Invalid HCI Command Parameters"). The
# kernel stops the controller's setup on that error, so hci0 never reaches
# BlueZ. Clearing the Park bit in the PSKEY's feature_set does not change
# what the firmware reports. Armbian's sunxi-6.18 series carries two
# patches for this, taken here byte-identical (armbian/build 2f1aac031813):
# one drops Park from the policy for this controller, the other lets setup
# go on when the controller rejects the policy. No other patch here
# touches the files they change.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.hardware.orangepi-zero2w;

  # The PSKEY and RF settings, from Armbian's firmware repo (the same
  # revision as the Wi-Fi's files in wifi.nix). The driver asks the
  # firmware loader for them, in the root and under uwe5622/.
  firmware =
    let
      fetch =
        name: hash:
        pkgs.fetchurl {
          url = "https://raw.githubusercontent.com/armbian/firmware/612bc7cc0e3539ea89c659049b7d8432e2de8ed7/${name}";
          inherit hash;
        };
    in
    pkgs.runCommand "uwe5622-bt-firmware" { } ''
      install -Dm444 ${fetch "bt_configure_pskey.ini" "sha256-WnofY/1okWIBAx1LJKEdxnrkX2zWlZULwyX7akh60Kw="} \
        $out/lib/firmware/uwe5622/bt_configure_pskey.ini
      install -Dm444 ${fetch "bt_configure_rf.ini" "sha256-QEQlK679+g6IS2HUxC9NB/dKjzEhuhkj54KWjQE9YX0="} \
        $out/lib/firmware/uwe5622/bt_configure_rf.ini
    '';

  # Unblocking powers and configures the core. When that fails, the rfkill
  # core keeps the switch blocked but still reports a successful write, so
  # read the state back. The driver names its switch "bluetooth"; hci0's
  # own switch is "hci0".
  unblock = pkgs.writeShellScript "uwe5622-bt-unblock" ''
    shopt -s nullglob
    for r in /sys/class/rfkill/rfkill*; do
      [[ $(< "$r/type") == bluetooth && $(< "$r/name") == bluetooth ]] || continue
      echo 0 > "$r/soft"
      [[ $(< "$r/soft") == 0 ]] && exit 0
      echo "$r is still blocked: the core did not start, see the kernel log" >&2
      exit 1
    done
    echo "no rfkill switch named bluetooth" >&2
    exit 1
  '';

  # The PSKEY file gives every board the same address, and the driver takes
  # another one only as a module parameter. Derive it from the SoC's chip
  # ID the way the expansion board's Ethernet MAC is derived
  # (patches/drv-net-stmmac-dwmac-sun8i-add-h616-internal-phy.patch): 0x02,
  # then the 16 bytes of the chip ID folded into five by XOR. The lowest
  # bit of the last byte is flipped, so that the two differ.
  load = pkgs.writeShellScript "uwe5622-bt-load" ''
    set -euo pipefail
    read -ra b < <(${pkgs.coreutils}/bin/od -A n -t u1 -N 16 /sys/bus/nvmem/devices/sunxi-sid0/nvmem) || true
    any=0
    for x in "''${b[@]}"; do any=$(( any | x )); done
    if (( ''${#b[@]} != 16 || any == 0 )); then
      echo "cannot read the chip ID from sunxi-sid0" >&2
      exit 1
    fi
    addr=$(printf '02:%02x:%02x:%02x:%02x:%02x' \
      $(( b[0] ^ b[1] ^ b[2] )) $(( b[3] ^ b[4] ^ b[5] )) \
      $(( b[6] ^ b[7] ^ b[8] )) $(( b[9] ^ b[10] ^ b[11] )) \
      $(( b[12] ^ b[13] ^ b[14] ^ b[15] ^ 1 )))
    # modprobe does nothing, and succeeds, when the module is loaded.
    if [[ -d /sys/module/sprdbt_tty ]]; then
      cur=$(< /sys/module/sprdbt_tty/parameters/bdaddr)
      [[ $cur == "$addr" ]] && exit 0
      echo "sprdbt_tty is loaded with bdaddr=$cur; reboot to load it with $addr" >&2
      exit 1
    fi
    exec ${pkgs.kmod}/bin/modprobe sprdbt_tty bdaddr="$addr"
  '';
in
{
  config = lib.mkIf cfg.bluetooth.enable {
    assertions = [
      {
        assertion = cfg.wifi.enable;
        message = ''
          hardware.orangepi-zero2w.bluetooth.enable needs wifi.enable: the
          Bluetooth core sits behind the Wi-Fi's SDIO transport and driver.
        '';
      }
    ];

    boot.kernelPatches =
      map
        (name: {
          inherit name;
          patch = ../patches/bluetooth + "/${name}.patch";
        })
        [
          "drv-bluetooth-hci-sprd-broken-park-link-quirk-v6.16-plus"
          "drv-net-bluetooth-hci-ignore-def-link-policy-error"
        ];

    hardware.firmware = [ firmware ];
    hardware.bluetooth.enable = lib.mkDefault true;

    # Loads the driver with the address above. A plain `modprobe sprdbt_tty`
    # gives the PSKEY file's address instead.
    systemd.services.uwe5622-bt-load = {
      description = "Load the UWE5622 Bluetooth driver with this board's address";
      wantedBy = [ "multi-user.target" ];
      after = [ "systemd-modules-load.service" ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStart = load;
      };
    };

    # Started by udev when the core's rfkill switch appears, which the
    # driver creates after ttyBT0, and stopped when ttyBT0 goes.
    services.udev.extraRules = ''
      SUBSYSTEM=="tty", KERNEL=="ttyBT0", TAG+="systemd"
      SUBSYSTEM=="rfkill", ATTR{type}=="bluetooth", ATTR{name}=="bluetooth", TAG+="systemd", ENV{SYSTEMD_WANTS}+="uwe5622-btattach.service"
    '';
    systemd.services.uwe5622-btattach = {
      description = "Attach the UWE5622 Bluetooth core as hci0";
      bindsTo = [ "dev-ttyBT0.device" ];
      after = [ "dev-ttyBT0.device" ];
      before = [ "bluetooth.service" ];
      serviceConfig = {
        ExecStartPre = unblock;
        ExecStart = "${pkgs.bluez}/bin/btattach --bredr /dev/ttyBT0 --protocol h4";
        Restart = "on-failure";
        RestartSec = 5;
      };
    };
  };
}
