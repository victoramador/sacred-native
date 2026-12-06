# SacredBild para el mando de PC

El parche se aplica al código de SacredBild en la revisión `a9111637b276865d91be3a6d00d7ff9ab995444b`. SacredBild y este parche se distribuyen bajo GPL v3. La compilación genera solo el complemento `ddraw.dll` para Windows x86. [Código original](https://github.com/kirides/sacred-bild/tree/a9111637b276865d91be3a6d00d7ff9ab995444b)

Ejecuta `build-controller.ps1` con Git, CMake 4.2 o posterior y Visual Studio 2026 con las herramientas de C++ para Windows x86. El script reúne el binario, el parche y la licencia en `build/sacred-bild-controller`. La primera compilación descarga vcpkg y las dependencias de SacredBild. La compilación no toca la instalación de Sacred Gold.

Para probar el cambio en una copia del juego, conserva una copia de su `ddraw.dll` y usa el generado por este script. Activa estas preferencias en el `SacredBild.ini` de esa copia.

```ini
[Controller]
Enabled=1
DualStick=1
```

El stick izquierdo desplaza al héroe en el mundo y el derecho mueve el cursor. A o R3 son el clic izquierdo y X es el clic derecho. B o Start cierran o abren el menú y Y abre el inventario en partida. La cruceta navega por los menús y LB o RB cambian de pestaña del inventario. En este modo, los botones que se usan para esas acciones tienen prioridad sobre sus asignaciones clásicas.

`SacredBild.log` muestra `SacredBild_DualStick_V1: active` cuando el motor reconoce los dos lectores de movimiento necesarios. Si el mando está desactivado o `DualStick=0`, se mantiene el control de SacredBild que corresponda a esa configuración.

En la edición GOG, Windows gestiona el foco durante el arranque. La línea `Startup focus: Windows manages activation without a synchronous wait` confirma que se sustituyeron las dos esperas de foco del ejecutable.

Con el renderizador Direct3D 9, `[Display] ShowFps=1` muestra los fotogramas por segundo en una esquina del juego. El contador no recibe el foco ni la entrada del mando.

En Sacred Gold 2.28 de GOG en inglés, el complemento elimina las dos esperas indefinidas que podía iniciar el juego al intentar obtener el foco. Windows sigue gestionando la activación de la ventana.

## Remapear botones

En modo `DualStick`, la sección `Controller.Remap` de `SacredBild.ini` permite asignar una acción a cada botón. Una entrada omitida, desconocida o con valor `default` conserva el comportamiento habitual. Usa `none` para desactivar un botón. El juego lee las asignaciones al arrancar. Los dos sticks conservan su función.

```ini
[Controller.Remap]
R3=left-click
RB=right-click
X=heal
UP=default
L3=none
```

Los botones son `A B X Y LB RB LT RT BACK START L3 R3 UP DOWN LEFT RIGHT`. Los nombres y valores admiten mayúsculas y minúsculas.

- `left-click`, `right-click`, `back`, `pause`, `inventory`, `overview` (Tab) y `world-map` (M).
- `heal`, `concentration`, `antidote`, `heal-hirelings`, `collect`, `stand-still` y `show-items`.
- `weapon-1` a `weapon-5` y `art-1` a `art-5`. Seleccionan la ranura. `right-click` ejecuta la habilidad activa.
- `nav-up`, `nav-down`, `nav-left`, `nav-right`, `previous-tab`, `next-tab`, `left-window` y `right-window` manejan la interfaz según la ventana abierta.

`SacredBild.log` indica cuántas asignaciones explícitas cargó con el marcador `SacredBild_ButtonRemap_V1`. La configuración de SacredBild conserva sus propios controles en su pantalla de opciones.
