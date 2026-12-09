# nixos-opi-zero2w

NixOS on the [Orange Pi Zero 2W][board] (Allwinner H618) and on Orange Pi's
expansion board for it: 100M Ethernet, two USB-A ports, IR, line out and
three keys on the 24-pin FPC.

The board runs mainline Linux 6.18 from nixpkgs. These modules add:

- the patches and the device tree overlay for the expansion board's
  Ethernet, which mainline does not support;
- the onboard UWE5622 Wi-Fi, and its Bluetooth as an option, on Armbian's
  out-of-tree driver;
- a fix for the CPU supply that stops random crashes under load;
- a cooling map that slows the CPU down above 85 °C, which mainline
  lacks;
- line out with its DAC unmuted, which PipeWire does not do;
- HDMI, which mainline does not support on the H616, as an option;
- hardware video decode on the H616's video engine, as an option;
- the power key, U-Boot and an SD card image.

## Status

Tested on the 4 GB board with nixos-26.05 and Linux 6.18.65. The flake's
lock can carry a later 6.18 release.

| Part                      | Status                                                     |
| ------------------------- | ---------------------------------------------------------- |
| Ethernet (expansion)      | works, 100M full duplex, a stable MAC from the SoC chip ID |
| USB-A x2 (expansion)      | works                                                      |
| USB-C host (board)        | works; U-Boot boots from a USB drive in it                 |
| USB-C gadget (power port) | NCM Ethernet works; mass storage does not                  |
| RJ45 LEDs (expansion)     | works: green for link, yellow for traffic                  |
| IR receiver (expansion)   | works                                                      |
| Line out (expansion)      | works                                                      |
| KEY1, KEY2 (expansion)    | works: `KEY_PROG1`, `KEY_PROG2`                            |
| PWR_ON (expansion)        | works: a short press powers off, a 1 s hold powers on      |
| Wi-Fi (UWE5622)           | works on 5 GHz; 2.4 GHz not tested                         |
| CPU frequency scaling     | works                                                      |
| Status LED (green)        | works; off by default, the dts sets no trigger             |
| RTC                       | keeps time across a reboot, not across a power-off         |
| SPI NOR flash (16 MB)     | works: read, erase, write; booting from it not tested      |
| Sleep                     | does not work: no deep sleep, no Ethernet after s2idle     |
| CPU temperature           | throttles from 85 °C                                       |
| Bluetooth (UWE5622)       | works, with `bluetooth.enable`; A2DP audio to line out     |
| HDMI                      | works at 1920x1080, with `hdmi.enable`; audio not tested   |
| GPU (Mali-G31)            | works (panfrost)                                           |
| Video decode              | H.264, H.265, VP8, MPEG-2 with `videoDecode.enable`        |
| TV-out (expansion)        | no mainline driver                                         |

[HARDWARE.md](HARDWARE.md) tells how each part was tested, and lists the
known issues.

## Use

Add the flake to your system's flake:

```nix
{
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.05";
    opi-zero2w = {
      url = "github:rmrfus/nixos-opi-zero2w";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    { nixpkgs, opi-zero2w, ... }:
    {
      nixosConfigurations.board = nixpkgs.lib.nixosSystem {
        modules = [
          opi-zero2w.nixosModules.sd-image
          {
            nixpkgs.hostPlatform = "aarch64-linux";
            hardware.orangepi-zero2w = {
              expansionBoard.enable = true;
              kernelBuildPlatform = "x86_64-linux";
            };
            # The rest of your configuration.
          }
        ];
      };
    };
}
```

`nixosModules.sd-image` includes `nixosModules.default` and adds what an SD
card image needs: U-Boot and the generic aarch64 image layout. Use
`nixosModules.default` alone if you do not build an image.

