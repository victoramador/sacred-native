<p align="center"><img src="assets/sacred-native-256.png" width="100" alt="Emblema de Sacred Native"></p>

# Sacred Native para Android y Windows

Lanzadores para usar tu copia original de **Sacred Gold 2.28** en Windows y Android ARM64. El proyecto incorpora un lanzador, ajustes de pantalla y control, partidas en red local o privada, chat de proximidad y sincronización opcional de guardados.

[Descargar para Windows](https://github.com/victoramador/sacred-native/releases/download/v0.15-windows/SacredGold-Windows.zip) · [Descargar para Android](https://github.com/victoramador/sacred-native/releases/download/v0.15-android/SacredNative-Android-arm64.apk) · [Instalación](#instalación) · [Multijugador](#multijugador) · [Chat de proximidad](#chat-de-proximidad) · [Google Drive](#guardados-en-google-drive) · [Pantalla y controles](#pantalla-texturas-y-controles) · [Código y compilación](#código-y-compilación)

## Instalación

Cada jugador necesita su propia instalación compatible. Usa la carpeta que contiene `Sacred.exe`, `granny.dll`, `tincat2.dll` y los datos del juego. Los paquetes públicos contienen el lanzador y sus componentes. Los archivos del juego y los packs HD salen de la copia de cada jugador.

### Windows

![Instalación en Windows: extrae el ZIP, selecciona tu copia original y pulsa Jugar.](docs/img/instalacion.svg)

1. [Descarga SacredGold-Windows.zip](https://github.com/victoramador/sacred-native/releases/download/v0.15-windows/SacredGold-Windows.zip) y extrae todo el contenido.
2. Abre **SacredGold-Launcher-PC.exe**. Requiere Windows de 64 bits con .NET Framework 4.8.
3. En **Juego**, selecciona tu instalación original de Sacred Gold 2.28 y pulsa **Jugar**. El lanzador abre el ejecutable de tu instalación. Si tu edición exige el disco o su cliente de tienda, sigue el inicio habitual de esa edición.
4. Si necesitas resoluciones adicionales, texturas HD o remapeo del mando, instala el complemento opcional incluido en **SacredBild-PC.zip**. [Instrucciones del complemento](windows/launcher/SacredBild-PC.md)

El lanzador acepta el ejecutable verificado y archivos originales con los metadatos de Sacred Gold 2.28. El chat de proximidad requiere el ejecutable verificado de la edición inglesa. Las funciones adicionales de SacredBild dependen de la compatibilidad con tu edición.

### Android

1. [Descarga e instala el APK firmado](https://github.com/victoramador/sacred-native/releases/download/v0.15-android/SacredNative-Android-arm64.apk). Necesitas un móvil ARM64 con Android 8 o posterior y OpenGL ES 3.2.
2. Abre Sacred Native y pulsa **Elegir datos del juego**. Selecciona la carpeta de tu copia original en el teléfono. También puedes seleccionar un ZIP con los archivos del juego en su raíz.
3. Deja abierta la aplicación mientras prepara el juego. La primera preparación puede durar más de media hora, según el teléfono. Cuando aparezca **Jugar**, el módulo estará listo. Los siguientes inicios reutilizan la preparación guardada.

Todo el proceso se ejecuta en Android. Los archivos originales y los módulos se quedan en el dispositivo. Para alojar una partida, selecciona también el `GameServer.exe` compatible si falta en la carpeta.

**Compatibilidad.** Esta versión usa los ejecutables de la edición inglesa de Sacred Gold 2.28 que coinciden con la receta del motor. Se ha comprobado con los archivos de referencia de GOG. Se elige una carpeta local y el APK no exige instalar GOG Galaxy ni tener sesión en una tienda. Los ejecutables de otras ediciones, incluida la copia con versión interna 2.0.2.58, necesitan su propia adaptación.

## Multijugador

![La partida privada conecta clientes Android y Windows al anfitrión Android por TCP 2006. La voz viaja por UDP 24606 y requiere el código de la sala.](docs/img/multijugador.svg)

- **Mismo Wi-Fi o red local.** Crea una sala en Android o desde **Multiplayer → Local Network** en Windows. Los invitados pueden usar la lista LAN o **Unirse por dirección** en sus lanzadores. Para una sala creada en Android usa su IP local, el puerto TCP **2006** y la misma dificultad.
- **Otra red o móvil con datos.** Conecta a todos a la misma red privada de Tailscale o comparte el dispositivo anfitrión. Crea la sala en Android y comparte su IPv4 de Tailscale, puerto **2006** y dificultad. Cada invitado abre **Unirse por dirección** y luego selecciona **Partida privada** en **Multiplayer → Local Network** dentro del juego.
- **Hasta cuatro jugadores** en el servidor Android, incluido el anfitrión. Déjalo abierto hasta terminar. Para detenerlo usa **Crear partida → Detener servidor**.

La [guía multijugador](docs/guia-multijugador-sacred-gold.md) incluye ejemplos, instrucciones de conexión por datos y solución de problemas.

## Chat de proximidad

El anfitrión Android elige un modo en **Ajustes → Sonido**, abre la partida privada y comparte el **código de voz** con sus invitados. La voz usa **UDP 24606** dentro de Tailscale y depende de la distancia entre los personajes.

- **Desactivado.** No participa en el chat.
- **Pulsar para hablar.** Mantén **Hablar** en Android o **F10** en Windows. El asistente Windows permite cambiar la tecla.
- **Micrófono siempre activo.** Habla con el juego en primer plano y el permiso de micrófono concedido.

En Android, pega el código en **Unirse por dirección**. En Windows, abre **Sonido → Abrir chat de proximidad**, indica la IP del anfitrión y el código, selecciona el modo y pulsa **Activar voz**. Los personajes deben estar en la misma sala y cerca para oírse. Cuando se alejan, la voz deja de llegar.

## Guardados en Google Drive

En ambos lanzadores abre **Juego → Google Drive → Conectar Google Drive** e inicia sesión con la misma cuenta. Guarda dentro del juego, vuelve al lanzador y deja que termine la sincronización antes de jugar en el otro equipo. **Sincronizar ahora** también funciona con el juego cerrado.

Las partidas de campaña y los héroes exportados se guardan en **Mi unidad → Sacred Native → Guardados**. Si dos dispositivos modifican la misma ranura antes de sincronizar, el lanzador conserva las dos versiones. La versión publicada de Windows incluye la configuración para iniciar sesión. Las compilaciones propias necesitan su configuración OAuth. [Guía de guardados](docs/guardar-en-google-drive.md) · [Política de privacidad](https://victoramador.github.io/sacred-native-drive/privacidad.html)

## Pantalla, texturas y controles

- **Android.** En **Pantalla** puedes ajustar resolución, escala de interfaz y texturas. En **Controles** puedes reorganizar los botones táctiles y asignar acciones a un mando. En las opciones de juego puedes habilitar el ataque continuo sobre el objetivo elegido o la respuesta automática mientras el personaje está inactivo. Las órdenes del jugador tienen prioridad.
- **Windows con SacredBild.** **Pantalla** ofrece perfiles 21:9 y 32:9, incluido **5120 × 1440**, modos de ventana y packs 2× y 4×. Los [packs HD de Windows](windows/README.md#texturas-hd) se generan desde tu instalación y cubren terreno, objetos y materiales de personajes y enemigos.
- **Mando.** Con el perfil de dos sticks, el izquierdo mueve al personaje, el derecho mueve el cursor y **R3** hace clic izquierdo con la asignación predeterminada. Se pueden asignar acciones como pociones, clics, inventario y mapa. El lanzador ofrece etiquetas de Xbox y PlayStation.

## Código y compilación

- [**android/**](android/) contiene la app Java, el motor C/C++ para ARM64 y el generador local de módulos. [Compilar Android](docs/compilar-android.md)
- [**windows/**](windows/) contiene el lanzador de .NET, el asistente de voz, las herramientas de texturas y el parche de SacredBild. [Compilar Windows](windows/README.md)
- [**docs/**](docs/) reúne las guías comunes. [**assets/**](assets/) contiene el logotipo que comparten los dos lanzadores.

El proyecto parte de [Sacred Native de Drashi](https://github.com/Drashi/sacred-native), revisión [62a7447](https://github.com/Drashi/sacred-native/commit/62a7447). Es un proyecto independiente de los titulares de Sacred Gold. El código propio se distribuye bajo GPL-3.0-o-posterior. [Licencia](LICENSE) · [Avisos de terceros](THIRD_PARTY_NOTICES.md)
