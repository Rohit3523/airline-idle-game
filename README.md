# Meadowport

A portrait airport turnaround game for Android and iOS. The offline campaign visits ten airports, from Meadowport to Atlas Exchange.

## Play a shift

- Tap **Start shift**. Two gates are already receiving flights. Arriving passengers unload before the next group can board. Each flight has a number and a shape as well as a colour.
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

## Next milestones

1. Playtest mixed queues, the two gate choices, safe areas and readability on real Android and iOS devices.
2. Expand shift goals and tune the local economy only once players voluntarily start another shift.
3. Test one optional post-departure reward and one permanent terminal expansion. No ad SDK, purchase SDK, backend, or analytics is shipped here. Use platform test purchases and test ads first; validate consent, reward-once delivery and entitlement restoration before production.

The prototype uses original procedural drawings, fictional flight identities and no third-party game assets.
