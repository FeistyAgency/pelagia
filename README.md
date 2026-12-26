# Pelagia

**This ocean is not a video.** It's a live wallpaper for your Mac, and every wave in it is being worked out as you watch.

[**See it running in your browser**](https://pelagia.feisty-agency.workers.dev) (Chrome, Edge or a recent Safari)

[![Golden hour at Uluwatu, rendered by Pelagia](docs/beach.webp)](https://pelagia.feisty-agency.workers.dev)

![Pelagia on a laptop at night](docs/desk.jpg)

## What it does

- **It never repeats.** Real wave physics, running live. Swells roll in from deep water, stand up on the sandbar, break, and run up the beach.
- **It follows the real ocean.** Pick one of 17 famous breaks. The tide, sun, moon and stars are where they are there this minute, and it can follow today's actual surf forecast.
- **It stays out of your way.** On an M-series Mac the beach adds about a watt. When something else needs the graphics chip, Pelagia gives it up first. When nobody can see the desktop, it stops.

| | |
|---|---|
| ![Open ocean in a trade wind](docs/open.jpg)<br>Open Ocean, trade wind | ![Dusk at Uluwatu](docs/dusk.jpg)<br>The Beach, ten minutes after sunset |
| ![A storm swell](docs/storm.jpg)<br>Open Ocean, storm | ![Sun on the sea from space](docs/orbit.jpg)<br>Orbit |

Ten views, eleven kinds of weather, and you can hang a picture of your own over the water. It all lives in one menu bar icon.

## Get it

Apple silicon, macOS 14 or later.

**[Download Pelagia](https://github.com/FeistyAgency/pelagia/releases/latest/download/Pelagia.zip)** (2 MB), unzip it and drag it to Applications. The first time you open it, macOS will block it. Click Done, then go to System Settings, Privacy & Security, scroll down and click Open Anyway.

**Or build it yourself**, in about a minute. You need Xcode or its command line tools, nothing else:

```sh
git clone https://github.com/FeistyAgency/pelagia
cd pelagia && ./build.sh && open dist/Pelagia.app
```

Look for the wave in your menu bar.

## How it works

About two thousand lines of Swift and Metal, with no dependencies.

- **Open water:** four FFT cascades of a JONSWAP spectrum, from 2.7 km swells to ripples you could cover with a finger.
- **The break:** a 320 m shallow-water solver takes over near shore, so waves shoal, break and drag foam back down the sand.
- **The sky:** physically based scattering, ray-marched clouds, and a real ephemeris for the sun, moon and the 97 brightest stars.
- **The weather:** a year of measured climate for each break drives an endless forecast, or it follows [Open-Meteo](https://open-meteo.com) live.
- **Smoothness:** frames are made ahead of time and each one carries its own duration, so motion stays even when your Mac is flat out.

## The same code, in a browser

The website isn't a port. It's this app, recompiled. Every file in `Shaders/` and the renderer, world, weather and astronomy in `Sources/` are used exactly as the Mac app uses them.

- The Metal shaders go through Apple's own compiler, then [metal2vulkan](https://github.com/steelbrain/metal2vulkan), SPIRV-Tools and [Naga](https://github.com/gfx-rs/wgpu) to become WebGPU shaders.
- The Swift goes through Swift's WebAssembly SDK, against [a small `Metal` module made of WebGPU](web/Shims/Metal/Metal.swift).

Three things stood in the way: Naga couldn't write to array textures by integer coordinate, WebGPU has no point sprites, and SPIR-V won't let a shader choose between two scratch buffers. The fixes are in [`web/tools`](web/tools), and [`web/build.sh`](web/build.sh) runs the whole thing.

## Made by Feisty

[Feisty](https://feistyagency.com) turns customer photos, videos and reviews into ads that convert. Sometimes we make an ocean.

MIT licensed. Forecasts by [Open-Meteo](https://open-meteo.com) (CC BY 4.0).
