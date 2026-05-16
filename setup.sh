#!/bin/bash
#
# setup.sh — Turn a Raspberry Pi into an AirPlay 2 + HomeKit speaker.
#
# Builds shairport-sync (with AirPlay 2) and its companion daemon nqptp
# from source, picks a sensible audio output, configures a self-healing
# discovery watchdog, and registers the Pi as a discoverable AirPlay 2
# device that can be paired with Apple Home.
#
# Usage:
#   sudo bash setup.sh [OPTIONS]
#
# Options:
#   --name "Device Name"   The name shown in AirPlay/Home apps.
#                          (Default: existing config -> hostname.)
#   --card N               ALSA card index to use for audio output.
#                          (Default: auto-detect USB DAC, then first card.)
#   --list-cards           Show available audio cards and exit.
#   --help, -h             Show this help and exit.
#
# Examples:
#   sudo bash setup.sh
#   sudo bash setup.sh --name "Living Room"
#   sudo bash setup.sh --name "Studio" --card 1
#
# Tested on: Raspberry Pi 5 / Pi 4 with Raspberry Pi OS Bookworm (64-bit).
# Project home: <add your GitHub URL here>
# License: MIT
#

set -euo pipefail

# ============================================================
# Helpers
# ============================================================

print_help() {
    cat <<'EOF'
Usage: sudo bash setup.sh [OPTIONS]

Turn a Raspberry Pi into an AirPlay 2 + HomeKit speaker.

Options:
  --name "Device Name"   The name shown in AirPlay/Home apps
                         (default: existing config or hostname)
  --card N               ALSA card index to use for audio output
                         (default: auto-detect USB DAC)
  --list-cards           List available audio cards and exit
  --help, -h             Show this help and exit

Examples:
  sudo bash setup.sh
  sudo bash setup.sh --name "Living Room"
  sudo bash setup.sh --name "Studio" --card 1

This script takes ~5-10 minutes and rebuilds shairport-sync from source.
Safe to re-run any time.
EOF
}

list_audio_cards() {
    aplay -l 2>/dev/null | grep -E '^card [0-9]+:' || true
}

detect_audio_card() {
    local cards
    cards=$(list_audio_cards)

    if [ -z "$cards" ]; then
        echo "ERROR: No ALSA playback cards detected." >&2
        echo "       Plug in a USB DAC (or audio HAT) and re-run." >&2
        exit 1
    fi

    # If the user named a card explicitly, honor it.
    if [ -n "${AUDIO_CARD:-}" ]; then
        if ! echo "$cards" | grep -qE "^card ${AUDIO_CARD}:"; then
            echo "ERROR: ALSA card ${AUDIO_CARD} not found. Available cards:" >&2
            echo "$cards" | sed 's/^/  /' >&2
            exit 1
        fi
        echo "$AUDIO_CARD"
        return
    fi

    # Auto-detect: prefer a USB card; fall back to the first one.
    local picked
    picked=$(echo "$cards" | grep -iE 'usb' | head -n 1 \
        | sed -E 's/^card ([0-9]+):.*/\1/' || true)
    if [ -z "$picked" ]; then
        picked=$(echo "$cards" | head -n 1 | sed -E 's/^card ([0-9]+):.*/\1/')
    fi
    echo "$picked"
}

# ============================================================
# Argument parsing
# ============================================================

DEVICE_NAME="${DEVICE_NAME:-}"
AUDIO_CARD="${AUDIO_CARD:-}"
LIST_CARDS_ONLY=false

while [ $# -gt 0 ]; do
    case "$1" in
        --name)
            [ $# -ge 2 ] || { echo "ERROR: --name requires a value" >&2; exit 1; }
            DEVICE_NAME="$2"; shift 2;;
        --card)
            [ $# -ge 2 ] || { echo "ERROR: --card requires a value" >&2; exit 1; }
            AUDIO_CARD="$2"; shift 2;;
        --list-cards)
            LIST_CARDS_ONLY=true; shift;;
        --help|-h)
            print_help; exit 0;;
        *)
            echo "Unknown option: $1" >&2
            echo "Run with --help for usage." >&2
            exit 1;;
    esac
done

# ============================================================
# Quick exits
# ============================================================

if [ "$LIST_CARDS_ONLY" = true ]; then
    echo "Available audio cards (aplay -l):"
    echo
    list_audio_cards | sed 's/^/  /'
    echo
    echo "Use --card N to select a specific one."
    exit 0
fi

if [ "$EUID" -ne 0 ]; then
    echo "This script must be run with sudo." >&2
    echo "Usage: sudo bash $0 [OPTIONS]   (try --help)" >&2
    exit 1
fi

