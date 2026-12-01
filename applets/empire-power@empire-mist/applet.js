// Empire Power — one ⏻ icon with Lock · Sleep · Log Out… · Restart… · Shut Down…
// Part of Empire Cinnamon — Mist Edition. MIT licence.
//
// Only native actions are used:
//   Lock        cinnamon-screensaver-command --lock      (same as the user applet)
//   Sleep       logind Suspend(interactive) over D-Bus   (same call the session dialog makes)
//   Log Out…    cinnamon-session-quit --logout           (native confirmation dialog)
//   Restart…    cinnamon-session-quit --reboot           (native confirmation dialog)
//   Shut Down…  cinnamon-session-quit --power-off        (native confirmation dialog)
//
// Cost at run time: nothing until the menu is opened. No timers. One async
// D-Bus call (logind CanSuspend) each time the menu opens.

const Applet = imports.ui.applet;
const PopupMenu = imports.ui.popupMenu;
const Util = imports.misc.util;
const Gio = imports.gi.Gio;
const GLib = imports.gi.GLib;

const LOGIND_BUS = 'org.freedesktop.login1';
const LOGIND_PATH = '/org/freedesktop/login1';
const LOGIND_IFACE = 'org.freedesktop.login1.Manager';

class EmpirePowerApplet extends Applet.IconApplet {
    constructor(metadata, orientation, panelHeight, instanceId) {
        super(orientation, panelHeight, instanceId);
        this.setAllowedLayout(Applet.AllowedLayout.BOTH);

        this.set_applet_icon_symbolic_path(`${metadata.path}/icons/empire-power-symbolic.svg`);
        this.set_applet_tooltip('Power');

        this._lockdown = new Gio.Settings({ schema_id: 'org.cinnamon.desktop.lockdown' });

        this.menuManager = new PopupMenu.PopupMenuManager(this);
        this.menu = new Applet.AppletPopupMenu(this, orientation);
        this.menu.actor.add_style_class_name('empire-power-menu');
        this.menuManager.addMenu(this.menu);

        this._lockItem = this._addItem('Lock', () => this._lock());
        this._sleepItem = this._addItem('Sleep', () => this._suspend());
        this._logoutItem = this._addItem('Log Out…', () => this._sessionQuit('--logout'));
        this.menu.addMenuItem(new PopupMenu.PopupSeparatorMenuItem());
        this._addItem('Restart…', () => this._sessionQuit('--reboot'));
        this._addItem('Shut Down…', () => this._sessionQuit('--power-off'));

        this._menuOpenId = this.menu.connect('open-state-changed', (menu, open) => {
            if (open)
                this._refresh();
        });
    }

    _addItem(label, callback) {
        let item = new PopupMenu.PopupMenuItem(label);
        item.connect('activate', callback);
        this.menu.addMenuItem(item);
        return item;
    }

    on_applet_clicked() {
        this.menu.toggle();
    }

    // Respect the lockdown keys and hide Sleep when logind says it is not possible.
    _refresh() {
        this._lockItem.actor.visible = !this._lockdown.get_boolean('disable-lock-screen');
        this._logoutItem.actor.visible = !this._lockdown.get_boolean('disable-log-out');

        Gio.DBus.system.call(LOGIND_BUS, LOGIND_PATH, LOGIND_IFACE, 'CanSuspend',
            null, new GLib.VariantType('(s)'), Gio.DBusCallFlags.NONE, -1, null,
            (conn, res) => {
                try {
                    let [answer] = conn.call_finish(res).deep_unpack();
                    this._sleepItem.actor.visible = (answer === 'yes' || answer === 'challenge');
                } catch (e) {
                    this._sleepItem.actor.visible = false;
                }
            });
    }

    _lock() {
        if (GLib.find_program_in_path('cinnamon-screensaver-command'))
            Util.spawn(['cinnamon-screensaver-command', '--lock']);
        else
            Util.spawn(['xdg-screensaver', 'lock']);
    }

    _suspend() {
        // interactive=true lets polkit ask for a password if the policy requires it.
        Gio.DBus.system.call(LOGIND_BUS, LOGIND_PATH, LOGIND_IFACE, 'Suspend',
            new GLib.Variant('(b)', [true]), null, Gio.DBusCallFlags.NONE, -1, null,
            (conn, res) => {
                try {
                    conn.call_finish(res);
                } catch (e) {
                    global.logError(`[empire-power] Suspend failed: ${e.message}`);
                }
            });
    }

    _sessionQuit(flag) {
        Util.spawn(['cinnamon-session-quit', flag]);
    }

    on_applet_removed_from_panel() {
        if (this._menuOpenId) {
            this.menu.disconnect(this._menuOpenId);
            this._menuOpenId = 0;
        }
        this.menu.destroy();
    }
}

function main(metadata, orientation, panelHeight, instanceId) {
    return new EmpirePowerApplet(metadata, orientation, panelHeight, instanceId);
}
