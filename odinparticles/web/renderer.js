// ─── Pixel Renderer — WASM Framebuffer Blit ───
// Minimal JS: loads WASM, blits framebuffer to canvas, forwards input
//
// odin.js is a non-module script provided by the Odin
// toolchain and publishes its API as `window.odin`.
const { WasmMemoryInterface } = window.odin ?? {};
if (!WasmMemoryInterface) {
    throw new Error(
        'odin.js is not loaded: window.odin.WasmMemoryInterface is missing. ' +
        'Make sure <script src="odin.js"> runs before renderer.js.'
    );
}

// ─── WASM bridge (minimal runtime for our pixel renderer) ───
function createEnvImports(wasmMem) {
    return {
        env: {},
        odin_env: {
            write: (fd, ptr, len) => {
                const str = wasmMem.loadString(ptr, len);
                if (fd === 1) {
                    console.log(str);
                } else if (fd === 2) {
                    console.error(str);
                }
            },
            rand_bytes: (ptr, len) => {
                const bytes = new Uint8Array(wasmMem.memory.buffer, ptr, len);
                crypto.getRandomValues(bytes);
            },
        },
    };
}

// ─── Main ───
(async function () {
    const canvas = document.getElementById('canvas');
    const ctx = canvas.getContext('2d');

    // Set up WASM memory interface
    const wasmMem = new WasmMemoryInterface();
    wasmMem.setIntSize(4);

    // Build import object
    const imports = createEnvImports(wasmMem);

    // Load and instantiate WASM
    const wasmResponse = await fetch('odinparticles.wasm');
    const wasmBytes = await wasmResponse.arrayBuffer();
    const { instance } = await WebAssembly.instantiate(wasmBytes, imports);
    const exports = instance.exports;

    wasmMem.setExports(exports);
    if (exports.memory) {
        wasmMem.setMemory(exports.memory);
    }

    // Get screen dimensions
    const screenW = exports.get_screen_width();
    const screenH = exports.get_screen_height();

    // Set canvas native resolution
    canvas.width = screenW;
    canvas.height = screenH;

    // Dynamically match container to WASM aspect ratio
    const container = document.getElementById('canvas-container');
    if (container) {
        container.style.aspectRatio = `${screenW} / ${screenH}`;
        container.style.width = `min(90vw, calc(90vh * ${screenW} / ${screenH}))`;
    }

    // Get framebuffer pointer
    const fbPtr = exports.get_framebuffer_ptr();

    // Seed RNG
    if (exports.set_random_seed) {
        exports.set_random_seed(Date.now() & 0xFFFFFFFF);
    }

    // Initialize
    if (exports.init) {
        exports.init();
    }

    // ─── Mouse tracking ───
    canvas.addEventListener('mousemove', (e) => {
        const rect = canvas.getBoundingClientRect();
        // Scale mouse coords from CSS size to native canvas resolution
        const scaleX = screenW / rect.width;
        const scaleY = screenH / rect.height;
        const x = (e.clientX - rect.left) * scaleX;
        const y = (e.clientY - rect.top) * scaleY;
        if (exports.on_mouse_move) {
            exports.on_mouse_move(x, y);
        }
    });

    canvas.addEventListener('mouseleave', () => {
        if (exports.on_mouse_leave) {
            exports.on_mouse_leave();
        }
    });

    // Touch support
    const handleTouch = (e) => {
        e.preventDefault();
        const touch = e.touches[0];
        const rect = canvas.getBoundingClientRect();
        const scaleX = screenW / rect.width;
        const scaleY = screenH / rect.height;
        const x = (touch.clientX - rect.left) * scaleX;
        const y = (touch.clientY - rect.top) * scaleY;
        if (exports.on_mouse_move) {
            exports.on_mouse_move(x, y);
        }
    };

    canvas.addEventListener('touchstart', handleTouch, { passive: false });
    canvas.addEventListener('touchmove', handleTouch, { passive: false });

    canvas.addEventListener('touchend', () => {
        if (exports.on_mouse_leave) {
            exports.on_mouse_leave();
        }
    });

    // ─── Render loop ───
    let lastTime;

    function frame(timestamp) {
        if (lastTime === undefined) {
            lastTime = timestamp;
        }
        const dt = (timestamp - lastTime) * 0.001; // ms → seconds
        lastTime = timestamp;

        // Call WASM step
        if (!exports.step(dt)) {
            return; // stop if step returns false
        }

        // Blit framebuffer to canvas
        const bufferSize = screenW * screenH * 4;
        const pixels = new Uint8ClampedArray(
            exports.memory.buffer,
            fbPtr,
            bufferSize
        );
        const imageData = new ImageData(pixels, screenW, screenH);
        ctx.putImageData(imageData, 0, 0);

        requestAnimationFrame(frame);
    }

    requestAnimationFrame(frame);
})();