# ============================================================
# Resolve device name
# ============================================================

EXISTING_NAME=""
if [ -f /etc/shairport-sync.conf ]; then
    EXISTING_NAME=$(grep -E '^\s*name\s*=' /etc/shairport-sync.conf 2>/dev/null \
        | head -n 1 \
        | sed -E 's/.*"([^"]+)".*/\1/' \
        || true)
fi

DEVICE_NAME="${DEVICE_NAME:-${EXISTING_NAME:-$(hostname)}}"

# ============================================================
# Resolve build environment
# ============================================================

REAL_USER="${SUDO_USER:-$(logname 2>/dev/null || echo pi)}"
REAL_HOME=$(getent passwd "$REAL_USER" | cut -d: -f6)
BUILD_DIR="${REAL_HOME}/airplay2-build"
BUILD_LOG="${BUILD_DIR}/build.log"

# Surface failures with a hint at where to look.
on_error() {
    echo >&2
    echo "Something went wrong on line $1." >&2
    echo "Build log:    ${BUILD_LOG}" >&2
    echo "Service logs: sudo journalctl -u shairport-sync -u nqptp -n 50 --no-pager" >&2
    exit 1
}
trap 'on_error $LINENO' ERR

# ============================================================
# Pre-flight: install aplay so we can inspect audio devices
# ============================================================

if ! command -v aplay >/dev/null 2>&1; then
    apt-get update -qq
    DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
        alsa-utils >/dev/null
fi

SELECTED_CARD=$(detect_audio_card)

# Friendly summary before we burn 10 minutes compiling things.
echo "============================================================"
echo " AirPlay 2 + HomeKit setup"
echo "   Device name: \"${DEVICE_NAME}\""
echo "   Audio card:  ${SELECTED_CARD} ($(list_audio_cards \
    | grep -E "^card ${SELECTED_CARD}:" | sed -E 's/^card [0-9]+: ([^,]+),.*/\1/'))"
echo "   Build dir:   ${BUILD_DIR}"
echo "============================================================"
echo

# ============================================================
# [1/8] Remove any prior shairport-sync from apt
# ============================================================

echo "==> [1/8] Removing prior shairport-sync (if any)..."

if [ -f /etc/shairport-sync.conf ]; then
    cp /etc/shairport-sync.conf /tmp/shairport-sync.conf.backup
    echo "    Backed up existing config to /tmp/shairport-sync.conf.backup"
fi

systemctl stop shairport-sync 2>/dev/null || true
systemctl disable shairport-sync 2>/dev/null || true
apt-get remove -y shairport-sync >/dev/null 2>&1 || true

# Clean apt's deb-systemd-helper symlinks; otherwise systemctl can be
# confused about whether shairport-sync.service exists.
rm -f /var/lib/systemd/deb-systemd-helper-enabled/multi-user.target.wants/shairport-sync.service
rm -f /var/lib/systemd/deb-systemd-helper-masked/shairport-sync.service

# ============================================================
# [2/8] Install build dependencies
# ============================================================

echo "==> [2/8] Installing build dependencies..."

apt-get update -qq

DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
    build-essential git autoconf automake libtool pkg-config \
    libpopt-dev libconfig-dev libasound2-dev \
    avahi-daemon avahi-utils libavahi-client-dev \
    libssl-dev libsoxr-dev \
    libplist-dev libsodium-dev libplist-utils \
    libavutil-dev libavcodec-dev libavformat-dev \
    uuid-dev libgcrypt-dev xxd \
    alsa-utils iw >/dev/null

mkdir -p "${BUILD_DIR}"
: > "${BUILD_LOG}"
chown -R "${REAL_USER}:${REAL_USER}" "${BUILD_DIR}" 2>/dev/null || true

# ============================================================
# [3/8] Build and install nqptp (PTP timing daemon)
# ============================================================

echo "==> [3/8] Building nqptp (timing daemon for AirPlay 2)..."

cd "${BUILD_DIR}"
if [ -d nqptp/.git ]; then
    cd nqptp
    git fetch --quiet
    git reset --hard origin/main --quiet 2>/dev/null || git reset --hard origin/master --quiet
else
    rm -rf nqptp
    git clone --quiet https://github.com/mikebrady/nqptp.git
    cd nqptp
fi

{
    echo "=== nqptp build $(date) ==="
    autoreconf -fi
    ./configure --with-systemd-startup
    make -j"$(nproc)"
    make install
} >>"${BUILD_LOG}" 2>&1

systemctl daemon-reload
systemctl enable --now nqptp >/dev/null 2>&1
echo "    nqptp running on UDP 319/320"

# ============================================================
# [4/8] Build and install shairport-sync with --with-airplay-2
# ============================================================

