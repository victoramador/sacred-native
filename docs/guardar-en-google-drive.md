# Guardados de Sacred Native en Google Drive

## Conectar y jugar

1. En el lanzador de Windows y en el de Android, abre **Juego → Google Drive → Conectar Google Drive**.
2. Inicia sesión con la misma cuenta en ambos equipos. El lanzador crea **Mi unidad → Sacred Native → Guardados** al vincular la cuenta. Las versiones de cada ranura aparecen como archivos `GAME01 - vN - huella.PAK` o `HERO00 - vN - huella.PAX`.
3. Guarda dentro del juego y vuelve al lanzador con la opción de salir del juego. Espera el mensaje de sincronización antes de jugar en el otro equipo. El lanzador también sincroniza antes de abrir el juego. Puedes iniciar la sincronización en cualquier momento con **Sincronizar ahora** mientras el juego esté cerrado.

La sincronización abarca partidas de campaña y héroes exportados. Cada jugador aporta su instalación compatible de Sacred Gold 2.28 de GOG en inglés por separado. Los guardados usan el espacio de tu cuenta de Drive. El proyecto utiliza el nivel estándar de la API de Drive, gratuito dentro de sus cuotas. [Cuotas de Google Drive API](https://developers.google.com/workspace/drive/api/guides/quotas)

Si modificas la misma ranura en los dos equipos antes de sincronizar, el lanzador conserva ambas versiones y mantiene la partida local en su ranura. Puedes sacar las alternativas con **Abrir copias protegidas** en Windows o **Exportar copias protegidas** en Android.

Al actualizar desde 0.13, vuelve a pulsar **Conectar Google Drive** para autorizar el permiso de la carpeta visible. Los guardados que estén descargados en el equipo se podrán subir a la nueva carpeta. Los archivos que solo estén en el espacio oculto de 0.13 se pueden descargar con esa versión antes de actualizar. Usa primero el equipo que tenga el guardado que quieras continuar.

**Desconectar Google Drive** desactiva la sincronización en el lanzador. Para retirar el consentimiento de la cuenta, usa [Conexiones con aplicaciones de terceros](https://myaccount.google.com/connections).

## Compilar una distribución con Drive

Esta configuración es del responsable de la distribución. Registra los clientes **Desktop app** y **Android** en el mismo proyecto de Google Cloud con Drive API habilitada y el alcance `https://www.googleapis.com/auth/drive.file`. Registra Android con el identificador de paquete y la huella SHA‑1 de la firma de la compilación. Para distribuir a cuentas de Google fuera de la lista de prueba, completa la información de marca y el proceso de publicación de OAuth. [Clientes OAuth](https://developers.google.com/workspace/guides/create-credentials) · [Publicación OAuth](https://developers.google.com/identity/protocols/oauth2/production-readiness/overview)

Al empaquetar Windows, pasa `-DriveDesktopConfig` con el JSON del cliente **de escritorio destinado a esa distribución**. El ejecutable incorpora esa configuración de aplicación nativa. Los tokens de usuario y las claves de firma se mantienen fuera del ejecutable y del ZIP de fuentes.
