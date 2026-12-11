# IAP Deck para macOS — organizaciones, buscador y cuentas de gcloud

Amplía `2026-12-10-iap-deck-macos-design.md` (la v1 de Mac, ya construida en `macos/`).

## Intención

El usuario ve proyectos de **varias organizaciones** de Google Cloud. Añadir proyectos a mano
por ID no escala: quiere que la barra lateral los muestre **ordenados por organización** y
encontrarlos con un **buscador**. Además, la v1 de Mac no permite iniciar sesión ni cambiar de
cuenta de gcloud desde la app (solo dice «ejecuta `gcloud auth login`»); la versión de Linux sí,
y el usuario lo echa en falta.

## Objetivos

- La barra lateral muestra **todos los proyectos que ve la cuenta activa**, agrupados por
  **organización** (nombre legible), ordenados por nombre, sin escribir IDs.
- Las VMs de un proyecto se cargan **al desplegarlo** (no todas a la vez). La app recuerda qué
  proyectos estaban desplegados y los recarga al abrir.
- **Buscador** (⌘F) que filtra organizaciones (nombre), proyectos (nombre o ID) y VMs
  (nombre, IP o zona) de los proyectos ya cargados.
- **Cuentas de gcloud**, como en Linux:
  - la cuenta activa siempre a la vista;
  - cambiar entre las cuentas de `gcloud auth list`;
  - «Añadir otra cuenta…» e «Iniciar sesión de nuevo» abren `gcloud auth login [cuenta]` en
    una pestaña de terminal (gcloud abre el navegador); al terminar bien, la pestaña se cierra
    y todo se recarga;
  - si los tokens caducan (o no hay cuenta activa), un aviso visible con botón
    **Iniciar sesión**.
- Cambiar de cuenta recarga el árbol de organizaciones (cada cuenta ve cosas distintas).

## No objetivos

- Carpetas como nivel visible del árbol (solo organización → proyecto).
- Buscar VMs en proyectos que no se han cargado nunca.
- Guardar el árbol de organizaciones en disco (se pide a gcloud al abrir y con ⌘R).
- Favoritos, grupos y el resto de funciones de Linux posteriores a su v1.

## Anti-objetivos

- Reimplementar OAuth: el inicio de sesión lo hace `gcloud auth login`.
- Pedir permisos de organización para funcionar: sin ellos la app sigue funcionando y agrupa
  como pueda.
- Romper la compatibilidad de `config.json` con Linux.

## Enfoques considerados

- **A. Barra lateral con todo: organización → proyecto → VMs (elegido por el usuario).** Todo
  aparece solo; las VMs se cargan al desplegar el proyecto. Contra: no se buscan VMs de
  proyectos nunca abiertos.
- **B. Solo «mis proyectos» agrupados por organización**, añadidos con un explorador con
  buscador. Barra corta y búsqueda de VMs completa, pero con un paso manual por proyecto.

## Diseño

### Datos de gcloud

- Proyectos: `gcloud projects list --format json` → `projectId`, `name`, `lifecycleState`,
  `parent {type: organization|folder, id}`. Solo los `ACTIVE`.
- Organizaciones: `gcloud organizations list --format json` → `name: organizations/ID`,
  `displayName`. Si falla (sin permiso), se sigue sin nombres.
- Carpetas: un proyecto cuyo padre es una carpeta se coloca en la organización de la carpeta,
  subiendo con `gcloud resource-manager folders describe ID --format json`
  (`parent: organizations/X | folders/Y`), con caché por carpeta durante la carga.
- Grupo de cada proyecto:
  - organización conocida → su `displayName`;
  - organización sin nombre (sin permiso para listarla) → «Organización ID»;
  - carpeta que no se puede describir → «Carpetas sin acceso»;
  - sin padre → «Sin organización».
- Los grupos se ordenan por nombre, con «Sin organización» y «Carpetas sin acceso» al final;
  los proyectos, por nombre visible (y después por ID).
- Cuentas: `gcloud auth list --format json` (`account`, `status: ACTIVE`);
  cambiar: `gcloud config set account CUENTA`; iniciar sesión: `gcloud auth login [CUENTA]`.

### Barra lateral

