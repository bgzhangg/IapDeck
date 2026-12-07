# Flatpak de IAP Deck

Compilar e instalar localmente:

```bash
flatpak install --user flathub org.gnome.Sdk//51 org.gnome.Platform//51
flatpak-builder --user --install --force-clean flatpak-build build-aux/flatpak/io.github.bgzhangg.IapDeck.yml
flatpak run io.github.bgzhangg.IapDeck
```

Revisar con el linter de Flathub:

```bash
flatpak install --user flathub org.flatpak.Builder
flatpak run --command=flatpak-builder-lint org.flatpak.Builder manifest build-aux/flatpak/io.github.bgzhangg.IapDeck.yml
```

## Módulos incluidos

| Módulo | Por qué |
|---|---|
| VTE 0.84 (GTK 4) | Terminal de las sesiones SSH; no viene en el runtime de GNOME |
| FreeRDP 3 (`xfreerdp`) | Sesiones RDP a VMs Windows |
| Google Cloud CLI | `gcloud compute ssh/scp/start-iap-tunnel`; incluye su propio Python. Sin `gsutil` ni `bq` |

`ssh`, `scp` y `ssh-keygen` vienen en el runtime.

## Permisos (justificación para la revisión de Flathub)

| Permiso | Motivo |
|---|---|
| `--share=network` | Túneles IAP y API de Google Cloud |
| `--socket=wayland` + `--socket=x11` | La app es GTK 4 (Wayland); FreeRDP abre la sesión RDP con su cliente X11 (`xfreerdp`). El linter avisa `finish-args-contains-both-x11-and-wayland`: hay que pedir la excepción con este motivo |
| `--socket=pulseaudio` | Sonido de la sesión RDP |
| `--socket=ssh-auth` | Claves del agente SSH del usuario |
| `--filesystem=~/.config/gcloud:create` | Compartir la sesión de gcloud con el sistema (evita volver a iniciar sesión y mantiene una sola configuración) |
| `--filesystem=~/.ssh:create` | `gcloud compute ssh` crea y usa `~/.ssh/google_compute_engine` y `google_compute_known_hosts` |
| `--filesystem=xdg-config/iapdeck:ro` | Importar en la primera ejecución la configuración de la versión sin Flatpak |
| `--talk-name=org.freedesktop.secrets` (+ nombres de KWallet) | Guardar las contraseñas RDP en el llavero del sistema; en KDE hay que poder activar KWallet |
| `--device=dri` | Renderizado acelerado de GTK 4 |

## Pendiente antes de enviar a Flathub

- El ID `io.github.bgzhangg.IapDeck` exige que exista `https://github.com/bgzhangg/IapDeck`
  (error del linter `appid-url-not-reachable`): renombrar el repo o cambiar el ID.
- Capturas reales en `data/screenshots/` (el metainfo ya apunta a `main.png`).
- Publicar un tag (`v0.2.0`) y cambiar en el manifiesto la fuente `type: dir` por `type: git` con `tag` y `commit`.
