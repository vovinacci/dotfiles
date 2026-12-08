// Thirds and two-thirds of the screen's work area, as Magnet does on macOS.
// KWin's own Quick Tile covers halves, quarters, maximize and centre; this
// adds what it lacks. Restore returns a window to its size before the first
// move made here.

const saved = new Map();

function place(left, width) {
    const window = workspace.activeWindow;
    if (!window || !window.normalWindow || !window.moveable || !window.resizeable) {
        return;
    }
    const key = window.internalId.toString();
    if (!saved.has(key)) {
        const g = window.frameGeometry;
        saved.set(key, { x: g.x, y: g.y, width: g.width, height: g.height });
    }
    window.setMaximize(false, false);
    const area = workspace.clientArea(KWin.MaximizeArea, window);
    const x = Math.round(area.x + area.width * left);
    const right = Math.round(area.x + area.width * (left + width));
    window.frameGeometry = { x: x, y: area.y, width: right - x, height: area.height };
}

function restore() {
    const window = workspace.activeWindow;
    if (!window) {
        return;
    }
    const key = window.internalId.toString();
    const geometry = saved.get(key);
    if (geometry) {
        window.frameGeometry = geometry;
        saved.delete(key);
    }
}

workspace.windowRemoved.connect(window => saved.delete(window.internalId.toString()));

registerShortcut("Magnet Left Third", "Magnet: Left Third", "Meta+Alt+D", () => place(0, 1 / 3));
registerShortcut("Magnet Center Third", "Magnet: Centre Third", "Meta+Alt+F", () => place(1 / 3, 1 / 3));
registerShortcut("Magnet Right Third", "Magnet: Right Third", "Meta+Alt+G", () => place(2 / 3, 1 / 3));
registerShortcut("Magnet Left Two Thirds", "Magnet: Left Two Thirds", "Meta+Alt+E", () => place(0, 2 / 3));
registerShortcut("Magnet Right Two Thirds", "Magnet: Right Two Thirds", "Meta+Alt+T", () => place(1 / 3, 2 / 3));
registerShortcut("Magnet Restore", "Magnet: Restore", "Meta+Alt+Backspace", restore);
