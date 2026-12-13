# BarBox Menús 1.2.1 para Apple Silicon

Este parche intenta quitar de la barra superior el duplicado de Logitech G HUB y de los demás iconos guardados. La caja, los accesos y sus preferencias usan el mismo identificador que BarBox Menús 1.2. La edición estándar sigue siendo independiente.

## Empezar

1. Sal de la versión anterior con clic derecho en la carpeta de la barra y **Salir de BarBox**. Evita abrir las dos versiones a la vez.
2. Descomprime **BarBox-Menus-1.2.1.zip** y abre **BarBox-Menus.app** desde la ubicación donde quieras conservarla. El ejecutable es arm64, requiere macOS 13 o posterior y usa Liquid Glass desde macOS 26.
3. Deja G HUB abierto. Si ya estaba guardado en la edición Menús, BarBox lo buscará al arrancar. Si falta, pulsa **+ → Añadir extensiones… → Barra de menús** y elige su icono.
4. Si macOS vuelve a pedir Accesibilidad al cambiar de versión, tú decides si autorizas esta copia. Sin autorización siguen disponibles la caja y los enlaces a Ajustes. La firma es local ad hoc, sin notarización de Apple. Puedes compilar la app en tu Mac siguiendo las instrucciones del final.

## Ocultar y devolver los iconos

- **Ocultar iconos guardados** viene activado en el menú de clic derecho de BarBox. Desmárcalo para recuperar los iconos y desactivar la ocultación. La elección se conserva.
- BarBox identifica los menús guardados y los iconos de apps de terceros enlazadas en la raíz de la caja, incluidos sus componentes internos identificables. Los accesos a Ajustes, por ejemplo el enlace a Wi-Fi, jamás seleccionan un icono de estado. Los alias de apps conservan el original y su ubicación en el Dock.
- Si tiene acceso, BarBox recuerda los iconos vecinos e intenta un breve arrastre horizontal con ⌘. Puede que veas moverse el puntero. Una línea temporal separa esos iconos de los demás. BarBox intenta ocultar la sección solo si identifica sus elementos y comprueba después qué ventanas de estado siguen visibles.
- Para usar G HUB, pulsa su icono en **Extensiones**. La sección reaparece temporalmente para que se abra el menú original. Al cabo de unos segundos BarBox vuelve a comprobar si puede ocultarla.
- Si G HUB sigue arriba, prueba **clic derecho en BarBox → Reintentar ocultar iconos**. Si aparece la línea vertical en la barra superior, mantén pulsada **⌘**, arrastra el icono horizontalmente a la izquierda de la línea, suelta y haz clic en la línea. Mantén el puntero en la barra durante el arrastre.
- **Quitar acceso** devuelve el icono si ninguna otra entrada lo sigue guardando. Si guardaste también su app en la raíz, el alias puede mantenerlo oculto. Desactiva la ocultación para ver todos los originales sin borrar accesos.
- **Salir de BarBox** o **⌘Q** con la caja activa intenta devolver los iconos a su sitio en orden inverso y retira el separador. Cerrar solo la ventana deja BarBox en ejecución. La selección queda guardada para la siguiente sesión. BarBox no cierra ni mueve aplicaciones, archivos instalados ni iconos del Dock.

### Límites de la restauración

Un control fijo, un elemento que no exponga su identidad o una barra con poco espacio junto a la cámara pueden impedir el movimiento. Si la sección incluye un icono ajeno o la posición resulta ambigua, BarBox deja la sección visible. La gestión requiere que el icono y el menú original estén disponibles en la pantalla de la barra de BarBox.

Si macOS bloquea un arrastre de vuelta, se pierde el permiso, cambia el monitor, se cierra la app de origen o se fuerza la salida, el orden exacto puede variar. Al salir desaparece el separador de BarBox. Las posiciones pendientes se conservan para un nuevo intento. Para corregir una posición a mano, desactiva la ocultación y usa ⌘ con un arrastre horizontal en la barra.

## Guardar y abrir extensiones