| Option                                           | Default | Description                                                |
| ------------------------------------------------ | ------- | ---------------------------------------------------------- |
| `hardware.orangepi-zero2w.expansionBoard.enable` | `false` | The expansion board on the FPC                             |
| `hardware.orangepi-zero2w.wifi.enable`           | `true`  | The onboard Wi-Fi                                          |
| `hardware.orangepi-zero2w.hdmi.enable`           | `false` | HDMI on the mini-HDMI connector                            |
| `hardware.orangepi-zero2w.bluetooth.enable`      | `false` | The onboard Bluetooth; needs the Wi-Fi                     |
| `hardware.orangepi-zero2w.videoDecode.enable`    | `false` | Hardware video decode, for GStreamer                       |
| `hardware.orangepi-zero2w.kernelBuildPlatform`   | `null`  | Where to build the kernel and U-Boot; `null` is native     |

The expansion board is off by default, because its LED outputs are pins
that are free on a bare board. HDMI is off by default, because it adds 42
kernel patches, and Bluetooth, because it adds two. Video decode is off
by default because it adds two kernel patches and raises CMA to 256 MB.

### Builds

With the expansion board or the Wi-Fi on, the kernel is patched, so it is
not in the binary cache. Set `kernelBuildPlatform = "x86_64-linux"` to
cross-compile the kernel, its modules and U-Boot on an x86_64 machine: this
takes minutes, and a native build under qemu emulation takes hours. The rest
of the system stays native and comes from the binary cache.

The system itself is still aarch64. The binary cache has most of it, but
everything that depends on the patched kernel (the module tree, the initrd,
the system and the image) is built locally. So the x86_64 machine needs
aarch64 emulation (`boot.binfmt.emulatedSystems = [ "aarch64-linux" ];`) or
a remote aarch64 builder.

## SD card image

The image of [examples/minimal.nix](examples/minimal.nix):

```sh
nix build github:rmrfus/nixos-opi-zero2w#sd-image
zstdcat result/sd-image/*.img.zst | sudo dd of=/dev/sdX bs=4M conv=fsync status=progress
```

On x86_64, this cross-compiles the kernel and needs aarch64 emulation or an
aarch64 builder (see [Builds](#builds)); on aarch64, it builds natively.

Log in as `nixos` on the serial console (UART0, 115200 baud). The image
does not enable HDMI: for a screen and a keyboard, set
`hardware.orangepi-zero2w.hdmi.enable = true;` in
[examples/minimal.nix](examples/minimal.nix) and build the image from a
clone, as below. On a local console the password is empty, and `nixos`
can use sudo with no password, so set a password at the first login. sshd
does not accept the empty password. To log in over ssh from the first boot,
clone this repository, add your key to
[examples/minimal.nix](examples/minimal.nix), and build the image from the
clone with `nix build .#sd-image`.

### Updating U-Boot

nixos-rebuild does not write U-Boot: a card keeps the one its image had.
To give it a newer one, build U-Boot and write it on the board, where the
card is /dev/mmcblk0:

```sh
nix build github:rmrfus/nixos-opi-zero2w#u-boot
sudo dd if=result/u-boot-sunxi-with-spl.bin of=/dev/mmcblk0 bs=1024 seek=8 conv=fsync,notrunc
```

It goes 8 KiB into the card, before the first partition. A card with a
broken U-Boot does not boot, so keep a way to write the card from another
computer.

## License

The Nix code and the documentation are under the [MIT license](LICENSE).
The kernel patches in [patches/](patches) and the driver patches in
[pkgs/uwe5622/](pkgs/uwe5622) are under GPL-2.0, as is the code they
change. The device tree overlays in [dts/](dts) are under
GPL-2.0-or-later OR MIT, as their SPDX headers say.

## Credits

- [Armbian][armbian]: the Ethernet, HDMI and video engine patches, the
  UWE5622 driver port and its firmware.
- Orange Pi: the [schematics][support] of the board and the expansion
  board, which this work depends on.
- [invaliddayta/nixos-orangepi-zero2w][invaliddayta]: another NixOS flake
  for the board, with HDMI and video decode, and without the expansion
  board.

[board]: http://www.orangepi.org/html/hardWare/computerAndMicrocontrollers/details/Orange-Pi-Zero-2W.html
[support]: http://www.orangepi.org/html/hardWare/computerAndMicrocontrollers/service-and-support/Orange-Pi-Zero-2W.html
[armbian]: https://github.com/armbian/build
[invaliddayta]: https://github.com/invaliddayta/nixos-orangepi-zero2w
