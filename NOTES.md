# Technical notes

MacBookPro16,1 with a Radeon Pro 5300M (1002:7340) and BCM4364 B3 Wi-Fi, `linux-t2` 7.3.9,
December 2026.

## Graphics

- The 5300M hangs the Mac on kernels without the UCLK fix. `linux-t2` 7.3.9 has it. The ISO kernel
  (7.2.6) and `linux-lts-t2` 6.18 do not, so boot them with `nomodeset`.
- Do not combine `nomodeset` with `apple_gmux.force_igd=1`. The second moves the display to Intel,
  and the first keeps the Intel driver off.
- With the display on Intel, amdgpu started before i915 in 3 boots out of 17, and the login screen
  came up about 8 s later. `arch-setup.sh intel on` adds a rule that loads i915 first and rebuilds
  the initramfs, because both drivers load from it. With the rule outside the initramfs, amdgpu
  still started first in 1 boot out of 11. With the rule inside, the order was not tested over
  enough boots yet.
- With the display on Intel, `Adding stream ... failed with err 28` appears at login and when a
  monitor is connected. It is about eDP-2, a phantom copy of the built-in display, and stops by
  itself.
- One minute of full load on each GPU, upscaling 1080p to 4K with ffmpeg and libplacebo, gave no
  kernel errors:

  | GPU | Speed | Power | Hottest sensor |
  |---|---|---|---|
  | Intel | 9 fps | 24 W with the CPU | 73 °C |
  | AMD | 83 fps | 37 to 41 W | 76 °C |

  Ten minutes on the AMD GPU, without an external monitor, also gave no errors. It held 1228 MHz and
  83 fps, and the hottest sensor stopped rising at 80 °C.
  With a 4K 60 Hz monitor it reached 86 °C in ten minutes without errors. With a video playing on
  that monitor, the test stopped itself at 95 °C after about a minute and a half.

## Sleep

