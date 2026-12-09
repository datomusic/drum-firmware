#!/bin/bash
#
# DRUM.command — hands-free DRUM factory flashing for the production bench
#
# Double-click on macOS, or use the Desktop launcher on the Linux bench (the
# production-setup repo's setup.sh / setup-linux.sh create those). Works on
# both; only the BOOTSEL volume detection differs per OS.
#
# Watches for an RP2350 in BOOTSEL mode and acts on its volume label:
#   RP2350    blank chip  → program the white-label OTP (drum/white-label.json,
#                           label becomes DRUMBOOT) and reboot it back into BOOTSEL
#   DRUMBOOT  white-labelled → flash + verify the factory image, run it,
#             then check the factory samples once the firmware has booted
#   running   already-flashed DRUM (USB "Dato DRUM") → verify its firmware
#             and factory samples; on mismatch, ask whether to reflash
#
# The production test page can also ask for a reflash: its Reflash button
# reboots the DRUM into BOOTSEL, so it shows up as DRUMBOOT and is flashed
# like a new board, also while this script is asking whether to reflash.
#
# So a blank board goes RP2350 → DRUMBOOT → running firmware without any
# key presses. After each step the script waits for the volume to disappear
# before looking again, so a board is never handled twice (and a failed
# board is not retried until it is unplugged and plugged in again).
#
# Requires picotool and uv on PATH (and on Linux, udev rules granting USB
# access).

# Firmware: the factory image is a GitHub release asset, not tracked in git.
# The bench setup script (setup.sh / setup-linux.sh in the production-setup
# repo) downloads the latest release into releases/ and writes
# releases/latest.env with DRUM_FIRMWARE_VERSION and DRUM_FIRMWARE.
FIRMWARE_ENV="releases/latest.env"

# Any failure before the loop starts must hold the window open, otherwise
# a double-click just flashes a Terminal window and closes it.
die() {
    echo "Error: $1" >&2
    shift
    for line in "$@"; do echo "$line" >&2; done
    echo ""
    read -s -n 1 -p "Press any key to close this window."
    echo ""
    exit 1
}

# This script lives in the repo it needs (tools/), so locate the repo root
# from its own path rather than a hardcoded checkout location.
cd "$(dirname "${BASH_SOURCE[0]}")/.." || die "Could not enter $(dirname "${BASH_SOURCE[0]}")/.."

command -v picotool >/dev/null || die "picotool is not installed or not on PATH."
command -v uv >/dev/null || die "uv is not installed or not on PATH." \
    "It runs tools/check_factory_samples.py."

[ -f "$FIRMWARE_ENV" ] || die "$FIRMWARE_ENV not found in $(pwd)." \
    "Run the bench setup script to download the latest release."
. "$FIRMWARE_ENV"
FIRMWARE="releases/$DRUM_FIRMWARE"
[ -f "$FIRMWARE" ] || die "Firmware $FIRMWARE not found in $(pwd)." \
    "Re-run the bench setup script to download the latest release."

