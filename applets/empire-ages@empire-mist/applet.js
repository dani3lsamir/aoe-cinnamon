// Empire Ages — workspace switcher with Roman numerals (I II III …).
// Part of Empire Cinnamon — Mist Edition. MIT licence.
//
// Cost at run time: no timers, no polling. Everything is driven by signals:
//   global.window_manager      'switch-workspace'                  -> move the capsule
//   global.workspace_manager   'notify::n-workspaces',
//                              'workspaces-reordered'              -> rebuild buttons
//   Main.wmSettings            'changed::workspace-names'          -> tooltips
//   global.settings            'changed::panel-edit-mode'          -> let the panel drag us
// Layout work is deferred to one idle callback when something changes.

const Applet = imports.ui.applet;
const Main = imports.ui.main;
const Tooltips = imports.ui.tooltips;
const SignalManager = imports.misc.signalManager;
const Settings = imports.ui.settings;
const Mainloop = imports.mainloop;
const St = imports.gi.St;
const Clutter = imports.gi.Clutter;
const Pango = imports.gi.Pango;

const NUMERALS = [
    [1000, 'M'], [900, 'CM'], [500, 'D'], [400, 'CD'], [100, 'C'], [90, 'XC'],
    [50, 'L'], [40, 'XL'], [10, 'X'], [9, 'IX'], [5, 'V'], [4, 'IV'], [1, 'I']
];

// Ignore wheel events closer than this (touchpads and free-spinning wheels).
const MIN_SCROLL_INTERVAL_MS = 180;

function toRoman(n) {
    let out = '';
    for (let [value, glyph] of NUMERALS) {
        while (n >= value) {
            out += glyph;
            n -= value;
        }
    }
    return out;
}

class AgeButton {
    constructor(applet, index) {
        this.applet = applet;
        this.index = index;

        // The capsule. Its height is set by the applet (panel height − 2×margin).
        this.actor = new St.BoxLayout({
            style_class: 'empire-age',
            vertical: true,
            reactive: !global.settings.get_boolean('panel-edit-mode'),
            track_hover: true,
            y_align: Clutter.ActorAlign.CENTER
        });

        this.label = new St.Label({
            style_class: 'empire-age-label',
            text: toRoman(index + 1),
            x_align: Clutter.ActorAlign.CENTER,
            y_align: Clutter.ActorAlign.CENTER,
            x_expand: true,
            y_expand: true
        });
        this.label.clutter_text.ellipsize = Pango.EllipsizeMode.NONE;

        // The short underline (10×2 px), only visible on the active age.
        this.mark = new St.Widget({
            style_class: 'empire-age-mark',
            x_align: Clutter.ActorAlign.CENTER,
            y_align: Clutter.ActorAlign.END
        });

        this.actor.add_child(this.label);
        this.actor.add_child(this.mark);

        this.actor.connect('button-release-event', (actor, event) => this._onRelease(event));

        // PanelItemTooltip needs an object with an `actor`; show it under the bar.
        this.tooltip = new Tooltips.PanelItemTooltip(this, Main.getWorkspaceName(index), applet.orientation);
    }

    _onRelease(event) {
        if (event.get_button() !== 1)
            return Clutter.EVENT_PROPAGATE;
        this.applet.activate(this.index);
        return Clutter.EVENT_STOP;
    }

    setActive(active) {
        if (active) {
            this.actor.add_style_pseudo_class('checked');
            this.mark.opacity = 255;
        } else {
            this.actor.remove_style_pseudo_class('checked');
            this.mark.opacity = 0;
        }
    }

    setReactive(reactive) {
        this.actor.reactive = reactive;
    }

    updateName() {
        this.tooltip.set_text(Main.getWorkspaceName(this.index));
    }

    applySize(capsuleHeight, fontPx) {
        this.actor.set_height(capsuleHeight);
        this.actor.style = `min-width: ${Math.max(capsuleHeight + 4, 22)}px;`;
        this.label.style = `font-size: ${fontPx}px;`;
    }

    destroy() {
        this.tooltip.destroy();
        this.actor.destroy();
    }
}

