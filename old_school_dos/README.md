# Old School DOS (Odin WASM)

A tribute to classic DOS screensavers: a polygon bouncing around the screen in DOS green, stretching and deforming as it travels. The +/- buttons on the page let you change how many points the shape is drawn with, from 2 (a line) up to 50.

Most of the code is documented, so if you have some basic Odin knowledge, you should easily be able to figure out how it works. I will explain a few things below, please check the code too!

![Old School DOS](old_school_dos.png)

## Building and Running

I assume you have Odin installed, on the path, and some kind of HTTP server. The `run.sh` script tries to use `http-server` or Python, to serve the build app with. (Oh with `http-server`, I mean [this one](https://www.npmjs.com/package/http-server) of course.)

Build only (writes output to `dist/`):

```bash
./build.sh
```

Build and start a local dev server:

```bash
./run.sh
```

Or build manually with Odin:

```bash
mkdir -p dist
odin build src -target:js_wasm32 -o:size -out:dist/basic_wasm.wasm
cp ./web/index.html ./dist/
cp "$(odin root)/core/sys/wasm/js/odin.js" ./dist/
```

## What we have

At the core of our program sits the `step` procedure, just like in our other examples. It is called on every `requestAnimationFrame` with a delta time argument so movement stays frame-rate independent. We clamp that delta time to avoid huge jumps after tab switches or frame stalls, a classic pitfall that I've stumbled into many times.

Each vertex is a `Point` (see `src/triangle.odin`) that has a position and velocity. Because every point moves independently, the shape deforms as it bounces instead of traveling as one rigid body. All points live in a fixed-size pool that we reuse, so growing or shrinking the shape never allocates new memory. That is how most games avoid memory churn during high framerate operations.

The JavaScript side (`web/index.html`) owns the canvas sizing and the +/- buttons, and exposes `clear_screen`, `draw_line`, `canvas_width`, `canvas_height` and `point_count` to Odin through foreign imports in `src/renderer.odin`. WebAssembly has no direct DOM access, so this is how we give Odin its superpowers: one cheap call per frame instead of many expensive canvas calls from inside wasm.

It still creates the illusion that Odin is running the show, but, in reality, it's a tightly coordinated dance between JavaScript and Odin. The result is a bouncy screensaver that looks like something from quite a few decades ago. If you remember these, hope your back doesn't hurt too much!
