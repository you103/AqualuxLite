Aqualux Lite 1.0 - a fast, good-looking shader pack for Iris
=============================================================

Works with
  - Iris 1.10.8 (Minecraft 1.21.11) and Iris 1.11.4 (Minecraft 26.2), with Sodium
  - Distant Horizons 3.3: LOD terrain and water, fog pushed out to the LOD distance
  - Physics Mod 3.1 / 3.2: its ocean gets the pack's own water shading
  - Resource packs: PBR packs in labPBR format (VibrantPBR, Patrix, Vanilla Normals
    Renewed...: Shader options > Resource Packs), HD packs, 3D plant packs (Fancy
    Crops...), connected textures (needs Continuity), Fresh Animations (needs EMF + ETF)
  Minecraft 26.2 must run on OpenGL (Iris offers to switch if the game is on Vulkan).

Getting started
  Shader options > Profile: Low = most FPS, Medium = default (tuned for an Apple
  M4 Mac at 1440p), High = best looks. Then open a page and hover any setting
  for a plain-English tooltip. Name colours show the FPS cost:
  green = free, yellow = small, red = bigger.

Biggest FPS levers (measured on an M4 at 1440p, per frame)
  Render Scale ................. 75% draws about half the pixels (Shader options >
                                 Brightness & Colour, needs TAA; overworld only)
  Volumetric Clouds ............ ~0.3 - 0.7 ms Blocky (default), ~1.2 ms Realistic
                                 (off = vanilla clouds, still fogged)
  Bloom + God Rays ............. ~1 ms together
  Water Refraction & Reflections 0.4 - 1.1 ms (more with lots of water on screen)
  Sun Shadows .................. Shadow Resolution and Shadow Distance; keep the
                                 distance at or below render distance x 16
  Auto Exposure ................ ~0.3 ms
  Light Beams / Valley Mist .... ~0.25 / ~0.2 ms
  Glow Light ................... ~0.2 - 0.3 ms in caves, free in daylight
  Mob Shadow Range, Your Own Shadow, Water & Glass Shadows: smaller shadow-map
  savings, biggest near mob farms, villages and oceans.

Pages
  Shadows & Lighting, Water Surface, Underwater, Clouds, Sun Moon & Stars,
  Weather & Atmosphere (rain, puddles, mist, wind, fog), Light & Glow,
  Camera (exposure, depth of field, motion blur, lens flare), Waving Plants,
  Brightness & Colour, Nether & End, Troubleshooting (debug views only).

Notes
  - Effects worked out on the picture (reflections, glow light, god rays) only
    see what is on screen.
  - Your saved settings live next to the pack in AqualuxLite.zip.txt; choosing
    a profile again resets the performance settings it covers.
