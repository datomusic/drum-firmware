# Drumtool Test Commands

## Test Commands and Expected Results

**⚠️ WARNING:** Tests 3 and 4 include destructive commands (`format` and `reboot-bootloader`) that will affect the device. Always ask the user for permission before running these tests.

### 1. Help Output Test
```bash
node tools/drumtool/drumtool.js
```
**Expected:** Shows usage information and exits with code 1

### 2. Version Command Test
```bash
node tools/drumtool/drumtool.js version
```
**Expected:** 
- "Initializing MIDI connection..."
- "Opened MIDI ports: DRUM" 
- "Device firmware version: v<major>.<minor>.<patch>" matching the installed firmware
- Clean exit

### 3. Format Command Test
```bash
echo "y" | node tools/drumtool/drumtool.js format
```
**Expected:**
- "Initializing MIDI connection..."
- "Opened MIDI ports: DRUM"
- "⚠️  WARNING: This will erase ALL files on the device filesystem!"
- "Are you sure you want to format the filesystem? (y/N):"
- "Sending command to format filesystem..."
- "Successfully sent format command. The device will now re-initialize its filesystem."
- Clean exit

```bash
echo "n" | node tools/drumtool/drumtool.js format
```
**Expected:**
- "Initializing MIDI connection..."
- "Opened MIDI ports: DRUM"
- "⚠️  WARNING: This will erase ALL files on the device filesystem!"
- "Are you sure you want to format the filesystem? (y/N):"
- "Format cancelled."
- Clean exit

### 4. Reboot-Bootloader Command Test
```bash
echo "y" | node tools/drumtool/drumtool.js reboot-bootloader
```
**Expected:**
- "Initializing MIDI connection..."
- "Opened MIDI ports: DRUM"
- "⚠️  WARNING: This will reboot the device into bootloader mode!"
- "The device will disconnect and enter firmware update mode."
- "Are you sure you want to reboot to bootloader? (y/N):"
- "Sending command to reboot to bootloader..."
- "Reboot command sent. Device should now enter bootloader mode."
- Clean exit

**Verification:**
```bash
picotool info
```
**Expected:** Shows "Program Information" with device details (confirms bootloader mode)

**Return to Application Mode:**
```bash
picotool reboot -f
```
**Expected:** "The device was asked to reboot into application mode."

**Verify Application Mode:**
```bash
node tools/drumtool/drumtool.js version
```
**Expected:** Device accessible via MIDI again

```bash
echo "n" | node tools/drumtool/drumtool.js reboot-bootloader
```
**Expected:**
- "Initializing MIDI connection..."
- "Opened MIDI ports: DRUM"
- "⚠️  WARNING: This will reboot the device into bootloader mode!"
- "The device will disconnect and enter firmware update mode."
- "Are you sure you want to reboot to bootloader? (y/N):"
- "Reboot cancelled."
- Clean exit

### 5. Invalid Command Tests
```bash
node tools/drumtool/drumtool.js invalid
node tools/drumtool/drumtool.js xyz
```
**Expected:** "Error: Unknown command 'invalid'. Use 'send', 'receive', 'version', ..." followed by the other commands (fast exit, no MIDI init)

### 6. Send Command Validation Tests
```bash
# No arguments
node tools/drumtool/drumtool.js send
```
**Expected:** "Error: 'send' command requires at least one file argument." (fast exit)

```bash
# Mixed formats
node tools/drumtool/drumtool.js send kick.wav:0 snare.wav
```
**Expected:** "Error: Mixed formats not allowed. Use either 'filename:slot' for all files or just 'filename' for all files." (fast exit)

```bash
# Invalid slot number (too high)
node tools/drumtool/drumtool.js send test.wav:999
```
**Expected:** "Error: Invalid slot number '999'. Must be 0-127." (fast exit)

```bash
# Non-numeric slot
node tools/drumtool/drumtool.js send test.wav:abc
```
**Expected:** "Error: Invalid slot number 'abc'. Must be 0-127." (fast exit)

## Key Validation Points
- ✅ All argument validation happens **before** MIDI initialization
- ✅ Invalid commands/arguments exit immediately with helpful error messages
- ✅ Valid commands successfully initialize MIDI and communicate with device
- ✅ Version command returns actual firmware version from device
- ✅ Format command has confirmation prompt and successfully sends format command to device
- ✅ Reboot-bootloader command has confirmation prompt and successfully sends reboot command to device
- ✅ Both destructive commands can be cancelled with 'n' response
- ✅ Bootloader mode can be verified using `picotool info` (shows Program Information)
- ✅ Device can be returned to application mode using `picotool reboot -f`
- ✅ Application mode can be verified by successful MIDI communication