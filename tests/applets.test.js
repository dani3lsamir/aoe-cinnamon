// Behaviour tests for the two Empire applets, run with Node (no Cinnamon needed).
// The applet sources are evaluated with stub versions of the Cinnamon/GJS
// modules they import. This checks logic and wiring, not pixels.
//
//   node tests/applets.test.js
'use strict';

const fs = require('fs');
const path = require('path');
const assert = require('assert');

const ROOT = path.resolve(__dirname, '..');
let failures = 0;
let passes = 0;

function test(name, fn) {
    try {
        fn();
        passes++;
        console.log(`  ✓ ${name}`);
    } catch (e) {
        failures++;
        console.log(`  ✗ ${name}\n      ${e.message}`);
    }
}

// ───────────────────────────────────────────────────────────── stubs

class Emitter {
    constructor() { this._handlers = {}; this._next = 1; }
    connect(sig, cb) { (this._handlers[sig] = this._handlers[sig] || []).push([this._next, cb]); return this._next++; }
    connect_after(sig, cb) { return this.connect(sig, cb); }
    disconnect(id) { for (let s in this._handlers) this._handlers[s] = this._handlers[s].filter(([i]) => i !== id); }
    emit(sig, ...args) { let r; for (let [, cb] of (this._handlers[sig] || []).slice()) r = cb(this, ...args); return r; }
    count(sig) { return (this._handlers[sig] || []).length; }
}

class Actor extends Emitter {
    constructor(params = {}) {
        super();
        Object.assign(this, { reactive: false, style: null, opacity: 255, visible: true }, params);
        this.children = [];
        this.pseudo = new Set();
        this.classes = new Set((params.style_class || '').split(' ').filter(Boolean));
        this.destroyed = false;
        this.clutter_text = {};
    }
    add_child(c) { this.children.push(c); c.parent = this; }
    add_actor(c) { this.add_child(c); }
    add(c) { this.add_child(c); }
    remove_child(c) { this.children = this.children.filter(x => x !== c); }
    add_style_class_name(n) { this.classes.add(n); }
    remove_style_class_name(n) { this.classes.delete(n); }
    add_style_pseudo_class(n) { this.pseudo.add(n); }
    remove_style_pseudo_class(n) { this.pseudo.delete(n); }
    has_style_pseudo_class(n) { return this.pseudo.has(n); }
    set_height(h) { this.height = h; }
    set_text(t) { this.text = t; }
    destroy() { this.destroyed = true; if (this.parent) this.parent.remove_child(this); }
}

