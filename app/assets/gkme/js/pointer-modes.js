// A held shortcut temporarily overrides the selected mode. Pointer IDs keep two
// overlapping holds independent, including when the older finger lifts first.
export function bindPointerModes(change) {
    const buttons = [...document.querySelectorAll('#left-controls [data-mode]')];
    const held = new Map();
    const policies = new Map();
    let selected = 'direct', effective = 'direct', enabled = false;

    function render() {
        let next = selected;
        for (const mode of held.values()) next = mode;
        if (!enabled) next = 'direct';
        if (next !== effective) {
            effective = next;
            change(next);
        }
        for (const button of buttons) {
            button.setAttribute('aria-pressed', String(button.dataset.mode === effective));
            button.disabled = !enabled;
        }
    }
    function release(id) {
        if (held.delete(id)) render();
    }
    function clearHolds() { held.clear(); render(); }
    for (const button of buttons) {
        const mode = button.dataset.mode;
        const select = document.getElementById('behavior-' + mode);
        const storage = 'yanyi.pointerBehavior.' + mode;
        try {
            const saved = localStorage.getItem(storage);
            if ([...select.options].some(option => option.value === saved)) select.value = saved;
        } catch {}
        policies.set(mode, select.value);
        select.onchange = () => {
            policies.set(mode, select.value);
            try { localStorage.setItem(storage, select.value); } catch {}
            if (selected === mode) selected = 'direct';
            clearHolds();
        };
        const hold = () => policies.get(mode) === 'hold';
        button.onpointerdown = e => {
            if (!enabled || !hold() || e.button !== 0) return;
            e.preventDefault();
            button.setPointerCapture(e.pointerId);
            held.set(e.pointerId, mode);
            render();
        };
        for (const name of ['pointerup', 'pointercancel', 'lostpointercapture']) {
            button.addEventListener(name, e => release(e.pointerId));
        }
        const keyId = 'key-' + mode;
        button.onkeydown = e => {
            if (!hold() || !['Enter', ' '].includes(e.key)) return;
            e.preventDefault();
            if (enabled && !e.repeat) { held.set(keyId, mode); render(); }
        };
        button.onkeyup = e => {
            if (['Enter', ' '].includes(e.key) && hold()) { e.preventDefault(); release(keyId); }
        };
        button.onblur = () => release(keyId);
        button.onclick = () => {
            if (!enabled || hold()) return;
            selected = selected === mode ? 'direct' : mode;
            render();
        };
        button.oncontextmenu = e => e.preventDefault();
    }
    window.addEventListener('blur', clearHolds);
    document.addEventListener('visibilitychange', () => { if (document.hidden) clearHolds(); });
    return {
        enable(value) {
            if (value === enabled) return;
            enabled = value;
            if (!enabled) { held.clear(); selected = 'direct'; }
            render();
        },
        closeMouse() {
            if (selected === 'mouse') selected = 'direct';
            for (const [id, mode] of held) if (mode === 'mouse') held.delete(id);
            render();
        },
        afterRightClick() {
            if (selected === 'right' && policies.get('right') === 'once') {
                selected = 'direct';
                render();
            }
        },
    };
}
