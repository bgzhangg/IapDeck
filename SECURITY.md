# Seguridad · Security

**No abras un issue público para una vulnerabilidad.** Avisa en privado desde
[Security → Report a vulnerability](https://github.com/bgzhangg/IapDeck/security/advisories/new).
Solo la última versión publicada recibe correcciones.

**Please don't open a public issue for a vulnerability.** Report it privately through
[Security → Report a vulnerability](https://github.com/bgzhangg/IapDeck/security/advisories/new).
Only the latest release gets fixes.

## Cómo maneja la app tus datos

- Las contraseñas RDP se guardan solo en el llavero del sistema. No se escriben en la
  configuración, en los archivos `.rdp` ni en la línea de comandos.
- En Mac, la contraseña se copia al portapapeles para pegarla en Windows App y se borra a los 30 s.
- La sesión de Google es la de `gcloud`: la app no lee ni guarda sus credenciales.
- Los túneles escuchan solo en `localhost`, pero cualquier programa de tu equipo puede usarlos
  mientras están abiertos.
- La app no envía datos a nadie: solo se comunica con Google Cloud, mediante `gcloud`, y con tus VMs.
