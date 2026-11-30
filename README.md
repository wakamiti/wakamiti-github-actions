# wakamiti-github-actions

Workflows reutilizables de GitHub Actions para los proyectos Maven de Wakamiti. Automatizan el ciclo completo de
desarrollo y publicación: validar el código, publicar snapshots, preparar y publicar las releases y los hotfixes. Cada
repositorio solo tiene unos pocos ficheros finos (*callers*) que llaman a estos workflows, de modo que todos los
proyectos se construyen y se publican igual.

## Índice

1. [Cómo funciona, en una página](#cómo-funciona-en-una-página)
2. [Ciclo de vida de un cambio](#ciclo-de-vida-de-un-cambio)
3. [Referencia de workflows](#referencia-de-workflows)
4. [Convenciones: commits, pull requests y changelog](#convenciones-commits-pull-requests-y-changelog)
5. [Hotfix paso a paso](#hotfix-paso-a-paso)
6. [Adoptar el flujo en un repositorio](#adoptar-el-flujo-en-un-repositorio)
7. [Solución de problemas](#solución-de-problemas)
8. [Uso, versionado y secretos](#uso-versionado-y-secretos)
9. [Estructura del repositorio](#estructura-del-repositorio)
10. [Pruebas](#pruebas)
11. [Contribuir a este repositorio](#contribuir-a-este-repositorio)
12. [Limitaciones conocidas](#limitaciones-conocidas)


## Cómo funciona, en una página

El flujo es *git-flow* con la versión y el changelog automatizados:

- **`develop`** es la rama de integración. Todo cambio llega mediante pull request. De ella sale la versión `SNAPSHOT`.
- **`main`** contiene lo que está en producción. Solo cambia al fusionar un pull request de release.
- **`release/vX.Y.Z`** la crea y la mantiene un bot. Nadie la edita a mano.
- **`hotfix/*`** es la rama de una corrección urgente, creada desde `main`.

Tres ideas explican todo lo demás:

1. **Los [Conventional Commits](https://www.conventionalcommits.org) son la fuente de verdad.** El título de cada pull
   request (que con *squash* pasa a ser el mensaje del commit) decide la siguiente versión y el changelog.
2. **La versión del `pom.xml` y `CHANGELOG.md` los escribe el bot, nunca una persona.** Editarlos a mano genera
   conflictos al devolver la release a `develop`.
3. **Fusionar el pull request `release/vX.Y.Z` → `main` es la decisión de publicar.** Hasta entonces el bot lo mantiene
   actualizado con cada cambio que llega a `develop`.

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

La rama `release` del dibujo es `release/v1.1.0`. Qué se ejecuta y cuándo (cada caja es un workflow, en [la referencia](#referencia-de-workflows)):

```mermaid
flowchart TD
    A["PR a develop"] -->|"validate · pr_title"| B["Squash merge en develop"]
    B -->|"snapshot"| C["SNAPSHOT en GitHub Packages"]
    B -->|"release_pr"| D["PR release/vX.Y.Z → main
        (se actualiza solo)"]
    D -->|"validate"| E{"¿Se fusiona?"}
    E -->|"sí"| F["publish: sube a Maven Central,
        tag y GitHub Release"]
    F --> G["back_merge: main → develop
        y siguiente SNAPSHOT"]
    G --> B
    H["push a hotfix/*"] -->|"hotfix_pr"| D
```


### Glosario

| Término | Significado |
|---|---|
| **Caller** | Fichero pequeño que cada repositorio tiene en `.github/workflows/`: dice cuándo se ejecuta algo y llama a un workflow de este repositorio. |
| **Workflow reutilizable** | Workflow de este repositorio (`workflow_call`) con la lógica real. Lo llaman los callers. |
| **Acción compuesta** | Pasos reutilizables (`setup-maven`, `release-notes`) que usan los workflows. |
| **SNAPSHOT** | Versión en desarrollo (`1.1.1-SNAPSHOT`) que se publica en GitHub Packages en cada cambio de `develop`. |
| **PR de release** | Pull request `release/vX.Y.Z` → `main` que mantiene el bot. Fusionarlo publica la versión. |
| **Back merge** | Devolver `main` a `develop` tras publicar y pasar a la siguiente SNAPSHOT. |
| **Conventional Commits** | Convención `tipo(alcance): resumen` para los títulos. Decide la versión y el changelog. |
| **Squash merge** | Fusionar un PR como un único commit, cuyo mensaje es el título y la descripción del PR. |

## Ciclo de vida de un cambio

Un ejemplo completo, desde la última release `v1.0.0`:

| # | Qué haces o qué ocurre | Workflow que se ejecuta | Resultado |
|---|---|---|---|
| 1 | Abres un PR a `develop` con el título `feat(api): add bulk export` | `validate` (compila, tests, Sonar) y `pr_title` | El PR se valida. Un título que no sigue Conventional Commits no pasa. |
| 2 | Lo fusionas con *squash* | `snapshot` | Se publica `1.0.1-SNAPSHOT` en GitHub Packages (sustituye al anterior). |
| 2 | (a la vez) | `release_pr` | El bot calcula la versión (`feat` → `1.1.0`), genera el changelog, crea la rama `release/v1.1.0` y abre (o actualiza) el PR a `main`. |
| 3 | Llegan más cambios a `develop` | `snapshot`, `release_pr` | El PR de release se regenera: la versión puede subir (p. ej. un `feat!` lo pasa a `2.0.0`) y el changelog crece. |
| 4 | El PR de release se abre o se actualiza | `validate` | Además de compilar, valida la release: versión no `SNAPSHOT`, tag inexistente y changelog sin `[unreleased]`. |
| 5 | Revisas el PR de release y lo fusionas (con *merge commit*, no *squash*) | `publish` | Se sube la release a Maven Central y se crea el tag `v1.1.0` y la GitHub Release con el changelog. Como `wakamiti-parent` usa `autoPublish=false`, el despliegue queda **pendiente de publicar a mano en el Central Portal** (paso 7). |
| 6 | (a continuación) | `publish` → `back_merge` | Se fusiona `main` en `develop` y `develop` pasa a `1.1.1-SNAPSHOT`. |
| 7 | Entras en el Central Portal y publicas el despliegue | (manual) | La versión pasa a ser pública en Maven Central. Es la aprobación humana final. |

La versión `SNAPSHOT` de `develop` siempre es la siguiente *patch* de la última release (`1.1.1-SNAPSHOT`). Es solo
provisional: la versión real de la próxima release la calcula `release_pr` a partir de los commits, no la lee del pom.

Si no hay ningún cambio publicable desde el último tag (solo `chore`, `ci`, `test`...), no hay PR de release.


## Referencia de workflows

### Los callers (`src/`)

Son los ficheros que cada repositorio copia en `.github/workflows/`. Solo contienen cuándo se ejecutan y a qué workflow
llaman; la lógica está aquí.

| Caller | Se activa con | Llama a |
|---|---|---|
| `validate.yml` | Pull request (`opened`, `synchronize`, `reopened`) | `validate_code`; y si es de `release/*` o `hotfix/*` a `main`: `status` → `validate_version` (y `package`, si `PACKAGE_DIST=true`) |
| `pr_title.yml` | Pull request (también al editar el título) | `pr_title` |
| `snapshot.yml` | Push a `develop` con cambios de código o dependencias | `validate_code` (sin Sonar) → `snapshot` |
| `release_pr.yml` | Push a `develop`, o manual | `release_pr` → `create_pr` |
| `hotfix_pr.yml` | Push a `hotfix/**` | `release_pr` (con esa rama como origen) → `create_pr` |
| `publish.yml` | Pull request fusionado a `main` desde `release/*` o `hotfix/*`, o manual desde `main` | `validate_code` → `status` → `deploy` → `back_merge` (solo si viene de `release/*`) y `package` (si `PACKAGE_DIST=true`) |
| `init_hotfix.yml` | Manual | `status` → `init_hotfix` |

`publish.yml` **no publica nada** si el pull request se cerró sin fusionar, si la rama de origen no es `release/*` o
`hotfix/*`, o si se lanzó a mano desde otra rama que no sea `main`.

### Los workflows reutilizables (`.github/workflows/`)

Cada fichero empieza con un comentario que explica qué hace, quién lo llama, sus entradas y lo que necesita.

| Workflow | Qué hace |
|---|---|
| `validate_code` | Compila, ejecuta los tests y, opcionalmente, analiza con SonarQube. |
| `validate_version` | Valida una release: changelog sin `[unreleased]`, versión no `SNAPSHOT`, tag inexistente y `mvn verify -Prelease`. |
| `status` | Lee de una rama el fichero de changelog, la versión del proyecto y si usa la propiedad `revision`. Sus salidas alimentan a otros. |
| `snapshot` | Despliega la `SNAPSHOT` a GitHub Packages, borrando antes las anteriores de esos paquetes. |
| `release_pr` | Calcula versión y changelog, regenera `release/vX.Y.Z` y deja el PR actualizado. Ver [abajo](#release_pr). |
| `create_pr` | Crea el PR de la rama de release (o actualiza su título y descripción si ya existe) y pide revisión al equipo `reviewers`. |
| `deploy` | Sube la release a Maven Central (firmada con GPG), crea el tag y la GitHub Release y sube los artefactos. Con `autoPublish=false` queda pendiente de publicar a mano en el Central Portal; una vez publicada, **no es reversible**. |
| `back_merge` | Reabre `develop` tras una release. Ver [abajo](#back_merge). |
| `package` | Construye en cada plataforma el archivo de las distribuciones y lo adjunta a la release. Opcional. Ver [abajo](#package). |
| `pr_title` | Comprueba que el título del PR sigue Conventional Commits. |
| `init_hotfix` | Opcional: crea la rama `hotfix/vX.Y.(Z+1)` desde `main`. |
| `sync-workflows` | Copia los callers de `src/` a los repositorios consumidores (ver `.github/syncs.yml`). |
| `lint` | Comprobaciones estáticas de este repositorio en cada pull request. |

Y dos acciones compuestas (`.github/actions/`) que usan los anteriores:

| Acción | Qué hace |
|---|---|
| `setup-maven` | Instala el JDK, cachea Maven y configura el acceso a GitHub Packages y a Maven Central. Sustituye al bloque de configuración que se repetía en cada workflow. |
| `release-notes` | Con [git-cliff](https://git-cliff.org), calcula la siguiente versión y la sección del changelog a partir de los commits desde el último tag. Su configuración está en `cliff.toml`. |

#### validate y snapshot

```mermaid
flowchart LR
    PR1(("pull_request"))
    D1(("push develop"))
    subgraph SUB1 ["validate"]
        direction TB
        V1["Configurar Maven"] --> V2["Compilar y tests"] --> V3["Análisis SonarQube"]
        V3 --> V4{"¿Destino 'main'
            y origen 'release'
            o 'hotfix'?"}
        V4 -- sí --> V5["Validar la versión"]
    end
    subgraph SUB2 ["snapshot"]
        direction TB
        S1["Configurar Maven"] --> S2["Compilar y tests"] --> S3["Validar que es SNAPSHOT"]
        S3 --> S4["Borrar la SNAPSHOT anterior"] --> S5["Desplegar la SNAPSHOT"]
    end
    PR1 --> SUB1
    D1 --> SUB2
```

#### release_pr

Se ejecuta en cada push a `develop` (o a un `hotfix/**`).

```mermaid
flowchart LR
    D1(("push develop"))
    subgraph SUB1 [ ]
        direction TB
        R1["Configurar Maven"]
        R2["Calcular versión y changelog"]
        R3{"¿Cambios
            publicables?"}
        R4["Regenerar rama release/vX.Y.Z"]
        R5["Crear o actualizar el pull request"]
        R6["Borrar ramas release antiguas"]
    end

    D1 --> SUB1
    R1 --> R2 --> R3
    R3 -- sí --> R4 --> R5
    R3 -- no --> R6
```

- Calcula la versión con la regla: `feat` → *minor*, `fix` → *patch*, `!` o `BREAKING CHANGE` → *major*. Los tipos `chore`,
  `ci`, `test`, `style` y `build` no suben la versión ni aparecen en el changelog. Antes de la `1.0.0`, una novedad sigue
  subiendo *minor* y un cambio incompatible sube a la `1.0.0`.
- **Regenera** la rama `release/vX.Y.Z` desde cero en cada ejecución (versión del pom y sección del changelog en un
  único commit `chore(release): vX.Y.Z`) y la sube con `--force`. Por eso nadie debe trabajar en ella.
- El commit lleva un trailer `Release-Source: <rama de origen>`. Al regenerar solo se borran las ramas `release/*` del
  mismo origen, de modo que la release de `develop` y la de un hotfix pueden coexistir.
- **No hace nada mientras haya una release fusionada en `main` sin tag**: significa que `publish` está desplegando (el tag
  es lo último que crea) o que falló. Calcularía la versión desde el tag anterior y ofrecería otra vez los commits que se
  están publicando. Vuelve a ejecutarse sola cuando `back_merge` reabre `develop`.
- Requiere que la versión de `develop` sea `SNAPSHOT`; si no, falla (suele significar que la release anterior aún no se
  ha devuelto a `develop`).
- Un bloque `[unreleased]` escrito a mano se sustituye por las notas generadas (con un aviso en el log). Las secciones de
  versiones anteriores se conservan, y la nueva se inserta antes de la primera.

Para ver en local qué versión y changelog saldrían:

```shell
git cliff --config .github/actions/release-notes/cliff.toml --unreleased --bump
```

#### back_merge

Se ejecuta tras publicar una release `release/*`: fusiona `main` en `develop` y pone `develop` en la siguiente
`SNAPSHOT` (patch). No hay conflictos mientras nadie haya editado a mano la versión o el changelog. Si los hay, **no
fuerza nada**: sube una rama `merge/<tag>` y abre un pull request para que lo resuelva una persona. Esa rama no incluye el
cambio de `SNAPSHOT`, que hay que poner a mano al resolverlo.

#### publish

```mermaid
flowchart LR
    D1(("pull_request"))
    D2{"¿Destino 'main',
        fusionado y
        origen 'release'
        o 'hotfix'?"}
    subgraph SUB1 [ ]
        direction TB
        S1["Compilar y validar"]
        S2["Subir a Maven Central
            (pendiente de publicar
            a mano en el Portal)"]
        S3["Crear tag y GitHub Release"]
        S4["Fusionar main en develop"]
        S5["Siguiente SNAPSHOT"]
    end

    D1 -- closed --> D2 -- sí --> SUB1
    S1 --> S2 --> S3 --> S4 --> S5
```


#### package

Para los proyectos que se entregan como **un archivo por plataforma** (hoy, `wakamiti-runtime`: el servicio y el CLI de
Wakamiti, con un JRE reducido). Es opcional y se activa con la variable `PACKAGE_DIST=true` del repositorio.

El archivo lleva partes nativas (el CLI en Go y el JRE reducido de `jlink`) que no se pueden compilar de forma cruzada,
así que el proyecto se construye en un runner de cada plataforma:

| Plataforma | Runner |
|---|---|
| Linux x64 / arm64 | `ubuntu-latest` / `ubuntu-24.04-arm` |
| Windows x64 | `windows-latest` |
| macOS arm64 / x64 | `macos-14` / `macos-15-intel` |

Cada plataforma ejecuta `./mvnw clean install -DskipTests` (los tests unitarios ya los ejecuta `validate_code`; el test de
integración de la distribución sí se ejecuta: arranca el servicio y lanza el CLI) y comprueba que existe al menos un
`target/wakamiti-<so>-<arquitectura>.zip` o `.tar.gz` con el nombre resuelto. Si no, falla.

```mermaid
flowchart LR
    V["PR de release a main
        (validate)"] -->|"PACKAGE_DIST=true"| G["package: construir y comprobar
        en cada plataforma"]
    P["publish: tras deploy"] -->|"PACKAGE_DIST=true"| U["package con el tag:
        construir desde el tag y
        adjuntar a la GitHub Release"]
```

- **En el pull request de release** (`validate.yml`): solo construye y comprueba, para detectar que una plataforma falla
  *antes* de publicar. No sube nada.
- **Al publicar** (`publish.yml`): tras `deploy`, construye desde el tag `vX.Y.Z` y adjunta los archivos a su GitHub
  Release, sustituyendo los que ya tengan el mismo nombre (se puede relanzar).
- Variables: `PACKAGE_DIST` (`true` para activarlo) y `PACKAGE_MATRIX` (opcional: JSON con las plataformas, en formato de
  matriz de jobs, para cambiar la lista por defecto).
- `wakamiti-runtime` no publica en Maven Central (su `pom` desactiva el deploy): su entrega son estos archivos.


## Convenciones: commits, pull requests y changelog

**Título del pull request** (con *squash*, será el mensaje del commit; un check lo valida):

| Título | Efecto |
|---|---|
| `feat(api): add bulk export` | Entrada en *Added*. Sube la versión *minor*. |
| `fix(parser): handle empty steps` | Entrada en *Fixed*. Sube la versión *patch*. |
| `feat!: drop deprecated option` | Cambio incompatible. Sube la versión *major*. |
| `perf`, `refactor` | Entrada en *Changed*. Sube la versión *patch*. |
| `docs` | Entrada en *Documentation*. Sube la versión *patch*. |
| `revert` | Entrada en *Reverted*. Sube la versión *patch*. |
| `chore`, `ci`, `test`, `style`, `build` | No aparecen en el changelog ni suben la versión. |

**Cambios incompatibles**: usa `!` en el título (`refactor(api)!: remove the old launcher`) o una línea
`BREAKING CHANGE: descripción` en el cuerpo del commit.

**Un PR, un cambio.** Si un PR no se puede dividir y necesita varias líneas en el changelog, las lista en su descripción
(que con *squash* pasa al cuerpo del commit), una por línea y con el mismo formato:

```
feat(api): add bulk export endpoint
fix(parser): handle empty steps
```

Cualquier otra línea de la descripción (listas de comprobación, texto libre) se ignora. La versión sube según el cambio
más alto de todas las líneas. La plantilla de PR (`src/pull_request_template.md`) lo recuerda.

**Formato del changelog**: [Keep a Changelog](https://keepachangelog.com), con una sección `## [X.Y.Z] - AAAA-MM-DD` por
versión y las categorías *Added*, *Fixed*, *Changed*, *Reverted* y *Documentation*. El proyecto necesita tener un fichero
`CHANGELOG.md`.


## Hotfix paso a paso

Un hotfix corrige producción sin esperar a lo que haya en `develop`.

1. Crea una rama `hotfix/<nombre>` desde `main` (o ejecuta a mano el workflow *Iniciar Hotfix*, que crea
   `hotfix/vX.Y.(Z+1)` con esa versión como `SNAPSHOT`).
2. Haz los commits con título Conventional Commits (`fix: handle a null pointer`) y haz push.
3. En cada push, `hotfix_pr` genera `release/vX.Y.Z` (la versión sale de los commits: *patch* si solo hay `fix`) con la
   versión del pom y el changelog, y abre el pull request hacia `main`.
4. Revísalo y fusiónalo: `publish` despliega y crea el tag y la release.
5. **Devuelve el hotfix a `develop`.** Tras publicar, `back_merge` intenta fusionar `main` en `develop`. Con un hotfix
   casi siempre habrá conflicto en la versión (`develop` ya está en otra `SNAPSHOT`), así que se abrirá un pull request
   `merge/vX.Y.Z`: resuélvelo **conservando la versión `SNAPSHOT` de `develop`**. (Un hotfix con una rama `hotfix/*` que
   se fusione directamente a `main`, sin pasar por `release_pr`, no ejecuta `back_merge`: fusiónalo tú.)

La release de `develop` y la del hotfix pueden estar abiertas a la vez (ramas `release/*` distintas, con orígenes
distintos).


## Adoptar el flujo en un repositorio

1. **Ramas**: `main` (producción) y `develop` (integración). La versión de `develop` debe ser `X.Y.Z-SNAPSHOT`, y el
   proyecto debe tener `CHANGELOG.md`, el wrapper de Maven (`mvnw`, Maven 3.9 o superior) y el tag de la última release
   (`vX.Y.Z`). Si nunca hubo release, la primera será la `0.1.0`.
2. **Callers**: copia de `src/` a `.github/workflows/` los ficheros `validate.yml`, `pr_title.yml`, `snapshot.yml`,
   `release_pr.yml`, `hotfix_pr.yml`, `publish.yml` e `init_hotfix.yml`. Opcionalmente `pull_request_template.md` (a
   `.github/`) y `CONTRIBUTING.md`. También se pueden sincronizar con `sync-workflows` (ver `.github/syncs.yml`).
3. **Ajustes del repositorio**:
   - *Settings → General → Pull Requests*: permitir **squash merge** y **merge commit**, con "Default to pull request
     title and description", y borrar la rama al fusionar.
   - *Rulesets* (el método de fusión se restringe por rama): `develop` solo **squash**; `main` solo **merge commit**. Los
     pull requests de feature se fusionan con *squash* (un commit con el título del PR); el de release **debe** fusionarse
     con *merge commit*, para que los commits de `develop` pasen a ser ancestros del tag. Con *squash*, `release_pr`
     volvería a ofrecer en la siguiente release todos los commits ya publicados.
   - Además, `main` y `develop` con pull request obligatorio y los checks de `validate` y `pr_title` obligatorios. La
     GitHub App debe poder hacer push a `develop` (excepción de ruleset), porque `back_merge` lo necesita.
4. **Secretos y variables**: ver [la tabla](#secretos-y-variables). La GitHub App debe estar instalada en el repositorio.
   Si el repositorio entrega un archivo por plataforma (`wakamiti-runtime`), define también `PACKAGE_DIST=true` (ver [package](#package)).
5. **Retira lo anterior**, si lo había: el commit `#ready`, el `[unreleased]` escrito a mano y los workflows
   `init_release.yml` y `release.yml`.
6. A partir de aquí, **no se edita a mano la versión del pom ni `CHANGELOG.md`**.


## Solución de problemas

| Síntoma | Causa y solución |
|---|---|
| No aparece el pull request de release | No hay `feat`, `fix` u otro tipo publicable desde el último tag (el log dice *No releasable commits*). O faltan los secretos `APP_ID`/`APP_KEY`: revisa el log de `release_pr`. |
| `release_pr` dice *merged into main but not tagged yet* y no hace nada | Hay una release fusionada en `main` sin tag: `publish` está en curso o falló. Si falló, mira su log y vuelve a lanzarlo (manual, desde `main`); si descartaste el despliegue en Maven Central, borra la release de GitHub y créale el tag o lanza `publish` otra vez. |
| La release incluye commits que ya estaban publicados | El PR de release anterior se fusionó con *squash*. Debe fusionarse con *merge commit* (ver [adoptar el flujo](#adoptar-el-flujo-en-un-repositorio)). |
| `release_pr` falla con *is not a snapshot* | `develop` tiene una versión sin `-SNAPSHOT`: el `back_merge` de la release anterior no terminó. Pon `develop` en la siguiente `SNAPSHOT` a mano. |
| El PR de release se crea pero no se ejecuta `validate` | El push de la rama se hizo con el `GITHUB_TOKEN`, que no dispara workflows. Configura `APP_ID` y `APP_KEY`. |
| Se abrió un PR `merge/vX.Y.Z` hacia `develop` | `back_merge` encontró conflictos. Resuélvelos y deja `develop` en la siguiente `SNAPSHOT`. |
| `validate_version` falla: *tag already exists* | La versión ya se publicó (existe el tag). Suele pasar si `develop` no se reabrió tras la release (ver *is not a snapshot*): corrígelo y el siguiente push a `develop` regenera la rama. |
| `validate_version` falla: *is a snapshot* o *[unreleased]* | Alguien editó la rama `release/*` a mano. Se regenera sola con el siguiente push a `develop`; no la edites. |
| El título del PR se rechaza | No sigue `tipo(alcance)?: resumen`. Ver [las convenciones](#convenciones-commits-pull-requests-y-changelog). |
| La versión de la release no es la esperada | Se calcula con los commits desde el último tag. Revisa los títulos (`feat`/`fix`/`!`) y prueba en local con `git cliff` (ver `release_pr`). |
| `publish` no hizo nada | Es la protección: el PR no estaba fusionado, o no venía de `release/*` ni `hotfix/*`, o se lanzó a mano fuera de `main`. |
| `package` falla con *No distribution archive* | La construcción no dejó ningún `target/wakamiti-*.zip` ni `.tar.gz`. Mira el log de `Build` de esa plataforma. |
| `package` falla con *unresolved property* | El nombre del archivo lleva `${os.detected.classifier}` sin resolver: falta la extensión `os-maven-plugin` (ver [limitaciones](#limitaciones-conocidas)). |
| Un workflow falla con *reference not found* al probar en local | Falta la caché de `act` de `.github/actions`. Ejecuta `make workflows`. |


## Uso, versionado y secretos

Los repositorios consumidores referencian los workflows por **tag mayor**, nunca por rama:

```yaml
uses: wakamiti/wakamiti-github-actions/.github/workflows/validate_code.yml@v1
```

- Los cambios compatibles se publican moviendo el tag `v1` (y creando `v1.x.y`). Los cambios que rompen la
  compatibilidad van a `v2`.
- Para publicar una versión de este repositorio (tras fusionar a `main`):
  ```shell
  git tag -f v1 && git tag v1.x.y && git push -f origin v1 v1.x.y
  ```
- Los workflows reutilizables usan las acciones de `.github/actions`, que también se referencian por `@v1`: un cambio en
  ellas no se aplica hasta mover el tag.
- Las actions de terceros están fijadas por SHA (con el tag como comentario); Dependabot propone las actualizaciones.
- Requiere Maven 3.9 o superior (el `settings.xml` de GitHub Packages se inyecta mediante `MAVEN_ARGS`).

### Secretos y variables

| Nombre | Tipo | Uso |
|---|---|---|
| `APP_ID`, `APP_KEY` | secret (organización) | GitHub App para empujar `release/*` y `develop`, y crear el pull request. Es la misma que usa `sync-workflows`. |
| `API_TOKEN` | secret | *Deprecado*. Sustituto del token de la App al crear el PR. |
| `SONAR_TOKEN` | secret | Análisis SonarQube. |
| `CENTRAL_USER`, `CENTRAL_PASSWORD` | secret | Publicación en Maven Central. |
| `GPG_SECRET_KEY`, `GPG_SECRET_KEY_PASSWORD` | secret | Firma de los artefactos. |
| `PACKAGES_URL` | variable | URL del repositorio Maven de GitHub Packages (snapshots y dependencias). |
| `SONAR_HOST_URL` | variable | URL de SonarQube. |
| `PACKAGE_DIST` | variable | `true` en los repositorios que entregan un archivo por plataforma (`wakamiti-runtime`): activa `package`. |
| `PACKAGE_MATRIX` | variable | Opcional. JSON con las plataformas de `package` (por defecto, las cinco de la tabla). |

La GitHub App debe estar instalada en los repositorios con permisos de *Contents* (lectura y escritura), *Pull requests*
(lectura y escritura) y *Members* de la organización (lectura, para pedir la revisión del equipo `reviewers`).

Sin la App, los workflows siguen funcionando pero con limitaciones: los pushes hechos con el `GITHUB_TOKEN` **no
disparan** otros workflows (el PR de release no se validaría solo), el PR se crea con `API_TOKEN`, y `back_merge` no
puede empujar a una rama `develop` protegida.


## Estructura del repositorio

```
.github/
├── workflows/        workflows reutilizables (y lint.yml y sync-workflows.yml, propios de este repo)
├── actions/
│   ├── setup-maven/  JDK, cachés y acceso a los repositorios Maven
│   └── release-notes/  versión y changelog desde Conventional Commits (cliff.toml)
├── dependabot.yml    actualiza las actions fijadas por SHA
└── syncs.yml         qué callers se copian a qué repositorios
src/                  los callers, plantilla de PR y CONTRIBUTING que usan los repositorios
test/                 pruebas con act (ver más abajo)
docker/, Makefile, make.bat   entorno de pruebas
```


## Pruebas

Los workflows se prueban localmente con [act](https://github.com/nektos/act), dockerizado junto con servicios simulados
(servidor git Gitea, Nexus, API de GitHub simulada con WireMock). Cada prueba monta un repositorio real en el servidor git,
ejecuta un workflow y comprueba el resultado: jobs, ramas, tags y ficheros empujados, y peticiones recibidas por la API
simulada.

> [!IMPORTANT]
> Es necesario poder conectarse a Git mediante clave pública SSH.
> [Ver más](https://docs.github.com/en/authentication/connecting-to-github-with-ssh/generating-a-new-ssh-key-and-adding-it-to-the-ssh-agent).

### Comandos

| Comando | Descripción |
|---|---|
| `make install` | Construye e inicia el entorno de pruebas. |
| `make test` | Actualiza los workflows en el contenedor y ejecuta todas las pruebas. Falla si alguna falla. |
| `make test T=release_pr` | Ejecuta solo las pruebas cuyo nombre contiene el texto. |
| `make lint` | Comprobaciones estáticas rápidas (sin act): YAML válido, actions fijadas por SHA, timeouts, permisos e inyección de scripts. |
| `make list` | Lista las pruebas. |
| `make workflows` | Carga los workflows actuales en el contenedor de `act`. |
| `make clean` | Elimina los repositorios de las pruebas y los contenedores de act. |
| `make shutdown` | Elimina el contenedor de `act` y la carpeta `target`. |

En Windows, `make` ejecuta `make.bat`, que admite los mismos comandos pero con el filtro como argumento (`make test release_pr`).
Cada prueba se muestra en cuanto termina y al final hay un resumen; si alguna falla, el comando termina con error.

Variables de entorno (dentro del contenedor): `JOBS` (grupos de pruebas en paralelo, por defecto 2), `TEST_TIMEOUT`
(segundos por prueba, 900), `ACT_VERBOSE` (salida de depuración de act) y `ACT_NO_M2_CACHE=1` (no reutiliza la caché de Maven).
Los logs quedan en `target/logs/test`: `<prueba>.log` (el script) y `<prueba>.act.log` (el workflow).

### Estructura

```
test/
├── harness/
│   ├── run              ejecuta las pruebas y muestra cada resultado y un resumen
│   ├── lib.sh           funciones comunes de las pruebas
│   ├── lint             comprobaciones estáticas
│   └── lint.ignore      workflows en desarrollo que no se comprueban (ahora vacío)
├── scripts/             una prueba por caso: Test_<área>-<caso>
└── resources/
    ├── workdirs/        proyectos Maven de ejemplo (snapshot, release, revision, dist)
    ├── workflows/       callers solo para pruebas (back_merge y package)
    ├── wiremock/        respuestas de la API de GitHub simulada
    └── patches/         redirigen los checkout al servidor git local
```

Los callers que se ejecutan son los de `src/`, igual que en producción. Cada prueba usa un repositorio propio
(`tester/<nombre de la prueba>`), por lo que no interfieren entre sí ni dependen del orden.

**Rapidez.** Dos mecanismos:

- **Caché de Maven**: cada job de `act` es un contenedor nuevo, así que descargaría Maven y los plugins una y otra vez. Un
  volumen por workflow (`act_m2_<workflow>`) conserva `~/.m2` entre jobs y entre ejecuciones (sobrevive a `make shutdown`).
  Ahorra entre un 15 % y un 30 % de cada prueba. Para vaciarlo:
  `docker exec act sh -c 'docker volume rm $(docker volume ls -q -f name=act_m2)'`.
- **Paralelismo**: las pruebas que ejecutan el mismo workflow forman un grupo y van una tras otra (`act` nombra los
  contenedores por workflow); los grupos distintos corren a la vez (`JOBS`, por defecto 2). Con 3 grupos, el contenedor de
  6 GB se queda sin memoria y mata algún job (exit 137). Cada ejecución de `act` usa su propio puerto para el servidor de
  artefactos, y las pruebas no escriben en el `~/.gitconfig` global.

La suite completa (49 pruebas) tarda unos 35 minutos con `JOBS=2`.

### Escribir una prueba

```bash
#!/bin/bash
# Un fix en develop sube la versión patch.
source /test/harness/lib.sh

init_repo snapshot              # proyecto de ejemplo en main y develop
tag_release v0.1.0              # última release
commit "fix: handle empty steps"
push develop

event_push develop              # evento que recibe el workflow
run_workflow push release_pr    # lo ejecuta con act
assert_act_success
assert_job prepare success
assert_release_branch 0.1.1 develop
assert_pr_created release/v0.1.1
```

Funciones principales de `lib.sh`: preparación (`init_repo`, `commit`, `push`, `tag_release`, `edit_commit`, `clone_repo`),
eventos (`event_push`, `event_pull_request`, `event_dispatch`), ejecución (`run_workflow`, `job_result`), comprobaciones
(`assert_act_success`, `assert_act_failure`, `assert_job`, `assert_log`, `assert_branch`, `assert_tag`,
`assert_release_branch`, `assert_pr_created`, `assert_mock_count`), inspección del servidor git (`inspect`,
`remote_file`, `remote_version`, `remote_message`, `remote_ahead`) y de la API simulada (`mock_count`, `mock_open_pr`,
`mock_stub`).


## Contribuir a este repositorio

Los cambios aquí afectan a todos los proyectos, así que:

1. Cambia el workflow o la acción y **añade o ajusta una prueba** en `test/scripts/`: cada comportamiento y cada caso de
   error tienen la suya.
2. Ejecuta `make lint` y `make test T=<área>` (y `make test` completo antes de fusionar).
3. Mantén en cada fichero la cabecera que explica qué hace, quién lo llama, sus entradas y lo que necesita, y actualiza este
   README si cambia el comportamiento.
4. Fusiona a `main` y mueve el tag `v1` (ver [Uso, versionado y secretos](#uso-versionado-y-secretos)): hasta entonces
   los repositorios siguen usando la versión anterior.

Los comentarios del código y los mensajes de commit (Conventional Commits) están en inglés, y la documentación en español.

## Limitaciones conocidas

### Publicación

- **El tag y la release se crean antes de la aprobación en Maven Central.** Con `autoPublish=false` el despliegue espera en
  el Central Portal a que alguien lo publique, y esa es la aprobación humana. Pero `deploy` crea el tag `vX.Y.Z` y la GitHub
  Release justo después de subirlo, antes de que nadie lo apruebe. Si se descarta el despliegue en el Portal, hay que borrar
  ese tag y esa release antes de reintentar (`validate_version` rechaza un tag que ya existe). Quedaría mejor crearlos solo
  después de la publicación. Las pruebas locales usan `autoPublish=true` (sin Portal).
- **Fusionar el PR de release no pide más aprobación en GitHub** que la revisión del propio PR. Se puede añadir un
  *Environment* con revisores obligatorios para el job `deploy`.
- **El nombre del archivo de `package` depende de `os-maven-plugin`.** El módulo `wakamiti-dist` nombra el archivo con
  `${os.detected.classifier}`. Si `wakamiti-parent` deja de cargar esa extensión (hay una revisión pendiente, #29, que la
  comenta), los archivos de todas las plataformas se llamarían igual; `package` lo detecta y falla con *unresolved property*.

### Flujo de ramas

- **Hotfix**: la devolución a `develop` siempre requiere una persona (casi siempre hay conflicto de versión).
- **El método de fusión no se valida.** Que el PR de release se fusione con *merge commit* y los demás con *squash* solo lo
  garantizan los rulesets. Si el PR de release se fusiona con *squash*, `release_pr` vuelve a ofrecer en la siguiente release
  commits ya publicados, y no hay ningún aviso.
- **Una release de `develop` y otra de un hotfix con la misma versión se pisan.** Cada origen solo borra sus propias ramas
  `release/*`, pero al subir la suya con `--force` reemplaza la que ya exista con ese nombre, aunque sea de otro origen. Es
  raro (ambas tendrían que calcular, por ejemplo, `1.0.1`), pero no avisa.
- **Un PR a `develop` mientras se publica** no genera PR de release hasta que termina `publish` y `back_merge` reabre
  `develop`. Si `back_merge` abre un PR por conflicto, hasta que se resuelva hace falta un push a `develop` o lanzar
  `release_pr` a mano para recalcularlo.

### Snapshots y concurrencia

- **`snapshot` borra los snapshots anteriores antes de desplegar el nuevo** (`keep: 0`). Entre el borrado y el despliegue los
  consumidores no tienen snapshot, y si el despliegue falla se quedan sin ninguno. El borrado, además, no detiene el flujo si
  falla.
- **`validate_code` agrupa sus ejecuciones por rama del pull request** y cancela la anterior del mismo grupo. En los eventos
  sin pull request (`push`, ejecución manual) el grupo es el mismo para todos, así que dos ejecuciones seguidas se cancelan
  entre sí, incluida la de un `publish` lanzado a mano.

### Sin verificar

- **Nada se ha probado en GitHub real.** Los tests locales (`act`) simulan la API de GitHub. Falta un ciclo completo en un
  repositorio de pruebas de la organización: sobre todo los eventos disparados por el token de la App, la publicación en
  Maven Central y el ruleset con excepción para el bot.
- **`package`**: los tests construyen un proyecto de ejemplo en Linux. Faltan por verificar Windows (con `bash`), macOS y
  arm64, las etiquetas de los runners (`macos-15-intel` sustituye al retirado `macos-13`) y la construcción real de
  `wakamiti-runtime`.

### Entorno de pruebas y configuración

- **El JDK es el 25** (input `java-version` de la acción `setup-maven`).
- **Las pruebas tardan unos 35 minutos** (49 pruebas, `JOBS=2`). Lo que queda es sobrecarga de cada job (arrancar el
  contenedor, checkout, `setup-java`). El servidor de caché local de acciones rechaza con 401 los guardados de `setup-java`;
  no hace falta arreglarlo porque la caché de Maven ya va por volumen.
