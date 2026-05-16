# Pi AirPlay 2 Speaker

Turn any speakers with a 3.5 mm aux input into a **HomeKit-compatible AirPlay 2 receiver** using a Raspberry Pi. ~$60 in parts, ~30 minutes from unboxing to "Hey Siri, play in the living room."

Once set up, the Pi behaves almost exactly like a HomePod for music: it shows up in your AirPlay menu, lives in the Home app, can be grouped with HomePods for multi-room playback, and responds to Siri commands from your phone, watch, or Mac.

## What you get

- **AirPlay 2 receiver** — Appears in Control Center on every iPhone, iPad, and Mac on your Wi-Fi.
- **HomeKit speaker** — Addable to the Apple Home app, assignable to rooms, usable in scenes and automations.
- **Multi-room sync** — Sub-millisecond timing accuracy with HomePods (via Apple's PTP protocol, implemented by `nqptp`).
- **Hardware volume control** — Your iPhone's volume slider physically drives the DAC's analog output, giving full dynamic range and a real loudness ceiling.
- **Self-healing** — A 3-minute watchdog automatically restores discovery when mDNS hiccups (which it sometimes does on Wi-Fi).
- **Customizable** — It's a Linux machine. You can layer Spotify Connect, Bluetooth, doorbell chimes, webhook-triggered sounds, Shortcuts integrations, etc.

## What you don't get

The Pi has no microphone, so the "talking to the speaker" half of the HomePod experience isn't here:

- No on-device "Hey Siri" — you have to address Siri from another Apple device
- No spatial audio
- No proximity-based handoff (the touch-iPhone-to-top trick)

For music streaming and Home integration, it's a full HomePod stand-in. For voice assistant duties, it isn't one.

## Hardware

| Item | Notes | Approx. cost |
|---|---|---|
| **Raspberry Pi 5** (or Pi 4) | Pi 4 works fine; Pi 5 is more comfortable. Pi 3B+ is the realistic minimum for AirPlay 2. Pi Zero 2 W can work but is tight on CPU. | $35–80 |
| **microSD card, 16 GB+** | Class 10 / A1 or better. Slow cards will work but boot more slowly. | $8 |
| **Power supply** | USB-C PD (Pi 4/5) or micro-USB (Pi 3). Use Pi's official supply if possible — undervoltage causes weird issues. | $10–15 |
| **USB DAC** | Anything that exposes a 3.5 mm jack over USB. Examples: Sabrent USB Audio Adapter, Behringer UCA202 (better quality), or any cheap "USB to 3.5 mm" dongle. **Required for Pi 5** (no built-in 3.5 mm jack). **Optional for Pi 4/3** (built-in jack works but is noisy). | $5–30 |
| **3.5 mm aux cable** | Or 3.5 mm to RCA if your speakers want RCA. | $4 |
| **A speaker with aux input** | Anything you already have works. |  |
| **Wi-Fi network** | The Pi and your iPhone need to be on the same Wi-Fi. Ethernet (optional) is more reliable. |  |
| **Optional: case** | Protects the Pi and looks nicer. | $5–15 |

**Approximate total: $60–130** depending on which Pi and DAC you pick.

If you want better-than-aux audio quality, swap the cheap USB DAC for an audio HAT (HiFiBerry DAC+, IQaudio DAC Pro, etc.). They sit on the Pi's GPIO header and output much cleaner analog. The script auto-detects them too.

## Setup

### 1. Flash Raspberry Pi OS

1. Download **Raspberry Pi Imager** from <https://www.raspberrypi.com/software/>.
2. Insert your microSD card into your computer.
3. Open Imager.
4. **Choose Device**: your Pi model.
5. **Choose OS**: Raspberry Pi OS Lite (64-bit). The "Lite" version has no desktop — that's what you want, it's smaller and faster.
6. **Choose Storage**: your microSD card.
7. Click **Next**, then **Edit Settings** to set:
   - **Hostname**: e.g. `airpi` (this is how you'll find it on the network)
   - **Username and password**: pick anything; you'll need them
   - **Wi-Fi**: enter your home Wi-Fi name and password
   - **Services tab → Enable SSH** with password authentication
8. Save settings, write the SD card, wait for it to finish.

### 2. Boot the Pi

1. Insert the microSD card into the Pi.
2. Plug your USB DAC into one of the Pi's USB ports.
3. Run the 3.5 mm aux cable from the USB DAC to your speaker.
4. Power on the speaker.
5. Plug the Pi into power.
6. Wait about 60 seconds for it to boot and join your Wi-Fi.

### 3. SSH into the Pi

From your computer (Mac/Linux/Windows), open a terminal and run:

```bash
ssh YOUR_USERNAME@YOUR_HOSTNAME.local
```

For example, if you set hostname `airpi` and username `kunal`:

```bash
ssh kunal@airpi.local
```

Type `yes` to accept the host key, then enter your password.

If `.local` doesn't resolve (rare, depending on your network), find the Pi's IP address from your router and use that instead.

### 4. Run the setup script

On the Pi:

```bash
wget https://raw.githubusercontent.com/YOUR_USERNAME/YOUR_REPO/main/setup.sh
chmod +x setup.sh
sudo ./setup.sh --name "Living Room"
```

Replace `YOUR_USERNAME/YOUR_REPO` with this project's actual GitHub path, and pick whatever device name you like (this is what shows up in AirPlay/Home).

The script will:

1. Detect your USB DAC (or audio HAT, or whatever's plugged in)
2. Install build dependencies (~20 packages)
3. Build `nqptp` from source (~1 minute)
4. Build `shairport-sync` with AirPlay 2 from source (~3–5 minutes on Pi 5)
5. Set up the system user, systemd service, and config
6. Disable Wi-Fi power-save (prevents random AirPlay dropouts)
7. Install a discovery watchdog that auto-restarts services if mDNS hiccups
8. Start everything

Total: ~5–10 minutes on a Pi 5, longer on older models.

### 5. Pair with Apple Home

1. On your iPhone, open Control Center, long-press the audio card.
2. Tap the AirPlay icon (top-right).
3. You should see "Living Room" (or whatever you named it) in the list. Tap it.
4. Play any audio briefly — music, a YouTube video, anything.
5. Open the Home app on the same iPhone. A banner appears at the top:
   **"Add Living Room to Home?"** — tap it.
6. Pick a room. Done.

If the banner doesn't show up, open **Home → + → Add Accessory → "More options..."** and you'll see the Pi in the list.

After this, you can say things like:

- "Hey Siri, play Taylor Swift in the living room."
- "Hey Siri, volume up on the living room speaker."
- "Hey Siri, pause music everywhere." (Stops Pi and HomePods together.)

## Using your AirPlay speaker

**Multi-room with HomePods.** If you have HomePods, you can play to them and the Pi simultaneously. From Control Center, long-press the audio card → AirPlay icon → tap the circle next to each speaker you want included. Each gets an independent volume slider.

**Stereo pairing with another Pi.** AirPlay 2 stereo pairing is restricted to identical HomePods — you can't pair the Pi as a left/right channel with a HomePod. Multi-room (both speakers playing mono-summed-then-stereo) does work.

**Spotify Connect.** If you'd rather have the Pi show up directly in the Spotify app (no AirPlay step), install `raspotify` separately:

```bash
sudo apt install -y raspotify
```

It coexists peacefully with shairport-sync.

**Bluetooth.** Add `bluez-alsa` to make the Pi also accept Bluetooth audio for non-Apple senders.

## Customization

### Change the device name later

```bash
sudo ./setup.sh --name "New Name"
```

This regenerates the config and restarts the service. You'll need to remove the device from Home first (Home → device → settings → Remove Accessory), then re-pair, because HomeKit caches the identity.

### Pick a different audio output

To see all available cards:

```bash
sudo ./setup.sh --list-cards
```

To use a specific one:

```bash
sudo ./setup.sh --card 1
```

This is useful if you have both a USB DAC and an audio HAT, or want to output over HDMI to an AVR.

### Edit the config directly

```bash
sudo nano /etc/shairport-sync.conf
sudo systemctl restart shairport-sync
```

The full reference for what you can put here is at <https://github.com/mikebrady/shairport-sync/blob/master/scripts/shairport-sync.conf>.

## Troubleshooting

### "Device doesn't show up in AirPlay menu"

Probably an mDNS issue. The watchdog should catch this within 3 minutes — just wait. To force a recovery:

```bash
sudo systemctl restart avahi-daemon nqptp shairport-sync
```

Also toggle Wi-Fi off/on on your iPhone; iOS caches AirPlay device lists.

To check if the Pi is actually advertising:

```bash
avahi-browse -rt _airplay._tcp
```

You should see your device name. If you don't, check `sudo systemctl status shairport-sync nqptp`.

### "It plays but the audio stutters"

Usually Wi-Fi. Run:

```bash
iwconfig wlan0 | grep -E "Signal|Bit Rate"
```

If signal is below -70 dBm, move the Pi closer to your router or switch to Ethernet (the most reliable cure — wired AirPlay basically never stutters).

### "Volume is too low"

The script automatically sets the hardware mixer to 100% and lets the iPhone slider control attenuation. If volume is still low, your speaker likely has its own volume knob — turn that up. Some cheap USB DACs also have weak output; a slightly better DAC (Behringer UCA202, Topping E30, FiiO E10K) will get you much more headroom.

### "It worked, then disappeared overnight"

Wi-Fi event. The watchdog should fix it automatically; check:

```bash
sudo journalctl -t airplay-watchdog --since today
```

If you see frequent restart entries, your Wi-Fi is unstable — use Ethernet if possible.

### Pi 5 specific: no audio out at all

The Pi 5 has no built-in 3.5 mm jack and no built-in DAC. You need either a USB DAC, an audio HAT, or HDMI audio to a receiver. The script will complain if it can't find any audio cards.

## How it works

Briefly, for the curious:

- **shairport-sync** is an open-source AirPlay receiver. The `--with-airplay-2` build adds AirPlay 2 + HomeKit support, which requires…
- **nqptp** ("Not Quite PTP") — a small daemon that implements Apple's Precision Time Protocol on UDP ports 319/320. AirPlay 2 needs this for sub-millisecond clock sync across speakers.
- **avahi-daemon** publishes the AirPlay/HomeKit services on your network via mDNS (Bonjour). This is how your iPhone discovers the Pi.
- **ALSA** is the Linux audio layer. We use `plughw` (auto-converting) rather than raw `hw` access, so sample rate and channel mismatches don't cause errors.
- **The hardware mixer** (`amixer` / `mixer_control_name` in config) is what makes the iPhone volume slider control the DAC's actual analog output level rather than just digital attenuation. Higher dynamic range, louder ceiling.
- **The watchdog** is a systemd timer + oneshot service that runs every 3 minutes, checks via `avahi-browse` whether our device is being advertised, and if not, restarts the discovery chain. Cheap fix for the occasional Wi-Fi-induced mDNS dropout.

## Limitations / known issues

- **No on-device Siri** — there's no microphone.
- **No AirPlay 1 fallback** for very old senders. AirPlay 2 is backwards-compatible for modern iOS/macOS though, so this is rarely a problem.
- **Pairing is per-Home, per-device** — if you swap SD cards or rebuild, you'll need to remove the old accessory from Home and re-pair.
- **Apple has historically not pursued shairport-sync** but this is reverse-engineered; behavior could change with future AirPlay versions.

## Credits

This is just glue. The hard work is by:

- **Mike Brady** for [shairport-sync](https://github.com/mikebrady/shairport-sync) and [nqptp](https://github.com/mikebrady/nqptp) — open-source AirPlay 2 in C, which is no small feat.
- **The Avahi team** for the Bonjour implementation.
- **The Raspberry Pi Foundation** for making cheap, well-supported Linux hardware.

## License

MIT. See `LICENSE`.