# BOOTSEL volume detection. macOS mounts the volume by label under /Volumes;
# INFO_UF2.TXT is served by the bootrom, so checking for it rules out a stale
# empty mount-point directory. On Linux udev symlinks the block device by FAT
# label as soon as the board enumerates, whether or not the desktop mounts it.
case "$(uname -s)" in
    Darwin)
        BLANK_VOLUME="/Volumes/RP2350"
        LABELLED_VOLUME="/Volumes/DRUMBOOT"
        volume_present() { [ -f "$1/INFO_UF2.TXT" ]; }
        drum_running() {
            ioreg -p IOUSB -l -w0 | grep -q '"USB Product Name" = "Dato DRUM"'
        }
        ;;
    Linux)
        BLANK_VOLUME="/dev/disk/by-label/RP2350"
        LABELLED_VOLUME="/dev/disk/by-label/DRUMBOOT"
        volume_present() { [ -e "$1" ]; }
        drum_running() { grep -qsx "Dato DRUM" /sys/bus/usb/devices/*/product; }
        [ -f /etc/udev/rules.d/70-dato-bench.rules ] || \
            echo "Warning: bench udev rules not found — picotool may get 'access denied'. Run setup-linux.sh."
        ;;
    *)
        die "Unsupported OS: $(uname -s)"
        ;;
esac

# Quit (Q or Ctrl-C). On macOS close the Terminal window like the other
# bench scripts; on Linux the launcher's terminal closes on exit by itself.
finish() {
    echo ""
    command -v osascript >/dev/null && osascript -e 'tell application "Terminal" to close first window' &
    exit 0
}
trap finish INT

# Wait ~1 s. Also lets the operator quit with Q.
pause() {
    local key=""
    if [ -t 0 ]; then
        read -s -n 1 -t 1 key
        if [[ $key == "q" || $key == "Q" ]]; then
            finish
        fi
    else
        sleep 1
    fi
}

# wait_for_removal <path> — block until the BOOTSEL volume is gone
wait_for_removal() {
    while volume_present "$1"; do
        pause
    done
}

# The factory image covers the partition table, both firmware slots and the
# littlefs data partition (0x10202000+). The firmware writes the data
# partition at runtime (saved sequencer state), so a used board never matches
# there; compare only the partition table and firmware slots.
VERIFY_RANGE="0x10000000 0x10202000"

# The data partition itself (4096K, see drum/partition_table.json) is checked
# by file instead: the factory samples must be there, whatever else the
# firmware has written. The firmware reformats a data partition it cannot
# mount on boot, which leaves a DRUM without samples whose firmware still
# verifies; so check after the firmware has booted, not just after flashing.
# Every sample is read back and compared: the littlefs metadata alone can list
# all samples while the data behind them is gone. Reading the whole partition
# takes about 9 s.
DATA_RANGE="0x10202000 0x10602000"

# check_samples — read the data partition of the running DRUM and check its
# factory samples. picotool -f reboots the DRUM into BOOTSEL for the read and
# back into the firmware afterwards.
check_samples() {
    local dir status
    dir="$(mktemp -d)" || return 1
    if picotool save -r $DATA_RANGE "$dir/data.bin" -f >/dev/null; then
        uv run --quiet tools/check_factory_samples.py "$dir/data.bin" 2>&1 | sed 's/^/    /'
        status=${PIPESTATUS[0]}
    else
        echo "    Could not read the data partition."
        status=1
    fi
    rm -rf "$dir"
    [ $status -eq 0 ]
}

# wait_for_boot — wait up to 15 s for the flashed firmware to enumerate, then
# give it time to mount (or reformat) the data partition: USB comes up first.
wait_for_boot() {
    local tries=0
    until drum_running; do
        tries=$((tries + 1))
        [ $tries -ge 15 ] && return 1
        pause
    done
    sleep 2
}

# flash_running <verb> — reflash a running DRUM and check it again
flash_running() {
    if picotool load -f --ignore-partitions -x -v "$FIRMWARE" && wait_for_boot && check_samples; then
        FLASHED=$((FLASHED + 1))
        echo "    $1 and verified. Boards done this session: $FLASHED"
        sound_ok
    else
        sound_failed
        echo "    !! $1 FAILED — set this board aside."
    fi
}

# wait_for_unplug — block until no running DRUM has been seen for 3 s. The
# debounce bridges the reboots picotool -f causes, and the gap between a
# flashed board leaving BOOTSEL and enumerating as a running DRUM.
wait_for_unplug() {
    local absent=0
    while [ $absent -lt 3 ]; do
        if drum_running; then absent=0; else absent=$((absent + 1)); fi
        pause
    done
}

# ask_reflash — single-key prompt whether to reflash, default No. Returns 0
# for yes, 1 for no, 2 when the DRUM showed up as DRUMBOOT meanwhile: the
# test page's Reflash button rebooted it into BOOTSEL, and the main loop
# flashes it from there.
ask_reflash() {
    local key=""
    echo -n "    Reflash with $DRUM_FIRMWARE_VERSION? [y/N, or Reflash on the test page] "
    # Without a terminal there is no one to answer (and read would return
    # at once instead of waiting); macOS's bash 3.2 cannot tell a timeout
    # from end of input by read's status.
    if [ ! -t 0 ]; then
        echo ""
        return 1
    fi
    while true; do
        if read -s -n 1 -t 1 key; then
            echo "$key"
            [[ $key == "y" || $key == "Y" ]]
            return
        fi
        if volume_present "$LABELLED_VOLUME"; then
            echo ""
            echo "    Reflash requested from the test page."
            return 2
        fi
    done
}

# Audible feedback from the factory kit samples, so the operator can work by
# ear. Falls back to terminal bells (1 = OK, 2 = reflash?, 3 = failed) when
# no audio player is available.
SOUNDS="samples/factory_kit"
if command -v afplay >/dev/null; then
    PLAYER="afplay"
elif command -v paplay >/dev/null; then
    PLAYER="paplay"
elif command -v aplay >/dev/null; then
    PLAYER="aplay -q"
else
    PLAYER=""
fi

# play_sound <sample> <fallback bell count> — plays in the background
play_sound() {
    if [ -n "$PLAYER" ] && [ -f "$SOUNDS/$1" ]; then
        $PLAYER "$SOUNDS/$1" >/dev/null 2>&1 &
    else
        (for _ in $(seq "$2"); do printf '\a'; sleep 0.4; done) &
    fi
}
sound_ok()      { play_sound 51_var_pow.wav 1; }
sound_reflash() { play_sound 50_var_sepp.wav 2; }
sound_failed()  { play_sound 41_snare_straw.wav 3; }

# Main Loop
clear
echo "Drum Factory Flashing Tool ($DRUM_FIRMWARE_VERSION)"
echo "Plug in boards in BOOTSEL mode. Press Q to quit."

FLASHED=0
while true; do
    if volume_present "$BLANK_VOLUME"; then
        echo ""
        echo "==> Blank RP2350 detected — programming white-label"
        sleep 1    # let enumeration settle before picotool claims the device
        if ./drum/build.sh --white-label && picotool reboot -f -u; then
            echo "    White-label done, rebooting into BOOTSEL as DRUMBOOT…"
        else
            sound_failed
            echo "    !! White-label FAILED — unplug the board and try again."
        fi
        wait_for_removal "$BLANK_VOLUME"

    elif volume_present "$LABELLED_VOLUME"; then
        echo ""
        echo "==> DRUMBOOT detected — flashing factory image"
        sleep 1
        if picotool load -f --ignore-partitions -x -v "$FIRMWARE"; then
            wait_for_removal "$LABELLED_VOLUME"
            echo "    Flashed. Checking factory samples after boot…"
            if ! wait_for_boot; then
                sound_failed
                echo "    !! The DRUM did not start after flashing — set this board aside."
            elif check_samples; then
                FLASHED=$((FLASHED + 1))
                echo "    Flashed and verified. Boards done this session: $FLASHED"
                sound_ok
            else
                sound_reflash
                echo "    !! Factory samples are missing after boot."
                ask_reflash
                case $? in
                    0) flash_running "Reflashed" ;;
                    2) continue ;;
                    *) echo "    Left as is." ;;
                esac
            fi
        else
            sound_failed
            echo "    !! Flash FAILED — unplug the board and try again."
            wait_for_removal "$LABELLED_VOLUME"
        fi
        wait_for_unplug
        echo "    Waiting for next board…"

    elif drum_running; then
        echo ""
        echo "==> Flashed DRUM detected — verifying firmware and samples against $DRUM_FIRMWARE_VERSION"
        sleep 1
        if ! picotool verify -f -r $VERIFY_RANGE "$FIRMWARE"; then
            echo "    !! Firmware does NOT match the factory image."
            MISMATCH=1
        elif ! wait_for_boot || ! check_samples; then
            echo "    !! Factory samples are missing or wrong."
            MISMATCH=1
        else
            MISMATCH=0
        fi
        if [ $MISMATCH -eq 0 ]; then
            echo "    Firmware and factory samples match the factory image."
            sound_ok
        else
            sound_reflash
            ask_reflash
            case $? in
                0) flash_running "Reflashed" ;;
                2) continue ;;
                *) echo "    Left as is." ;;
            esac
        fi
        echo "    Unplug the board to continue."
        wait_for_unplug
        echo "    Waiting for next board…"

    else
        pause
    fi
done
