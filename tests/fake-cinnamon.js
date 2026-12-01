// Fake org.Cinnamon service for the test-suite (gjs). NOT used on a real system.
//
// Implements the bits of Cinnamon's D-Bus API that install.sh/restore.sh use,
// and imitates two real side effects of 'enabled-applets' changing:
//  - Cinnamon deletes the settings file of every multi-instance applet taken
//    off a panel (js/ui/appletManager.js → removeAppletFromPanels(deleteConfig));
//  - loading an applet that has a settings-schema.json creates
//    ~/.config/cinnamon/spices/<uuid>/<id>.json (js/ui/settings.js).
//
// Usage: gjs fake-cinnamon.js LOGFILE SYSTEM_APPLET_DIR USER_APPLET_DIR SPICES_DIR

const { Gio, GLib } = imports.gi;

const [logFile, systemApplets, userApplets, spicesDir] = ARGV;

const IFACE = `
<node>
  <interface name="org.Cinnamon">
    <method name="RestartCinnamon"><arg type="b" direction="in" name="show_osd"/></method>
    <method name="ReloadTheme"/>
    <method name="ReloadXlet">
      <arg type="s" direction="in" name="uuid"/><arg type="s" direction="in" name="type"/>
    </method>
    <method name="GetRunningXletUUIDs">
      <arg type="s" direction="in"/><arg type="as" direction="out"/>
    </method>
    <property name="CinnamonVersion" type="s" access="read"/>
  </interface>
</node>`;

function log(line) {
    let f = Gio.File.new_for_path(logFile);
    let stream = f.append_to(Gio.FileCreateFlags.NONE, null);
    stream.write_all(new TextEncoder().encode(line + '\n'), null);
    stream.close(null);
}

const settings = new Gio.Settings({ schema_id: 'org.cinnamon' });

function appletDir(uuid) {
    for (let base of [userApplets, systemApplets]) {
        let dir = Gio.File.new_for_path(`${base}/${uuid}`);
        if (dir.get_child('metadata.json').query_exists(null))
            return dir;
    }
    return null;
}

function maxInstances(uuid) {
    let dir = appletDir(uuid);
    if (!dir)
        return 1;
    try {
        let [, bytes] = dir.get_child('metadata.json').load_contents(null);
        let meta = JSON.parse(new TextDecoder().decode(bytes));
        return meta['max-instances'] !== undefined ? parseInt(meta['max-instances']) : 1;
    } catch (e) {
        return 1;
    }
}

function definitions() {
    return settings.get_strv('enabled-applets')
        .map(raw => raw.split(':'))
        .filter(p => p.length >= 5)
        .map(p => ({ key: `${p[3]}:${p[4]}`, location: `${p[0]}:${p[1]}:${p[2]}`, uuid: p[3].replace('!', ''), id: p[4] }));
}

function ensureSettings() {
    for (let d of definitions()) {
        let dir = appletDir(d.uuid);
        if (!dir || !dir.get_child('settings-schema.json').query_exists(null))
            continue;
        let file = Gio.File.new_for_path(`${spicesDir}/${d.uuid}/${d.id}.json`);
        if (file.query_exists(null))
            continue;
        let [, bytes] = dir.get_child('settings-schema.json').load_contents(null);
        let data = JSON.parse(new TextDecoder().decode(bytes));
        for (let key in data)
            if ('default' in data[key])
                data[key].value = data[key].default;
        data.__md5__ = 'fake';
        GLib.mkdir_with_parents(file.get_parent().get_path(), 0o755);
        file.replace_contents(new TextEncoder().encode(JSON.stringify(data, null, 4)), null, false,
            Gio.FileCreateFlags.NONE, null);
        log(`created-config ${d.uuid}/${d.id}`);
    }
}

let current = definitions();
ensureSettings();

settings.connect('changed::enabled-applets', () => {
    let next = definitions();
    let nextKeys = new Set(next.map(d => d.key));
    for (let d of current) {
        if (nextKeys.has(d.key))
            continue;                                   // moved or unchanged: kept
        if (maxInstances(d.uuid) === 1)
            continue;                                   // Cinnamon keeps these files
        let file = Gio.File.new_for_path(`${spicesDir}/${d.uuid}/${d.id}.json`);
        if (file.query_exists(null)) {
            file.delete(null);
            log(`deleted-config ${d.uuid}/${d.id}`);
        }
    }
    current = next;
    ensureSettings();
});

const impl = {
    RestartCinnamon(showOsd) { log(`RestartCinnamon ${showOsd}`); },
    ReloadTheme() { log('ReloadTheme'); },
    ReloadXlet(uuid, type) { log(`ReloadXlet ${uuid} ${type}`); },
    GetRunningXletUUIDs(type) {
        if (type !== 'applet')
            return [];
        let seen = new Set();
        for (let d of definitions())
            if (appletDir(d.uuid))
                seen.add(d.uuid);
        return [...seen];
    },
    get CinnamonVersion() { return '6.4.8'; },
};

const exported = Gio.DBusExportedObject.wrapJSObject(IFACE, impl);
exported.export(Gio.DBus.session, '/org/Cinnamon');
Gio.bus_own_name_on_connection(Gio.DBus.session, 'org.Cinnamon', Gio.BusNameOwnerFlags.NONE,
    () => log('ready'), () => log('name-lost'));

new GLib.MainLoop(null, false).run();
