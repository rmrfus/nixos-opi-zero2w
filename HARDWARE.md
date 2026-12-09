# Hardware notes

How each part was tested, what to know about it, and what is still wrong.
The board under test: an Orange Pi Zero 2W with 4 GB of RAM, on the
expansion board of Orange Pi's ZERO_2W_24PIN_EXTEND schematic (V1.0). The
sheet numbers below refer to Orange Pi's [schematics][support].

## The FPC

Put the FPC in with its bare contacts facing the PCB, at both ends.

If the cable is turned over, the board still boots and `eth0` still
appears, because the EMAC and the PHY are both inside the SoC package. Only
the twisted pairs, USB and 5 V go over the cable. The symptoms are:

- `eth0` stays at NO-CARRIER;
- a USB device in a USB-A port does not show in `lsusb` (the root hubs
  show either way).

A cable that is not fully seated makes the link go down and up.

## Ethernet

The PHY is an X-Powers AC300, on a second die inside the H618 package. It
needs nine patches from Armbian, listed in
[modules/expansion-board.nix](modules/expansion-board.nix).

- Link: 100M full duplex. 200 pings of 1400 bytes, with no loss.
- Throughput: 91 Mbit/s in each direction, over ssh to a host on the same
  LAN, close to the 94 Mbit/s that TCP gets out of 100M.
- MAC address: derived from the SoC chip ID, so it does not change when you
  write a new image.
- Interface name: `eth0`. The RJ45 LED unit (`lan-leds.service`) uses this
  name.

## USB

Every USB port is USB 2.0: the H618 has no USB 3 controller.

- A USB flash drive (Kingston DataTraveler 3.0, 8 GB) came up at
  480 Mbit/s as `usb-storage` in a USB-A port of the expansion board, and
  in the USB-C port that does not power the board, through a USB-C to
  USB-A adapter. It read at 28 to 35 MB/s with direct I/O in either, about
  what USB 2.0 carries. A 737 MB image was written at 5.4 MB/s and read
  back identical. The drive was not measured on another host, so 5.4 MB/s
  may be its own limit.
- U-Boot boots from a USB drive in that USB-C port: `run bootcmd_usb0` at
  its prompt, since by default it tries the microSD card first. It does
  not see the expansion board's USB-A ports, which its device tree leaves
  disabled. Debian 13's arm64 netinst image booted this way, through
  U-Boot's EFI support and GRUB, to the installer on the serial console.
  Its kernel, 6.12, found no network interface on the board.