echo "==> [4/8] Building shairport-sync with AirPlay 2 support..."
echo "    (Compile takes ~3-5 minutes on a Pi 5, longer on older Pis.)"

cd "${BUILD_DIR}"
if [ -d shairport-sync/.git ]; then
    cd shairport-sync
    git fetch --quiet
    git reset --hard origin/master --quiet
else
    rm -rf shairport-sync
    git clone --quiet https://github.com/mikebrady/shairport-sync.git
    cd shairport-sync
fi

{
    echo "=== shairport-sync build $(date) ==="
    autoreconf -fi
    ./configure \
        --sysconfdir=/etc \
        --with-alsa \
        --with-soxr \
        --with-avahi \
        --with-ssl=openssl \
        --with-systemd \
        --with-airplay-2 \
        --with-metadata
    make -j"$(nproc)"
    make install
} >>"${BUILD_LOG}" 2>&1

# The binary reports "AirPlay2" (no space) in its version string.
if ! /usr/local/bin/shairport-sync -V 2>&1 | grep -qiE 'airplay.?2'; then
    echo "    WARNING: built binary does not report AirPlay 2 support." >&2
    echo "    Check ${BUILD_LOG} for configure output." >&2
fi

# ============================================================
# [5/8] System user, systemd unit, and config
# ============================================================

echo "==> [5/8] Setting up system user, service, and config..."

# Create the shairport-sync system user if it doesn't already exist.
if ! id shairport-sync >/dev/null 2>&1; then
    useradd -r -s /usr/sbin/nologin -G audio shairport-sync
    echo "    Created shairport-sync system user"
fi

# Install a deterministic systemd service file. shairport-sync's
# --with-systemd can silently skip this step on some Pi OS builds; writing
# it ourselves makes the outcome the same every time.
cat > /lib/systemd/system/shairport-sync.service <<'SVCEOF'
[Unit]
Description=Shairport Sync - AirPlay 2 Audio Receiver
Requires=avahi-daemon.service nqptp.service
After=avahi-daemon.service nqptp.service
Wants=network-online.target
After=network.target network-online.target sound.target

[Service]
ExecStart=/usr/local/bin/shairport-sync
User=shairport-sync
Group=shairport-sync

[Install]
WantedBy=multi-user.target
SVCEOF

# Detect a hardware mixer control on the chosen card. When present,
# shairport-sync uses it for volume, so the iPhone/Mac slider directly
# drives the DAC's analog output (full dynamic range).
ALSA_DEVICE="plughw:${SELECTED_CARD}"
MIXER_CONTROL=$(amixer -c "${SELECTED_CARD}" scontrols 2>/dev/null \
    | head -n 1 \
    | sed -E "s/.*'([^']+)'.*/\1/" \
    || true)

if [ -n "${MIXER_CONTROL:-}" ]; then
    # Crank the hardware mixer to its max; shairport-sync will scale it
    # down based on the sender's volume slider.
    amixer -c "${SELECTED_CARD}" sset "${MIXER_CONTROL}" 100% unmute >/dev/null 2>&1 || true
    echo "    Audio: plughw:${SELECTED_CARD} with hardware mixer \"${MIXER_CONTROL}\""
else
    echo "    Audio: plughw:${SELECTED_CARD} with software volume"
fi

# Build the alsa block (conditional on mixer presence).
ALSA_BLOCK="alsa = {
    output_device = \"${ALSA_DEVICE}\";"
if [ -n "${MIXER_CONTROL:-}" ]; then
    ALSA_BLOCK+="
    mixer_control_name = \"${MIXER_CONTROL}\";
    mixer_device = \"hw:${SELECTED_CARD}\";"
fi
ALSA_BLOCK+="
};"

cat > /etc/shairport-sync.conf <<EOF
// Generated by setup.sh. Re-running the script will regenerate this file.
// The 'name' here is what shows up in AirPlay and the Apple Home app.
general = {
    name = "${DEVICE_NAME}";
    output_backend = "alsa";
};

${ALSA_BLOCK}
EOF

# Make the config readable to the shairport-sync user only.
chown root:shairport-sync /etc/shairport-sync.conf
chmod 640 /etc/shairport-sync.conf

# ============================================================
# [6/8] Disable Wi-Fi power save (prevents AirPlay dropouts)
# ============================================================

echo "==> [6/8] Disabling Wi-Fi power save..."

cat > /etc/systemd/system/wifi-powersave-off.service <<'EOF'
[Unit]
Description=Disable WiFi Power Save for stable AirPlay
After=network.target