function makeEnv() {
    const idle = [];
    const spawned = [];
    const dbusCalls = [];
    const timers = [];

    const workspaces = [];
    const wsManager = Object.assign(new Emitter(), {
        n_workspaces: 3,
        active: 0,
        get_active_workspace_index() { return this.active; },
        get_workspace_by_index(i) {
            if (i < 0 || i >= this.n_workspaces) return null;
            return workspaces[i] || (workspaces[i] = { index: i, activate: () => { wsManager.active = i; wsManager.activations.push(i); } });
        },
        activations: [],
    });
    const windowManager = new Emitter();
    const cinnamonSettings = Object.assign(new Emitter(), {
        values: { 'panel-edit-mode': false },
        get_boolean(k) { return !!this.values[k]; },
    });
    const wmSettings = new Emitter();
    let names = ['Dark Age', 'Feudal Age', 'Castle Age'];

    class SignalManager {
        constructor() { this.list = []; }
        connect(obj, sig, cb, bind) { this.list.push([obj, obj.connect(sig, (o, ...a) => cb.call(bind, o, ...a))]); }
        connect_after(obj, sig, cb, bind) { this.connect(obj, sig, cb, bind); }
        disconnectAllSignals() { for (let [o, id] of this.list) o.disconnect(id); this.list = []; }
    }

    class Tooltip {
        constructor(item, text) { this.item = item; this.text = text; this.destroyed = false; }
        set_text(t) { this.text = t; }
        destroy() { this.destroyed = true; }
    }

    class PopupMenu extends Emitter {
        constructor() { super(); this.items = []; this.actor = new Actor({ style_class: 'menu' }); this.isOpen = false; }
        addMenuItem(i) { this.items.push(i); }
        toggle() { this.isOpen = !this.isOpen; this.emit('open-state-changed', this.isOpen); }
        destroy() { this.destroyed = true; }
    }
    class PopupMenuItem extends Emitter {
        constructor(label) { super(); this.label = label; this.actor = new Actor({ style_class: 'popup-menu-item' }); }
        activate() { this.emit('activate'); }
    }
    class PopupSeparatorMenuItem { constructor() { this.separator = true; } }

    class Applet {
        constructor(orientation, panelHeight, instanceId) {
            this.actor = new Actor({ style_class: 'applet-box', reactive: true });
            this.panel = { height: panelHeight };
            this.instance_id = instanceId;
        }
        setAllowedLayout(l) { this.allowedLayout = l; }
    }
    class IconApplet extends Applet {
        set_applet_icon_symbolic_path(p) { this.iconPath = p; }
        set_applet_tooltip(t) { this.tooltip = t; }
    }

    class AppletSettings {
        constructor(obj, uuid, id) { this.obj = obj; this.finalized = false; }
        bind(key, prop) {
            const defaults = { 'font-family': 'serif', 'margin': 2 };
            this.obj[prop] = defaults[key];
        }
        finalize() { this.finalized = true; }
    }

    const imports = {
        ui: {
            applet: { Applet, IconApplet, AppletPopupMenu: PopupMenu, AllowedLayout: { HORIZONTAL: 0, VERTICAL: 1, BOTH: 2 } },
            main: { getWorkspaceName: i => names[i] || `Workspace ${i + 1}`, wmSettings },
            tooltips: { PanelItemTooltip: Tooltip },
            settings: { AppletSettings },
            popupMenu: { PopupMenuManager: class { addMenu(m) { this.menu = m; } }, PopupMenuItem, PopupSeparatorMenuItem },
        },
        misc: {
            signalManager: { SignalManager },
            util: { spawn: argv => spawned.push(argv) },
        },
        mainloop: {
            idle_add(cb) { idle.push(cb); return idle.length; },
            source_remove(id) { idle[id - 1] = null; },
            timeout_add() { timers.push('timeout_add'); return 99; },
            timeout_add_seconds() { timers.push('timeout_add_seconds'); return 99; },
        },
        gi: {
            St: { BoxLayout: Actor, Label: Actor, Widget: Actor, Bin: Actor, Align: { MIDDLE: 1 } },
            Clutter: {
                ActorAlign: { CENTER: 1, END: 2 },
                ScrollDirection: { UP: 0, DOWN: 1, LEFT: 2, RIGHT: 3, SMOOTH: 4 },
                EVENT_STOP: true, EVENT_PROPAGATE: false,
            },
            Pango: { EllipsizeMode: { NONE: 0 } },
            Gio: {
                Settings: class { constructor() { this.v = { 'disable-lock-screen': false, 'disable-log-out': false }; } get_boolean(k) { return this.v[k]; } },
                DBus: { system: { call: (...a) => dbusCalls.push(a), } },
                DBusCallFlags: { NONE: 0 },
            },
            GLib: {
                Variant: class { constructor(t, v) { this.type = t; this.value = v; } },
                VariantType: class { constructor(t) { this.t = t; } },
                find_program_in_path: p => p === 'cinnamon-screensaver-command' ? '/usr/bin/' + p : null,
                timeout_add() { timers.push('GLib.timeout_add'); },
                timeout_add_seconds() { timers.push('GLib.timeout_add_seconds'); },
            },
        },
    };

    const global = {
        workspace_manager: wsManager,
        window_manager: windowManager,
        settings: cinnamonSettings,
        ui_scale: 1,
        get_current_time: () => 1234,
        logError: () => {},
    };

    return {
        imports, global, idle, spawned, dbusCalls, timers, wsManager, windowManager, cinnamonSettings, wmSettings,
        setNames(n) { names = n; },
        runIdle() { while (idle.some(Boolean)) { let i = idle.findIndex(Boolean); let cb = idle[i]; idle[i] = null; cb(); } },
    };
}

function load(uuid, env) {
    const src = fs.readFileSync(path.join(ROOT, 'applets', uuid, 'applet.js'), 'utf8');
    const extra = src.includes('function toRoman') ? 'toRoman' : 'undefined';
    // eslint-disable-next-line no-new-func
    return new Function('imports', 'global', `${src}\nreturn { main, toRoman: ${extra} };`)(env.imports, env.global);
}

function scroll(direction, time) {
    return { get_scroll_direction: () => direction, get_time: () => time };
}
function click(button) {
    return { get_button: () => button };
}

// ───────────────────────────────────────────────────────────── Empire Ages

