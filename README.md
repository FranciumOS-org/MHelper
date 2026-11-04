![MHelper: G-Helper for macOS](docs/banner.png)

# MHelper

**G-Helper for macOS.** Keyboard backlight and RGB, performance modes, fan speeds,
battery charge limit, panel overdrive and dGPU Eco mode for ASUS laptops running
macOS (Hackintosh), from a small menu-bar app.

MHelper talks to the same firmware interface (ASUS WMI, `WMNB` on `ATKD`) as
Linux's `asus-wmi` driver and G-Helper on Windows. It works alongside AsusSMC.

| | |
|---|---|
| Performance | Silent / Balanced / Turbo |
| Fans | CPU, GPU and mid fan RPM, live; custom fan curve per fan and mode |
| Keyboard | Brightness 0–3; RGB colour (wheel, hex, swatches), Static / Breathing / Colour cycle / Strobe, speed; lit while asleep; save to firmware. TUF keyboards through the firmware, ROG keyboards over USB |
| Fn keys | Without AsusSMC: media, screen and keyboard brightness, touchpad, sleep, Fn+F5 mode, Fn+F4 Aura effect, Fn lock |
| Battery | Charge limit (60 / 80 / 100 %) |
| Display & GPU | Panel overdrive; Eco mode (NVIDIA dGPU off) |
| System | Fn lock, boot sound |
| Look | Liquid Glass panel and buttons on macOS 26; the standard look before it |
| ROG / TUF mice | DPI slots, polling rate, angle snapping, per-zone lighting, button bindings; battery, auto power-off, lift-off and debounce on models that have them (Mouse tab; no kext needed). 67 models from G-Helper's list, see below |

The app only shows what your laptop's firmware reports, so it adapts to each model.
Settings are reapplied at login and after sleep.

## Tested

| Laptop | Status |
|---|---|
| ASUS TUF Gaming A15 FA507NU (2023) | Modes, fan RPM, keyboard brightness and RGB, charge limit work. Not yet tested: Eco mode, overdrive, lit while asleep, reapply after sleep, fan curves, Fn keys, Fn lock, boot sound. |
| ROG Strix Impact III (wired, `0b05:1a88`) | DPI, polling, angle snapping, lighting. Not yet tested: button bindings. |

**Mouse battery, power-off, lift-off, debounce and button bindings** haven't been tried
on any mouse yet. On most models, changing lift-off also resets the sensor's surface
calibration. If a remapped button gets in your way, *Reset all buttons* undoes them all.

**ROG keyboards over USB** haven't been tried on any laptop yet; please report yours in
an issue. If macOS blocks access, allow MHelper under System Settings → Privacy &
Security → Input Monitoring.