1. En **BarBox Menús**, pulsa **+ → Añadir extensiones… → Barra de menús**. También puedes pulsar el botón de la propia franja.
2. Si quieres conectar los menús reales, pulsa **Permitir acceso…** y confirma solo si confías en la app. Accesibilidad permite que una app interactúe con la interfaz de otras apps. Tú decides si autorizas BarBox Menús en **Ajustes del Sistema → Privacidad y seguridad → Accesibilidad**. Puedes revocarlo allí. Vuelve al selector y pulsa **Actualizar** si es necesario.
3. Con la app de origen abierta, arrastra un icono **desde el selector** a la franja o púlsalo para guardarlo. La marca azul indica que ya está guardado. Otra pulsación en el selector lo quita. Pulsa **Listo** o Esc para volver.
4. Pulsa el icono guardado en la franja para usarlo. Arrástralo horizontalmente para cambiar su posición. Con clic secundario puedes moverlo a izquierda o derecha o elegir **Quitar acceso**. La lista y el orden se guardan automáticamente.

La franja conserva los accesos aunque su icono original quede oculto. El dibujo del acceso puede ser el icono de la aplicación o un símbolo del sistema y no muestra contadores en vivo.

**Barra de menús** busca los elementos de estado accesibles e identificables de apps abiertas. Al pulsar un acceso pide al elemento original que muestre su menú. Si ese elemento solo ofrece la acción de pulsar, se ejecuta su acción habitual, que puede abrir una ventana o cambiar un estado. El menú suele aparecer junto al icono original. Un menú oculto, desactivado o ambiguo puede no aparecer. Si el icono cambia de identidad, abre la app de origen y vuelve a añadirlo.

**Ajustes del Sistema** ofrece 14 enlaces sin permiso de Accesibilidad en ambas ediciones. Abren las secciones de Wi-Fi, Bluetooth, Sonido, Batería, Pantallas, Barra de menús, Concentración, AirDrop y Handoff, Notificaciones, Red, Fecha y hora, Teclado, Spotlight y Siri. No cambian sus valores. La sección concreta disponible depende de tu versión de macOS y tu equipo.

## Apps, archivos y atajos

- Mantén pulsada la carpeta de BarBox y desliza hacia abajo. Pasa por el icono de una app abierta y suelta en la caja por debajo de las dos filas.
- **+ → Apps abiertas** muestra la fila de apps en ejecución. Haz clic para abrir una, arrástrala a la caja para guardarla o usa clic secundario y **Añadir**.
- **+ → Elegir app…** permite buscar en Aplicaciones. También puedes arrastrar una app desde Finder. BarBox guarda un alias. Un doble clic o Retorno abre la original. Eliminar el alias conserva la app instalada.

## Guardar material

Arrastra archivos o carpetas al panel o directamente a la carpeta de la barra. Mantén el puntero sobre la carpeta unos instantes para desplegarla durante el arrastre. El panel guarda los elementos en la carpeta abierta. El icono de la barra siempre guarda en la raíz.

Pulsa ⌘V para pegar imágenes, texto, enlaces y otros formatos compatibles. El texto se guarda en UTF-8. Los enlaces HTTP y HTTPS se guardan como archivos .webloc. El formato depende de lo que ofrezca la app de origen. El menú contextual ofrece vista rápida, información, compartir, copiar y mostrar en Finder.

Las carpetas y los archivos se copian al almacenamiento de la edición que has abierto. Las apps añadidas directamente se guardan como alias. La papelera y «Reemplazar» afectan a los elementos de la caja. Al mover desde la caja hacia Finder, Finder determina la operación. Si un elemento ya existe puedes conservar ambos, reemplazar, omitir o detener el lote.

## Teclado

