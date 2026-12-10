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
  gcloud auth login
  ```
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

Tests (núcleo y app):

```bash
macos/test.sh
```

## Estructura

- `IAPDeckCore/` — paquete Swift sin interfaz (solo Foundation y Security): modelo de
  instancias, comandos de `gcloud`, archivo `.rdp`, configuración, túnel IAP, localizador de
  `gcloud`, Llavero. Tests con `IAPDeckCore/test.sh`.
- `IAPDeck/` — la app (SwiftUI/AppKit): `AppModel`, barra lateral (`Sidebar/`) y pestañas (`Sessions/`).
- `IAPDeckTests/` — tests de la app.
- `Support/Info.plist`, `scripts/build-app.sh` — empaquetado del `.app`.
