# unhooked — Source Engine Movement & Viewmodel

Universal Roblox client script featuring Source-style movement physics and procedural CS-style knife viewmodels.

## Loadstring
```lua
local url = "https://raw.githubusercontent."
    .. "com/j98914904-source/unhooked/main/main.lua"
loadstring(game:HttpGet(url))()
```

## Features
* **Movement:** Bunnyhop (`Space`), Air Strafe (`A / D`), Smooth Slide (`C / LeftCtrl`) + Slide Jump.
* **Camera:** Smooth rotation damping, dynamic FOV, slide camera offset.
* **Procedural Viewmodel:** Rendered inside an isolated `ViewportFrame` (no wall clipping, zero lag).
* **Knives & Skins:** Butterfly Knife, Karambit, and M9 Bayonet with Inspect (`F`), Slash (`LMB`), and custom neon colors.
* **UI:** Modern dark menu (`Insert` to toggle) with live speedometer.
