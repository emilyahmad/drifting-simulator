# Drifting Simulator (Riyadh)

A PS2-style drifting game set in the dunes outside Riyadh at sunset. Slide a white desert
jeep (or one of 13 other cars) across the sand, link long drifts for points, and explore the
desert to discover hidden landmarks, from Najdi mud-brick ruins and a lost city of pillars
to a palm oasis, a rock-cut tomb, an old railway station and a Bedouin camp.

Built with [Godot 4.7](https://godotengine.org). Almost everything (the terrain, ruins,
cockpit, sounds and UI) is generated in code, rendered through a low-poly, vertex-lit PS2
shader.

## Demos

### Picking a car
[▶ Watch: picking a car (with sound)](https://github.com/user-attachments/assets/a7d1766b-00b5-49bb-b9de-7ea77a656be4)

### Drifting, chase & camera POVs

[▶ Watch: a long drift, switching from the chase camera to the in-car view (with sound)](https://github.com/user-attachments/assets/cea93bae-c377-4694-8370-57fe3e6a426d)

## Features

- **Real Giza, plus a squeezed-up Cairo**: the streets and buildings of Giza from OpenStreetMap,
  with Egyptian and Arabic building styles (Khedivial facades, mashrabiya, ablaq stripes, Nubian
  colours, minarets and domes). On the east side, a played-up Cairo: the Nile winding past
  Gezira island and the Cairo Tower, stone quays, bridges where the roads cross (Qasr al-Nil with
  its four bronze lions), feluccas on the water and the Nahdet Masr statue.
- **7 landmarks to discover**, each with a drone-shot reveal the first time you find it.
- **Arcade drifting**: kick the back out with the handbrake or with full steer and throttle,
  then steer to hold the angle you want. Points build up with angle × speed and are banked
  when the drift ends. Quick, responsive steering for snaking through traffic.
- **Congested traffic** that spreads out evenly and clears its own jams: drivers honk when you
  block them (each horn its own note and rhythm), honk back when you honk, and reckless ones
  speed and cut you off. Hit a car and it gets knocked about for real.
- **Police**: speed past a white patrol car (or ram one) and its lights and siren come on. More
  join the chase. Get far enough away to lose them, or stop and get caught.
- **Street life**: PS2-style Egyptians in galabeyas, thobes, shemaghs, turbans, abayas and hijabs
  walk the pavements and cross the road through traffic. Street dogs chase your car barking, and
  cats meow and hiss. Anything in a car's path jumps and runs for it.
- **Wildlife**: tourist camels by the pyramids, a camel train crossing the plateau, black kites
  overhead, pigeon flocks over the rooftops, pigeons on the ground that burst up as you pass,
  and egrets on the Nile quays.
- Palm groves that sway in the wind and desert scrub.
- **Rocket boosters** for short flights, on a fuel tank that recharges on the ground.
- **Chase and in-car cameras**: in the cockpit, desert dust builds up on every window as
  you drive (faster when you drift); press **X** to wipe. Plus an animated steering wheel,
  hands on the horn and gauges.
- **Car stereo** that plays the bundled tracks or your own music, crossfading between songs.
  Even the horn retunes itself to the key of the song that's playing.

## Running the game

1. Install [Godot 4.7](https://godotengine.org/download) (standard build).
2. Open Godot, choose **Import**, and select this folder's `project.godot`.
3. Press **F5** (or the ▶ Play button).

## Controls

### Driving

| Key | Action |
| --- | --- |
| **W** | Accelerate |
| **S** | Brake / reverse |
| **A** / **D** | Steer |
| **Space** | Handbrake (start a drift) |
| **Shift** (hold) | Rocket boost (fly). Uses fuel, which refills on the ground |
| **H** (hold) | Horn |
| **X** | Wipe the windows: wipers and washer fluid clean the whole windshield and rear window, a rag cleans the side windows |
| **R** or **V** | Unstuck: drop the car back onto the map at the nearest clear spot |

**Drifting tips:** tap **Space** while steering into a turn, or hold full steer with full
throttle above ~30 km/h. Once you're sliding, steer *into* the slide for a deeper angle, let
go to hold a medium angle, or countersteer to straighten out.

### Camera

| Key | Action |
| --- | --- |
| **C** | Switch between the chase camera and the in-car view |
| **Arrow keys** / two-finger swipe | Look around (orbit in chase view, turn your head in the car) |
| **+** / **−** | Zoom in / out |

### Radio

| Key | Action |
| --- | --- |
| **M** | Radio on / off |
| **E** / **Q** | Next / previous track |
| **]** / **[** | Volume up / down |

### Menus and window

| Key | Action |
| --- | --- |
| **↑** / **↓** (or **W** / **S**) | Move through the menu |
| **←** / **→** (or **A** / **D**) | Change car |
| **Enter** | Select |
| **Esc** | Pause / back |
| **F11** or **Alt + Enter** | Toggle fullscreen |

## Adding your own music

Drop `.ogg` or `.mp3` files into the game's user music folder and they'll show up on the
radio after the bundled tracks:

- **macOS:** `~/Library/Application Support/Godot/app_userdata/Riyadh Desert Drift/music/`
- **Windows:** `%APPDATA%\Godot\app_userdata\Riyadh Desert Drift\music\`
- **Linux:** `~/.local/share/godot/app_userdata/Riyadh Desert Drift/music/`

The folder is created the first time you run the game.

## Credits

See [CREDITS.md](CREDITS.md). Note: the tracks in `assets/music/` are for local playtesting
only and must be replaced before the game is shared or released.
