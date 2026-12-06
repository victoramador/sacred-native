# SacredBild controller support for Windows

The patch applies to SacredBild revision `a9111637b276865d91be3a6d00d7ff9ab995444b`. SacredBild and this patch are distributed under GPL v3. The build produces the Windows x86 `ddraw.dll` add-on. [Upstream source](https://github.com/kirides/sacred-bild/tree/a9111637b276865d91be3a6d00d7ff9ab995444b)

Run `build-controller.ps1` with Git, CMake 4.2 or later, and Visual Studio 2026 with the Windows x86 C++ tools. The script puts the binary, patch, and license in `build/sacred-bild-controller`. The first build downloads vcpkg and the SacredBild dependencies. The build leaves your game installation untouched.

To try the patch in a copy of the game, back up its existing `ddraw.dll` and replace it with the DLL produced by the script. Enable these settings in that copy's `SacredBild.ini`.

```ini
[Controller]
Enabled=1
DualStick=1
```

The left stick moves the hero and the right stick moves the cursor. A or R3 is left-click, and X is right-click. B or Start opens or closes the menu. Y opens the inventory during play. The directional pad navigates menus, and LB or RB changes inventory tabs. In this mode, those actions take priority over the classic bindings.

`SacredBild.log` shows `SacredBild_DualStick_V1: active` when the engine recognises the two movement readers it needs. Disabling the controller or setting `DualStick=0` uses the SacredBild controls for that configuration.

On the English GOG edition of Sacred Gold 2.28, the add-on removes two indefinite waits when the game tries to obtain window focus. Windows handles activation. The log shows `Startup focus: Windows manages activation without a synchronous wait` when the change applies.

With Direct3D 9, `[Display] ShowFps=1` displays the frame rate in a corner of the game. The counter leaves focus and controller input with the game.

## Remap buttons

In `DualStick` mode, assign an action to each button in the `Controller.Remap` section of `SacredBild.ini`. Missing entries, unrecognised values, and `default` keep the usual action. Use `none` to disable a button. The game reads the bindings at startup. Both sticks keep their original functions.

```ini
[Controller.Remap]
R3=left-click
RB=right-click
X=heal
UP=default
L3=none
```

The button names are `A B X Y LB RB LT RT BACK START L3 R3 UP DOWN LEFT RIGHT`. Names and values are case-insensitive.

- `left-click`, `right-click`, `back`, `pause`, `inventory`, `overview` (Tab), and `world-map` (M).
- `heal`, `concentration`, `antidote`, `heal-hirelings`, `collect`, `stand-still`, and `show-items`.
- `weapon-1` through `weapon-5` and `art-1` through `art-5` select a slot. Use `right-click` to activate the selected combat art.
- `nav-up`, `nav-down`, `nav-left`, `nav-right`, `previous-tab`, `next-tab`, `left-window`, and `right-window` navigate the current interface.

`SacredBild.log` reports how many explicit bindings it loaded under `SacredBild_ButtonRemap_V1`. The SacredBild settings screen retains its own controls.