console.log('Empire Ages');
{
    const env = makeEnv();
    const mod = load('empire-ages@empire-mist', env);
    const meta = { uuid: 'empire-ages@empire-mist', path: '/x' };

    test('Roman numerals', () => {
        const expect = ['I', 'II', 'III', 'IV', 'V', 'VI', 'VII', 'VIII', 'IX', 'X', 'XI', 'XII'];
        expect.forEach((r, i) => assert.strictEqual(mod.toRoman(i + 1), r));
        assert.strictEqual(mod.toRoman(36), 'XXXVI');
    });

    const applet = mod.main(meta, 0 /* St.Side.TOP */, 26, 7);
    const buttons = () => applet.actor.children;
    const labels = () => buttons().map(b => b.children[0].text);

    test('builds I II III for 3 workspaces', () => {
        assert.deepStrictEqual(labels(), ['I', 'II', 'III']);
    });

    test('26 px bar: capsule 22 px (2 px margin), numerals 13 px, serif', () => {
        assert.strictEqual(buttons()[0].height, 22);
        assert.match(buttons()[0].children[0].style, /font-size: 13px/);
        assert.match(applet.actor.style, /font-family: serif/);
    });

    test('active workspace has the capsule and the 10×2 underline', () => {
        assert.ok(buttons()[0].pseudo.has('checked'));
        assert.strictEqual(buttons()[0].children[1].opacity, 255);
        assert.ok(!buttons()[1].pseudo.has('checked'));
        assert.strictEqual(buttons()[1].children[1].opacity, 0);
        assert.ok(buttons()[0].children[1].classes.has('empire-age-mark'));
    });

    test('tooltips carry the age names', () => {
        assert.deepStrictEqual(applet._buttons.map(b => b.tooltip.text), ['Dark Age', 'Feudal Age', 'Castle Age']);
    });

    test('left click switches workspace; other buttons are ignored', () => {
        buttons()[2].emit('button-release-event', click(3));
        assert.deepStrictEqual(env.wsManager.activations, []);
        buttons()[2].emit('button-release-event', click(1));
        assert.deepStrictEqual(env.wsManager.activations, [2]);
    });

    test('capsule follows the switch-workspace signal', () => {
        env.windowManager.emit('switch-workspace', 0, 2);
        assert.ok(buttons()[2].pseudo.has('checked'));
        assert.ok(!buttons()[0].pseudo.has('checked'));
    });

    test('mouse wheel moves one workspace, stops at the ends, ignores bursts', () => {
        env.wsManager.activations = [];
        applet.actor.emit('scroll-event', scroll(1, 1000));          // down at III: stays
        applet.actor.emit('scroll-event', scroll(0, 2000));          // up → II
        applet.actor.emit('scroll-event', scroll(0, 2050));          // too soon: ignored
        applet.actor.emit('scroll-event', scroll(0, 3000));          // up → I
        applet.actor.emit('scroll-event', scroll(0, 4000));          // up at I: stays
        applet.actor.emit('scroll-event', scroll(4, 5000));          // smooth: not handled
        assert.deepStrictEqual(env.wsManager.activations, [1, 0]);
    });

    test('renaming a workspace updates the tooltip', () => {
        env.setNames(['Dark', 'Feudal', 'Castle']);
        env.wmSettings.emit('changed::workspace-names');
        assert.strictEqual(applet._buttons[1].tooltip.text, 'Feudal');
        env.setNames(['Dark Age', 'Feudal Age', 'Castle Age']);
    });

    test('adding a workspace rebuilds once, in an idle callback', () => {
        env.wsManager.n_workspaces = 4;
        env.wsManager.emit('notify::n-workspaces');
        env.wsManager.emit('workspaces-reordered');
        assert.strictEqual(env.idle.filter(Boolean).length, 1);
        env.runIdle();
        assert.deepStrictEqual(labels(), ['I', 'II', 'III', 'IV']);
        env.wsManager.n_workspaces = 3;
        env.wsManager.emit('notify::n-workspaces');
        env.runIdle();
        assert.deepStrictEqual(labels(), ['I', 'II', 'III']);
    });

    test('panel edit mode makes the buttons non-reactive', () => {
        env.cinnamonSettings.values['panel-edit-mode'] = true;
        env.cinnamonSettings.emit('changed::panel-edit-mode');
        assert.ok(buttons().every(b => b.reactive === false));
        env.cinnamonSettings.values['panel-edit-mode'] = false;
        env.cinnamonSettings.emit('changed::panel-edit-mode');
        assert.ok(buttons().every(b => b.reactive === true));
    });

    test('64 px bar: capsule 60 px, numerals capped at 26 px', () => {
        applet.panel.height = 64;
        applet.on_panel_height_changed();
        env.runIdle();
        assert.strictEqual(buttons()[0].height, 60);
        assert.match(buttons()[0].children[0].style, /font-size: 26px/);
    });

    test('no timers', () => {
        assert.deepStrictEqual(env.timers, []);
    });

    test('removal disconnects every signal', () => {
        applet.on_applet_removed_from_panel();
        assert.strictEqual(env.windowManager.count('switch-workspace'), 0);
        assert.strictEqual(env.wsManager.count('notify::n-workspaces'), 0);
        assert.strictEqual(env.wmSettings.count('changed::workspace-names'), 0);
        assert.strictEqual(env.cinnamonSettings.count('changed::panel-edit-mode'), 0);
        assert.ok(applet.settings.finalized);
    });
}

