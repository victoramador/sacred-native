# Jugar a Sacred Gold en red

## Qué necesita cada jugador

- En Android, la versión de desarrollo usa los archivos compatibles con la receta de **Sacred Gold 2.28 de GOG en inglés**. En Windows, abre el lanzador y elige tu instalación original de Sacred Gold 2.28, en la carpeta que contiene `Sacred.exe` y los datos del juego.
- Para crear la sala desde Android necesitas la opción **Crear partida**, el archivo `GameServer.exe` de esa instalación y el ZIP de módulos generado con `--host`. [Preparar los módulos de Android](compilar-android.md) En Windows puedes crear una sala LAN desde el menú original de Sacred.
- El anfitrión debe compartir la dirección que corresponda a la red y la dificultad elegida. El servidor de Android usa el puerto **TCP 2006** y admite hasta cuatro jugadores en total.

## Crear una partida

### Anfitrión en Android

1. En el menú principal toca **Crear partida**. Si el lanzador pide los módulos, importa el ZIP generado con `--host`. Selecciona también el `GameServer.exe` original si la app lo solicita. Después vuelve a **Crear partida**, elige la dificultad y confirma.
2. Espera al aviso **Partida abierta**. Para una partida en la misma red, comparte la IPv4 local del móvil y el puerto `2006`. Para jugar desde otra red, comparte la IPv4 de Tailscale del móvil y el mismo puerto. Si usáis voz, activa su modo en **Ajustes → Sonido** antes de crear la partida y comparte también el código que aparece en el aviso.
3. Pulsa **Entrar**. En Sacred abre **Multiplayer → Local Network**, elige tu personaje y entra en **Partida privada**. El servidor sigue abierto hasta que lo detengas. Puedes hacerlo con **Crear partida → Detener servidor** o desde la notificación de la partida.

### Anfitrión en Windows en la misma red

