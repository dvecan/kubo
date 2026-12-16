# Kubo

Kubo es una app de tareas para macOS que vive en un borde de la pantalla. Se abre al iniciar sesión como una pestaña pequeña; al hacer clic se despliega un panel con la semana de lunes a domingo y las tareas del día que elijas.

## Qué hace

- **Pestaña en el borde.** Arrástrala al borde izquierdo, derecho o inferior y a cualquier altura: al acercarla, el borde la atrae y se funde con él. Recuerda dónde la dejaste y muestra cuántas tareas te quedan hoy.
- **Semana de un vistazo.** Cada día marca con puntos las prioridades pendientes. Al elegir un día, la lista muestra solo sus tareas. «s/f» agrupa las tareas sin fecha.
- **Tareas completas.** Prioridad (alta, media, baja), día y hora opcionales, notas, notas de voz, enlaces y archivos adjuntos (se copian dentro de Kubo).
- **Proyectos y espacios.** Cada proyecto pertenece a Trabajo o a Personal y tiene su color e icono, que eliges en el filtro de proyectos. Filtra por espacio con un clic, busca entre decenas de proyectos (⌘P) y saca al borde de la pantalla los que más uses, cada uno con su pestaña.
- **Pestaña siempre a mano.** Al pasar por encima de una pestaña aparece «+» para crear una tarea al momento.
- **Historial.** «Tareas completadas», en el menú ⋯, las agrupa por día y por proyecto, con buscador.
- **Recordatorios.** Una notificación de macOS a la hora elegida, con las acciones «Completar» y «Posponer 10 min».
- **Hecha para macOS.** Modo claro, oscuro o el del sistema, y animaciones que respetan «Reducir movimiento» y «Reducir transparencia». El texto cumple el contraste WCAG 2.2 AA.
- **En tu idioma.** Castellano, català e inglés, según el idioma de macOS.

### Atajos

| Atajo | Acción |
|---|---|
| ⌘N | Nueva tarea |
| ⌘↩ | Guardar tarea |
| ⌘P | Filtrar por proyecto |
| ⌘T | Ir a hoy |
| Esc | Cerrar el formulario o el panel |

## Tus datos

Todo se guarda en tu Mac, en `~/Library/Application Support/Kubo`:

- `kubo.json`: tareas y proyectos.
- `Audio/`: notas de voz.
- `Files/`: archivos adjuntos.
- `Backups/`: una copia diaria de `kubo.json` (se guardan las últimas 7).

Esa carpeta está fuera de la app, así que reinstalar o actualizar Kubo no borra nada. Las versiones nuevas leen los datos de las anteriores. Si `kubo.json` se estropea, Kubo lo aparta y recupera la última copia buena.

«Borrar todo», en el menú ⋯, elimina tareas, proyectos, notas de voz y copias. Pide confirmación dos veces.

## Compilar

Necesitas macOS 14 o posterior y las herramientas de línea de comandos de Xcode (Swift 5.10 o posterior).

```bash
scripts/build-app.sh
```

Crea `build/Kubo.app`. Para instalarla en `~/Applications` y abrirla:

```bash
scripts/build-app.sh --install
```

La primera vez que se abre desde una carpeta de aplicaciones, Kubo se añade a los ítems de inicio de sesión. Puedes desactivarlo en el menú ⋯.

La app se firma en local (ad hoc). Para distribuirla a otras personas habría que firmarla con un Developer ID y notarizarla.

### Desarrollo

```bash
swift build
CONFIG=debug scripts/build-app.sh && build/Kubo.app/Contents/MacOS/Kubo --demo --open
```

- `--demo` usa datos de ejemplo en una carpeta temporal y no toca tus tareas ni tus recordatorios. `scripts/demo.sh` cierra tu Kubo, abre la instalada en modo demo y la vuelve a abrir al salir.
- `--open` abre el panel al arrancar.
- `--snapshots <carpeta>` (solo en debug) guarda capturas de cada pantalla en modo claro y oscuro, y cierra la app.

## Estructura

```
Sources/Kubo/
  App/        arranque, menú y coordinación de ventanas
  Model/      tareas, proyectos, calendario y guardado
  Windows/    pestaña del borde y panel
  Views/      vistas SwiftUI y colores del diseño
  Services/   notas de voz, recordatorios e inicio de sesión
Resources/    Info.plist y traducciones (es, ca, en)
Tests/        pruebas
scripts/      compilación del .app, icono y modo demo
```

## Licencia

[MIT](LICENSE)
