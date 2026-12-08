# Simple Animation (Odin WASM)

The simplest example I could think off to show basic Odin and HTML Canvas interaction, animation and event handling.

Most of the code is documented, so if you have some basic Odin knowledge, you should easily be able to figure out how it works. I will explain a few things below, please check the code too!

## Building and Running

Run the build and local dev server script:

```bash
./run.sh
```

Or build manually with only Odin:

```bash
mkdir -p dist
odin build src -target:js_wasm32 -o:size -out:dist/simple_car.wasm
cp ./html/index.html ./dist/
cp "$(odin root)/core/sys/wasm/js/odin.js" ./dist/
```

## What we have

At the core of our program sits the `step` procedure. This is an Odin convention for wasm apps. Basically, `step` is called on every `requestAnimationFrame` call from the browser. This is handy for animations and is the modern way JavaScript drives animations as well. So the browser lets us know it's ready for a new frame and we provide it.

The `step` function is supported by a `Player`, `Particle` and `Renderer` struct. Each of them is responsible for one area of the program. `Player`, funny enough, handles the player entity, while `Particle` handles a single particle. We put a bunch of particles in a list and now we have a simple starfield animation. With `Renderer`, we make it easy to call HTML Canvas functions from our Odin procedures.
