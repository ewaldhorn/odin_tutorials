# Simple Animation (Odin WASM)

The simplest example I could think off to show basic Odin and HTML Canvas interaction, animation and event handling.

Most of the code is documented, so if you have some basic Odin knowledge, you should easily be able to figure out how it works. I will explain a few things below, please check the code too!

## Building and Running

I assume you have Odin installed, on the path, and some kind of HTTP server. The `run.sh` script tries to use `http-server` or Python, to serve the build app with.

Build only (writes output to `dist/`):

```bash
./build.sh
```

Build and start a local dev server:

```bash
./run.sh
```

Or build manually with only Odin:

```bash
mkdir -p dist
odin build src -target:js_wasm32 -o:size -out:dist/simple_animation.wasm
cp ./web/index.html ./dist/
cp "$(odin root)/core/sys/wasm/js/odin.js" ./dist/
```

## What we have

At the core of our program sits the `step` procedure. This is an Odin convention for wasm apps. Basically, `step` is called on every `requestAnimationFrame` call from the browser. This is handy for animations and is the modern way JavaScript drives animations as well. So the browser lets us know it's ready for a new frame and we provide it.

The `step` function is supported by the `Player` and `Particle` structs, along with the canvas rendering procedures in `src/renderer.odin` (such as `clear_screen`, `draw_rect`, and `draw_pixel`). `Player`, funny enough, handles the player entity, while `Particle` handles a single particle. We put a bunch of particles in a list and now we have a simple starfield animation. With `src/renderer.odin`, we make it easy to call HTML Canvas functions from our Odin procedures.