class EmpireAgesApplet extends Applet.Applet {
    constructor(metadata, orientation, panelHeight, instanceId) {
        super(orientation, panelHeight, instanceId);
        this.setAllowedLayout(Applet.AllowedLayout.HORIZONTAL);

        this.orientation = orientation;
        this._fallbackHeight = panelHeight;
        this._buttons = [];
        this._rebuildQueued = 0;
        this._lastScroll = 0;

        this.actor.add_style_class_name('empire-ages');

        this.settings = new Settings.AppletSettings(this, metadata.uuid, instanceId);
        this.settings.bind('font-family', 'fontFamily', () => this._queueRebuild());
        this.settings.bind('margin', 'margin', () => this._queueRebuild());

        this._signals = new SignalManager.SignalManager(null);
        this._signals.connect(global.window_manager, 'switch-workspace', this._onSwitch, this);
        this._signals.connect(global.workspace_manager, 'notify::n-workspaces', this._queueRebuild, this);
        this._signals.connect(global.workspace_manager, 'workspaces-reordered', this._queueRebuild, this);
        // connect_after so Main has already refreshed its copy of the names.
        this._signals.connect_after(Main.wmSettings, 'changed::workspace-names', this._onNamesChanged, this);
        this._signals.connect(global.settings, 'changed::panel-edit-mode', this._onEditMode, this);
        this._signals.connect(this.actor, 'scroll-event', this._onScroll, this);

        this._rebuild();
    }

    // ---------------------------------------------------------------- actions

    activate(index) {
        let ws = global.workspace_manager.get_workspace_by_index(index);
        if (ws && index !== global.workspace_manager.get_active_workspace_index())
            ws.activate(global.get_current_time());
    }

    _onScroll(actor, event) {
        let direction = event.get_scroll_direction();
        let step = 0;
        if (direction === Clutter.ScrollDirection.UP || direction === Clutter.ScrollDirection.LEFT)
            step = -1;
        else if (direction === Clutter.ScrollDirection.DOWN || direction === Clutter.ScrollDirection.RIGHT)
            step = 1;
        else
            return Clutter.EVENT_PROPAGATE;

        let now = event.get_time();
        if (now - this._lastScroll < MIN_SCROLL_INTERVAL_MS)
            return Clutter.EVENT_STOP;
        this._lastScroll = now;

        let n = global.workspace_manager.n_workspaces;
        let target = global.workspace_manager.get_active_workspace_index() + step;
        if (target >= 0 && target < n)
            this.activate(target);
        return Clutter.EVENT_STOP;
    }

    // ---------------------------------------------------------------- signals

    _onSwitch() {
        let active = global.workspace_manager.get_active_workspace_index();
        this._buttons.forEach((b, i) => b.setActive(i === active));
    }

    _onNamesChanged() {
        this._buttons.forEach(b => b.updateName());
    }

    _onEditMode() {
        let reactive = !global.settings.get_boolean('panel-edit-mode');
        this._buttons.forEach(b => b.setReactive(reactive));
    }

    on_panel_height_changed() {
        this._queueRebuild();
    }

    on_orientation_changed(orientation) {
        this.orientation = orientation;
        this._queueRebuild();
    }

    // ----------------------------------------------------------------- layout

    _queueRebuild() {
        if (this._rebuildQueued)
            return;
        this._rebuildQueued = Mainloop.idle_add(() => {
            this._rebuildQueued = 0;
            this._rebuild();
            return false;
        });
    }

    _rebuild() {
        this._buttons.forEach(b => b.destroy());
        this._buttons = [];

        // panel.height is in device pixels; St lengths are in logical pixels.
        let scale = global.ui_scale || 1;
        let panelPx = Math.round((this.panel ? this.panel.height : this._fallbackHeight) / scale);
        let margin = Math.max(0, Math.min(8, this.margin | 0));
        let capsule = Math.max(14, panelPx - 2 * margin);
        let fontPx = Math.max(11, Math.min(26, Math.round(panelPx * 0.5)));

        this.actor.style = this.fontFamily ? `font-family: ${this.fontFamily};` : null;

        let n = global.workspace_manager.n_workspaces;
        for (let i = 0; i < n; i++) {
            let button = new AgeButton(this, i);
            button.applySize(capsule, fontPx);
            this.actor.add(button.actor, { y_align: St.Align.MIDDLE, y_fill: false });
            this._buttons.push(button);
        }
        this._onSwitch();
    }

    on_applet_removed_from_panel() {
        if (this._rebuildQueued) {
            Mainloop.source_remove(this._rebuildQueued);
            this._rebuildQueued = 0;
        }
        this._signals.disconnectAllSignals();
        this.settings.finalize();
        this._buttons.forEach(b => b.destroy());
        this._buttons = [];
    }
}

function main(metadata, orientation, panelHeight, instanceId) {
    return new EmpireAgesApplet(metadata, orientation, panelHeight, instanceId);
}
