# IAP Deck

[English](README.en.md)

Conecta por SSH y RDP a muchas VMs de Google Cloud a la vez, a través de
[Identity-Aware Proxy (IAP)](https://cloud.google.com/iap/docs/using-tcp-forwarding), así que
las VMs no necesitan IP pública. Hay una versión para **Linux** (GTK 4) y otra para **Mac**
(SwiftUI), con las mismas funciones.

![IAP Deck en Linux, con dos sesiones SSH en pestañas](data/screenshots/main.png)

> **En beta.** La app es nueva y se ha probado poco con VMs reales. Si algo falla,
> [abre un issue](https://github.com/bgzhangg/IapDeck/issues).

| Sistema | Cómo instalarla |
|---|---|
| **Mac** (macOS 14 o posterior, Apple Silicon o Intel) | [Descarga el zip](https://github.com/bgzhangg/IapDeck/releases/latest) y sigue el `LEEME.txt`. No está firmada con un certificado de Apple: la primera vez hay que pulsar **Abrir igualmente** en Ajustes del Sistema → Privacidad y seguridad |
| **Bazzite, Fedora Atomic y otras distribuciones** | [Descarga el Flatpak](https://github.com/bgzhangg/IapDeck/releases/tag/linux-v0.3.1): incluye todo lo necesario ([pasos](#flatpak)) |
| **Fedora Workstation** | [Descarga el RPM](https://github.com/bgzhangg/IapDeck/releases/tag/linux-v0.3.1): ligero, usa los paquetes del sistema ([pasos](#rpm-para-fedora-workstation)) |

En todos los casos necesitas una cuenta de Google con acceso a las VMs
([requisitos en Google Cloud](#requisitos-en-google-cloud)).

Es un proyecto independiente, sin relación con Google ni con Microsoft. Está inspirado en
[IAP Desktop](https://github.com/GoogleCloudPlatform/iap-desktop), la aplicación de Google para
Windows, pero está escrito desde cero.

## Funciones

- Barra lateral con tus proyectos, **agrupados por organización**, y sus VMs (estado, zona, IP,
  Windows/Linux). Las organizaciones se pliegan con un clic y la búsqueda mira en todo.
- **Explorador de proyectos**: elige de una lista con todo lo que ve tu cuenta, sin escribir IDs.
- **Linux** → pestaña de terminal SSH (`gcloud compute ssh --tunnel-through-iap`; gcloud gestiona claves y OS Login).
- **Windows** → túnel IAP en un puerto local fijo por VM + FreeRDP en su propia ventana (Windows App en Mac).
  La pestaña mantiene el túnel, y permite reconectar o desconectar.
- Todas las sesiones que quieras en pestañas; cerrar una pestaña cierra su túnel.
- Credenciales RDP en el llavero del sistema (KWallet, GNOME Keyring o el Llavero de Mac), nunca en la línea de comandos.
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

## Instalación en Linux

### Flatpak

Para PC (x86_64). Incluye VTE, FreeRDP y Google Cloud CLI. Descarga el archivo `.flatpak` de la
[última versión de Linux](https://github.com/bgzhangg/IapDeck/releases/tag/linux-v0.3.1) y, en la carpeta de descargas:

```bash
flatpak install --user ./IAP-Deck-0.3.1-x86_64.flatpak
flatpak run io.github.bgzhangg.IapDeck
```

Comparte con el sistema la sesión de gcloud (`~/.config/gcloud`) y las claves SSH (`~/.ssh`), así que
si ya iniciaste sesión con gcloud no tienes que repetirlo. Su configuración se guarda en
`~/.var/app/io.github.bgzhangg.IapDeck/config/iapdeck/`; la primera vez importa la de
`~/.config/iapdeck/`, si existe. Todavía no está en Flathub; para compilarlo tú, mira
[`build-aux/flatpak/README.md`](build-aux/flatpak/README.md).

### RPM para Fedora Workstation

Google Cloud CLI no está en los repositorios de Fedora, así que primero hay que añadir el de Google:

```bash
sudo tee /etc/yum.repos.d/google-cloud-sdk.repo <<'REPO'
[google-cloud-cli]
name=Google Cloud CLI
baseurl=https://packages.cloud.google.com/yum/repos/cloud-sdk-el9-x86_64
enabled=1
gpgcheck=1
repo_gpgcheck=0
gpgkey=https://packages.cloud.google.com/yum/doc/rpm-package-key.gpg
REPO
```

Después, descarga el `.rpm` de la [última versión de Linux](https://github.com/bgzhangg/IapDeck/releases/tag/linux-v0.3.1) y, en la carpeta de descargas:

```bash
sudo dnf install google-cloud-cli ./iapdeck-0.3.1-1.fc45.noarch.rpm
```

Está hecho y probado en Fedora 45.

### Desde el código, con distrobox

En Bazzite y Fedora Atomic también puedes ejecutar el código en una distrobox Fedora 45 con las
dependencias (GTK 4, libadwaita, VTE, libsecret, FreeRDP, Google Cloud CLI):

```bash
git clone https://github.com/bgzhangg/IapDeck.git
cd IapDeck
./scripts/setup-distrobox.sh          # crea la distrobox "iapdeck" y añade "IAP Deck" al menú
distrobox enter iapdeck -- gcloud auth login   # solo la primera vez
```

Abre **IAP Deck** desde el menú de aplicaciones o ejecuta `./bin/iapdeck`.
(También puedes iniciar sesión desde la propia app: el aviso «No hay una cuenta activa» tiene un botón.)

## Uso en Linux

Los atajos de la versión de Mac están en [`macos/README.md`](macos/README.md#atajos).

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

La configuración se guarda en `~/.config/iapdeck/config.json`.

## Requisitos en Google Cloud

- Una regla de firewall que permita `35.235.240.0/20` hacia los puertos que uses (22 para SSH,
  3389 para RDP).
- En tu cuenta, el rol `IAP-secured Tunnel User` (`roles/iap.tunnelResourceAccessor`) y permiso
  para ver las VMs (por ejemplo, `roles/compute.viewer`).

## macOS

La versión de Mac está en [`macos/`](macos/README.md) y usa el mismo formato de configuración. El RDP se abre en Windows App de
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
`iapdeck/ui/` (GTK), `tests/`. La versión de Mac tiene su propio código en `macos/`.

Los tests de las dos versiones se ejecutan en GitHub en cada cambio.

## Seguridad y licencia

Para avisar de una vulnerabilidad, mira [SECURITY.md](SECURITY.md).

Licencia Apache 2.0 (ver [`LICENSE.txt`](LICENSE.txt)). La versión de Mac incluye
[SwiftTerm](https://github.com/migueldeicaza/SwiftTerm), con licencia MIT.