Everything else MHelper should work with is under [Supported devices](#supported-devices).

## Requirements

- macOS 13 Ventura or newer (Intel/AMD Hackintosh, x86_64)
- An ASUS laptop with the `ATKD` ACPI device (every recent ASUS laptop has it)
- OpenCore, to load the kext at boot

## Install

Download `MHelper-<version>.dmg` (or `.zip`) from [Releases](../../releases). Inside:
`MHelper.app`, `MHelper.kext`, `How to install.txt`, and an `Extras` folder.

### 1. The kext, with OpenCore

**Automatic:** `sudo Extras/install.sh` finds your OpenCore EFI, copies `MHelper.kext`
to `EFI/OC/Kexts`, adds it to `config.plist` (backup: `config.plist.pre-mhelper`) and
asks you to restart. `sudo Extras/uninstall.sh` switches it off again. If OpenCore is on
more than one drive, it lists them and asks which one.

**By hand:**

1. Copy `MHelper.kext` to `EFI/OC/Kexts/`.
2. In `config.plist`, add to **Kernel → Add**:

   | Key | Value |
   |---|---|
   | `Arch` | `x86_64` |
   | `BundlePath` | `MHelper.kext` |
   | `Enabled` | `true` |
   | `ExecutablePath` | `Contents/MacOS/MHelper` |
   | `PlistPath` | `Contents/Info.plist` |
   | `MinKernel` | `22.0.0` |

   (ProperTree: *OC Snapshot* adds it for you.) No Lilu needed.
3. Reboot.

To try it first without touching your EFI (needs unsigned kexts allowed, for example
`csr-active-config` `0x03`; it is gone after a reboot):

    sudo Extras/load.sh

### 2. The app

Move `MHelper.app` to **Applications** and open it. The app isn't notarised: the
first time, right-click it → **Open** → **Open**, or run

    xattr -dr com.apple.quarantine /Applications/MHelper.app

It lives in the menu bar (no Dock icon). Tick **Open at login** in its panel.

### Command line

`mhelper` does the same from Terminal:

    mhelper                          # status
    mhelper mode silent|balanced|turbo
    mhelper kbd 0-3
    mhelper color ff8800 [static|breathe|cycle|strobe] [0-2] [--save]
    mhelper lights <boot> <awake> <sleep> <keyboard> [--save]
    mhelper charge 80
    mhelper overdrive 0|1
    mhelper eco 0|1                  # 1 = NVIDIA dGPU off
    mhelper fnlock 0|1
    mhelper bootsound 0|1
    mhelper curve cpu|gpu|mid [silent|balanced|turbo]    # show a fan curve
    mhelper curve cpu mode set 40:10,50:20,...           # 8 points, °C:%
    mhelper curve cpu mode off                           # back to the firmware's curve

The command line's fan curves last until the kext unloads or the laptop restarts; the
app saves its own and sets them again at login.

## Fn keys

With AsusSMC loaded, it keeps the Fn keys and MHelper leaves them alone. For MHelper's
own Fn keys (Fn+F5 mode, Fn+F4 Aura, keyboard light and the rest), remove AsusSMC from
your EFI; `sudo Extras/asussmc.sh off` switches its config entry and `on` brings it back.

## Safety

- Loading MHelper changes nothing. It only reads which features the firmware has;
  every change comes from you.
- Colours aren't stored in the firmware unless you choose **Save to firmware**
  (or `--save`): a reboot undoes any experiment.
- **Eco mode** powers the NVIDIA GPU off at firmware level. It stays off, also in
  Windows, until you turn Eco off again; a reboot may be needed for it to come back.
  MHelper refuses Eco while the GPU MUX is in dGPU-only mode, like Linux does.
- MHelper never changes the GPU MUX (dGPU-only would mean a black screen in macOS)
  and doesn't touch CPU/GPU power limits.
- **Fan curves** are yours to get right: too little fan at high temperatures can
  overheat the laptop. *Use firmware curve* undoes a custom one.
- On **ROG USB keyboards** every colour change is stored in the keyboard, as in G-Helper.

## Reporting a laptop

`MHelperProbe.kext` (in the zip) only reads: it lists every ASUS WMI feature your
firmware reports. Load it and open an issue with the output and your model:

    sudo Extras/load.sh probe

## Building

Command Line Tools are enough (no Xcode):

    make            # MHelper.kext, mhelper, MHelper.app in build/out
    make probe      # MHelperProbe.kext
    make release    # build/release/MHelper-<version>.dmg and .zip

Liquid Glass needs the macOS 26 SDK; with an older one the app builds with the standard look.

## Not working yet

- Changing the refresh rate (needs a GPU driver for the iGPU)
- macOS's own keyboard-brightness slider
- CPU/GPU power limits (TGP, PPT)
- Mouse rapid fire and low-battery warning

## Credits and licence

The protocol (method and device IDs, value encodings, safety checks) comes from the
Linux kernel's [`asus-wmi`](https://github.com/torvalds/linux/blob/master/drivers/platform/x86/asus-wmi.c)
driver and [G-Helper](https://github.com/seerge/g-helper); MHelper's code is its own.
Built with acidanthera's [MacKernelSDK](https://github.com/acidanthera/MacKernelSDK)
(APSL 2.0, in `third_party/`).

MHelper is GPL-2.0. It isn't affiliated with or endorsed by ASUS; "ASUS", "TUF" and
"ROG" are ASUS trademarks, used only to say which laptops this is for.

## Supported devices

"Supported" means the code handles the device. Only the laptop and mouse under
[Tested](#tested) have actually been tried on macOS; if yours works (or doesn't), please
say so in an issue. See [Reporting a laptop](#reporting-a-laptop).

### Laptops

ASUS laptops that Linux `asus-wmi` supports should work, for the features their firmware
has: TUF, ROG, Zenbook and Vivobook with the `ATKD` ACPI device.

### Mice

Every mouse G-Helper supports, wired and over a wireless dongle or Omni receiver where
the model has them (`app/Sources/MouseModels.swift`):

| Family | Models |
|---|---|
| ROG Chakram | Chakram, Chakram Core, Chakram X |
| ROG Gladius | Gladius II, II Origin, II Origin COD, II PNK LTD, II Wireless; Gladius III, III Aimpoint, III Eva 2 |
| ROG Harpe | Harpe Ace Aim Lab Edition, Ace Extreme, Ace Mini; Harpe II Ace |
| ROG Keris | Keris, Keris EVA Edition, Keris Wireless Aimpoint; Keris II Ace, II Origin, II Origin KJP |
| ROG Pugio | Pugio, Pugio II |
| ROG Spatha | Spatha X |
| ROG Strix | Carry, Evolve, Impact, Impact II (also Electro Punk, Moonlight White), Impact III |
| TUF Gaming | M3, M3 Gen II, M4 Air, M4 Wireless, M5, Mini Miku Edition |
| TX Gaming | TX Gaming Mouse, TX Gaming Mouse Mini |
| ASUS | MD200 |
