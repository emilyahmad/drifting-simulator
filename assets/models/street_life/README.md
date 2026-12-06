# Street life models

Drop your own models here and the game uses them instead of the built-in blocky figures:

- `people/` — pedestrians (scaled to about 1.7 m tall)
- `dogs/` — street dogs (about 0.62 m tall)
- `cats/` — cats (about 0.3 m tall)

`.glb`, `.gltf` or `.tscn`, facing -Z (Godot's forward), any size: they're scaled to fit and
stood on the ground. If a file has animations, one with "walk" or "run" in its name is looped
(otherwise the first one), sped up and slowed down with how fast the figure is moving.
Open the project in the Godot editor once after adding files so they get imported.
About 85% of the figures use your models once there are any; the rest stay built-in for variety.
