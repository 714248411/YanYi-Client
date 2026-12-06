export function createRemoteKeyboard(send) {
    const root = document.getElementById('keyboard-keys');
    const shortcuts = document.getElementById('keyboard-shortcuts');
    const commonTab = document.getElementById('keyboard-common'), fullTab = document.getElementById('keyboard-full');
    const tip = document.getElementById('keyboard-tip');
    const held = new Set(), pointers = new Map(), buttons = new Map();
    const letters = text => [...text].map(c => [c, c.charCodeAt(0) - 65 + 4]);
    const rows = [
        [['Esc',41], ...Array.from({length:12}, (_,i) => ['F'+(i+1),58+i])],
        [['`',53], ...Array.from({length:10}, (_,i) => [String((i+1)%10), 30+i]), ['−',45], ['=',46], ['⌫',42,'wide']],
        [['Tab',43], ...letters('QWERTYUIOP'), ['[',47], [']',48], ['\\',49]],
        [['Caps',57], ...letters('ASDFGHJKL'), [';',51], ["'",52], ['Enter',40,'wide']],
        [['Shift',225,'wide'], ...letters('ZXCVBNM'), [',',54], ['.',55], ['/',56], ['↑',82]],
        [['Ctrl',224], ['Win',227], ['Alt',226], ['空格',44,'space'], ['←',80], ['↓',81], ['→',79], ['Del',76]],
        [['PrtSc',70],['ScrLk',71],['Pause',72],['Ins',73],['Home',74],['PgUp',75],['End',77],['PgDn',78]],
    ];
    const numberPad = document.createElement('details');
    const numberLabel = document.createElement('summary'); numberLabel.textContent = '数字小键盘';
    numberPad.appendChild(numberLabel);
    rows.push([['Num',83],['÷',84],['×',85],['−',86],['+',87],['Enter',88]],
        Array.from({length:9}, (_,i)=>[String(i+1),89+i]).concat([['0',98],['.',99]]));
    function setKey(code, down) {
        if (held.has(code) === down) return;
        if (down) held.add(code); else held.delete(code);
        send(`key ${code} ${Number(down)}`);
        buttons.get(code)?.classList.toggle('held', down);
        buttons.get(code)?.setAttribute('aria-pressed', String(down));
    }
    for (const row of rows) {
        const line = document.createElement('div'); line.className = 'key-row';
        for (const [label, code, style] of row) {
            const button = document.createElement('button');
            button.type = 'button'; button.textContent = label; button.dataset.key = code;
            button.setAttribute('aria-label', label === '⌫' ? '退格' : label);
            button.setAttribute('aria-pressed', 'false');
            if (style) button.className = style;
            buttons.set(code, button);
            const modifier = code >= 224;
            button.onpointerdown = e => {
                if (e.button !== 0) return;
                e.preventDefault(); button.setPointerCapture(e.pointerId);
                if (modifier) setKey(code, !held.has(code));
                else { pointers.set(e.pointerId, code); setKey(code, true); }
            };
            const up = e => {
                const key = pointers.get(e.pointerId);
                if (key != null) { pointers.delete(e.pointerId); if (![...pointers.values()].includes(key)) setKey(key, false); }
            };
            button.onpointerup = button.onpointercancel = button.onlostpointercapture = up;
            // Keyboard / assistive activation, with no duplicate click after a pointer press.
            button.onclick = e => {
                if (e.detail !== 0) return;
                if (modifier) setKey(code, !held.has(code)); else { setKey(code, true); setKey(code, false); }
            };
            line.appendChild(button);
        }
        if (row[0][1] === 83 || row[0][1] === 89) numberPad.appendChild(line); else root.appendChild(line);
    }
    root.appendChild(numberPad);
    function release() { pointers.clear(); for (const key of [...held]) setKey(key, false); }
    const common = [
        ['复制','Ctrl + C',[224,6]], ['粘贴','Ctrl + V',[224,25]], ['全选','Ctrl + A',[224,4]],
        ['撤销','Ctrl + Z',[224,29]], ['保存','Ctrl + S',[224,22]], ['切换窗口','Alt + Tab',[226,43]],
        ['Esc','退出当前操作',[41]], ['Tab','下一项',[43]], ['Enter','回车',[40]],
        ['⌫','退格',[42]], ['↑','上',[82]], ['↓','下',[81]],
    ];
    for (const [label, caption, keys] of common) {
        const button = document.createElement('button');
        button.type = 'button'; button.dataset.shortcut = keys.join('-');
        button.textContent = label;
        const small = document.createElement('small'); small.textContent = caption; button.appendChild(small);
        button.onclick = () => {
            // A shortcut is a complete chord; do not inherit sticky modifiers.
            release();
            for (const key of keys) setKey(key, true);
            for (const key of [...keys].reverse()) setKey(key, false);
        };
        shortcuts.appendChild(button);
    }
    const imeTab = document.getElementById('keyboard-ime'), ime = document.getElementById('ime-pane');
    const input = document.getElementById('ime-text'), submit = document.getElementById('ime-send');
    let composing = false;
    input.oncompositionstart = () => { composing = true; };
    input.oncompositionend = () => { composing = false; };
    submit.onclick = () => {
        if (composing || imeTab.disabled || !input.value) return;
        const bytes = new TextEncoder().encode(input.value);
        if (send('text ' + btoa(String.fromCharCode(...bytes)))) input.value = '';
    };
    function mode(name) {
        const full = name === 'full', common = name === 'common';
        release(); root.hidden = !full; shortcuts.hidden = !common; ime.hidden = full || common;
        imeTab.setAttribute('aria-selected', String(!ime.hidden));
        if (ime.hidden) input.blur(); else input.focus();
        commonTab.setAttribute('aria-selected', String(common)); fullTab.setAttribute('aria-selected', String(full));
        tip.textContent = full ? 'Ctrl / Shift / Alt 可点亮组合使用；收起键盘后释放。' : common ? '快捷键作用于远端电脑的当前窗口。' : '用手机输入法选好字，再点发送。';
    }
    commonTab.onclick = () => mode('common'); fullTab.onclick = () => mode('full');
    imeTab.onclick = () => mode('ime'); imeTab.disabled = true; mode('full');
    window.addEventListener('blur', release);
    document.addEventListener('visibilitychange', () => { if (document.hidden) release(); });
    return {release, allowText(enabled) { imeTab.disabled = !enabled; }};
}
