# IAP Deck para macOS

Versión nativa de IAP Deck para Mac (SwiftUI + AppKit, macOS 14 Sonoma o posterior).
Lista tus proyectos y VMs de Google Cloud y abre muchas sesiones por
[IAP](https://cloud.google.com/iap/docs/using-tcp-forwarding) en paralelo, cada una en su pestaña:

- **Linux** → terminal SSH integrada (`gcloud compute ssh --tunnel-through-iap`, con [SwiftTerm](https://github.com/migueldeicaza/SwiftTerm)).
- **Windows** → túnel IAP a un puerto local fijo por VM y sesión RDP en **Windows App** de Microsoft.

Usa el mismo formato de configuración que la versión de Linux.

## Requisitos

- macOS 14 o posterior.
- [Google Cloud CLI](https://cloud.google.com/sdk/docs/install):
  ```bash
  brew install --cask gcloud-cli
  ```
  El inicio de sesión se puede hacer desde la propia app (o con `gcloud auth login`).
- [Windows App](https://apps.apple.com/app/id1295203466) (App Store), para las VMs Windows.
- Para compilar: Xcode 16 o posterior, o al menos las Command Line Tools (`xcode-select --install`).

## Compilar y ejecutar

```bash
cd macos
scripts/build-app.sh
open "build/IAP Deck.app"
```

`scripts/build-app.sh` compila en modo release y genera `build/IAP Deck.app` con firma local
(ad hoc). Puedes copiarla a `/Aplicaciones`. También puedes abrir `macos/Package.swift` en Xcode
y ejecutar el esquema **IAPDeck**.

### Paquete para compartir

```bash
scripts/package.sh
```

Genera `dist/IAP-Deck-<versión>-macOS.zip`: la app universal (Apple Silicon e Intel) con
[`LEEME.txt`](Support/LEEME.txt), que explica cómo instalarla. `dist/` no se guarda en git.
La firma es ad hoc, sin certificado de Apple, así que en otro Mac hay que permitirla la primera
vez en Ajustes del Sistema → Privacidad y seguridad → **Abrir igualmente**. La versión sale de
`CFBundleShortVersionString` en `Support/Info.plist`.

Tests (núcleo y app):

```bash
macos/test.sh
```

Para probar sin tocar tu configuración, arranca el binario con otra ruta:

```bash
IAPDECK_CONFIG=/tmp/iapdeck-prueba.json "build/IAP Deck.app/Contents/MacOS/IAP Deck"
```

## Uso

1. **Cuenta de gcloud**: arriba en la barra lateral está la cuenta activa. Su menú permite
   cambiar de cuenta, **Añadir otra cuenta…** e **Iniciar sesión de nuevo**; el inicio de sesión
   (`gcloud auth login`) se abre en una pestaña y gcloud abre el navegador. Al terminar bien, la
   pestaña se cierra y todo se recarga. Si la sesión caduca, aparece un aviso con
   **Iniciar sesión**.
2. **Proyectos**: la barra lateral muestra los proyectos que has añadido, agrupados por
   organización. Cada organización se pliega con un clic en su nombre (⌃⌘← / ⌃⌘→ pliegan o
   despliegan todas) y la app lo recuerda. Al desplegar un proyecto se cargan sus VMs con su
   estado (verde: encendida, ámbar: en transición, gris: apagada), zona e IP interna; la app
   recuerda qué proyectos tenías desplegados. Si el proyecto da error (sin permisos, API
   desactivada…), el motivo aparece bajo el proyecto. Clic derecho en un proyecto:
   Actualizar o **Quitar de la barra lateral**.
   - **Añadir proyectos** (⌘N): muestra todas las organizaciones y proyectos que ve tu cuenta,
     con buscador; marca los que quieras y pulsa Añadir. Los que están en carpetas aparecen en
     su organización (o en «Carpetas sin acceso»). Abajo puedes escribir el ID de un proyecto
     que tu cuenta no lista (p. ej. si solo tienes permisos de Compute); va a «Otros proyectos».
   - **Favoritos**: clic derecho en una VM → **Añadir a favoritos**. Aparecen arriba, en
     «Favoritos», con su proyecto, aunque el proyecto esté plegado. Se comparten con la versión
     de Linux (clave `favorites`).
   - **Buscar** (⌘F): organización, proyecto (nombre o ID) o VM (nombre, IP, zona o proyecto)
     de los proyectos ya cargados.
3. **Doble clic** en una VM (o clic derecho → Conectar):
   - **Linux**: se abre una pestaña con la terminal SSH. ⌘C/⌘V copian y pegan; ⌘+clic abre
     enlaces. Si la sesión termina, aparece **Reconectar**.
   - **Windows**: la primera vez se piden usuario, dominio y contraseña (todo opcional).
     IAP Deck abre un túnel IAP a un puerto local fijo para esa VM (desde 33890) y abre la
     conexión en Windows App. Si la contraseña está guardada, la copia al portapapeles
     (oculta para los gestores de portapapeles): pégala con ⌘V en Windows App. A los 30 s se
     borra del portapapeles, salvo que hayas copiado otra cosa. Conectar otra vez a la misma
     VM vuelve a su pestaña.
   - Si la VM está apagada, IAP Deck ofrece encenderla y conecta cuando arranca.
4. Clic derecho en una VM: Encender, Apagar, Reiniciar y, en Windows, **Cambiar credenciales…**
   (también para olvidar la contraseña guardada).
5. Cerrar una pestaña cierra su túnel o su conexión SSH. Al salir se pide confirmación si hay
   sesiones abiertas y se cierran todas.

Windows App no avisa cuando cierras su ventana: la pestaña RDP mantiene el túnel hasta que
pulsas **Desconectar** o cierras la pestaña.

### Atajos

| Acción | Atajo |
|---|---|
| Añadir proyectos | ⌘N |
| Buscar | ⌘F |
| Actualizar | ⌘R |
| Cerrar pestaña | ⌘W |
| Cerrar ventana | ⇧⌘W |
| Pestaña siguiente / anterior | ⌃⇥ / ⌃⇧⇥ |
| Mostrar/ocultar barra lateral | ⌃⌘S |
| Plegar / desplegar todas las organizaciones | ⌃⌘← / ⌃⌘→ |
| Preferencias (ruta de gcloud, tamaño de letra) | ⌘, |

### Configuración y contraseñas

- Configuración: `~/Library/Application Support/IAP Deck/config.json`, con el mismo formato
  que la versión de Linux (puedes copiar el `config.json` de Linux; las claves que la versión
  de Mac no usa se conservan). `projects` son los proyectos de la barra lateral y
  `favorites` las VMs favoritas. Los ajustes propios de Mac (ruta de gcloud, tamaño de letra,
  proyectos desplegados en `expanded_projects`, organizaciones plegadas en `collapsed_groups`) van bajo la clave `macos` y los puertos RDP fijos bajo `rdp_ports`.
- Contraseñas RDP: solo en el Llavero, servicio `io.github.bgzhangg.IapDeck.rdp`. Nunca en
  la configuración, en el `.rdp` ni en la línea de comandos.
- `gcloud` se busca en la ruta de Preferencias, `/opt/homebrew/bin`, `/usr/local/bin`,
  `~/google-cloud-sdk/bin` y, por último, en el PATH de tu shell de login. Los procesos usan
  el entorno de tu shell de login (cuenta, proxy, `CLOUDSDK_*`).

## Estructura

- `IAPDeckCore/` — paquete Swift sin interfaz (solo Foundation y Security): modelo de
  instancias, comandos de `gcloud`, archivo `.rdp`, configuración, túnel IAP, localizador de
  `gcloud`, Llavero. Tests con `IAPDeckCore/test.sh`.
- `IAPDeck/` — la app (SwiftUI/AppKit): `AppModel`, barra lateral (`Sidebar/`) y pestañas (`Sessions/`).
- `IAPDeckTests/` — tests de la app.
- `Support/`, `scripts/build-app.sh`, `scripts/package.sh` — empaquetado del `.app` y del zip para compartir.
