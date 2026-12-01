# Empire Cinnamon — Mist Edition

Dotfiles minimalistas para **Linux Mint 22.x + Cinnamon 6.x (X11)**, pensados para un PC de juego (Age of Empires II: DE, Steam, OBS).
Una sola barra arriba, fina y opaca, con la paleta "Mist" de [Empire Plasma](https://github.com/dani3lsamir/aoe-plasma). Nada se queda consumiendo CPU en segundo plano.

![Maqueta: la barra sobre un fondo de ejemplo](docs/preview.png)

![Maqueta con el calendario, el menú de apagado y un tooltip abiertos](docs/preview-popups.png)

![Maqueta: la barra sola, a doble tamaño](docs/preview-bar@2x.png)

> **Sobre las imágenes:** son una **maqueta renderizada** (`docs/mockup.html` → Playwright) con las medidas y colores del tema.
> **No son capturas de Cinnamon.** El fondo es el [wallpaper del tema](#wallpaper); los iconos de apps son de ejemplo, porque cada app muestra el suyo.
> Este repositorio se escribió y probó en un contenedor sin escritorio. Mira [Estado de verificación](#estado-de-verificación).

---

## Qué hace

Un panel horizontal arriba, de **26 px** (configurable de 24 a 64), 100 % opaco y sin bordes llamativos. Sustituye al panel inferior de Mint: el instalador lo pregunta antes y hace copia. De izquierda a derecha:

| Zona | Contenido | Componente |
|---|---|---|
| Izquierda | **Λ** en color niebla → menú de Mint | `menu@cinnamon.org` nativo con icono propio |
| | `I` `II` `III` en serif; el activo lleva una cápsula `#253846` y un subrayado de 10×2 px | **Empire Ages** (applet propio) |
| | Apps ancladas y abiertas con su icono original (18 px) | `grouped-window-list@cinnamon.org` nativo |
| Centro | `Tue Dec 1 · 1:38`, centrado en la pantalla; clic → calendario | `calendar@cinnamon.org` nativo con formato propio |
| Derecha | Bandeja (Steam, Discord, Bluetooth…) | `systray@` + `xapp-status@cinnamon.org` |
| | Teclado · red · volumen · batería (solo si hay) · notificaciones | applets nativos |
| | ⏻ al final de todo → Lock · Sleep · Log Out… · Restart… · Shut Down… | **Empire Power** (applet propio) |

Además:

- **Tema Cinnamon `Empire-Mist`**: barra, menús, calendario, tooltips, OSD, notificaciones, diálogos de fin de sesión y Alt+Tab. Menús y popups 100 % opacos, con radio de 5–6 px y sombra pequeña.
- **Tema GTK `Empire-Mist`** para las apps (Nemo, Xed, ajustes, GNOME Terminal…) y los **bordes de ventana**: mínimos, título centrado, botones `minimizar · maximizar · cerrar` a la derecha.
- **Efectos**: animaciones de ventanas, de escritorios, de menús y de diálogos desactivadas, igual que la animación de arranque y el fundido de las listas. El compositor sigue activo.
- **GNOME Terminal**: perfil `Empire Mist` (predeterminado), fondo opaco `#101820`, cursor fino, sin barra de desplazamiento. Usa la primera fuente instalada de esta lista: JetBrains Mono, Hack, Fira Code, Noto Sans Mono, DejaVu Sans Mono.
- **Prompt** para bash, zsh y fish: `Λ ~/proyectos ›`. Si el último comando falla: `Λ ~/proyectos ×127 ›`.
- **Escritorios**: exactamente tres, fijos (no dinámicos), llamados *Dark Age*, *Feudal Age* y *Castle Age*. Los nombres aparecen solo en los tooltips y en el OSD; la barra muestra `I II III`.

**No se tocan:** wallpaper (el del tema viene en el repo y se pone a mano, ver [Wallpaper](#wallpaper)), distribuciones de teclado, iconos de apps, fuentes del sistema, kernel, drivers, Steam, Proton, OBS, energía, arranque ni servicios. **No se instala ningún paquete.**

### Paleta "Mist"

| Token | Color | Uso |
|---|---|---|
| base | `#101820` | Barra, ventanas, cabeceras, menús, terminal |
| view | `#141F29` | Listas, vistas, entradas de texto |
| hover | `#1C2B36` | Hover en la barra y en los menús |
| slate | `#253846` | Selección, escritorio activo, elemento pulsado, app enfocada |
| mist | `#B8D5E0` | Texto e iconos (contraste 11,6:1 sobre la base) |
| mist-dim | `#86A0AC` | Texto inactivo, escritorios inactivos, apps abiertas sin foco |
| mist-bright | `#DCEBF1` | Texto seleccionado |

Los colores semánticos se mantienen, pero desaturados hacia la niebla: error `#C48888`, aviso `#CEB88C` y OK `#8AB6A0`. Lo mismo con los 16 colores ANSI del terminal, que son los de tu perfil de Konsole. Nada decorativo usa dorado, borgoña, morado ni neón.

---

## Lo que Cinnamon no permite tal cual (y qué se hizo)

| Pedido | Qué pasa en Cinnamon 6.x | Solución |
|---|---|---|
| `·` del reloj en color atenuado | El applet de reloj nativo pinta su etiqueta con `set_text()`, sin markup: todo el texto sale del mismo color. | Se usa el reloj **nativo**, así que el `·` sale en niebla como el resto. Para atenuarlo haría falta un applet de reloj propio. |
| Fecha en inglés aunque el sistema esté en español | El reloj nativo formatea con el `LC_TIME` de Cinnamon y no tiene opción de idioma. | Tu Mint está en inglés, así que sale en inglés. Si un día pasas el sistema a español, mira [Idioma](#idioma-de-la-fecha). |
| Subrayado "corto" bajo cada app | En St, un borde ocupa todo el ancho del botón. | La línea mide lo que el icono más 5 px por lado (28 px con iconos de 18 px), con 1 px de separación entre apps. |
| I II III | `workspace-switcher@cinnamon.org` solo muestra números arábigos o miniaturas. | Applet propio **Empire Ages**. |
| Un solo ⏻ con 5 acciones | `user@cinnamon.org` muestra tu avatar y no tiene Sleep ni Restart por separado. | Applet propio **Empire Power**, que usa solo acciones nativas. |
| Apps GTK 4 con libadwaita | Ignoran los temas GTK. | Se marca la preferencia oscura (`org.x.apps.portal color-scheme`), así que usan su estilo oscuro propio, no la paleta Mist. |

### Wallpaper

La barra y la paleta están pensadas para el bosque con niebla de `assets/wallpaper/empire-mist-forest.jpg` (2000×1333). El instalador **no** cambia tu fondo. Para ponerlo, cópialo fuera del repo, así sigue ahí aunque borres la carpeta:

```bash
mkdir -p ~/Pictures/Wallpapers && cp assets/wallpaper/empire-mist-forest.jpg ~/Pictures/Wallpapers/
```

```bash
gsettings set org.cinnamon.desktop.background picture-uri "file://$HOME/Pictures/Wallpapers/empire-mist-forest.jpg"
```

```bash
gsettings set org.cinnamon.desktop.background picture-options zoom
```

O con el ratón: *clic derecho en el escritorio → Change Desktop Background → +* y elige la imagen. En pantallas de más de 2000 px de ancho se verá algo escalada.

---

## Requisitos

Todo viene con una instalación normal de **Linux Mint 22.x Cinnamon**. No se instala nada.

| Necesario | Paquete Mint | Para qué |
|---|---|---|
| Cinnamon 6.2, 6.4 o 6.6 (Mint 22, 22.1, 22.2, 22.3), sesión X11 | `cinnamon` | Barra, applets, temas |
| Tema Mint-Y-Dark-Grey (o Mint-Y-Dark) y bordes Mint-Y | `mint-themes` | Base de los temas `Empire-Mist` |
| `gsettings`, `gdbus` | `libglib2.0-bin` | Leer y escribir ajustes, hablar con Cinnamon |
| `dconf` | `dconf-cli` | Copias de seguridad y restauración clave por clave |
| `python3` | `python3` | Editar los JSON de los applets y planificar la barra |
| Opcional: `gnome-terminal` | `gnome-terminal` | Perfil de terminal |
| Opcional: `fc-list`, `xrandr` | `fontconfig`, `x11-xserver-utils` | Elegir fuente monoespaciada; mostrar monitores |

En Wayland (experimental en Cinnamon) el instalador avisa y no reinicia Cinnamon. Cierra la sesión y vuelve a entrar.

---

## Instalación

```bash
git clone https://github.com/dani3lsamir/aoe-cinnamon.git empire-cinnamon
```

```bash
cd empire-cinnamon
```

```bash
./install.sh --dry-run
```

```bash
./install.sh
```

`--dry-run` solo detecta y enseña qué cambiaría. Sin opciones, el instalador sigue estos pasos:

1. **Detecta** la versión de Mint y de Cinnamon, si la sesión es X11 o Wayland, los monitores, los paneles y applets actuales, los escritorios, si hay batería y tu shell.
2. **Muestra** la lista completa de cambios, applet por applet, con el ID de instancia que usará cada uno.
3. **Pregunta** antes de aplicar. Además pregunta aparte antes de reemplazar tus paneles y antes de bajar de 4 escritorios a 3.
4. **Hace una copia de seguridad** en `~/.local/share/empire-cinnamon/backups/<fecha>/`:
   - `dconf dump` de `/org/cinnamon/`, del terminal y del portal;
   - el valor previo de **cada** clave que va a tocar;
   - `~/.config/cinnamon/spices` entero;
   - tus `.bashrc`, `.zshrc` y `config.fish`.

   La primera copia queda marcada como **original**. Si reinstalas, se le añaden solo las claves nuevas, con su valor de antes de Empire.
5. **Aplica** los cambios y reinicia Cinnamon por D-Bus (`org.Cinnamon.RestartCinnamon`). La pantalla parpadea un segundo; las ventanas no se cierran.
6. **Verifica** lo que un script puede comprobar: las claves escritas, los archivos y que Cinnamon está ejecutando los applets. Informa de cualquier fallo.

Reutiliza los **ID de instancia** de tus applets actuales, así que conservas tus apps ancladas y los ajustes del menú y del sonido.

Opciones:

```
--dry-run        detectar y previsualizar, sin cambios
-y, --yes        responder "sí" a todo (igualmente hace la copia)
--keep-panels    añadir la barra sin quitar los paneles actuales
--no-panel       sin barra ni applets: solo temas, efectos, terminal y prompt
--no-shell       no tocar bash/zsh/fish
--no-desktops    no cambiar el número ni los nombres de los escritorios
--thickness 26   alto de la barra en px (24–64); los iconos de apps miden el alto − 8 px
--help
```

Con `--keep-panels`:

- La barra se añade como un panel nuevo arriba. Falla si ya tienes un panel arriba en ese monitor.
- Los applets que Cinnamon solo admite una vez (bandeja, red, sonido, batería y notificaciones) **se mueven** a la barra.
- El menú, la lista de ventanas y el reloj se añaden como instancias nuevas. La lista nueva copia tus apps ancladas.

## Restaurar

```bash
./restore.sh
```

```bash
./restore.sh --list
```

```bash
./restore.sh --from 20261201-093000
```

Sin opciones, vuelve al estado anterior a la **primera** instalación. Qué hace:

- Cada clave de gsettings vuelve a su valor anterior, **una por una**. Si la clave no tenía valor propio, se resetea a la de fábrica. Los ajustes que cambiaste después en otras claves se quedan como estén.
- Los paneles, los applets y sus archivos de ajustes vuelven. Cinnamon borra el JSON de los applets que quitas de un panel; el restore los recupera de la copia.
- En los ajustes de applets que se cambiaron (icono del menú, formato del reloj), vuelven las claves tocadas. Si el resto del archivo no cambió, recupera también sus bytes exactos.
- De tus `.bashrc`, `.zshrc` y `config.fish` solo se quita el bloque marcado `# >>> empire-cinnamon prompt >>>`. Lo demás se queda, incluso lo que editaras después.
- Se borra **solo lo que instaló**: `~/.themes/Empire-Mist`, los dos applets, sus ajustes, el perfil de terminal y las carpetas que tuvo que crear, si quedan vacías.

Las copias de seguridad se conservan hasta que las borres tú.

---

## Por qué hay applets propios (y lo que cuestan)

Lo nativo tiene prioridad. Solo hay código propio donde Cinnamon no ofrece lo pedido:

| Applet | Por qué no basta el nativo | Coste en ejecución |
|---|---|---|
| **Empire Ages** (`empire-ages@empire-mist`) | El selector de escritorios nativo no tiene modo "números romanos con cápsula y subrayado". | **Sin temporizadores.** Solo señales: `switch-workspace` mueve la cápsula, `notify::n-workspaces` reconstruye los botones (una vez, en un idle), `changed::workspace-names` actualiza los tooltips. El clic y la rueda llaman a `workspace.activate()`. |
| **Empire Power** (`empire-power@empire-mist`) | `user@cinnamon.org` no tiene Sleep ni Restart, y muestra tu avatar. | **Nada hasta abrir el menú.** Al abrirlo, una llamada D-Bus asíncrona (`logind CanSuspend`) para ocultar Sleep si no está disponible. |

Acciones de Empire Power, todas nativas:

| Opción | Acción |
|---|---|
| Lock | `cinnamon-screensaver-command --lock` (igual que el applet de usuario) |
| Sleep | `org.freedesktop.login1.Manager.Suspend(true)`, la misma llamada que el diálogo de la sesión |
| Log Out…, Restart…, Shut Down… | `cinnamon-session-quit --logout`, `--reboot`, `--power-off`, con la confirmación nativa |

Si la política del sistema bloquea cerrar sesión o bloquear la pantalla (`org.cinnamon.desktop.lockdown`), esas opciones se ocultan.

El reloj es el nativo: su tic por minuto lo da `CinnamonDesktop.WallClock`, igual que con el reloj de Mint por defecto.

---

## Personalizar

### Tamaño

```bash
./install.sh --thickness 32
```

O en *clic derecho en la barra → Panel settings*. Los iconos de las apps miden el alto menos 8 px (26 → 18 px, 32 → 24 px) y los simbólicos el 62 % del alto, con un mínimo de 16 px. Los números romanos se adaptan solos: la cápsula ocupa el alto menos 2×2 px y la letra la mitad del alto, con un máximo de 26 px.

Ajustes de **Empire Ages**, en *clic derecho → Configure…*:

- **Font of the numerals**: por defecto `serif`. Deja el campo vacío para usar la fuente del panel.
- **Gap**: margen de la cápsula respecto al borde del panel, en px (por defecto 2).

### Formato de la fecha

*Clic derecho en el reloj → Configure… → Use a custom date format*. El instalador pone:

| Campo | Valor | Resultado |
|---|---|---|
| Date format | `%a %b %-e · %-l:%M` | `Tue Dec 1 · 1:38` |
| Date format for tooltip | `%A, %B %-e, %Y` | `Tuesday, December 1, 2026` |

Otros ejemplos: `%-l:%M` (solo la hora), `%a %-e · %H:%M` (24 h), `%-l:%M %p` (con AM/PM). La referencia está en el botón *Show information on date format syntax* del mismo diálogo.

### Idioma de la fecha

El reloj nativo escribe los nombres de días y meses en el idioma de **formatos** del sistema. Si cambias el sistema a español pero quieres la fecha en inglés: *Preferencias → Idiomas → Región: English (United States)*, sin tocar el idioma de la interfaz. Eso afecta a los formatos de fecha de todas las apps. La alternativa sería un applet de reloj propio que formatee siempre en inglés: un applet más que mantener.

### Colores

Los colores están en:

- `theme/Empire-Mist/cinnamon/cinnamon.css`: la barra y los menús.
- `theme/Empire-Mist/gtk-3.0/gtk.css`: apps y bordes. Las variables `wm_*` colorean los bordes de las ventanas.
- `applets/empire-ages@empire-mist/stylesheet.css`: la cápsula y el subrayado.

Después de editar, vuelve a ejecutar `./install.sh`.

---

## Rendimiento

- No se instala nada que se quede ejecutándose: ni barras externas, ni Conky, ni scripts en bucle, ni servicios.
- Ningún applet propio sondea. Las pruebas comprueban que el código no llama a `timeout_add`, `setTimeout` ni `setInterval`.
- El compositor queda como estaba. Solo se apagan las animaciones (`desktop-effects-*`, `startup-animation`, `enable-vfade`). Con `desktop-effects-workspace=false`, Cinnamon desactiva todas sus animaciones de St.
- El calendario nativo conserva tu opción **Show calendar events**. Si no usas calendarios de GNOME/Evolution, puedes apagarla en *Configure…*: así no se arranca `cinnamon-calendar-server`.
- **No prometo más FPS.** Quitar animaciones reduce trabajo del escritorio, pero no he medido diferencias en juegos. Si quieres datos, compara con MangoHud antes y después.

---

## Estado de verificación

**Comprobado aquí**, en un contenedor Ubuntu 24.04 sin escritorio (la misma base que Mint 22: GLib 2.80, GTK 3.24.41, GTK 4.14, dconf 0.40). Para repetirlo: `tests/run-tests.sh`. Resultado: **103/103 correctas**.

- **shellcheck 0.9** sin avisos en `install.sh`, `restore.sh`, `lib/common.sh`, el prompt de bash y el runner de pruebas.
- **Sintaxis JS** de los applets con SpiderMonkey (gjs 1.80, el mismo motor que el `cjs` de Cinnamon) y con Node. JSON y Python válidos.
- **CSS de GTK 3 y GTK 4** analizado con el parser real de GTK: 0 errores. También importando el `gtk-dark.css` de Mint-Y-Dark de mint-themes 2.3.8.
- **Comportamiento de los applets** (23 pruebas) con la API de Cinnamon simulada:
  - `I`…`XXXVI`; con 3 escritorios, `I II III`.
  - La cápsula sigue a `switch-workspace`. El clic izquierdo cambia de escritorio y los otros botones no.
  - La rueda avanza de uno en uno, se para en los extremos e ignora ráfagas.
  - Los tooltips cambian al renombrar escritorios. Añadir un escritorio reconstruye una sola vez. En modo edición del panel, los botones dejan pasar el arrastre.
  - Tamaños a 26 y 64 px.
  - El menú ⏻ tiene las 5 entradas en orden y cada una lanza el comando o la llamada D-Bus correcta. Sleep se oculta si logind dice "no". Se respetan las claves de lockdown.
  - Ningún temporizador. Al quitar el applet, se desconectan todas las señales.
- **Planificador de la barra:**
  - Con el panel por defecto de Mint 22 da el orden exacto, reutiliza los ID (pins incluidos) y pone la batería solo si hay.
  - `--keep-panels` mueve los applets de instancia única y rechaza un segundo panel arriba.
  - Reinstalar conserva las instancias.
- **Ciclo completo** *instalar → reinstalar → restaurar* en un HOME temporal:
  - Entorno: **gsettings y dconf reales** sobre un bus de sesión aislado. Esquemas con las claves que se tocan, copiadas de Cinnamon 6.6, cinnamon-desktop 6.4, muffin 6.4, xapp y GNOME Terminal 3.52; todas existen también en Cinnamon 6.2 y 6.4.
  - Un **`org.Cinnamon` falso** que imita a Cinnamon: borra el JSON de los applets que salen del panel y crea el de los que entran.
  - `--dry-run` no cambia ni un byte ni una clave.
  - La instalación pasa todas sus verificaciones y reinicia Cinnamon una vez.
  - El menú, el reloj y los pins quedan como deben. La fuente del terminal es la primera instalada de la lista. El compositor no se toca.
  - La reinstalación no modifica la copia original.
  - **Tras restaurar, el HOME queda idéntico byte a byte y `dconf dump /` idéntico.** Probado en cinco escenarios: normal, Cinnamon parado, `--keep-panels --no-shell --no-desktops`, con batería y `--no-panel`.
- El formato del reloj, evaluado con GLib 2.80: `Tue Dec 1 · 1:38` y `Tuesday, December 1, 2026`.
- **Prompts** en bash 5.2, zsh 5.9 y fish 3.7, con y sin código de error.
- Las APIs usadas se revisaron contra el **código fuente** de Cinnamon 6.2.9, 6.4.8 y 6.6.7, cinnamon-session y mint-themes 2.3.8:
  - formato de `enabled-applets` y `panels-enabled`, zonas, centrado, carga de `stylesheet.css`;
  - semilla y actualización de los JSON de applets, `max-instances`;
  - `RestartCinnamon`, `GetRunningXletUUIDs`, `@import` en St;
  - bordes Mint-Y con `gtk:custom(wm_*)`, `desktop-effects-workspace`.

**No se pudo probar sin un Cinnamon real:**

- Que St (el motor CSS de Cinnamon) acepte `cinnamon.css` y lo pinte como en la maqueta. Aquí no hay parser de St; solo se comprobó la estructura del CSS.
- Que los applets carguen y funcionen dentro de Cinnamon: widgets St reales, tooltips, menús, tamaño en el panel.
- El aspecto real de la barra: alto efectivo, centrado del reloj, tamaños de iconos, línea de las apps.
- Que el menú aplique el icono Λ y el reloj el formato tras el reinicio.
- Que Muffin coja los colores `wm_*` del tema GTK para los bordes, y cómo queda el tema GTK sobre el Mint-Y-Dark-**Grey** compilado. Aquí solo estaba el fuente de Mint-Y-Dark.
- `cinnamon-session-quit`, la suspensión por logind y el bloqueo de pantalla.
- `RestartCinnamon` en un escritorio real, en multimonitor, en HiDPI y en Wayland.
- El perfil en un GNOME Terminal real.
- Rendimiento: no hay mediciones.

### Checklist para comprobar en tu PC

Ningún script puede ver esto. Marca cada punto:

- [ ] La barra está **arriba**, mide 26 px, es completamente opaca y sin bordes llamativos; el panel inferior ya no está.
- [ ] **Λ** en color niebla abre el menú de Mint.
- [ ] `I II III` en serif: la cápsula y el subrayado siguen al escritorio activo; el clic y la rueda cambian de escritorio; el tooltip dice *Dark Age* / *Feudal Age* / *Castle Age*.
- [ ] El OSD al cambiar de escritorio muestra el nombre de la edad.
- [ ] Las apps muestran **su** icono a 18 px; la enfocada lleva fondo slate y línea niebla, y las abiertas una línea atenuada. Anclar y desanclar funciona, y tus apps ancladas siguen ahí.
- [ ] El reloj dice `Tue Dec 1 · 1:38` **centrado en la pantalla**; el tooltip, `Tuesday, December 1, 2026`; el clic abre el calendario.
- [ ] La bandeja muestra Steam, Discord y similares; teclado, red, volumen y batería (si hay) funcionan; las notificaciones se abren.
- [ ] ⏻ está al final de todo: Lock bloquea, Sleep suspende, y Log Out… / Restart… / Shut Down… **preguntan antes**.
- [ ] Menús, calendario, tooltips, notificaciones y OSD son opacos, con esquinas de 5–6 px y la paleta Mist.
- [ ] Ventanas: bordes discretos, título centrado, botones minimizar · maximizar · cerrar a la derecha.
- [ ] Nemo, Xed y los ajustes usan la paleta Mist; la selección es slate.
- [ ] GNOME Terminal abre con el perfil *Empire Mist* (fondo `#101820`, fuente de la lista) y el prompt `Λ ~/dir ›`, con `×N` tras un error.
- [ ] No hay iconos cortados ni desalineados.
- [ ] Steam, AoE II: DE y OBS (captura de pantalla y de juego) funcionan igual que antes.
- [ ] `./restore.sh` devuelve tu escritorio anterior.

Si algo falla, guarda la salida de `./install.sh` y de `grep -i empire ~/.xsession-errors`. En Cinnamon, *Super+L* abre Looking Glass, cuya pestaña *Log* muestra los errores de los applets.

---

## Estructura

```
empire-cinnamon/
├── install.sh                      detección → vista previa → copia → aplicar → recargar → verificar
├── restore.sh                      deshace todo, clave por clave
├── lib/
│   ├── common.sh                   salida, gsettings/dconf con registro, manifiesto, D-Bus de Cinnamon
│   ├── layout.py                   planifica enabled-applets/panels-enabled reutilizando instancias
│   └── spices.py                   lee/edita los JSON de ajustes de los applets
├── applets/
│   ├── empire-ages@empire-mist/    I II III
│   └── empire-power@empire-mist/   ⏻
├── theme/Empire-Mist/              cinnamon/, gtk-3.0/, gtk-4.0/ (capas sobre Mint-Y-Dark-Grey)
├── assets/
│   ├── icons/empire-lambda-symbolic.svg    logo Λ del menú
│   └── wallpaper/empire-mist-forest.jpg    fondo del tema (se pone a mano)
├── config/shell/                   prompt.bash · prompt.zsh · prompt.fish
├── tests/                          run-tests.sh, pruebas de applets, Cinnamon falso, esquema de prueba
└── docs/                           maqueta HTML, script de render y PNG
```

Dónde se instala: `~/.themes/Empire-Mist`, `~/.local/share/cinnamon/applets/empire-*@empire-mist` y `~/.local/share/empire-cinnamon/` (icono, prompts y copias de seguridad).

## Licencia

MIT. Consulta [LICENSE](LICENSE).

El wallpaper `assets/wallpaper/empire-mist-forest.jpg` **no** está cubierto por la licencia MIT: es una fotografía de terceros y conserva los derechos de su autor.

`tests/fixtures/empire-test.gschema.xml` reproduce definiciones de claves de Cinnamon, cinnamon-desktop, muffin, xapp y GNOME Terminal (GPL-2.0-or-later). Solo se usa para ejecutar las pruebas y conserva la licencia de origen.
