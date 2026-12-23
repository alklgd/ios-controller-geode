# iOS Controller Support (Geode mod)

Adds Bluetooth / MFi / Xbox / PlayStation / Backbone controller support to Geometry Dash on **iOS** using Apple's `GameController.framework` (`GCController`).

- Target: Geode **6.1.0**, GD iOS **2.2091** (same as [Draw-divide-iOS](https://github.com/alklgd/Draw-divide-iOS))
- Mod ID: `alklgd.ios-controller`
- Supports `extendedGamepad` controllers (Xbox, DualShock/DualSense, Backbone, MFi) and falls back to `microGamepad`.

## Default button layout

| Action | Default bind |
| --- | --- |
| P1 Jump (Primary) | A / Cross |
| P1 Jump (Secondary) | R2 / RT |
| P2 Jump (Primary, 2-player only) | B / Circle |
| P2 Jump (Secondary, 2-player only) | L2 / LT |
| P1 Move Left (Platformer) | D-Pad Left (+ left stick) |
| P1 Move Right (Platformer) | D-Pad Right (+ left stick) |
| P2 Move Left (Platformer, 2-player) | None (+ right stick) |
| P2 Move Right (Platformer, 2-player) | None (+ right stick) |
| Place Checkpoint (Practice) | L1 / LB |
| Remove Checkpoint (Practice) | R1 / RB |
| Pause / Resume | Menu / Start |
| Quick Restart | Options / Select |

## Customizable binds

Every action above is a dropdown in the mod settings (Geode string setting with `one-of`). Options:

None, A / Cross, B / Circle, X / Square, Y / Triangle, L1 / LB, R1 / RB, L2 / LT, R2 / RT, D-Pad Up, D-Pad Down, D-Pad Left, D-Pad Right, L3 (Left Stick Click), R3 (Right Stick Click), Menu / Start, Options / Select.

- Bind changes apply immediately. Anything held under the old bind is released first.
- Primary and secondary binds for the same action are combined with OR, so releasing one while the other is still held keeps the action active.

## Other settings

- **Enable Controller**: master switch.
- **Override Geode's Built-in Controller Input** (default on): Geode 6 on iOS already forwards controller buttons as controller key codes. While enabled, this mod's binds are used and Geometry Dash ignores controller keys during levels (gameplay, pause menu, end screens) so presses aren't doubled. Geode's forwarding is left intact, so other mods such as Eclipse Mod Menu still receive every controller press, both when recording a keybind and when triggering one. Turn off to use Geode's built-in handling instead; the mod then does nothing.
- **Left Stick Moves P1 (Platformer)**, **Right Stick Moves P2 (Platformer)**, **Stick Deadzone** (default 0.35).
- **Swap P1 / P2**: in 2-player mode, swaps which player the P1/P2 binds and sticks control.
- **Practice Checkpoint Buttons**, **Pause / Restart Buttons**.
- **Connection Notifications**: toast when a controller connects/disconnects.

## How it works

- Controller state is polled once per frame on the main thread (cocos scheduler), so all game calls run on the main thread. Connect/disconnect notifications are delivered on the main queue.
- Jumps and movement are sent with `GJBaseGameLayer::handleButton(down, button, isPlayer1)`, only on press/release transitions.
- Held inputs are released when the game pauses, the player dies, the level ends, the level is exited, a controller disconnects, or binds change.
- Pause/Resume uses `PlayLayer::pauseGame(false)` / `PauseLayer::onResume`; Quick Restart uses `PlayLayer::resetLevel()` / `PauseLayer::onRestart`; checkpoints use `PlayLayer::markCheckpoint()` / `PlayLayer::removeCheckpoint(false)`.

## Build (GitHub Actions, no Mac needed)

1. Create a GitHub repository and push this folder's contents (repo root must contain `mod.json`, `CMakeLists.txt`, `src/`, `.github/`).
2. The **Build iOS Geode Mod** workflow runs on push (or via **Run workflow**). It uses a macOS runner and `geode-sdk/build-geode-mod` with `target: iOS`.
3. Download the **ios-controller** artifact, unzip it to get `alklgd.ios-controller.geode`.
4. Transfer it to your iPhone and install it into Geode on iOS (see https://github.com/geode-sdk/ios-launcher).

## Changelog

- **v1.0.1**: Fixed controller presses not reaching Eclipse Mod Menu and other mods. v1.0.0 replaced the controller's input handler, which stopped Geode from emitting controller key events. Double inputs are now prevented by GD's in-level key handlers ignoring controller keys instead.
- **v1.0.2**: Fixed a crash on the level-complete screen on iOS (JIT-Less). v1.0.1 hooked `EndLevelLayer::keyUp`, `PauseLayer::keyUp`, `RetryLevelLayer::keyUp` and `UILayer::keyUp`, which are tiny 8-12 byte stubs on iOS; the hook overwrote the next function in memory (`EndLevelLayer::EndLevelLayer()` in the crashing case). All `keyUp` hooks are removed (those stubs ignore controller keys anyway). The remaining hooks are `UILayer::keyDown`, `PauseLayer::keyDown`, `EndLevelLayer::keyDown`, `RetryLevelLayer::keyDown` and `PlayLayer::onExit`, each at least 68 bytes before the next function.
