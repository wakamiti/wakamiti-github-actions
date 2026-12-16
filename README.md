# wakamiti-github-actions

Workflows reutilizables de GitHub Actions para los proyectos Maven de Wakamiti: validan el código, publican snapshots y
preparan y publican las releases y los hotfixes. Cada repositorio solo tiene unos pocos ficheros finos (*callers*, en
`src/`) que dicen cuándo se ejecuta algo y llaman a los workflows de aquí, donde está la lógica. Cada workflow empieza con un
comentario que explica qué hace, sus entradas y lo que necesita.

## Cómo funciona

El flujo es *git-flow* con la versión y el changelog automatizados:

- **`develop`**: integración. Todo llega mediante pull request. De ella sale la versión `SNAPSHOT`.
- **`main`**: lo que está en producción. Solo cambia al fusionar un pull request de release.
- **`release/vX.Y.Z`**: la crea y la mantiene un bot. Nadie la edita a mano.
- **`hotfix/*`**: corrección urgente, creada desde `main`.

Tres ideas explican el resto:

1. **Los [Conventional Commits](https://www.conventionalcommits.org) son la fuente de verdad.** El título de cada PR (con
   *squash* pasa a ser el mensaje del commit) decide la siguiente versión y el changelog.
2. **La versión del `pom.xml` y `CHANGELOG.md` los escribe el bot, nunca una persona.** Editarlos a mano genera conflictos al
   devolver la release a `develop`.
3. **Fusionar el PR `release/vX.Y.Z` → `main` es la decisión de publicar.** Hasta entonces el bot lo mantiene al día con cada
   cambio que llega a `develop`.

```mermaid
gitGraph
   commit id: "v1.0.0" tag: "v1.0.0"
   branch develop
   checkout develop
   commit id: "feat: add export"
   commit id: "fix: empty steps"
   branch release
   commit id: "chore(release): v1.1.0"
   checkout main
   merge release tag: "v1.1.0"
   checkout develop
   merge main
   commit id: "next SNAPSHOT 1.1.1"
```

La rama `release` del dibujo es `release/v1.1.0`.

## Un cambio de principio a fin

Desde la última release `v1.0.0`:

| # | Qué ocurre | Workflow | Resultado |
|---|---|---|---|
| 1 | Abres un PR a `develop` titulado `feat(api): add bulk export` | `validate`, `pr_title` | Compila, tests, Sonar y comprueba el título. |
| 2 | Lo fusionas con *squash* | `snapshot` | Se publica `1.0.1-SNAPSHOT` en GitHub Packages. |
| 2 | (a la vez) | `release_pr` | El bot calcula la versión (`1.1.0`), genera el changelog y abre o actualiza el PR `release/v1.1.0` → `main`. Cada nuevo cambio en `develop` lo regenera. |
| 3 | Se abre o actualiza el PR de release | `validate` | Además valida la release: versión no `SNAPSHOT`, tag inexistente, changelog sin `[unreleased]`. |
| 4 | Revisas el PR y lo fusionas (con *merge commit*, no *squash*) | `publish` | Sube la release a Maven Central y crea el tag `v1.1.0` y la GitHub Release. |
| 5 | (a continuación) | `back_merge` | Fusiona `main` en `develop` y lo pasa a `1.1.1-SNAPSHOT`. |
| 6 | Publicas el despliegue en el Central Portal | (manual) | Con `autoPublish=false` (`wakamiti-parent`), la versión no es pública hasta este paso. |

La `SNAPSHOT` de `develop` es solo provisional: la versión real de la próxima release la calcula `release_pr` desde los
commits. Si desde el último tag solo hay `chore`, `ci`, `test`..., no hay PR de release.

## Workflows

Los callers que cada repositorio copia en `.github/workflows/`:

| Caller (`src/`) | Se activa con | Qué hace |
|---|---|---|
| `validate.yml` | Pull request | `validate_code` (compila, tests, Sonar). Si es de `release/*` a `main`, valida además la versión (`status` → `validate_version`) y, con `PACKAGE_DIST=true`, construye las distribuciones (`package`). |
| `pr_title.yml` | Pull request | `pr_title`: el título sigue Conventional Commits. |
| `snapshot.yml` | Push a `develop` con cambios de código o dependencias | `validate_code` → `snapshot`: publica la `SNAPSHOT`. |
| `release_pr.yml` | Push a `develop`, o manual | `release_pr` → `create_pr`: mantiene el PR de release. |
| `hotfix_pr.yml` | Push a `hotfix/**` | Lo mismo, con esa rama como origen. |
| `publish.yml` | PR fusionado a `main` desde `release/*` (también el de un hotfix), o manual desde `main` | `validate_code` → `status` → `deploy` → `back_merge` (solo `release/*`) y `package` (con `PACKAGE_DIST=true`). No hace nada si el PR no se fusionó, si el origen no es `release/*`, o si se lanzó a mano fuera de `main`. |