- Use `deep`, not `s2idle`. Without a power cut the AMD GPU does not resume and logs SMU error -62
  ([omacom/omarchy#14664](https://github.com/omacom/omarchy/issues/14664)).
- Do not test with `echo devices > /sys/power/pm_test`. It fails the same way and leaves the GPU
  dead until a reboot.
- Others report losing Wi-Fi after sleep without
  [t2linux/linux-t2-patches#91](https://github.com/t2linux/linux-t2-patches/pull/91). Here it
  survived 9.5 hours of sleep.
- A night on battery, 11 hours 49 minutes in `deep`, took the charge from 83.0% to 72.6%, or
  about 0.7 W with a battery that holds 78 Wh.
- `rtcwake` does not work, because the RTC has no wake alarm.

## Power

- The AMD GPU never suspends by itself: the driver logs `Runtime PM not available`. Do not force
  `amdgpu.runpm=1`, it hangs this model
  ([omacom/omarchy#14664](https://github.com/omacom/omarchy/issues/14664)).
- `gpu/gpu.sh off-once` cuts power to the GPU: sensor PZ2G drops to 0.1 W. The Mac without
  the CPU then draws 10.3 W instead of 13.4 W. Compare without the CPU, because its share changes
  more than the GPU saves.
- Closing the lid with the GPU off hung the Mac, so the script blocks sleep in that state.
- Both Thunderbolt controllers stay active and draw about 6 W with nothing connected. The driver
  lets only USB4 hosts suspend (`drivers/thunderbolt/tb.c`).
- Their USB 3 controllers (8086:15ec) do suspend, and then miss a USB 3 disk being plugged in.
  Waking them brought the disk up at 10 Gbit/s. `fixes/90-usb3-hotplug.rules` keeps them on. That
  costs about 1 W each, measured on the right one. USB 2 devices use another controller and always
  show up.
- The long-term CPU limit is 100 W by default, more than the Mac can cool. `power/power.sh cpu on`
  sets 45 W. With 16 threads of an openssl benchmark for 40 s, two runs per limit:

  | Limit | Speed | Time throttled |
  |---|---|---|
  | 45 W | 4.63 GB/s | 9 s |
  | 60 W | 4.33 GB/s | 12 s |
  | 100 W | 4.33 GB/s | 20 s |

  Runs differ by about 7%, so the speeds are equal within the error. The limit survives a reboot
  and sleep.
- The short-term CPU limit is 125 W. A battery with 74% of its capacity left, charged to 97 to 99%,
  sagged under it. The long-term limit was 45 W in both runs:

  | Threads | 125 W bursts | 45 W bursts |
  |---|---|---|
  | 4 | 11.17 V, 9.0 A | 11.53 V, 5.7 A |
  | 8 | 10.80 V, 11.2 A, stopped by the test | 11.46 V, 6.0 A |
  | 16 | not run | 11.40 V, 6.0 A |

  `power/90-battery-cpu-bursts.rules` sets 45 W on battery and 125 W on the charger. It switched both
  ways when the charger was plugged in and out. After the charger was unplugged during sleep the
  limit stayed at 125 W, so `power/battery-cpu-bursts.service` checks again on every wake-up. With
  it the limit was 45 W after the same test.
- `/sys/class/power_supply/macsmc-battery/charge_control_end_threshold` accepts a charge limit. With
  80 charging stopped at 76%, with 90 at 85%. When the charger was plugged in at 75% with a limit of
  80, charging did not start for two minutes. Write 100 to charge fully.
- The limit does not always survive a boot: it was gone after a reboot through macOS, and once it
  was 0 after a plain boot. `power/power.sh charge 90` installs a service that writes the limit at
  boot until it holds. A udev rule that wrote it once was not enough. After a reboot with the limit
  at 100 the service set 90 on the first try, and 9 hours later it was still 90, with charging
  stopped at 86%. A boot after macOS was not tested.
- Charging started right away when the charger was plugged in at 15%. Before that the Mac drew up to
  67 W at about 25% charge without shutting down.

## Video and light sensor

- One 1080p30 YouTube video in Firefox 162. The first codec was not checked, but the CPU decoded it:
  the decoder process used 68% of a core and the GPU video engine was idle. With AV1 off YouTube sent
  VP9, the video engine worked and the process used 2%.
- The light sensor reports about 1000 times too many lux. KDE learns from relative values, so
  automatic brightness is not affected.

## Touch ID

- Tested with [touchid-cachyos](https://github.com/ShawnCockburn/touchid-cachyos), which packages the
  KAIT2EN daemon. It uses fingers enrolled in macOS and cannot add new ones.
- After installing, the T2 network link was down. Unbinding and binding `cdc_ncm` brought it up
  without a reboot.
- Do not test a wrong finger more than once. After five rejections the sensor stopped reading any
  finger. A password login in macOS cleared that. A forced power-off can also lock Touch ID until such
  a login, according to the package author.
- `sudo` and system prompts accept the finger after `sudo t2-touchid-pam enable`. The KDE lock screen
  needs only `fprintd-enroll`.
- When the finger failed, `sudo` asked for the password and accepted it. While it waits for the finger,
  typed characters show on the screen and do not reach the password prompt, so do not type the
  password until it asks. Three failed attempts
  block the password for 10 minutes. If the finger does not work, run `sudo t2-touchid-pam disable`.
- `arch-mact2` has another package named `t2-touchid`. An upgrade replaces the one above with it, and
  its install script adds the finger to `/etc/pam.d/system-local-login`. To prevent that, put
  `t2-touchid` in `IgnorePkg` in `/etc/pacman.conf`.

## Sound

- Each side has two woofers and a tweeter, exposed as FL SL RL FR SR RR. Never send unfiltered
  sound to the tweeters.
- The built-in microphone has three channels. Its profile mixes the first two, filters low
  frequencies and adds 39 dB. Speech rose from about -58 to -20 dB, with peaks at -3 dB, so loud
  speech close to the Mac may clip. Music from the speakers clipped it in one test.
- Do not simulate headphones with `pactl set-card-profile`. WirePlumber saves the profile in
  `~/.local/state/wireplumber/default-profile` and stops switching by itself.
- Bluetooth sound broke up while MagicPods 1.0.5 kept scanning for devices. Turning off "Headphones
  animation" in its settings stopped the scan and the dropouts. To see if something is scanning, run
  `bluetoothctl show | grep Discovering`.
- The headset microphone works when the headset was plugged in before startup.
- With MagicPods, AirPods have two microphones. While microphones were being switched in Discord, the
  AirPods went into headset mode. MagicPods Virtual Mic does not work in that mode, and the AirPods
  disconnected about 20 s later. Turn the automatic switch off and use MagicPods Virtual Mic:
  `wpctl settings --save bluetooth.autoswitch-to-headset-profile false`. Without MagicPods the AirPods
  microphone will then not turn on by itself.

## Packages

- Fan control needs `t2fanrd` r21 or newer.

## Not tested

- `install/write-usb.sh` on macOS itself
- installation without encryption, except in a virtual machine
- booting `linux-t2-prev`
- `arch-setup.sh sleepfix` and `intel off`
