// Parse GTK CSS files with the real GTK parser (gjs). Exit 1 on any error.
//   gjs tests/gtkcss-check.js 3.0|4.0 FILE…   (needs a display: use xvfb-run)
const ver = ARGV[0];
imports.gi.versions.Gtk = ver;
const { Gtk } = imports.gi;
if (ver === '3.0')
    Gtk.init(null);
else
    Gtk.init();
let errors = 0;
for (const path of ARGV.slice(1)) {
    const provider = new Gtk.CssProvider();
    provider.connect('parsing-error', (p, section, err) => {
        const line = ver === '3.0' ? section.get_start_line() + 1 : section.get_start_location().lines + 1;
        print(`${path}:${line}: ${err.message}`);
        errors++;
    });
    try {
        provider.load_from_path(path);
    } catch (e) {
        errors++;
    }
}
print(`${errors} error(s)`);
imports.system.exit(errors ? 1 : 0);
