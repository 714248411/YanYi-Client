/*
 * noVNC: HTML5 VNC client
 * Copyright (C) 2020 The noVNC authors
 * Licensed under MPL 2.0 (see LICENSE.txt)
 *
 * See README.md for usage and integration instructions.
 */

/*
 * HTML element utility functions
 */

export function clientToElement(x, y, elem) {
    const bounds = elem.getBoundingClientRect();
    // YanYi: undo the outer view transform before noVNC applies framebuffer scale.
    const turns = Number(elem.dataset.yanyiTurns || 0);
    const zoom = Number(elem.dataset.yanyiZoom || 1);
    if (turns || zoom !== 1) {
        let dx = (x - bounds.left - bounds.width / 2) / zoom;
        let dy = (y - bounds.top - bounds.height / 2) / zoom;
        for (let i = 0; i < turns; i++) [dx, dy] = [dy, -dx];
        return {
            x: Math.max(0, Math.min(elem.clientWidth - 1, dx + elem.clientWidth / 2)),
            y: Math.max(0, Math.min(elem.clientHeight - 1, dy + elem.clientHeight / 2)),
        };
    }
    let pos = { x: 0, y: 0 };
    // Clip to target bounds
    if (x < bounds.left) {
        pos.x = 0;
    } else if (x >= bounds.right) {
        pos.x = bounds.width - 1;
    } else {
        pos.x = x - bounds.left;
    }
    if (y < bounds.top) {
        pos.y = 0;
    } else if (y >= bounds.bottom) {
        pos.y = bounds.height - 1;
    } else {
        pos.y = y - bounds.top;
    }
    return pos;
}
