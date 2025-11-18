# 🎮 Arcade Joystick Bind Check

Fix random controller reordering on arcade setups by enforcing a specific USB device sequence.

## Introduction

Do your arcade sticks swap Player 1 and Player 2 randomly after a reboot? This is a common issue on Linux-based arcade cabinets (like Batocera, Retropie, or custom setups) where identical USB encoders are used. Since they share the same Product/Vendor ID, the system often initializes them in an unpredictable order.

Arcade Joystick Bind Check solves this issue by identifying controllers via their physical USB path and forcing them to initialize in a specific, deterministic order.

## How it works

Unlike high-level configuration tools that simply remap inputs in the emulator frontend, this utility operates at the kernel/driver level.

It manages the assignment of _/dev/input/event*_ nodes for USB input devices. By programmatically unbinding and re-binding the USB drivers in a configured sequence, this script ensures that your controllers always appear to the OS (and subsequently to emulators) in the exact order you physically plugged them in.

## Disclaimer & Compatibility

Tested Environment: This script has been personally tested and is currently running on Batocera V41.

Experimental Method: The technique used (software bind/unbind of USB ports) is powerful but depends heavily on the specific Linux kernel and USB controller hardware. While it works flawlessly on the test machine, it might cause issues or not work as expected on different hardware configurations.

Feedback Welcome: Use at your own risk. Feedback from users on different systems/versions is highly appreciated to improve compatibility.

## History & Relationship with arcade-js-setconfig.sh

This project is an evolution of my previous script: [eric-void/arcade-js-setconfig.](https://github.com/eric-void/arcade-js-setconfig)

**Old script (arcade-js-setconfig.sh):**
Worked by rewriting the EmulationStation configuration file at boot based on USB paths.

Pros: Safer (doesn't touch kernel drivers).

Cons: Only affects EmulationStation. Some standalone emulators (which look directly at /dev/input/js* or event*) might still see the "wrong" physical order even if ES is correct.

**This script (arcade-js-bindcheck.sh):**
Fixes the root cause by reordering the actual device nodes in the OS.

Pros: Universal fix (ES, RetroArch, and standalone emulators all see the correct order).

Recommendation: You can use this script as your primary solution. The old arcade-js-setconfig can still be used as a fallback or in addition to this one if you need to enforce specific ES button mappings alongside physical ordering.

## Usage

### Prerequisites

Root privileges: The script performs driver operations and requires root access.

On Batocera: You are root by default in SSH.

On Ubuntu/Debian/Retropie: You may need to switch to root (sudo -i) or run commands with sudo.

bash, grep, readlink must be available (standard on most distros).

### Installation

Download arcade-js-bindcheck.sh.

Make it executable:
```
chmod +x arcade-js-bindcheck.sh
```
(Optional) Create the settings file (see below).

### Commands

_Note: These commands assume you are running as root._

1. List current devices and their paths:
   This command will output the full sysfs paths of your devices, for example:
_pci-0000:00:14.0-usb-0:6.1.2:1.0-event-joystick_

   To get the ID, simply extract the unique part representing the port (e.g., _6.1.2_).
   
   **Tip**: You don't need the full path. Just use a substring (like _6.1.2_ or _1-2.3_) that is unique to that controller (ensure no other controller path contains the same string).
```
./arcade-js-bindcheck.sh -list
```

2. Check if order is correct:
Checks if the devices listed are currently assigned to event* nodes in the specified order.
```
./arcade-js-bindcheck.sh -check 6.1.4 6.1.2
```

3. Run (Reorder):
Checks the order; if incorrect, it unbinds the devices and re-binds them in the sequence provided.
```
./arcade-js-bindcheck.sh -run 6.1.4 6.1.2
```

### Automatic Mode (Configuration File) ###

Instead of passing arguments every time, you can create a file named arcade-js-bindcheck.settings in the same directory as the script.

Example arcade-js-bindcheck.settings:
```
# Default list of IDs (Player 1, Player 2, etc.)
DEFAULT_ID_LIST="6.1.4 6.1.2"

# Optional: Override max wait time (seconds)
# MAX_WAIT=10
```

If this file exists and is configured, you can simply run:
```
./arcade-js-bindcheck.sh -run
```

## Installation on batocera

Copy the script on a /userdata/ path (for my scripts i use "_/userdata/bin_") and "_chmod +x_" it to set executable flag.

Edit _arcade-js-bindcheck.settings_ to set PHYS addresses of your devices (see above).

To run the script at boot, put it in your _/boot/postshare.sh_ file on "start" section.
For example, if you don't have a previous postshare.sh, you can simply put this:

```
#!/bin/bash
if [ "$1" == "start" ] then /userdata/bin/arcade-js-setconfig.sh save; fi
```

(Remember, to edit /boot partition you should remount it in read-write mode, with this command: _mount -o remount,rw /boot_)