Este repositorio tiene además tres workflows propios: `lint.yml` (comprobaciones estáticas en cada PR), `release.yml` (al fusionar a
`main`, crea los tags; ver [versionado](#versionado-secretos-y-variables)) y `sync_callers.yml` (manual: copia los callers a otros
repositorios, según `.github/syncs.yml`).

Las piezas que merece la pena conocer:

- **`release_pr`** calcula la versión con [git-cliff](https://git-cliff.org) (`feat` → *minor*, `fix` → *patch*, `!` o
  `BREAKING CHANGE` → *major*; configuración en `.github/actions/release-notes/cliff.toml`) y regenera `release/vX.Y.Z` desde cero
  en cada ejecución, en un único commit `chore(release): vX.Y.Z`, que sube con `--force`. Reglas:
  - El commit lleva un trailer `Release-Source`: solo se borran las ramas `release/*` del mismo origen, así que la release de
    `develop` y la de un hotfix pueden coexistir.
  - Falla si la versión de `develop` no es `SNAPSHOT` (suele significar que el `back_merge` anterior no terminó).
  - Un `[unreleased]` escrito a mano se sustituye por las notas generadas, con un aviso en el log.
  - No hace nada mientras haya en `main` una release sin tag: `publish` está desplegando (el tag es lo último que crea) o falló.
    Vuelve a ejecutarse cuando `back_merge` reabre `develop`.
  - Para ver en local qué saldría: `git cliff --config .github/actions/release-notes/cliff.toml --unreleased --bump`.
- **`deploy`** sube la release a Maven Central firmada con GPG, crea el tag y la GitHub Release y adjunta los artefactos.
- **`back_merge`** fusiona `main` en `develop` y pone la siguiente `SNAPSHOT` (*patch*). Si hay conflicto no fuerza nada: sube una
  rama `merge/<tag>` y abre un PR para resolverlo a mano, sin cambiar la versión.
- **`package`** (opcional, `PACKAGE_DIST=true`) es para los proyectos que se entregan como un archivo por plataforma
  (`wakamiti-runtime`: el servicio y el CLI, con un JRE reducido). El CLI en Go y el JRE de `jlink` no se pueden compilar de
  forma cruzada, así que construye en un runner de cada plataforma (Linux x64 y arm64, Windows, macOS arm64 y x64; configurable
  con `PACKAGE_MATRIX`). Ejecuta `./mvnw clean install -DskipTests` (el test de integración de la distribución sí corre) y
  comprueba que existe un `target/wakamiti-<so>-<arq>.zip` o `.tar.gz` con el nombre resuelto. En el PR de release solo construye;
  al publicar, construye desde el tag y adjunta los archivos a la GitHub Release.

Y dos acciones compuestas en `.github/actions/`: `setup-maven` (permiso de ejecución de `mvnw`, JDK, caché de Maven y acceso a GitHub Packages y Maven Central) y
`release-notes` (versión y changelog con git-cliff).

## Convenciones

**Título del PR** (con *squash*, el mensaje del commit; un check lo valida):

| Título | Efecto |
|---|---|
| `feat(api): add bulk export` | Entrada en *Added*. Versión *minor*. |
| `fix(parser): handle empty steps` | Entrada en *Fixed*. Versión *patch*. |
| `feat!: drop deprecated option` | Cambio incompatible. Versión *major*. |
| `perf`, `refactor`, `revert` | Entrada en el changelog. Versión *patch*. |
| `chore`, `ci`, `test`, `style`, `build`, `docs` | No aparecen en el changelog ni suben la versión de un proyecto Maven (sin otros tipos, no hay PR de release). Este repositorio es distinto: ver [Versionado](#versionado-secretos-y-variables). |

Un cambio incompatible también se declara con una línea `BREAKING CHANGE: descripción` en el cuerpo del commit.

**Un PR, un cambio.** Si no se puede dividir y necesita varias líneas en el changelog, las lista en su descripción, una por
línea y con el mismo formato (`feat(api): ...`). El resto de la descripción se ignora. La plantilla de PR
(`src/pull_request_template.md`) lo recuerda; sus ejemplos no empiezan una línea con un tipo, porque se convertirían en entradas.

El `!` marca un cambio incompatible con cualquier tipo, incluidos los que no suben la versión. `docs` es para la documentación del
código del propio repositorio: en `wakamiti-docs`, el contenido de la documentación se escribe como `feat` (contenido nuevo) o `fix`
(corrección), y `docs` queda para la documentación del código de la web.

El changelog es [Keep a Changelog](https://keepachangelog.com): una sección `## [X.Y.Z] - AAAA-MM-DD` por versión.

## Hotfix

1. Crea `hotfix/<nombre>` desde `main` (el nombre describe la corrección, sin versión: la calcula el bot), haz commits `fix: ...` y push.
2. `hotfix_pr` genera `release/vX.Y.Z` (versión *patch* si solo hay `fix`) y abre el PR a `main`. Ese PR sale de la rama
   `release/vX.Y.Z`, no de `hotfix/<nombre>`: el bot es quien escribe la versión y el changelog, y lo hace en la rama
   `release/*`, sin tocar la tuya. `hotfix/*` es solo la rama donde trabajas; un PR de `hotfix/*` a `main` no se valida
   ni se publica.
3. Revísalo y fusiónalo: `publish` despliega.
4. `back_merge` intenta fusionar `main` en `develop`. Con un hotfix casi siempre hay conflicto de versión: se abre un PR
   `merge/vX.Y.Z`; resuélvelo **conservando la `SNAPSHOT` de `develop`** y fusiónalo con *merge commit*.

## Adoptar el flujo en un repositorio

1. **Ramas y proyecto**: `main` y `develop`; `develop` en `X.Y.Z-SNAPSHOT`; `CHANGELOG.md`, `mvnw` (Maven 3.9 o superior) y el tag de
   la última release (sin releases, la primera será la `0.1.0`).
2. **Callers**: añade el repositorio a `.github/syncs.yml`, que dice qué ficheros recibe cada repositorio (por defecto `validate`,
   `pr_title`, `snapshot`, `release_pr`, `hotfix_pr` y `publish`, la plantilla de PR y `CONTRIBUTING.md`), y lanza *Sync callers*
   (Actions de este repositorio, ejecución manual) con su nombre. Abre en él un PR `chore/update-callers`; fusiónalo con *squash*.
   El sync no borra ficheros: si quitas un caller de la lista de un repositorio, bórralo allí a mano.
3. **Ajustes del repositorio**:
   - Permitir *squash* y *merge commit*, con "Default to pull request title and description".
   - *Rulesets* (el método se restringe por rama de destino): `main` solo **merge commit**; `develop` **squash** y **merge commit**.
     Cada tipo de PR tiene su método:

     | PR | Método |
     |---|---|
     | Feature, fix... → `develop` | **squash** (un commit con el título del PR) |
     | `release/*` → `main` | **merge commit** |
     | `merge/vX.Y.Z` → `develop` (lo abre `back_merge` por un conflicto) | **merge commit** |

     Los dos últimos **deben** ser *merge commit*: con *squash*, los commits de `develop` o el tag de `main` no pasan a ser
     ancestros, y `release_pr` volvería a ofrecer commits ya publicados. `develop` tiene que admitir *merge commit* por el PR
     `merge/*`, y el ruleset no distingue tipos de PR: que los demás usen *squash* es una convención, no se puede imponer.
   - PR obligatorio y checks de `validate` y `pr_title` obligatorios en ambas. La GitHub App debe poder hacer push a `develop`.
4. **Secretos y variables** (tabla de abajo). Un repo que entrega un archivo por plataforma define también `PACKAGE_DIST=true`.
5. Retira lo del flujo anterior, si lo había: el commit `#ready`, el `[unreleased]` a mano y los workflows `init_release.yml`,
   `init_hotfix.yml` y `release.yml` del repositorio.

## Solución de problemas

| Síntoma | Causa y solución |
|---|---|
| No aparece el PR de release | No hay cambios publicables desde el último tag (el log dice *No releasable commits*), o faltan `APP_ID`/`APP_KEY`. |
| `release_pr`: *merged into main but not tagged yet* | Hay una release fusionada sin tag: `publish` está en curso o falló. Si falló, relánzalo (manual, desde `main`). Si descartaste el despliegue en Maven Central, borra la release de GitHub y vuelve a lanzar `publish`. |
| `release_pr`: *is not a snapshot* | `develop` no tiene `-SNAPSHOT`: el `back_merge` anterior no terminó. Ponlo en la siguiente `SNAPSHOT` a mano. |
| El PR de release no ejecuta `validate` | El push se hizo con el `GITHUB_TOKEN`, que no dispara workflows. Configura `APP_ID` y `APP_KEY`. |
| `publish` falla en `deploy` con *not a merge commit* | El PR de release se fusionó con *squash* o *rebase*. No se ha desplegado nada: revierte esa fusión en `main` (con un PR) y vuelve a fusionar el PR de release con *merge commit*. |
| La release incluye commits ya publicados | Un PR de release anterior se fusionó con *squash* antes de existir esta comprobación o con el ruleset desactivado. |
| Se abrió un PR `merge/vX.Y.Z` hacia `develop` | `back_merge` encontró conflictos: resuélvelos, deja `develop` en la siguiente `SNAPSHOT` y fusiónalo con *merge commit*. |
| `validate_version` falla | Alguien editó `release/*` a mano o la versión ya tiene tag. La rama se regenera con el siguiente push a `develop`. |
| `package` falla con *No distribution archive* o *unresolved property* | No hay archivo, o su nombre lleva `${os.detected.classifier}` sin resolver (falta la extensión `os-maven-plugin`). |

## Versionado, secretos y variables

Los repositorios referencian los workflows por **tag mayor**, nunca por rama (`.../validate_code.yml@v1`). Las acciones
de `.github/actions` también van por `@v1`, y las actions de terceros están fijadas por SHA (Dependabot propone las
actualizaciones).

Los tags los crea `release.yml` al fusionar a `main` un cambio de `.github/workflows`, `.github/actions` o `src` (no los de solo
documentación):

- Un tag de versión inmutable `vX.Y.Z`, con la siguiente versión calculada desde los commits como en `release_pr` (si ninguno
  cuenta para el changelog, sube el *patch*: los repositorios reciben igualmente el cambio). La primera es `v1.0.0`.
- El tag mayor `vX`, que se mueve a ese mismo commit.

Un cambio incompatible (`!`) **no** se publica solo en el mayor actual: el workflow falla y hay que lanzar *Release* a mano con
`allow_major`, que crea `v2.0.0` y `v2` sin tocar `v1`.

**Los callers no se sincronizan solos.** La lógica llega a los repositorios por el tag mayor, pero el caller (cuándo se ejecuta cada
workflow) es un fichero de cada repositorio. Por eso, dentro de una versión mayor un cambio de un caller tiene que seguir siendo
compatible con los workflows de esa versión, y un cambio incompatible es una versión mayor nueva. Cuando cambia un caller de `src/`,
lanza *Sync callers* con los repositorios afectados (nombres separados por comas, o `all`; solo los de `.github/syncs.yml`): abre un
PR por repositorio con un token limitado a ese repositorio.

Si el repositorio no tiene ningún tag de versión, `release.yml` crea antes `v1`: el workflow de tags usa `release-notes@v1` y no
podría arrancar sin él.

| Nombre | Tipo | Uso |
|---|---|---|
| `APP_ID`, `APP_KEY` | secret (organización) | GitHub App para empujar `release/*` y `develop`, crear el PR, crear los tags de este repositorio y, en *Sync callers*, abrir los PR de los callers en otros repositorios. |
| `API_TOKEN` | secret | *Deprecado*: sustituto del token de la App al crear el PR. |
| `SONAR_TOKEN` | secret | SonarQube. |
| `CENTRAL_USER`, `CENTRAL_PASSWORD`, `GPG_SECRET_KEY`, `GPG_SECRET_KEY_PASSWORD` | secret | Maven Central y firma. |
| `PACKAGES_URL`, `SONAR_HOST_URL` | variable | GitHub Packages y SonarQube. |
| `PACKAGE_DIST`, `PACKAGE_MATRIX` | variable | `true` activa `package`; `PACKAGE_MATRIX` (JSON, opcional) cambia las plataformas. |

La App necesita permisos de *Contents* y *Pull requests* (lectura y escritura) y *Members* de la organización (lectura, para pedir
la revisión del equipo `reviewers`). *Sync callers* necesita además *Workflows* (escritura), porque GitHub rechaza a una App el push
de ficheros de `.github/workflows` sin él. Sin la App los workflows funcionan, pero los pushes con el `GITHUB_TOKEN` no disparan
otros workflows, el PR se crea con `API_TOKEN` y `back_merge` no puede empujar a un `develop` protegido.

## Pruebas

Los workflows se prueban en local con [act](https://github.com/nektos/act), junto con servicios simulados (Gitea, Nexus y una API de
GitHub simulada con WireMock). Cada prueba monta un repositorio en el servidor git, ejecuta un workflow y comprueba jobs, ramas,
tags, ficheros y las peticiones a la API simulada. Requiere poder conectarse a Git por SSH.

| Comando | Descripción |
|---|---|
| `make install` | Construye e inicia el entorno. |
| `make test` | Actualiza los workflows y ejecuta todas las pruebas (más de media hora; falla si alguna falla). |
| `make test T=release_pr` | Solo las pruebas cuyo nombre contiene el texto. En Windows, `make test release_pr`. |
| `make lint` | Comprobaciones estáticas rápidas, en el contenedor: YAML válido, actions fijadas por SHA, timeouts, permisos e inyección de scripts. En GitHub, `lint.yml` hace lo mismo en cada PR, sin Docker. |
| `make workflows` | Carga en `act` los workflows actuales (si falla con *reference not found*). |
| `make clean`, `make shutdown` | Limpia los repositorios de prueba; elimina el entorno. |

En Windows, `make` ejecuta `make.bat`. Los logs quedan en `target/logs/test`. Las pruebas están en `test/scripts/`
(`Test_<área>-<caso>`) y usan las funciones de `test/harness/lib.sh`; los proyectos de ejemplo, los callers de prueba y las
respuestas de la API simulada, en `test/resources/`. Para acelerarlas se reutiliza `~/.m2` en un volumen por workflow y se
ejecutan en paralelo los grupos de pruebas que no comparten workflow (`JOBS`, por defecto 2; con 3 el contenedor de 6 GB se
queda sin memoria).

## Contribuir a este repositorio

Los cambios afectan a todos los proyectos desde que se crea el tag. Para cada cambio:

1. Añade o ajusta una prueba para cada comportamiento, ejecuta `make lint` y `make test`, mantén la cabecera de cada fichero y
   actualiza este README si cambia el comportamiento.
2. Abre un PR a `develop` (con *squash*) y, cuando toque publicar, un PR de `develop` a `main` fusionado con *merge commit*. Al
   llegar a `main`, `release.yml` crea los tags. Si el cambio toca un caller de `src/`, lanza después *Sync callers*.
3. Este repositorio no usa `release_pr`: devolver `main` a `develop` tras publicar (con *merge commit*) se hace a mano.

Los comentarios y los mensajes de commit (Conventional Commits) van en inglés, y la documentación en español.

## Limitaciones conocidas

- **El tag y la release se crean antes de la aprobación en el Central Portal.** Si se descarta el despliegue, hay que borrarlos
  antes de reintentar (`validate_version` rechaza un tag existente).
- **El nombre del archivo de `package` depende de `os-maven-plugin`**: el módulo de distribución lo nombra con
  `${os.detected.classifier}`. Si `wakamiti-parent` no carga esa extensión, todas las plataformas darían el mismo nombre; `package`
  lo detecta y falla.
- **La devolución de un hotfix a `develop` requiere una persona.**
- **El método de fusión solo se comprueba al publicar**: `deploy` falla, antes de desplegar, si la punta de `main` no es un
  commit de fusión. Pero el PR ya está fusionado: hay que revertirlo y volver a fusionarlo. Lo que evita que ocurra es el ruleset.
- **Dos releases con la misma versión se pisan**: la de `develop` y la de un hotfix pueden calcular la misma, y la segunda reemplaza
  la rama de la primera.
- **`snapshot` borra los snapshots anteriores antes de desplegar el nuevo**: entre ambos pasos, y si el despliegue falla, los
  consumidores no tienen snapshot.
- **`validate_code` cancela ejecuciones del mismo grupo**, que en `push` y ejecuciones manuales es el mismo para todas (incluida la
  de un `publish` manual).
- **Los tags dependen de que la App pueda crearlos y moverlos** si hay un ruleset de tags (`v1` se reasigna en cada versión).
- **El JDK es el 25** (input `java-version` de `setup-maven`).
