# Controllers and input

OpenReliant supports joysticks and gamepads:

- flight sticks
- sticks with a throttle
- HOTAS sets, with one USB cable or with the stick and the throttle on separate cables
- rudder pedals, together with a stick
- old gameport sticks on USB adapters
- gamepads, such as Xbox, PlayStation and Nintendo Switch controllers.

You can connect a controller before you start the game or while the game runs. The keyboard continues to work when a controller is connected.

## Which controller is used

OpenReliant flies with one controller: the stick or the gamepad. If more than one controller is connected, it uses a joystick before a gamepad. While a stick is connected, it never selects a standalone throttle as the stick. To select a controller yourself, see [Choosing a controller](#choosing-a-controller).

A stick can work together with a throttle and rudder pedals on their own cables:

- **A separate throttle** gives the throttle. A throttle that SDL knows as one, such as the Thrustmaster TWCS, is used without any setup. For other throttles, give part of the name in `Throttle`.
- **Rudder pedals** give the twist. Give part of their name in `Pedals`. SDL cannot tell pedals from other controllers, so OpenReliant never uses them without this setting.

The buttons of the throttle and the pedals cannot be bound yet: the game reads the buttons of the stick only. See [Using a separate throttle and pedals](#using-a-separate-throttle-and-pedals).

## Gamepad controls

| Control | Action |
|---|---|
| Left stick | Pitch and turn. Push forward to pitch the nose down |
| Right stick left and right | Roll |
| Right stick up and down | Increase and decrease speed |
| Right trigger | Fire lasers |
| Left trigger | Launch missile |
| A (bottom button) | Afterburner, while held |
| B (right button) | Match target speed |
| X (left button) | Countermeasures |
| Y (top button) | Target nearest enemy |
| Right bumper | Next enemy target |
| Left bumper | Previous enemy target |
| Left stick click | Toggle afterburner |
| Right stick click | Target what is under the reticle |
| Back, View or Share | Change radar range |
| D-pad | Look left, right or back while held; up looks forward |

The face buttons have names by their position, not by their label. For example, the bottom button is A on an Xbox controller, cross on a PlayStation controller and B on a Nintendo controller.



The left stick works like a flight stick: when you push it forward, the nose goes down. To invert this, set `JoystickInvert=0` (see [Settings](#settings)).

## Rumble

A controller with rumble motors, such as an Xbox, PlayStation or Nintendo Switch controller, plays the force-feedback effects of StarLancer as rumble. Each gun has its own effect. Missile launches, hits on your shields and hull, crashes, shockwaves and the afterburner also have effects. `ForceFeedback=0` turns rumble off (see [Settings](#settings)).

Rumble cannot push a stick as the force-feedback joysticks of the original did. Flight sticks without motors play no effects.

## Flight stick controls

| Control | Action |
|---|---|
| Stick left and right | Turn, banking into the turn |
| Stick forward and back | Pitch the nose down and up |
| Throttle | Speed: fully forward is full throttle |
| Twist | Nothing by default. To roll with the twist, set `TwistEnable=1` |
| Hat | Look left, right or back while held; forward looks forward |
| Button 0 (trigger) | Fire lasers |
| Button 1 | Launch missile |
| Button 2 | Afterburner, while held |
| Button 3 | Target nearest enemy |
| Button 4 | Strafe right |
| Button 5 | Next friendly target |
| Button 6 | Countermeasures |
| Button 7 | Strafe left |

These are the defaults of StarLancer, from `DEFAULT.TXT` in the game folder. Button numbers start at 0, as `openreliant joysticks` shows them. Thus, the button that your stick calls 1 is button 0 here. To roll with the stick instead of turning, hold the `/` key. If your stick has no throttle, use the throttle keys on the keyboard.

## Checking your controller

`openreliant joysticks` lists the connected controllers. It shows the controller that the game will use. For joysticks, it shows the function of each axis. Open a terminal in the folder where you extracted OpenReliant. Then run this command:

```bash
./openreliant joysticks StarLancer
```

On Windows, use `.\openreliant.exe` instead of `./openreliant`. `StarLancer` is the folder of the installed game. The tool reads your settings from there. If you do not give the folder, the tool finds the game as `openreliant` does ([Installation](installation.md#4-launch-the-game)). The first line of the output gives the `starlancer.ini` that the tool read. If the tool found no file, the first line says so, and the tool uses none of your settings. For a joystick, the output then looks like this:

```text
Settings from StarLancer/starlancer.ini.
1. Logitech Extreme 3D (used by the game)
   joystick, USB ID 046d:c215, 4 axes, 12 buttons, 1 hat
   X: axis 0, Y: axis 1, throttle: axis 3 (automatic), twist: axis 2 (automatic)
   To choose it: Joystick=Logitech Extreme 3D
```

The third line gives the function of each axis in the game. `(automatic)` shows a guess by OpenReliant from the number of axes. `(ThrottleAxis)` or `(TwistAxis)` shows a selection from your `starlancer.ini`. The last line is the setting that selects this controller when more than one controller is connected.

To see the live input as the game reads it, add `--watch`:

```bash
./openreliant joysticks StarLancer --watch
```

```text
X  1000  Y     0  throttle   500  twist  1000  hat   -
Buttons down: 0
Axis  0:  100% (X)
Axis  1:    0% (Y)
Axis  2:  100% (twist)
Axis  3:    0% (throttle)
```

The view updates when you move the controls. The first line shows the values as the game reads them. The second line shows the numbers of the buttons that you hold down. On a gamepad, it also shows the name of each button. For a joystick, each axis then has a line. The line gives its number, its position from -100% to 100% of its travel, and its function in the game.

Move a control or push a button, and look at the number that changes. Give this number to `ThrottleAxis`, `TwistAxis` or `JOY BUTTON`. Axis and button numbers start at 0. To stop, push Ctrl+C.

## The controls screen

CONTROL DEVICES opens the controls screen. You find CONTROL DEVICES in GAME OPTIONS, in the in-game options and in the pause menu. F1 in flight also opens the screen. On this screen, you can:

- Select how you steer: with the joystick or gamepad, the mouse or the keyboard.
- Turn force feedback, pitch inversion, the hat and the roll of the twist on and off.
- Bind the actions.

To bind an action, click its row. Then push a key, alone or with Shift or Ctrl, or push a button on your controller. When you are done, click in a different location. To keep the old binding, push Escape. If a different action has the key or button already, the screen asks you first if it can take it.

The keys show the names that your keyboard layout gives them. For example, on a French keyboard, the key that the US layout calls Q shows as A. To scroll the list, use the mouse wheel, or Up and Down. CANCEL CHANGES removes your changes since the screen opened. RESET DEFAULTS sets the defaults again. The screen saves your changes to `starlancer.ini` ([Settings](#settings)). It does not change the other lines of the file.

If you selected the joystick and no joystick is connected, the keyboard steers until a controller is connected. The joystick stays your selection. The right stick of a gamepad always rolls. Thus, its JOYSTICK ROLL box shows ticked and dimmed.

## Settings

StarLancer keeps its settings in `starlancer.ini` in the game folder. OpenReliant reads the same file. If the file does not exist, create it with a text editor:

```ini
[KeyConfig]
JoystickInvert=1
TwistEnable=1
HatEnable=1
Controller=0

[JoyConfig]
DeadZone=5
Joystick=Extreme 3D
ThrottleAxis=3
TwistAxis=2
ThrottleInvert=0
FIRE LASERS=JOY BUTTON 0
LAUNCH MISSILE=JOY BUTTON 1
```

If you do not give a setting, it keeps its default.

| Setting | Section | Default | Description |
|---|---|---|---|
| `JoystickInvert` | `KeyConfig` | 1 | 1: pull back to pitch up. 0: inverted |
| `TwistEnable` | `KeyConfig` | 0 | 1: the twist of the stick rolls the ship. The right stick of a gamepad always rolls the ship |
| `HatEnable` | `KeyConfig` | 1 | 1: the hat, or the D-pad of a gamepad, looks around |
| `Controller` | `KeyConfig` | 0 | 0: use the joystick or gamepad, and the keyboard while no controller is connected. 1: use the keyboard. 2: steer with the mouse |
| `ForceFeedback` | `KeyConfig` | 1 | 1: the controller rumbles, if it can. 0: it does not rumble |
| `DeadZone` | `JoyConfig` | 10 | The distance that an axis must move before the game uses it, in percent of its travel (0 to 100) |
| `Joystick` | `JoyConfig` | | Part of the name of the controller to use |
| `Throttle` | `JoyConfig` | automatic | Part of the name of a separate throttle |
| `Pedals` | `JoyConfig` | | Part of the name of rudder pedals |
| `ThrottleAxis` | `JoyConfig` | automatic | Number of the throttle axis, or -1 for none. With a separate throttle, the axis number on the throttle |
| `TwistAxis` | `JoyConfig` | automatic | Number of the twist axis, or -1 for none. With pedals, the axis number on the pedals |
| `ThrottleInvert` | `JoyConfig` | 0 | 1: reverse the throttle axis |

**Improvement:** `DeadZone`, `Joystick`, `Throttle`, `Pedals`, `ThrottleAxis`, `TwistAxis` and `ThrottleInvert` are OpenReliant settings. The original game ignores them. The axis numbers are the numbers that `openreliant joysticks` shows.

### Button bindings

The controls screen binds buttons ([The controls screen](#the-controls-screen)). You can also bind a button in the file:

- For a joystick, add `ACTION NAME=JOY BUTTON number` to the `JoyConfig` section. Use the button numbers that `openreliant joysticks --watch` shows.
- For a gamepad, add the same line to the `GamepadConfig` section. Gamepads have a section of their own because their button numbers are different.
- To unbind an action, write `ACTION NAME=` with nothing after it.

The numbers of a gamepad are always these:

| Number | Gamepad button | Number | Gamepad button |
|---|---|---|---|
| 0 | A / cross (bottom) | 16 | Right paddle 1 |
| 1 | B / circle (right) | 17 | Left paddle 1 |
| 2 | X / square (left) | 18 | Right paddle 2 |
| 3 | Y / triangle (top) | 19 | Left paddle 2 |
| 4 | Back, View or Share | 20 | Touchpad click |
| 5 | Guide (Xbox or PS button) | 21 to 25 | Other extra buttons |
| 6 | Start or Menu | 26 | Left trigger |
| 7 | Left stick click | 27 | Right trigger |
| 8 | Right stick click | 28 | Right stick up |
| 9 | Left bumper | 29 | Right stick down |
| 10 | Right bumper | 30 | Right stick left |
| 11 | D-pad up | 31 | Right stick right |
| 12 | D-pad down | | |
| 13 | D-pad left | | |
| 14 | D-pad right | | |
| 15 | Capture, mute or other extra button | | |

The action names are:

COCKPIT CAMERA, LEFT VIEW CAMERA, RIGHT VIEW CAMERA, REAR VIEW CAMERA, FLYBY CAMERA, TARGET CAMERA, EXTERNAL CAMERA, MISSILE CAMERA, NEXT ENEMY TARGET, PREVIOUS ENEMY TARGET, NEXT FRIENDLY TARGET, PREVIOUS FRIENDLY TARGET, NEXT SUBTARGET, PREVIOUS SUBTARGET, TARGET UNDER RETICULE, TARGET NEAREST ENEMY, TARGET NEAREST FRIENDLY, TARGET TORPEDO, SMART TARGET, PRIMARY TARGET, AFTERBURNERS, AFTERBURNER TOGGLE, REVERSE THRUST, JUMP DRIVE, MATCH SPEED, ACCELERATE, DECELERATE, ZERO THROTTLE, FULL THROTTLE, ROLL SHIP CLOCKWISE, ROLL SHIP ANTI-CLOCKWISE, NOSE UP, NOSE DOWN, ROTATE CLOCKWISE, ROTATE ANTI-CLOCKWISE, STRAFE LEFT, STRAFE RIGHT, JOYSTICK ROLL, FIRE LASERS, FULL GUNS, GUNNERY WINDOW, GUNNERY WINDOW LOCKED, SYNCHRONISE GUNS, TOGGLE BLINDFIRE, LAUNCH MISSILE, MISSILE WINDOW, ROTATE MISSILES CLOCKWISE, ROTATE MISSILES ANTICLOCKWISE, COMMS WINDOW, POWERBALL WINDOW, POWERBALL WINDOW LOCKED, FULL POWER TO GUNNERY, FULL POWER TO ENGINES, FULL POWER TO SHIELDS, EQUALIZE POWER, OBJECTIVES WINDOW, WING STATUS WINDOW, WING STATUS WINDOW LOCKED, DAMAGE WINDOW, DAMAGE WINDOW LOCKED, RADAR RANGES, SHIELD BALANCING, COUNTERMEASURES, EJECT, CLOAK SHIP, ECM, SPECTRAL SHIELDS, ATTACK MY TARGET, BACK OFF, HELP ME, PERMISSION TO LAND, DISPLAY KILLS, SEND COMMS MESSAGE, KEY CONFIG.

For example, `STRAFE LEFT=JOY BUTTON 13` and `STRAFE RIGHT=JOY BUTTON 14` strafe with the D-pad. If you do this, also set `HatEnable=0`. If you do not, the D-pad also looks around.

### Choosing a controller

If more than one controller is connected, `Joystick` selects the first controller whose name contains the given text. Letter case is not important. For example, `Joystick=xbox` uses an Xbox controller when a stick is also connected. If no connected controller has the text in its name, the game selects a controller as it does without the setting. The log of the game tells you this, and `openreliant joysticks` also tells you this.

### Using a separate throttle and pedals

With a separate throttle and pedals, the settings look like this:

```ini
[JoyConfig]
Joystick=T.16000M
Throttle=TWCS
Pedals=Rudder
TwistAxis=2

[KeyConfig]
TwistEnable=1
```

`Throttle` and `Pedals` select a controller by part of its name, as `Joystick` does. A separate throttle uses its first axis, and pedals use their third axis, which is the rudder on most pedals (the first two are the toe brakes). If this is not correct, set `ThrottleAxis` or `TwistAxis` to the axis number on that controller. `ThrottleInvert` reverses the axis of the throttle. With a separate throttle, the stick's own throttle axis does nothing. With pedals, the stick's twist does nothing.

The game uses the twist to roll the ship, and only with `TwistEnable=1`. Thus, the pedals also roll the ship, and only with this setting.

If one of these controllers is disconnected, the game continues with the others. Without the throttle, the throttle keys set the speed again.

`openreliant joysticks` shows which controller gives which axis:

```text
1. T.16000M (used by the game)
   joystick, USB ID 044f:b10a, 4 axes, 16 buttons, 1 hat
   X: axis 0, Y: axis 1, throttle: from another controller, twist: from another controller
   To choose it: Joystick=T.16000M
2. TWCS Throttle (used by the game for the throttle)
   joystick, USB ID 044f:b687, 5 axes, 14 buttons, 1 hat
   throttle: axis 0 (automatic)
   To choose it: Throttle=TWCS Throttle
3. T-Rudder (used by the game for the twist)
   joystick, USB ID 044f:b679, 3 axes, 0 buttons, 0 hats
   twist: axis 2 (automatic)
   To choose it: Pedals=T-Rudder
```

With `--watch`, the axes of each controller show under its name.

## Common controllers

- **Xbox, PlayStation, Nintendo Switch and most other gamepads**: work with no setup, with the gamepad controls above.
- **Sticks with a twist and a throttle**, such as the Logitech Extreme 3D Pro: work with no setup. To roll with the twist, set `TwistEnable=1`.
- **HOTAS sets with one USB cable**, such as the Saitek/Logitech X52: work with no setup. With `openreliant joysticks --watch`, make sure that the correct axis is the throttle. If it is not, set `ThrottleAxis`.
- **Stick and throttle with separate USB cables**, such as the Thrustmaster T.16000M and TWCS: the throttle works with no setup if SDL knows it as a throttle. If it does not, set `Throttle` ([Using a separate throttle and pedals](#using-a-separate-throttle-and-pedals)). The buttons of the throttle cannot be bound yet.
- **Rudder pedals**: set `Pedals` and `TwistEnable=1` ([Using a separate throttle and pedals](#using-a-separate-throttle-and-pedals)).
- **Old gameport sticks on a USB adapter**: steering and buttons work. Use the keyboard for the throttle.
- **Gamepads listed as a joystick**: SDL, the library that OpenReliant uses for controllers, does not know the gamepad. Thus, OpenReliant uses its right stick as a throttle. Set `ThrottleAxis=-1` and `TwistAxis=2`. You can also add a mapping for the gamepad to a `gamecontrollerdb.txt` file in the game folder. You then get the full gamepad controls. The [SDL_GameControllerDB](https://github.com/mdqinc/SDL_GameControllerDB) project has mappings for thousands of gamepads.

If your controller needs one of these settings, or does not work, open an issue on GitHub. Include the output of `openreliant joysticks`. This information helps to improve the support.

## Troubleshooting

- **The controller is not in the list**: Make sure that your system finds it. On Linux, you need read access to its device in `/dev/input`. Usually, desktop sessions give this access to the logged-in user.
- **The ship drifts or turns by itself**: Your stick does not stop exactly in the centre. Increase `DeadZone`.
- **Small movements do nothing**: Decrease `DeadZone`. The default of 10 is large for a modern stick.
- **The throttle works in reverse**: Set `ThrottleInvert=1`.
- **The wrong axis controls the throttle or twist**: Find the correct axes with `openreliant joysticks --watch`. Then set `ThrottleAxis` and `TwistAxis`.