- The USB-C port that powers the board is the OTG port, used as a USB
  device: see [USB gadget](#usb-gadget).

## USB gadget

The USB-C port that powers the board is wired to the MUSB controller, which
the device tree sets to peripheral mode, so the board can be a USB device.
Tested with a configfs gadget, the board powered from a PC's USB-A port
through a USB 2.0 cable:

- The board enumerated at 480 Mbit/s.
- **NCM Ethernet works.** No loss in 40 pings, round trip 2 ms. Over ssh,
  107 Mbit/s from the PC and 158 Mbit/s to it.
- **Mass storage does not work.** Reads stall at random until the host
  gives up on the command after 30 s and resets the device; with those
  retries, a 256 MiB read came back identical, at 1 to 19 MB/s depending
  on the run. Writes hang: the first write command never completes, and
  the host resets the device until it takes it offline. Mass storage alone
  behaved the same as next to NCM, and so did a second cable on another
  port of the PC; the PC logged no USB transaction errors. Since NCM moves
  data both ways over the same port, the cause is more likely in the driver
  than in the hardware. Not investigated.
- An ACM serial port as a third function, next to NCM and mass storage,
  did not fit: the kernel reported "unable to autoconfigure all endpoints"
  (-524).

## Power key (PWR_ON)

The key connects to the PWRON pin of the AXP313A PMIC.

- While the board runs, a short press sends `KEY_POWER`, and logind powers
  off. TF-A then switches the PMIC off. This needs
  `patches/input-axp20x-pek-add-axp313a.patch`: mainline has no driver for
  the AXP313A power key.
- While the board is off, hold the key for about a second to power it on. A
  shorter press does nothing.

Off is not unpowered. The PMIC switches only the SoC, DRAM, 1.8 V and
VCC-IO rails. These stay powered:

- VDD33, from a separate buck converter that is enabled directly from 5 V
  (Zero 2W sheet 4). It supplies the SD card, the Wi-Fi and the 3.3 V pins
  of the header.
- 5 V, which includes the VBUS of the USB-A ports.

So both red LEDs stay on after power-off: the one on the Zero 2W is on
VDD33 (sheet 6), the one on the expansion board is on 5 V.

## KEY1 and KEY2

A resistor ladder into the LRADC. KEY1 sends `KEY_PROG1`, KEY2 sends
`KEY_PROG2`. Nothing is bound to them.

## Line out

The codec comes up with its DAC muted. PipeWire sets only the Line Out
control, through the codec's UCM profile in alsa-ucm-conf. While the DAC
is muted, the kernel keeps it powered down: playback stops after the
first few frames, and the write fails with EIO. A browser then shows a
video frozen at its first frame, because the audio clock it follows does
not move. The expansion board module unmutes the DAC with a udev rule
when the card appears. `hardware.alsa` without PipeWire unmuted it as
well, from its `alsactl restore` at boot.

Tested with PipeWire: after a boot, a test tone played on headphones on
the line out with no manual step, and a YouTube video played with its
sound.

## Wi-Fi

The UWE5622 has no mainline driver. This flake builds Armbian's port of the
vendor driver, at the revision that Armbian's own 6.18 build uses, with two
fixes ([armbian/uwe5622#41][pr41]):

- The command buffers had no space for the 4-byte padding that the SDIO
  transport sends. KASAN reported the overflow through swiotlb, which a
  4 GB board uses.
- `sprdwl_ng` dereferenced a NULL pointer when it loaded after a failed
  probe of the transport.

Other settings:

- The firmware's power save is off, as in Armbian: it drops frames and
  delays the first connection.
- The kernel has `RESET_GPIO` off, as in Armbian. With it on, the radio
  stays in reset (see [modules/wifi.nix](modules/wifi.nix)).
- The MAC address comes from the radio's efuse and does not change.

Tested on 5 GHz (VHT80, -39 dBm): more than 30 GB in both directions with
no fault, after the CPU supply fix below.

Throughput over ssh to a host on the same LAN, with both directions on
Wi-Fi, and no loss in 100 pings on either band:

| Band    | Link                            | To the board | From the board |
| ------- | ------------------------------- | ------------ | -------------- |
| 5 GHz   | VHT80, MCS 9, 1 stream, -38 dBm | 121 Mbit/s   | 132 Mbit/s     |
| 2.4 GHz | HT20, MCS 7, 1 stream, -34 dBm  | 36 Mbit/s    | 39 Mbit/s      |

Once, after a restart of wpa_supplicant that moved it from 2.4 GHz back to
5 GHz, the radio stopped transmitting. It stayed associated and its DHCP
renewal went through; then frames still left the queue for the driver, but
the driver's transmit counter stopped. `ip link set wlan0 down` and `up`
brought it back. Seven more restarts did not reproduce it. When Ethernet is
up on the same subnet, a check that pings the gateway does not notice this
unless the ping is bound to wlan0.

If Wi-Fi and Ethernet are on the same subnet, the kernel answers ARP for
either address on either port, and the strict reverse path filter of the
NixOS firewall drops what comes in on the other port. This configuration
makes each address answer only on its own port:

```nix
boot.kernel.sysctl = {
  "net.ipv4.conf.all.arp_ignore" = 1;
  "net.ipv4.conf.all.arp_announce" = 2;
};
networking.firewall.checkReversePath = "loose";
```

## CPU supply

The CPU supply is DCDC2 of the AXP313A. Its driver and the board's device
tree give it no ramp rate, so on a step up cpufreq raises the clock before
the voltage has risen. Wi-Fi traffic moves the cores between the lowest and
the highest operating point all the time. Under that load the board crashed
after a few hundred MB: oopses with register contents that made no sense,
hard lockups.

The `vdd-cpu-ramp` overlay in [modules/board.nix](modules/board.nix) sets
200 uV/us, the value that the vendor's Android device tree uses. With it,
the crashes stopped. The mechanism is not fully known: stress-ng with the
clock cycled between 480 and 1416 MHz, without Wi-Fi traffic, never failed,
even before the fix. This probably applies to all H618 boards with an
AXP313A.

## Status LED

The board's green LED is on PC13 (`green:status`); it blinked with the
heartbeat trigger. The board's dts sets no trigger for it, so it stays
off. The red LED is wired to the 3.3 V supply and cannot be switched.

## RTC

The RTC runs from the SoC's internal RC oscillator, which the kernel
calibrates against the 24 MHz crystal: the board has no 32.768 kHz crystal,
and the H616's RTC driver in mainline has no support for one. The PMIC's
RTC LDO powers it, and there is no battery.

- A reboot keeps the time: after one, the time the kernel read from the
  RTC was less than a second off.
- A power-off loses it, even with the power cable connected: after
  `systemctl poweroff` and two minutes off, the kernel read
  1970-01-02 00:00:14. systemd then moves the clock forward to the time of
  the last shutdown (`/var/lib/systemd/timesync/clock`), so until
  timesyncd reaches an NTP server the clock is behind by the time the board
  was off.
- While the board runs, the kernel writes the system time to the RTC once
  NTP has synchronised it (`RTC_SYSTOHC`). Between writes, the RTC fell
  behind the system clock by 14.6 ppm, about 1.3 s a day (35 minutes,
  idle).
- The alarm works: a 15 s alarm (`rtcwake -m on`) raised the RTC
  interrupt. Waking from suspend was not tested.

## SPI NOR flash

The board has 16 MB of SPI NOR flash, JEDEC ID 5e 40 18, which the kernel
has no entry for and drives as `spi-nor-generic`, from its SFDP tables
(`mtd0`). It came with Orange Pi's factory image: Allwinner's boot0,
U-Boot 2018.05, OP-TEE and a GPT. The boot ROM tries the microSD card
first, so with a card in, the image on the flash is not used.

- Reading the whole flash took 3.6 s, 4.4 MB/s.
- Erasing it took 52 to 61 s. Writing 16 MB of random data took 44 s, and
  the data read back was identical. The factory image, saved first, was
  written back and read back identical.
- Booting from the flash was not tested.

## Sleep

No sleep state works.

- Suspend to RAM is not offered: the kernel offers only s2idle, in which
  the CPUs idle and the devices are suspended, because the TF-A firmware
  does not support PSCI SYSTEM_SUSPEND.
- With systemd's runtime watchdog on (`RuntimeWatchdogSec`), s2idle longer
  than 16 s resets the board. The SoC watchdog keeps counting in s2idle,
  because its driver has no suspend handling, and 16 s is its longest
  timeout. A 20 s s2idle ended in a reset.
- After a 10 s s2idle, woken by the RTC alarm, the Ethernet did not
  resume ("EMAC reset timeout"), and the board could not be reached until
  it was power cycled. The Wi-Fi, Bluetooth and USB OTG drivers suspended
  and resumed without errors; whether they worked after the resume was not
  checked.
- Hibernation was not tested: it needs swap on a disk, and the test board
  has swap on zram only.

## CPU temperature

Mainline's H616 device tree gives the CPU's thermal zone two passive
trips, at 60 and 70 °C, and no cooling map. So nothing slows the CPU down
when it gets hot, and the next protection is the shutdown at 110 °C.
Under four threads of video decode, the board with a small heatsink
reached 81 °C at 1416 MHz, and the CPU's cooling device stayed at state 0. The `cpu-cooling` overlay
in [modules/board.nix](modules/board.nix) moves the 70 °C trip to 85 °C
and maps it to the CPUs, as mainline does for the H6 and Armbian does for
the H616.

Tested with the trip lowered to 70 °C at run time (the trip temperatures
are writable in sysfs): under four threads of x264 encoding, the cooling
device went between states 1 and 3 of 7, the clock between 1104 and
1320 MHz, and the temperature stayed between 72 and 76 °C.

Under ten minutes of four-thread x264 encoding, the CPU levelled off at
80 to 82 °C with a small heatsink, 66 to 68 °C with a larger one, and 54
to 55 °C with the larger one and a fan blowing from the side. None of
them reached the trip, and the clock stayed at 1416 MHz. Video decoded
as fast at 54 °C as at 80 °C (H.264 at 1080p: 36 and 37 frames per
second), so the speeds in [GPU and video](#gpu-and-video) are the limit
of the CPU, not of its cooling.

## HDMI

Mainline 6.18 has no display pipeline for the H616. `hdmi.enable` adds
Jernej Skrabec's series for it, as Armbian carries it, and an overlay that
connects the board's mini-HDMI connector (see
[modules/hdmi.nix](modules/hdmi.nix)). The HDMI PHY's 1.8 V supply is ALDO1
of the AXP313A, as on the Orange Pi Zero 3.

Tested with a USB capture dongle (MS2109) on the connector: the kernel read
its EDID, set 1920x1080, and the console and the login prompt showed on it.
Not tested: a real monitor, other modes, HDMI audio.

The HDMI driver loads from the initrd, so the console shows on HDMI about
4 s into the boot. Loaded later by udev, it bound about 30 s in, after
the switch to the root filesystem, and its first bind failed with
"Couldn't get the HDMI PHY", a deferred probe. Nothing shows before
Linux: U-Boot has no display driver for the H616.

## GPU and video

panfrost drives the Mali-G31. Its power domain driver must come from the
initrd, or panfrost fails at boot (see [modules/board.nix](modules/board.nix)).

### Video decode on the CPU

Without `videoDecode.enable`, the CPU decodes all video. With it, players
that do not use GStreamer still decode on the CPU (see the next section).
With four threads, ffmpeg decoded these streams, in
frames per second: H.264 at 720p 142, at 1080p 37, at 2160p 9; HEVC at
1080p 37; VP9 at 1080p 56; AV1 at 1080p 34.

Tested in sway on the HDMI output at 1920x1080, with sway rendering on
the GPU:

- VLC, 30 fps files, full screen: H.264 at 720p lost 1 % of its frames.
  At 1080p, H.264 lost 28 %, VP9 29 % and HEVC 39 %. H.264 at 2160p
  showed about 5 frames per second. AV1 at 1080p showed no frames.
- Firefox, YouTube, a 24 fps film: YouTube sends AV1 by default, which is
  too slow, and at 1080p only 8 frames per second were shown. With
  `media.av1.enabled` set to false YouTube sends VP9: at 720p, 23 frames
  per second were shown and 7 % were dropped; at 1080p, 16 and 31 %.

### Video decode on the video engine

With `videoDecode.enable`, the Cedrus driver (mainline, in staging) decodes
MPEG-2, H.264, H.265 and VP8 on the H616's video engine. It does not decode
VP9 or AV1, so YouTube in a browser gains nothing from it.

Cedrus is a stateless decoder: the application parses the stream and gives
the driver one frame at a time through the V4L2 request API. In nixpkgs,
only GStreamer does this, with the v4l2codecs decoders in gst-plugins-bad
(`v4l2slh264dec` and the others). Their rank is above the software
decoders', so playbin3 selects them without configuration, and so do
`gst-play-1.0` and other players built on GStreamer. FFmpeg in nixpkgs has
no hwaccel for the request API, so VLC, mpv and Firefox decode on the CPU.

playbin, the older GStreamer playback element, does not start with these
decoders: "DMABuf caps negotiated without the mandatory support of
VideoMeta". playbin3 works. `gst-play-1.0` uses playbin3 unless it is given
`--use-playbin2`.

The decoder's buffers come from CMA. With the kernel's default of 32 MB,
2160p failed with an allocation error, so the module sets `cma=256M`.
Decoding 2160p H.264 used up to 193 MB of it. Movable pages still use the
CMA area while the decoder does not need it.

GStreamer decoded these 30 fps files to `fakesink` as fast as it could.
The frames per second count every decoded frame:

| Stream       | Frames per second | CPU, % of one core |
| ------------ | ----------------- | ------------------ |
| H.264 720p   | 280               | 40                 |
| H.264 1080p  | 133               | 25                 |
| H.264 2160p  | 32                | 17                 |
| HEVC 1080p   | 311               | 56                 |
| HEVC 2160p   | 86                | 28                 |
| VP8 1080p    | 178               | 28                 |
| MPEG-2 1080p | 163               | 50                 |

Each frame was compared with FFmpeg's software decode of the same file.
H.264 at 1080p and 2160p, HEVC at 1080p and 2160p and VP8 at 1080p were
bit-exact over the whole file. MPEG-2 differed in every frame, with a PSNR
of 61.9 dB or more: MPEG-2 lets decoders differ in the inverse DCT.

Played in sway on the HDMI output at 1920x1080, through playbin3, with the
frames shown on time:

| Stream      | waylandsink                     | glimagesink                     |
| ----------- | ------------------------------- | ------------------------------- |
| H.264 1080p | 30 fps, 4 dropped, CPU 46 %     | 30 fps, 0 dropped, CPU 55 %     |
| HEVC 1080p  | 30 fps, 4 dropped, CPU 47 %     | 30 fps, 0 dropped, CPU 67 %     |
| HEVC 2160p  | 30 fps, 4 dropped, CPU 59 %     | 30 fps, 0 dropped, CPU 102 %    |
| H.264 2160p | about 1 fps                     | about 1 fps                     |

CPU is in % of one core. H.264 at 2160p does not play: the engine decodes
it at 32 fps when nothing is shown, but at 22 to 24 fps when waylandsink
shows it as fast as it can. With the frames shown on time, GStreamer then
drops frames until about one frame per second is shown.

Not tested: 10-bit HEVC, interlaced streams, `kmssink` without a
compositor.

## Bluetooth

`bluetooth.enable` builds the Bluetooth part of the UWE5622 driver,
sprdbt_tty, which exposes the core as /dev/ttyBT0, and runs BlueZ's
`btattach` on it (see [modules/bluetooth.nix](modules/bluetooth.nix)).
Unblocking the core's rfkill switch powers it and sends it the PSKEY and RF
settings from Armbian's firmware files.

The firmware rejects the default link policy that the kernel derives from
its features, and the kernel would then stop setting up hci0. Two patches
from Armbian's kernel series let the setup go on.

The PSKEY file gives every board the same address, 6D:6D:8E:8E:8F:8F. The
module derives one from the SoC's chip ID instead, the way the Ethernet MAC
address is derived, with the lowest bit flipped so that the two differ.

Tested: hci0 comes up at boot with the address from the chip ID. A 20 s
scan found 33 devices, BLE sensors among them, while the Wi-Fi stayed
connected. A connection to one of the sensors read its GATT services, and
another computer's L2CAP echo over BR/EDR got 10 replies out of 10.

A laptop paired with the board and bonded (Secure Simple Pairing, Just
Works) in 7 of 8 attempts; the other attempt ended in an authentication
timeout, which did not occur again. Over the encrypted link, L2CAP data
(l2test) went at 1.2 Mbit/s in each direction, and TCP over PAN, to
BlueZ's NAP server on the board, at 0.85 Mbit/s. TCP in both directions
over the 5 GHz Wi-Fi and over PAN at the same time slowed neither link,
and the board stayed up.

An iPhone paired with the board and streamed music to it over A2DP, with
AAC at 44.1 kHz. BlueALSA (NixOS's `hardware.alsa.enableBluetooth`, not
part of this flake) played it on the line out, and the phone's volume
keys worked. With `hardware.alsa`, the DAC and the line out were at about
-21 dB after boot, which is barely audible: set both to full scale, for
example with `amixer -c Codec sset 'Line Out' 100%` and the same for
`DAC`.

## Reboot after a kernel panic

Twice, with systemd's runtime watchdog on and `kernel.panic` set, the
reboot after a panic did not reset the board: TF-A printed `PANIC at PC`
and the board stayed down until a power cycle. An ordinary reboot worked.
Linux stops the watchdog before an ordinary reboot, but not before a panic
reboot, and TF-A's reset shortened the interval of the running watchdog
without restarting its counter, so the watchdog never fired. Writing
TF-A's values to a running watchdog by hand reproduced it.

The U-Boot of this flake carries a TF-A patch that restarts the counter
([pkgs/tf-a-watchdog-reload.patch](pkgs/tf-a-watchdog-reload.patch)).
Tested: with the runtime watchdog on, a crash from `echo c >
/proc/sysrq-trigger` with `kernel.panic = 10` rebooted the board. A card
made before the patch keeps the old U-Boot until you write the new one
(see [Updating U-Boot](README.md#updating-u-boot)).

## Known issues

- **Ethernet link drops.** In one day, the link went down twice, for 1 to
  2 seconds each time. The switch saw it too, so the link really went down.
  There were no CRC or frame errors on either side. Mechanical contact and
  EEE (the AC300 does not support it) are not the cause, and the PHY driver
  does not reset the PHY at run time. The cause is not known.
- **H.264 at 2160p does not play** on the video engine, at about 1 frame
  per second (see [Video decode on the video
  engine](#video-decode-on-the-video-engine)).
- **Sleep does not work** (see [Sleep](#sleep)).
- **The USB mass storage gadget does not work** (see [USB
  gadget](#usb-gadget)).
- **Wi-Fi stopped transmitting once** after a reconnect (see
  [Wi-Fi](#wi-fi)).
- **Not done:** TV-out (no mainline driver), and hardware decode of VP9
  and AV1 (Cedrus has none).

[support]: http://www.orangepi.org/html/hardWare/computerAndMicrocontrollers/service-and-support/Orange-Pi-Zero-2W.html
[pr41]: https://github.com/armbian/uwe5622/pull/41