```
┌──────────────────────────┐
│ 👤 ana@cliente-a.com  ▾   │  ← menú de cuenta
│ ⚠ La sesión de gcloud ha │  ← aviso solo si caduca
│   caducado [Iniciar sesión]
│ 🔍 Buscar                 │
│ ▾ cliente-a.com           │  ← organización (sección)
│   ▸ Web (proyecto-web)    │  ← proyecto plegado: sin cargar
│   ▾ Datos (proyecto-datos)│  ← desplegado: VMs cargadas
│      ● db-01  🐧          │
│ ▸ cliente-b.com           │
│ ▸ Sin organización        │
└──────────────────────────┘
```

- Organización: sección plegable. Proyecto: fila con nombre visible y el ID en gris, triángulo
  para desplegar, indicador de carga, ⚠ y mensaje si falla (como hoy).
- Desplegar un proyecto lo carga (`instances list`) la primera vez; ⌘R recarga el árbol y los
  proyectos desplegados. Menú contextual del proyecto: Actualizar.
- **Búsqueda**, sin distinguir mayúsculas:
  - si coincide la organización → se ven todos sus proyectos;
  - si coincide un proyecto (nombre o ID) → se ve el proyecto;
  - si coinciden VMs de un proyecto cargado → se ve el proyecto (desplegado) con esas VMs;
  - mientras se busca, las organizaciones y proyectos con coincidencias se muestran abiertos.
- Proyectos que la cuenta no lista pero el usuario añadió a mano (⌘N, como hoy; p. ej. solo
  tiene permisos de Compute): aparecen en un grupo **«Añadidos a mano»** al principio.

### Configuración

- `projects` sigue siendo la lista de proyectos **añadidos a mano** (formato Linux).
- Proyectos desplegados: `macos.expanded_projects` (lista de IDs), para no mezclarlo con la
  lista de Linux.

### Cuentas e inicio de sesión

- Cabecera de la barra lateral con la cuenta activa y un menú: cuentas (✓ en la activa),
  «Añadir otra cuenta…», «Iniciar sesión de nuevo».
- Pestaña de inicio de sesión: terminal (SwiftTerm, como SSH) con `gcloud auth login [cuenta]`;
  una sola a la vez. Al salir con código 0 se cierra sola y se recarga todo; si no, queda
  abierta con «Sesión terminada».
- Error de autenticación al cargar el árbol o un proyecto → aviso «La sesión de gcloud (de
  CUENTA) ha caducado» con **Iniciar sesión** (inicia sesión con la cuenta activa).
- Sin cuenta activa → mismo aviso con «No hay ninguna cuenta activa» y **Iniciar sesión**.

## Cambio del 2026-12-11: barra con tus proyectos, explorador al añadir y favoritos

Tras probar el enfoque A, el usuario pidió que por defecto **no salgan todas las
organizaciones**: ver todos los proyectos y organizaciones es para el momento de añadir.

- La barra lateral muestra solo los proyectos de `projects` (como en Linux), agrupados por
  organización; los que la cuenta no lista van a «Otros proyectos».
- «Añadir proyectos» (⌘N) es un explorador con todas las organizaciones y proyectos de la
  cuenta, buscador, selección múltiple y un campo para un ID que la cuenta no lista.
- **Favoritos** (clave `favorites` de Linux, claves «proyecto/zona/vm»): sección arriba de
  todo; sus proyectos se cargan al abrir aunque estén plegados.
- Las organizaciones (y Favoritos) se pliegan con un clic en la cabecera, con la flecha siempre
  visible; se recuerda en `macos.collapsed_groups`. ⌥⌘← / ⌥⌘→ pliegan o despliegan todas.

## Lo que queda al constructor

- Organización del código en `IAPDeckCore` y en la app, y cómo se modelan árbol y búsqueda.
- Concurrencia al describir carpetas (en serie o pocas a la vez).
- Detalles visuales del menú de cuenta y del aviso.

## Cómo se verifica

- Núcleo: tests con JSON de ejemplo de `projects list`, `organizations list`,
  `folders describe` y `auth list`, incluidos permisos denegados y carpetas anidadas.
- App: tests del modelo con un ejecutor falso (agrupación, búsqueda, carga al desplegar, cambio
  de cuenta, aviso de sesión caducada, pestaña de inicio de sesión).
- Prueba con un `gcloud` falso (`IAPDECK_CONFIG`).
- **[Usuario]** con su cuenta real: varias organizaciones, carpetas, cambio de cuenta e inicio
  de sesión.
