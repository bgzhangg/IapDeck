#!/usr/bin/env bash
# Crea (o actualiza) la distrobox "iapdeck" con todas las dependencias
# y exporta el lanzador al menú del sistema anfitrión.
set -euo pipefail

BOX=${IAPDECK_BOX:-iapdeck}
IMAGE=${IAPDECK_IMAGE:-registry.fedoraproject.org/fedora-toolbox:45}
REPO_DIR="$(cd "$(dirname "$0")/.." && pwd)"

if ! distrobox list | awk -F'|' '{gsub(/ /,"",$2); print $2}' | grep -qx "$BOX"; then
    distrobox create --yes --name "$BOX" --image "$IMAGE"
fi

distrobox enter "$BOX" -- bash -s <<'INNER'
set -euo pipefail
if [ ! -f /etc/yum.repos.d/google-cloud-sdk.repo ]; then
sudo tee /etc/yum.repos.d/google-cloud-sdk.repo >/dev/null <<'REPO'
[google-cloud-cli]
name=Google Cloud CLI
baseurl=https://packages.cloud.google.com/yum/repos/cloud-sdk-el9-x86_64
enabled=1
gpgcheck=1
repo_gpgcheck=0
gpgkey=https://packages.cloud.google.com/yum/doc/rpm-package-key.gpg
REPO
fi
sudo dnf install -y \
    python3-gobject gtk4 libadwaita vte291-gtk4 libsecret \
    freerdp google-cloud-cli python3-pytest \
    adwaita-icon-theme
INNER

# Lanzador e icono en el menú del anfitrión.
mkdir -p "$HOME/.local/share/applications"
for d in scalable symbolic; do
    mkdir -p "$HOME/.local/share/icons/hicolor/$d/apps"
    cp "$REPO_DIR"/data/icons/hicolor/$d/apps/*.svg "$HOME/.local/share/icons/hicolor/$d/apps/"
done
sed "s|@REPO_DIR@|$REPO_DIR|g; s|@BOX@|$BOX|g" \
    "$REPO_DIR/data/iapdeck-distrobox.desktop.in" \
    > "$HOME/.local/share/applications/io.github.bgzhangg.IapDeck.desktop"

echo "Listo. Ejecuta: distrobox enter $BOX -- gcloud auth login   (solo la primera vez)"
echo "Luego abre 'IAP Deck' desde el menú o ejecuta: $REPO_DIR/bin/iapdeck"
