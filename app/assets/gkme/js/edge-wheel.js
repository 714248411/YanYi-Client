export function bindEdgeWheel(root, send) {
    let pointer = null, previousY = 0, remainder = 0, timer;
    const period = 14;
    const scroll = steps => send('move 0 0 ' + steps + ' 0');
    function stop() {
        clearTimeout(timer);
        const id = pointer;
        pointer = null;
        remainder = 0;
        root.classList.remove('rolling');
        if (id !== null && root.hasPointerCapture(id)) root.releasePointerCapture(id);
    }
    root.onpointerdown = e => {
        if (root.hidden || pointer !== null || e.button !== 0) return;
        const button = e.target.closest('button');
        if (!button) return;
        e.preventDefault();
        pointer = e.pointerId;
        root.setPointerCapture(pointer);
        previousY = e.clientY;
        root.classList.add('rolling');
        const step = Number(button.dataset.step);
        if (step) {
            scroll(step);
            const repeat = () => { scroll(step); timer = setTimeout(repeat, 85); };
            timer = setTimeout(repeat, 390);
        }
    };
    root.onpointermove = e => {
        if (e.pointerId !== pointer || timer != null) return;
        remainder += previousY - e.clientY;
        previousY = e.clientY;
        const steps = Math.trunc(remainder / period);
        if (steps) { scroll(Math.max(-12, Math.min(12, steps))); remainder -= steps * period; }
    };
    function cancel() { stop(); timer = null; }
    for (const type of ['pointerup','pointercancel','lostpointercapture']) root.addEventListener(type, e => {
        if (e.pointerId === pointer) cancel();
    });
    root.onclick = e => { const step = Number(e.target.closest('button')?.dataset.step); if (!e.detail && step) scroll(step); };
    root.onkeydown = e => {
        if (e.key === 'ArrowUp' || e.key === 'ArrowDown') { e.preventDefault(); scroll(e.key === 'ArrowUp' ? 1 : -1); }
    };
    window.addEventListener('blur', cancel);
    window.addEventListener('pagehide', cancel);
    document.addEventListener('visibilitychange', () => { if (document.hidden) cancel(); });
    return {enable(active) { root.hidden = !active; if (!active) cancel(); }};
}