| Teclas | Función |
| --- | --- |
| ⌘⇧E | Mostrar u ocultar |
| ⌘⇧F | Maximizar o restaurar |
| ⌘, | Ajustes |
| ⌘O | Elegir archivos, carpetas o apps |
| ⌘1 / ⌘2 | Cuadrícula / Lista |
| ⌘V / ⌘C | Pegar / Copiar |
| Espacio / Retorno | Vista rápida / Abrir |
| ⌘I / ⌘R | Información / Actualizar |
| ⌘A / ⌘⌫ | Seleccionar todo / Trasladar a la papelera |
| ⌘[ / ⌘] | Atrás / Adelante |
| Esc | Cerrar el selector de extensiones, la vista previa, la fila de apps o el panel |

Los dos atajos globales pueden cambiarse en Ajustes o desactivarse con ⌫ al grabar un atajo. El engranaje permite elegir tamaño, aspecto, transparencia, extensiones de archivo e inicio de sesión. El icono de chincheta mantiene la caja abierta al cambiar de app.

## Privacidad y almacenamiento

**BarBox** usa App Sandbox y conserva el identificador de la versión 1.1. La caja habitual es

    ~/Library/Containers/dev.icryeasily.BarBox/Data/Library/Application Support/BarBox/Box

**BarBox Menús** se ejecuta fuera de App Sandbox y mantiene preferencias y una caja independientes. La primera vez puede aparecer vacía. La ubicación es

    ~/Library/Application Support/BarBox Menus/Box

La actualización no migra archivos automáticamente. Para copiar elementos entre ediciones, haz clic secundario en la carpeta de la versión de origen y elige **Mostrar en Finder**. Selecciona lo que quieras copiar, pulsa ⌘C, sal de esa edición, abre la otra y pega con ⌘V. Conserva una copia de los archivos importantes.

BarBox no requiere cuentas ni servidor y no incorpora analítica. En Menús, la gestión de iconos observa el inicio y cierre de apps y consulta la geometría de sus iconos. Solo se guardan localmente la selección, el orden y las referencias de posición necesarias para la restauración. El permiso de Accesibilidad es opcional en Menús. La consulta de iconos usa la barra de estado de las apps. No solicita grabación de pantalla. Abrir enlaces o compartir puede utilizar otras apps y sus conexiones.

## Compilación y pruebas

Necesitas las herramientas de desarrollo de Apple con el SDK de macOS 26 o posterior. Si tu carpeta está sincronizada, ejecuta desde la raíz de este proyecto los siguientes comandos. Compilan en una copia temporal para mantener estables los archivos durante la lectura.

```bash
(
  set -e
  dir=$(mktemp -d)
  cp -RX Sources Support Resources Tests build.command test.command "$dir/"
  cd "$dir"
  /bin/bash test.command
  /bin/bash Tests/view-tests.command
  /bin/bash Tests/parking-tests.command
  BARBOX_MENUS=1 /bin/bash build.command --no-open
  /bin/bash build.command --no-open
  open "$dir/build"
)
```

El directorio build contiene las dos apps y sus ZIP. Los scripts de compilación producen la arquitectura del Mac que los ejecuta. Para forzar Apple Silicon usa `export BARBOX_ARCHS=arm64` antes de compilar. Las pruebas de AppKit requieren una sesión gráfica local y no muestran ventanas.

### Verificación de este parche

Pasaron 91 comprobaciones de almacenamiento y lógica, 24 de controles de AppKit y 56 con una barra simulada. La simulación cubre el componente de G HUB, alias y menús coincidentes, varios iconos, salida durante el movimiento, falta de permiso, arrastre rechazado, comprobación de visibilidad y recuperación del orden. También se comprobó el tipo de ambas variantes y la sintaxis de las once traducciones.

Las pruebas usan datos locales de prueba y una barra simulada. Se compiló la edición Menús para Apple Silicon sin abrirla. Queda por comprobar el comportamiento de G HUB en la barra real con Accesibilidad autorizada por el usuario.

Para comprobarlo, observa qué iconos rodean a G HUB antes de abrir BarBox. Comprueba que se oculte solo el seleccionado, que siga accesible en la franja, y que al elegir **Salir de BarBox** vuelva a aparecer entre los mismos vecinos.
