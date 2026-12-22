%global source_date_epoch_from_changelog 0

Name:           iapdeck
Version:        @VERSION@
Release:        1%{?dist}
Summary:        Conecta por SSH y RDP a VMs de Google Cloud mediante IAP

License:        Apache-2.0
URL:            https://github.com/bgzhangg/IapDeck
Source0:        %{name}-%{version}.tar.gz
BuildArch:      noarch

BuildRequires:  meson
BuildRequires:  python3-devel
BuildRequires:  desktop-file-utils
BuildRequires:  appstream
BuildRequires:  /usr/bin/gtk4-update-icon-cache

Requires:       python3-gobject
Requires:       gtk4
Requires:       libadwaita
Requires:       vte291-gtk4
Requires:       libsecret
Requires:       freerdp
Requires:       openssh-clients
# No está en los repositorios de Fedora, sino en el de Google: ver el README.
Recommends:     google-cloud-cli

%description
IAP Deck abre sesiones SSH y RDP con muchas máquinas virtuales de Google Cloud
a la vez, a través de Identity-Aware Proxy, así que no necesitan IP pública.
Necesita Google Cloud CLI (gcloud), que se instala desde el repositorio de Google.

%prep
%autosetup

%build
%meson -Dtests=false
%meson_build

%install
%meson_install
# Compilado ya, para que Python no deje archivos sueltos si se ejecuta como root.
%py_byte_compile %{python3} %{buildroot}%{_datadir}/iapdeck

%check
desktop-file-validate %{buildroot}%{_datadir}/applications/io.github.bgzhangg.IapDeck.desktop
appstreamcli validate --no-net %{buildroot}%{_datadir}/metainfo/io.github.bgzhangg.IapDeck.metainfo.xml

%files
%license LICENSE.txt
%doc README.md README.en.md
%{_bindir}/iapdeck
%{_datadir}/iapdeck/
%{_datadir}/applications/io.github.bgzhangg.IapDeck.desktop
%{_datadir}/metainfo/io.github.bgzhangg.IapDeck.metainfo.xml
%{_datadir}/icons/hicolor/scalable/apps/io.github.bgzhangg.IapDeck.svg
%{_datadir}/icons/hicolor/symbolic/apps/io.github.bgzhangg.IapDeck-symbolic.svg
