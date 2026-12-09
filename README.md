# Meadowport

A portrait airport turnaround game for Android and iOS. The offline campaign visits ten airports, from Meadowport to Atlas Exchange, with regional scenery and different traffic demands.

## Run an airport

- Tap **Start airport**. Flights automatically take the next available gate. Landing and unloading are followed by boarding; aircraft wait until the last passenger has reached the plane.
- Cars, buses, and later an airport express bring passengers. They follow marked terminal routes to the counters, scanner, lounge, and jet bridges. Flight colors and symbols match each plane.
- Check-in for travelers with checked bags and security for everyone take time. Assign the floating crew where you need them, or spend credits on permanent speed upgrades at either station.
- There's no countdown. Every departure earns credits and counts toward unlocking the next airport. Keep running the same airport, expand from the first level, or switch to any unlocked airport via Routes.
- Credits, airport progress, and upgrades save locally. Live aircraft and queues restart the next time you open an airport. The game does not earn credits while closed.

## Development

Open `project.godot` with **Godot 4.7.2**, then run the main scene. Desktop preview is for development, not a release target.

```sh
godot --headless --editor --path . --import
godot --headless --path . --script res://tests/smoke.gd
godot --headless --path . --script res://tests/motion_contract.gd
```

[Android export](https://docs.godotengine.org/en/stable/tutorials/export/exporting_for_android.html): install matching export templates, Android SDK and JDK, then use the Android preset. [iOS export](https://docs.godotengine.org/en/stable/tutorials/export/exporting_for_ios.html): open the project on macOS with Xcode, install matching templates, and set your team and signing options in the iOS preset before device testing. Treat the bundle identifier as provisional until final store registration.

## Mobile test and release checklist

1. Verify portrait layout and safe areas, touch targets, sound and reduced motion on a physical Android phone and iPhone. The Android debug APK can be built with matching Godot export templates and an Android SDK; the app requires Android 7.0+ on arm64.
2. Confirm campaign saves survive quitting and restarting on each device. Verify the first gate unlock and all three rail hubs, then reach the Atlas Exchange goal on device.
3. The current full offline campaign contains no ads or paid purchases. Before adding monetization, test one optional post-departure reward and one permanent expansion with platform test transactions. Validate privacy consent, reward-once delivery and entitlement restoration before production.

Meadowport uses original procedural drawings, fictional flight identities and no third-party game assets.
