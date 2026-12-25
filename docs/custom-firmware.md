# Make your own DRUM firmware

This guide takes you from a clean computer to your own firmware on a Dato DRUM,
and back again. You can do it by hand or let an AI coding agent do the work; the
agent reads `AGENTS.md` for the rules of this codebase.

Custom firmware is at your own risk. Read [Going back](#going-back) before you
flash anything.

## 1. Install the tools

- Git, CMake, Python 3, and Ninja or Make
- [Node.js](https://nodejs.org) 18 or newer
- [Arm GNU Toolchain](https://developer.arm.com/downloads/-/arm-gnu-toolchain-downloads)
  **14.2.Rel1 or newer**, the `arm-none-eabi` variant, with its `bin` directory
  on your `PATH`

Check the compiler version. The one from your package manager is often too old:

```bash
arm-none-eabi-gcc --version
```

The build scripts are written for macOS and Linux. On Windows, use WSL to build.

## 2. Get the code

```bash
git clone https://github.com/datomusic/drum-firmware.git
cd drum-firmware
git submodule update --init --depth 1 lib/etl lib/test/Catch2 \
  musin/ports/pico/libraries/arduino_midi_library \
  musin/ports/pico/libraries/Arduino-USBMIDI
git submodule update --init --recursive --depth 1 \
  musin/ports/pico/pico-sdk musin/ports/pico/pico-extras \
  musin/ports/pico/libraries/pico-vfs
npm install
```

On Linux, `npm install` also needs the ALSA headers (`libasound2-dev` on Debian
and Ubuntu).

## 3. Build it unchanged first

```bash
drum/build.sh --no-upload
```

The firmware ends up in `drum/build/` as `drum-<version>.uf2`.

## 4. Change something small

Good first changes, all in `drum/config.h`:

- `global_note_definitions`: the color of each sample, as `0xRRGGBB`
- `MIN_BPM_ADJUST` and `MAX_BPM_ADJUST`: the range of the tempo knob
- `STEP_VELOCITY_ON_HOLD`: how soft a step becomes when you hold it

For anything bigger, describe to your agent what the instrument should do, and
ask it to add a test.

## 5. Check it

```bash
(cd test && ./run_all_tests.sh)
drum/build.sh --clean --no-upload
python3 tools/check_isr_ram_residency.py drum/build/drum-*.elf
```

The last command must end with `OK`. If it reports `FAIL`, do not flash: the
audio code would be read from flash while the DRUM is saving, which makes it
reboot at random.

## 6. Flash it

Connect the DRUM over USB, close other programs that use MIDI, and run:

```bash
node tools/drumtool/drumtool.js version
node tools/drumtool/drumtool.js flash drum/build/drum-*.uf2
```

The DRUM keeps two firmware versions. This writes the one that is not running
and then tries it out. If the new firmware crashes or hangs in the first
seconds, the DRUM restarts with the old one. Your samples are stored separately
and are not overwritten.

## Going back

Download `drum-<version>.uf2` from the
[releases](https://github.com/datomusic/drum-firmware/releases) and flash it the
same way. Do not use the `drum-factory-image` file for this: it replaces
everything, including your samples.

This needs working USB MIDI. The DRUM accepts new firmware after about 5 seconds
of running without a crash, even if you broke MIDI in it. So be careful with
these parts:

- `musin/usb/`, `musin/midi/` and `drum/sysex/`
- `drum/firmware_update_buyer.cpp`, and the watchdog in `drum/main.cpp`

Never run `drum/build.sh --white-label`, `drum/build.sh --setup-partitions` or
`tools/provision` on a finished DRUM. They are for production, and the first
makes a permanent change to the chip.
