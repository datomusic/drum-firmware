# Musin Project

Musin is a collection of C++ libraries and drivers for building embedded musical instruments and audio applications. It currently targets the Raspberry Pi RP2350, as used in the Dato DRUM. It integrates parts of the Pico SDK, external libraries like ETL (Embedded Template Library), and custom drivers and components.

## Project Goals

*   Provide reusable components for common hardware (audio codecs, LEDs, buttons, analog inputs).
*   Offer building blocks for audio processing (mixing, effects, sample playback).
*   Simplify integration with standard protocols like USB MIDI.
*   Enable rapid prototyping and development of firmware for custom musical hardware.

## Structure and Build System (CMake)

Musin is a set of modular CMake libraries, so an application links only the components it needs. The targets are defined by macros in `musin/musin.cmake`; there is no `musin/CMakeLists.txt` to add as a subdirectory.

### Components (CMake Targets)

Each target is an `INTERFACE` library that links a private `STATIC` library with the sources.

| Target | Macro | Contents |
| :- | :- | :- |
| `musin::hal` | `musin_setup_hal_target()` | GPIO, ADC, analog multiplexer scanning, loggers |
| `musin::drivers` | `musin_setup_drivers_target()` | WS2812 LED driver (PIO) |
| `musin::ui` | `musin_setup_ui_target()` | Drumpads, buttons, analog controls, keypad |
| `musin::usb_midi` | `musin_setup_usb_midi_target()` | USB and DIN MIDI, message queues, MIDI clock input |
| `musin::audio` | `musin_setup_audio_target()` | Audio output, AIC3204 codec, mixer, filter, crusher, pitch shifter |
| `musin::filesystem` | `musin_setup_filesystem_target()` | littlefs through pico-vfs, flash access that keeps audio running |
| `musin::core` | `musin_setup_core_target()` | Clocks, tempo handling and sync |

### Using Musin Components in an Application

`drum/CMakeLists.txt` is the reference. In short:

1.  **Include Musin before `project()`.** This also initializes the Pico SDK.
    ```cmake
    set(PICO_BOARD dato_submarine)
    include(${CMAKE_CURRENT_LIST_DIR}/../musin/musin.cmake)
    project(my_application)
    ```

2.  **Create the targets you need and link them.** Call `musin_setup_core_target()` last, because core depends on hal and usb_midi.
    ```cmake
    musin_setup_hal_target()
    musin_setup_usb_midi_target()
    musin_setup_core_target()

    target_link_libraries(my_application PRIVATE
        musin::hal
        musin::usb_midi
        musin::core
    )
    ```

CMake links the dependencies of each component automatically.

### Benefits

*   **Modularity:** Clear separation of concerns.
*   **Maintainability:** Easier to manage dependencies within Musin and for applications.
*   **Reduced Coupling:** Applications only depend on the parts of Musin they actually use.
*   **Improved Build Times:** Only necessary components are compiled and linked.