[Service]
Type=oneshot
ExecStart=/usr/sbin/iw dev wlan0 set power_save off
RemainAfterExit=yes

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable wifi-powersave-off >/dev/null 2>&1
systemctl start wifi-powersave-off >/dev/null 2>&1 || true

# ============================================================
# [7/8] Install the AirPlay discovery watchdog
# ============================================================

echo "==> [7/8] Installing AirPlay discovery watchdog..."

cat > /usr/local/bin/shairport-sync-watchdog.sh <<'EOF'
#!/bin/bash
# Restart shairport-sync + avahi if the AirPlay service isn't being advertised.
# Runs every few minutes via systemd timer.
set -u

DEVICE_NAME=$(grep -E '^\s*name\s*=' /etc/shairport-sync.conf 2>/dev/null \
    | head -n 1 \
    | sed -E 's/.*"([^"]+)".*/\1/')

if [ -z "${DEVICE_NAME:-}" ]; then
    logger -t airplay-watchdog "Could not read device name from config; skipping."
    exit 0
fi

if timeout 10 avahi-browse -rt _airplay._tcp 2>/dev/null | grep -qF "$DEVICE_NAME"; then
    exit 0
fi

logger -t airplay-watchdog "\"$DEVICE_NAME\" not advertising; restarting services."
systemctl restart avahi-daemon
sleep 3
systemctl restart nqptp
systemctl restart shairport-sync
EOF
chmod +x /usr/local/bin/shairport-sync-watchdog.sh

cat > /etc/systemd/system/airplay-watchdog.service <<'EOF'
[Unit]
Description=AirPlay advertisement watchdog
After=avahi-daemon.service shairport-sync.service

[Service]
Type=oneshot
ExecStart=/usr/local/bin/shairport-sync-watchdog.sh
EOF

cat > /etc/systemd/system/airplay-watchdog.timer <<'EOF'
[Unit]
Description=Check AirPlay advertisement every 3 minutes

[Timer]
OnBootSec=2min
OnUnitActiveSec=3min
AccuracySec=30sec

[Install]
WantedBy=timers.target
EOF

systemctl daemon-reload
systemctl enable --now airplay-watchdog.timer >/dev/null 2>&1
echo "    Watchdog active (check 'sudo journalctl -t airplay-watchdog')"

# ============================================================
# [8/8] Start services and verify
# ============================================================

echo "==> [8/8] Starting services..."

systemctl enable --now avahi-daemon >/dev/null 2>&1
systemctl daemon-reload
systemctl enable shairport-sync >/dev/null 2>&1
systemctl restart shairport-sync

sleep 3

NQPTP_OK="no";  SPS_OK="no"
systemctl is-active --quiet nqptp && NQPTP_OK="yes"
systemctl is-active --quiet shairport-sync && SPS_OK="yes"

echo
if [ "$NQPTP_OK" = "yes" ] && [ "$SPS_OK" = "yes" ]; then
    echo "============================================================"
    echo " Done. Your Pi is an AirPlay 2 + HomeKit speaker."
    echo "   Name:     ${DEVICE_NAME}"
    echo "   Output:   ${ALSA_DEVICE}"
    if [ -n "${MIXER_CONTROL:-}" ]; then
        echo "   Volume:   hardware mixer (iPhone slider drives the DAC)"
    else
        echo "   Volume:   software"
    fi
    echo "   Services: shairport-sync, nqptp, avahi-daemon, watchdog (3 min)"
    echo "============================================================"
    echo
    echo " Pair with Apple Home (one-time):"
    echo "   1. Open Control Center on your iPhone, long-press the audio card."
    echo "   2. Tap the AirPlay icon, pick \"${DEVICE_NAME}\", play any audio."
    echo "   3. Open the Home app. A banner appears:"
    echo "        \"Add ${DEVICE_NAME} to Home?\"  — tap it."
    echo "   4. Assign the device to a room. Done."
    echo
    echo "   Fallback: Home -> + -> Add Accessory -> More options -> pick the Pi."
    echo
    echo " Once added, \"Hey Siri, play X in [room]\" works from any Apple device."
    echo
    echo " Useful commands:"
    echo "   sudo systemctl status shairport-sync nqptp"
    echo "   sudo journalctl -u shairport-sync -f"
    echo "   sudo journalctl -t airplay-watchdog --since today"
else
    echo "One or more services failed to start:" >&2
    echo "   nqptp:          ${NQPTP_OK}" >&2
    echo "   shairport-sync: ${SPS_OK}" >&2
    echo
    echo "Diagnose with:" >&2
    echo "   sudo systemctl status nqptp shairport-sync" >&2
    echo "   sudo journalctl -u shairport-sync -n 50 --no-pager" >&2
    echo "   Build log: ${BUILD_LOG}" >&2
    exit 1
fi