Abre el juego con **Jugar**. En Sacred entra en **Multiplayer → Local Network**, elige personaje y continúa a la lista LAN. Usa la opción de crear una partida, elige tipo, dificultad y, si quieres, contraseña. Confirma la creación y mantén el juego abierto. Los invitados en la misma red pueden entrar desde la lista LAN si la sala aparece allí. El menú **Online** del lanzador Windows prepara la conexión del invitado por dirección. [Manual de Sacred Gold, sección multijugador](https://steamcdn-a.akamaihd.net/steam/apps/12320/manuals/manual.pdf?t=1572372627#page=10)

Para unirse por dirección a una sala de Windows, confirma el puerto TCP que escucha la partida en ese PC. Puedes identificarlo en PowerShell con la sala abierta y una sola instancia de Sacred mediante `Get-NetTCPConnection -OwningProcess (Get-Process Sacred).Id -State Listen`. Usa el `LocalPort` de la escucha del juego accesible desde la red. Para una partida remota con el flujo de invitación descrito abajo, crea la sala en Android. El lanzador Windows admite invitados para ese flujo y su aplicación de voz se conecta a la sala creada en Android.

## Unirse en la misma red local

1. Conecta el anfitrión y el invitado a la misma red local. El PC puede usar Ethernet y el móvil Wi-Fi si ambos están en esa red. Pide la IPv4 local y la dificultad al anfitrión si vais a usar la conexión por dirección.
2. En **Android**, toca **Unirse por dirección**, escribe la IPv4 y el puerto TCP del anfitrión, elige la dificultad y pulsa **Abrir juego**. Deja vacío **Código de voz** si solo queréis jugar por LAN.
3. En **Windows**, abre **Online**, rellena la dirección, el puerto y la dificultad, y pulsa **Unirse por dirección**. Deja el lanzador abierto mientras aparece la sala en el juego.
4. En Sacred, entra en **Multiplayer → Local Network**. Elige un personaje apto para la dificultad y selecciona la sala. Si usaste **Unirse por dirección**, la entrada se muestra como **Partida privada** o con su nombre en el idioma del lanzador.

## Unirse desde otra red o con el móvil solo con datos

1. Instala y conecta Tailscale en el anfitrión y el invitado. Ambos pueden estar en la misma red privada de Tailscale o el propietario puede compartir el dispositivo anfitrión con el invitado. Confirma que el acceso permite llegar al equipo que aloja el juego. [Instalación en Android](https://tailscale.com/docs/install/android), [instalación en Windows](https://tailscale.com/docs/install/windows), [invitar o compartir un dispositivo](https://tailscale.com/docs/reference/inviting-vs-sharing)
2. Para jugar en el móvil solo con datos, activa los datos, apaga el Wi-Fi y comprueba que Tailscale sigue conectado. Copia la **IPv4 de Tailscale del anfitrión** desde Tailscale o desde **Ajustes → En línea** en el Android anfitrión cuando la muestre. Esa IP se conserva cuando el dispositivo cambia de Wi-Fi a datos. Si el anfitrión de Android tiene voz activa, **Copiar invitación** puede incluir esa dirección, el puerto y el código de voz. Si solo aparece **Copiar código**, comparte la IPv4 de Tailscale aparte. [Direcciones IP de Tailscale](https://tailscale.com/docs/concepts/tailscale-ip-addresses)
3. Repite **Unirse por dirección** con la IPv4 de Tailscale, el puerto `2006` del anfitrión Android y la dificultad elegida. Dentro de Sacred se sigue entrando por **Multiplayer → Local Network**. Tailscale permite este flujo sin redirigir el puerto del juego en el router. [Conectar con otro dispositivo](https://tailscale.com/docs/how-to/connect-to-devices), [Tailscale y cortafuegos](https://tailscale.com/docs/integrations/firewalls)

## Activar el chat de proximidad

1. El anfitrión Android activa **Pulsar para hablar** o **Micrófono siempre activo** en **Ajustes → Sonido**, abre la partida privada y comparte el código de 32 caracteres con los invitados. El código corresponde a esa partida y sirve para la voz. La invitación o el permiso de Tailscale se gestiona por separado.
2. En el **Android invitado**, habilita un modo de voz en **Ajustes → Sonido**. Pega el código en **Unirse por dirección** y usa la IPv4 de Tailscale del anfitrión. Concede acceso al micrófono para hablar. En modo **Pulsar para hablar**, mantén pulsado **Hablar** durante la partida.
3. En **Windows**, el chat requiere el ejecutable verificado de Sacred Gold 2.28 en inglés. Abre **Sonido → Abrir chat de proximidad**. En la aplicación de voz, indica la IPv4 de Tailscale del anfitrión y el código de voz. Elige un modo y pulsa **Activar voz**. El puerto TCP predeterminado es `2006`; si usas otro, escríbelo junto a la IP (`IPv4:puerto`). Con **Pulsar para hablar**, mantén **F10** o la tecla escogida en esa aplicación.
4. Entrad en la misma partida y acercaos en el juego para probar el sonido. Cada jugador debe mantener el juego en primer plano para participar en la voz. El anfitrión Android debe seguir en la partida para que el audio circule. El chat usa **UDP 24606** dentro de Tailscale.

## Si falla la conexión

- **La sala no aparece.** Comprueba que el anfitrión sigue en línea, que ambos usáis la misma versión y que la dificultad coincide. En una unión por dirección, abre **Multiplayer → Local Network** después de lanzar desde **Unirse por dirección**. En una LAN, evita la red Wi-Fi de invitados si aísla los dispositivos entre sí.
- **La sala aparece pero no puedes entrar.** Revisa la IP del anfitrión y el puerto TCP de la partida. Con Tailscale comprueba primero si aparece el anfitrión y si tienes acceso. Desde Windows puedes usar `tailscale ping IP_DEL_ANFITRION` y, con el servidor Android encendido, `Test-NetConnection -ComputerName IP_DEL_ANFITRION -Port 2006`. Sustituye `IP_DEL_ANFITRION` por la IPv4 del anfitrión. `TcpTestSucceeded = True` confirma que se llega al puerto de la sala. [Diagnóstico de Tailscale](https://tailscale.com/docs/reference/troubleshooting/connectivity/connect-device-failure)
- **Puedes jugar, pero no se oye la voz.** Revisa que ambos estáis conectados por Tailscale, que está activado un modo de voz, que tenéis el código de la partida actual y que el micrófono tiene permiso. Acercad los personajes y comprobad que Sacred sigue en primer plano en el móvil anfitrión. En redes con reglas de acceso, la voz requiere que el anfitrión sea accesible también por `UDP 24606`.
