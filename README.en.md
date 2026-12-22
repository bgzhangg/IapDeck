# IAP Deck

[Español](README.md)

Connect over SSH and RDP to many Google Cloud VMs at once, through
[Identity-Aware Proxy (IAP)](https://cloud.google.com/iap/docs/using-tcp-forwarding), so your VMs
don't need public IP addresses. There is a **Linux** version (GTK 4) and a native **Mac** version
(SwiftUI) with the same features.

![IAP Deck on Linux with two SSH sessions in tabs](data/screenshots/main.png)

> **Beta, and in Spanish only for now.** The app is new and has had little testing against real
> VMs. If something breaks, [open an issue](https://github.com/bgzhangg/IapDeck/issues) — English
> is fine.

## Features

- Projects grouped by organization, with a browser to pick the ones you want at hand.
- SSH terminals in tabs, or tiled in a grid that can type into all of them at once.
- RDP to Windows VMs with FreeRDP (Linux) or Microsoft's Windows App (Mac). Passwords stay in the
  system keyring, never on the command line or in the config file.
- Tunnels to any port, file transfer over SCP, live serial port output and Windows password reset.
- Favorites, VM groups, session restore, auto refresh, notifications and several gcloud accounts.

## Install

**Mac** (macOS 14 or later, Apple Silicon or Intel): download the zip from
[Releases](https://github.com/bgzhangg/IapDeck/releases/latest) and move the app to Applications.
It isn't signed with an Apple certificate, so the first time you have to allow it in System
Settings → Privacy & Security → **Open Anyway**. You also need the
[Google Cloud CLI](https://cloud.google.com/sdk/docs/install) and, for Windows VMs,
[Windows App](https://apps.apple.com/app/id1295203466).

**Bazzite, Fedora Atomic and other distributions** (x86_64): download the `.flatpak` from the
[Linux release](https://github.com/bgzhangg/IapDeck/releases/tag/linux-v0.3.1). It bundles VTE, FreeRDP and the Google Cloud CLI.

```bash
flatpak install --user ./IAP-Deck-0.3.1-x86_64.flatpak
```

**Fedora Workstation**: download the `.rpm` from the [Linux release](https://github.com/bgzhangg/IapDeck/releases/tag/linux-v0.3.1). You also need the
[Google Cloud CLI](https://cloud.google.com/sdk/docs/install#rpm), which comes from Google's repository.

```bash
sudo dnf install ./iapdeck-0.3.1-1.fc45.noarch.rpm
```

## Google Cloud requirements

- A firewall rule allowing `35.235.240.0/20` to the ports you use (22 for SSH, 3389 for RDP).
- The `IAP-secured Tunnel User` role (`roles/iap.tunnelResourceAccessor`) and permission to view
  the VMs (for example `roles/compute.viewer`).

## About

An independent project, not affiliated with Google or Microsoft. Inspired by
[IAP Desktop](https://github.com/GoogleCloudPlatform/iap-desktop), Google's Windows app, but
written from scratch. Apache 2.0 license; the Mac app includes
[SwiftTerm](https://github.com/migueldeicaza/SwiftTerm) (MIT). To report a vulnerability, see
[SECURITY.md](SECURITY.md).
