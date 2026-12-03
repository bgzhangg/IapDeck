# IAP Deck — diseño

## Intención

El usuario se conecta a menudo a varias VMs de Google Cloud mediante IAP y trabaja
en ellas en paralelo. En Windows usaba IAP Desktop por su interfaz: árbol de
proyectos/VMs y muchas sesiones abiertas a la vez. Ahora usa Bazzite (Fedora 45,
KDE, Wayland) y necesita la misma comodidad en Linux.

IAP Desktop no es portable (WinForms, control ActiveX de RDP, control de Windows
Terminal, Registro), así que se reescribe desde cero como app nativa de Linux en
el mismo repositorio.

## Objetivos

- Árbol lateral: proyectos añadidos por el usuario → VMs, con estado y SO, y búsqueda.
- Doble clic / botón Conectar:
  - VM Linux → pestaña SSH con terminal integrada.
  - VM Windows → túnel IAP + sesión RDP.
- Muchas sesiones en paralelo, cada una en su pestaña; cerrar pestaña = cerrar túnel.
- Reconectar una sesión caída.
- Credenciales RDP guardadas en el llavero del sistema (libsecret / KWallet).
- Encender / apagar / reiniciar una VM desde el menú contextual.

## No objetivos (v1)

Transferencia de archivos, log del puerto serie, gestión avanzada (OS Login keys,
usuarios de Windows), políticas de grupo, empaquetado Flatpak.

## Anti-objetivos

- Pasar contraseñas en la línea de comandos (visibles en `ps`).
- Reimplementar autenticación OAuth propia: se usa la sesión de `gcloud`.

## Restricciones

- Bazzite es inmutable: todo corre dentro de una distrobox Fedora 45 (`iapdeck`)
  creada por `scripts/setup-distrobox.sh`; el lanzador se exporta al menú del anfitrión.
- GTK4 no admite XEmbed: **FreeRDP no se puede incrustar** dentro de una pestaña.
  La sesión RDP abre su propia ventana; la pestaña muestra estado, Reconectar y
  Desconectar, y mantiene vivo el túnel. (`gtk-frdp` no está empaquetado en Fedora.)

## Enfoques considerados

1. Portar a .NET 8 + Avalonia reutilizando el núcleo C#: sin terminal ni RDP
   incrustables maduros; mucho trabajo.
2. **App nueva GTK4 + libadwaita en Python (elegido)**: VTE para terminales,
   FreeRDP para RDP, `gcloud` para auth, inventario y túneles.
3. Perfiles de Remmina generados por script: barato, pero sin la experiencia de IAP Desktop.

## Diseño

Paquete `iapdeck/`:

| Módulo | Responsabilidad |
|---|---|
| `model.py` | `Instance` (dataclass), parseo del JSON de `gcloud`, detección de SO (licencias/guestOsFeatures con "windows") |
| `gcloud.py` | Construcción de comandos `gcloud` y ejecución asíncrona (hilo + `GLib.idle_add`) |
| `tunnel.py` | `IapTunnel`: puerto libre, `gcloud compute start-iap-tunnel`, espera a que el puerto acepte conexiones, parada |
| `rdp.py` | Construye argumentos de FreeRDP y los pasa por `/args-from:stdin`; lanza `xfreerdp` |
| `secrets.py` | Guardar/leer credenciales RDP con libsecret |
| `config.py` | JSON en `~/.config/iapdeck/config.json`: proyectos, usuario/dominio RDP por VM |
| `ui/window.py` | `Adw.ApplicationWindow`: `Gtk.Paned` con barra lateral + `Adw.TabView` |
| `ui/sidebar.py` | Árbol proyectos→VMs (`Gtk.TreeListModel`), filtro, menú contextual |
| `ui/ssh_page.py` | Pestaña VTE que ejecuta `gcloud compute ssh --tunnel-through-iap` |
| `ui/rdp_page.py` | Pestaña de estado para una sesión RDP + túnel |
| `ui/dialogs.py` | Añadir proyecto, credenciales RDP |

Lógica pura (modelo, comandos, configuración, puertos) con pruebas `pytest`.

## Decisiones tomadas por el implementador

- Nombre "IAP Deck" (para no usar la marca "IAP Desktop"), id `io.github.bgzhangg.IapDeck`.
- SSH vía `gcloud compute ssh --tunnel-through-iap`: gcloud gestiona claves y OS Login.
- `xfreerdp` (XWayland) con `/dynamic-resolution /cert:tofu`.
