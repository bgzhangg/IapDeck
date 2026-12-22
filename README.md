# IAP Deck

Cliente de escritorio para Linux que conecta a VMs de Google Cloud mediante
[Identity-Aware Proxy (IAP)](https://cloud.google.com/iap/docs/using-tcp-forwarding),
pensado para trabajar con muchas VMs en paralelo. Inspirado en IAP Desktop
(solo Windows), reescrito desde cero con GTK 4 / libadwaita para Fedora y Bazzite.

- Barra lateral con tus proyectos, **agrupados por organización**, y sus VMs (estado, zona, IP,
  Windows/Linux). Las organizaciones se pliegan con un clic y la búsqueda mira en todo.
- **Explorador de proyectos**: elige de una lista con todo lo que ve tu cuenta, sin escribir IDs.
- **Linux** → pestaña de terminal SSH (`gcloud compute ssh --tunnel-through-iap`; gcloud gestiona claves y OS Login).
- **Windows** → túnel IAP en un puerto local fijo por VM + FreeRDP en su propia ventana.
  La pestaña mantiene el túnel, y permite reconectar o desconectar.
- Todas las sesiones que quieras en pestañas; cerrar una pestaña cierra su túnel.
- Credenciales RDP en el llavero del sistema (KWallet / GNOME Keyring), nunca en la línea de comandos.
- Encender, apagar y reiniciar VMs desde el menú de cada VM.
- **Favoritos y grupos**: marca VMs con estrella o agrúpalas («Cliente X», «Producción»)
  y conéctate a todo un grupo a la vez.
- **Restaurar sesiones**: al abrir, ofrece reabrir las pestañas de la última vez
  (Preferencias → Preguntar / Siempre / Nunca).
- **Opciones de RDP por VM**: ajustar a la ventana, pantalla completa (con todos los monitores)
  o tamaño fijo, escala 100/140/180 %, carpeta local compartida y sonido.
- **Actualización automática** de la lista de VMs (configurable).
- **Transferencia de archivos** (VMs Linux): subir y descargar por SCP a través de IAP.
- **Túneles a cualquier puerto** (PostgreSQL, MySQL, HTTP…) para usar con tus propias herramientas.
- **Puerto serie**: ver (y seguir en vivo) la salida de la consola serie, útil si la VM no arranca.
- **Restablecer la contraseña de Windows**: crea o restablece el usuario y guarda las credenciales.
- **Mosaico de terminales**: abre las VMs Linux de un grupo en una cuadrícula (menú ⋮ del grupo)
  y, si quieres, escribe en todas a la vez («Escribir en todas»).
- **Opciones de SSH por VM**: usuario remoto y clave privada propios.
- **Varias cuentas de gcloud**: cambia de cuenta desde el título de la ventana o añade otra.
- **Notificaciones**: aviso cuando una VM que encendiste termina de arrancar
  (con botón «Conectar») o cuando una sesión se cae con la ventana en segundo plano.

## Instalación (Bazzite / Fedora Atomic)

Bazzite es inmutable, así que la app corre en una distrobox Fedora 45 con todas las
dependencias (GTK 4, libadwaita, VTE, libsecret, FreeRDP, Google Cloud CLI):

```bash
git clone https://github.com/bgzhangg/IapDeck.git
cd IapDeck
./scripts/setup-distrobox.sh          # crea la distrobox "iapdeck" y añade "IAP Deck" al menú
distrobox enter iapdeck -- gcloud auth login   # solo la primera vez
```

Abre **IAP Deck** desde el menú de aplicaciones o ejecuta `./bin/iapdeck`.
(También puedes iniciar sesión desde la propia app: el aviso «No hay una cuenta activa» tiene un botón.)

En Fedora Workstation (no atómico) puedes instalar los paquetes directamente y ejecutar
`./bin/iapdeck`:
`sudo dnf install python3-gobject gtk4 libadwaita vte291-gtk4 libsecret freerdp google-cloud-cli`.

### Flatpak (en preparación para Flathub / Bazaar)

El manifiesto `build-aux/flatpak/io.github.bgzhangg.IapDeck.yml` incluye todo lo necesario
(VTE, FreeRDP 3 y Google Cloud CLI), así que no hace falta instalar nada más:

```bash
flatpak install --user flathub org.gnome.Sdk//51 org.gnome.Platform//51
flatpak-builder --user --install --force-clean flatpak-build build-aux/flatpak/io.github.bgzhangg.IapDeck.yml
flatpak run io.github.bgzhangg.IapDeck
```

La versión Flatpak comparte con el sistema la sesión de gcloud (`~/.config/gcloud`) y las claves
SSH (`~/.ssh`), así que si ya iniciaste sesión con gcloud no tienes que repetirlo. Su propia
configuración se guarda en `~/.var/app/io.github.bgzhangg.IapDeck/config/iapdeck/`; la primera vez
importa la de la versión distrobox (`~/.config/iapdeck/`) si existe.

## Uso

| Acción | Cómo |
|---|---|
| Añadir proyectos | `+` o `Ctrl+N`: márcalos en la lista, o escribe el ID si tu cuenta no lo ve |
| Conectar | Doble clic en la VM, o menú ⋮ → Conectar |
| Buscar | `Ctrl+F` (organización, proyecto, o VM por nombre, IP o zona) |
| Actualizar | `F5` |
| Cerrar pestaña | `Ctrl+W` |
| Mostrar/ocultar barra lateral | `F9` |
| Preferencias | `Ctrl+,` |
| Favoritos, grupos, opciones de RDP | Menú ⋮ de cada VM |
| Copiar / pegar en terminal | `Ctrl+Shift+C` / `Ctrl+Shift+V`; `Ctrl+clic` abre enlaces |

Requisitos en GCP: regla de firewall que permita `35.235.240.0/20` hacia los puertos 22/3389,
y el rol `IAP-secured Tunnel User` (`roles/iap.tunnelResourceAccessor`).

La configuración se guarda en `~/.config/iapdeck/config.json`.

## macOS

Hay una versión nativa para Mac (SwiftUI, macOS 14 o posterior) en [`macos/`](macos/README.md),
con las mismas funciones y el mismo formato de configuración. El RDP se abre en Windows App de
Microsoft en lugar de FreeRDP, con estas diferencias:

- La contraseña se pega con ⌘V (no se puede pasar a Windows App) y el túnel sigue abierto hasta
  que lo cierras, porque Windows App no avisa cuando cierras su ventana.
- La carpeta compartida se elige una vez en los ajustes de Windows App; por VM solo se activa o no.
- La escala es de 100, 150 o 175 % (en Linux, 100, 140 o 180 %).

## Limitaciones conocidas

- GTK 4 no puede incrustar ventanas externas, así que RDP se abre en una ventana de
  FreeRDP aparte (con resolución dinámica y portapapeles).
- En VMs Windows la transferencia de archivos se hace con la carpeta compartida de RDP.

## Desarrollo

```bash
distrobox enter iapdeck -- python3 -m pytest tests
```

`tests/test_ui.py` abre la ventana real con un `gcloud` falso; sin pantalla se omite
(en un servidor, usa `xvfb-run`).

Estructura: `iapdeck/` (núcleo sin GTK: `model`, `projects`, `commands`, `config`, `tunnel`, `processes`, `errors`),
`iapdeck/ui/` (GTK), `tests/`, diseño en `docs/superpowers/specs/`.

Licencia Apache 2.0 (ver `LICENSE.txt`).