// ───────────────────────────────────────────────────────────── Empire Power

console.log('Empire Power');
{
    const env = makeEnv();
    const mod = load('empire-power@empire-mist', env);
    const applet = mod.main({ uuid: 'empire-power@empire-mist', path: '/apps/empire-power' }, 0, 26, 9);
    const items = applet.menu.items;
    const labels = items.map(i => (i.separator ? '—' : i.label));

    test('menu: Lock · Sleep · Log Out… · — · Restart… · Shut Down…', () => {
        assert.deepStrictEqual(labels, ['Lock', 'Sleep', 'Log Out…', '—', 'Restart…', 'Shut Down…']);
    });

    test('symbolic ⏻ icon from the applet folder', () => {
        assert.strictEqual(applet.iconPath, '/apps/empire-power/icons/empire-power-symbolic.svg');
    });

    test('Lock → cinnamon-screensaver-command --lock', () => {
        items[0].activate();
        assert.deepStrictEqual(env.spawned.pop(), ['cinnamon-screensaver-command', '--lock']);
    });

    test('Log Out / Restart / Shut Down → cinnamon-session-quit (native confirmation)', () => {
        items[2].activate();
        items[4].activate();
        items[5].activate();
        assert.deepStrictEqual(env.spawned, [
            ['cinnamon-session-quit', '--logout'],
            ['cinnamon-session-quit', '--reboot'],
            ['cinnamon-session-quit', '--power-off'],
        ]);
    });

    test('Sleep → logind Suspend(interactive=true)', () => {
        items[1].activate();
        const call = env.dbusCalls.pop();
        assert.deepStrictEqual(call.slice(0, 4), ['org.freedesktop.login1', '/org/freedesktop/login1', 'org.freedesktop.login1.Manager', 'Suspend']);
        assert.strictEqual(call[4].type, '(b)');
        assert.deepStrictEqual(call[4].value, [true]);
    });

    test('opening the menu asks logind CanSuspend once; "no" hides Sleep', () => {
        env.dbusCalls.length = 0;
        applet.on_applet_clicked();
        assert.strictEqual(env.dbusCalls.length, 1);
        const call = env.dbusCalls[0];
        assert.strictEqual(call[3], 'CanSuspend');
        const callback = call[call.length - 1];
        callback({ call_finish: () => ({ deep_unpack: () => ['no'] }) }, null);
        assert.strictEqual(items[1].actor.visible, false);
        applet.on_applet_clicked();                 // close: no new call
        assert.strictEqual(env.dbusCalls.length, 1);
        applet.on_applet_clicked();                 // open again
        const cb2 = env.dbusCalls[1][env.dbusCalls[1].length - 1];
        cb2({ call_finish: () => ({ deep_unpack: () => ['yes'] }) }, null);
        assert.strictEqual(items[1].actor.visible, true);
    });

    test('lockdown keys hide Lock and Log Out', () => {
        applet._lockdown.v['disable-lock-screen'] = true;
        applet._lockdown.v['disable-log-out'] = true;
        applet.on_applet_clicked();
        applet.on_applet_clicked();
        assert.strictEqual(items[0].actor.visible, false);
        assert.strictEqual(items[2].actor.visible, false);
    });

    test('no timers', () => {
        assert.deepStrictEqual(env.timers, []);
    });

    test('removal disconnects the menu signal', () => {
        applet.on_applet_removed_from_panel();
        assert.strictEqual(applet.menu.count('open-state-changed'), 0);
        assert.ok(applet.menu.destroyed);
    });
}

console.log(`\n${passes} passed, ${failures} failed`);
process.exit(failures ? 1 : 0);
