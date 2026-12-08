# Meadowport

A portrait airport turnaround game for Android and iOS. The offline campaign visits ten airports, from Meadowport to Atlas Exchange, with regional scenery and different traffic demands.

## Play a shift

- Tap **Start shift**. Two gates are already receiving flights. Arriving passengers unload before the next group can board. Each flight has a number and a shape as well as a colour.
- Cars, buses, and later an airport express bring real passenger waves. Watch people cross the terminal, take a seat, then walk to their flight.
- Move your floating employee to **Bag drop** or **Security** when a line fills up. Travellers with no bags skip the bag counter.
- When a gate opens, tap it to dock the next inbound flight. Gate A unloads faster; Gate B boards faster. Meet each airport’s departure target to unlock the next route. Open more gates with credits, starting at Meadowport.
- Collect credits on departure and spend them on extra gates or permanent equipment between shifts. The Routes board lets you replay unlocked airports. Progress, upgrades and best score save locally. An unfinished shift is not resumed after closing the app.

## Development

Open `project.godot` with **Godot 4.7.2**, then run the main scene. Desktop preview is for development, not a release target.

```sh
godot --headless --editor --path . --import
godot --headless --path . --script res://tests/smoke.gd
```

[Android export](https://docs.godotengine.org/en/stable/tutorials/export/exporting_for_android.html): install matching export templates, Android SDK and JDK, then use the Android preset. [iOS export](https://docs.godotengine.org/en/stable/tutorials/export/exporting_for_ios.html): open the project on macOS with Xcode, install matching templates, and set your team and signing options in the iOS preset before device testing. Treat the bundle identifier as provisional until final store registration.

## Mobile test and release checklist

1. Verify portrait layout and safe areas, touch targets, sound and reduced motion on a physical Android phone and iPhone. The Android debug APK can be built with matching Godot export templates and an Android SDK; the app requires Android 7.0+ on arm64.
2. Confirm campaign saves survive quitting and restarting on each device. Verify the first gate unlock and all three rail hubs, then play through the Atlas Exchange finale on device.
3. The current full offline campaign contains no ads or paid purchases. Before adding monetization, test one optional post-departure reward and one permanent expansion with platform test transactions. Validate privacy consent, reward-once delivery and entitlement restoration before production.

The prototype uses original procedural drawings, fictional flight identities and no third-party game assets.
