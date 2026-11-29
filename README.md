# wakamiti-github-actions

Un repositorio centralizado de workflows reutilizables diseñados para agilizar y automatizar flujos de trabajo 
para proyectos impulsados por Wakamiti. Este repositorio proporciona acciones modulares para tareas comunes, 
asegurando consistencia y eficiencia a través de los repositorios.


## Workflows

1. **Validar Código**

   Este workflow se activa al crear una pull request. Valida el código mediante compilación, ejecución de tests y 
   análisis en SonarQube. Si la rama de destino es `main` y la pull request proviene de una rama `release` o 
   `hotfix`, también valida los elementos necesarios para hacer la release (fichero changelog, que la versión no 
   exista, que no contenga dependencias snapshot, ...).
    ```mermaid
    flowchart LR
        PR1(("pull_request"))
        subgraph SUB1 [ ]
            direction TB
            V1["Configurar maven *"]
            V2["Compilar código *"]
            V3["Ejecutar tests"]
            V4["Análisis SonarQube"]
            V5{"Si 
                destino 'main' y 
                origen 'release' 
                o 'hotfix'"}
            V6["Validar nueva versión"]
        end
        
        PR1 -- opened
               synchronize
               reopened --> SUB1
        V1 --> V2 --> V3 --> V4 --> V5 --> V6
    ```

2. **Crear Snapshot**

   Este workflow se activa al hacer push a la rama `develop`. Se compila el código, se ejecutan tests, se valida la 
   versión snapshot, se elimina el snapshot antiguo si existe y se despliega la nueva snapshot.
     ```mermaid
    flowchart LR
        D1(("push"))
        subgraph SUB1 [ ]
            direction TB
            S1["Configurar maven *"]
            S2["Compilar código *"]
            S3["Ejecutar tests"]
            S4["Validar Snapshot"]
            S5["Eliminar Snapshot antiguo"]
            S6["Desplegar Snapshot"]
        end
        
        D1 -- develop --> SUB1
        S1 --> S2 --> S3 --> S4 --> S5 --> S6
    ```

3. **Release PR**

   Este workflow se activa al hacer push a `develop` (o manualmente). Calcula con [git-cliff](https://git-cliff.org)
   la siguiente versión a partir de los Conventional Commits desde el último tag (`feat` → minor, `fix` → patch,
   `!` o `BREAKING CHANGE` → major) y el changelog. Regenera la rama `release/vX.Y.Z` a partir de `develop` (versión
   del pom y sección del changelog) y crea o actualiza el pull request hacia `main`. Si no hay cambios publicables, no
   deja ningún pull request abierto. Fusionar ese pull request es la decisión de publicar.
    ```mermaid
    flowchart LR
        D1(("push develop"))
        subgraph SUB1 [ ]
            direction TB
            R1["Configurar maven *"]
            R2["Calcular versión y changelog"]
            R3{"¿Cambios
                publicables?"}
            R4["Regenerar rama release/vX.Y.Z"]
            R5["Crear o actualizar pull request"]
            R6["Borrar ramas release antiguas"]
        end

        D1 --> SUB1
        R1 --> R2 --> R3
        R3 -- sí --> R4 --> R5
        R3 -- no --> R6
    ```

   Reglas:
   - **Nadie edita a mano la versión ni `CHANGELOG.md`**: los escribe el bot. Un bloque `[unreleased]` escrito a mano se
     sustituye por las notas generadas (con un aviso en el log).
   - Los PRs se fusionan con *squash*; su título (validado por el punto 6) es la entrada del changelog. Si un PR necesita
     varias entradas, las lista en su descripción, una por línea (`feat(api): ...`). Las líneas que no siguen el formato
     se ignoran, y `chore`, `ci`, `test`, `style` y `build` no aparecen ni suben la versión.
   - Cada rama `release/*` lleva en su commit un trailer `Release-Source:` con la rama de la que sale. Al regenerar solo se
     borran las ramas del mismo origen, de modo que la release de `develop` y la de un hotfix pueden coexistir.
   - El bot necesita poder hacer push a `develop` (excepción en el ruleset) y la App de la sección de secretos.

   La configuración del changelog está en `.github/actions/release-notes/cliff.toml`.

4. **Publicar Release**

   Este workflow se activa cuando se cierra y fusiona un pull request de una rama `release` o `hotfix` a `main`, o
   manualmente desde `main`. Despliega la versión final, crea el tag y la release en GitHub y, si la rama es `release/*`,
   reabre `develop`: fusiona `main` en `develop` y pasa a la siguiente `-SNAPSHOT` (patch). Si la fusión tiene
   conflictos no se fuerza: se abre un pull request para resolverlos.
    ```mermaid
    flowchart LR
        D1(("pull_request"))
        D2{"Si 
            destino 'main',
            fusionado y 
            origen 'release'
            o 'hotfix'"}
        subgraph SUB1 [ ]
            direction TB
            S1["Configurar maven *"]
            S2["Compilar y validar"]
            S3["Desplegar Release"]
            S4["Crear tag y Release"]
            S5["Fusionar main en develop"]
            S6["Siguiente SNAPSHOT"]
        end

        D1 -- closed --> D2 --> SUB1
        S1 --> S2 --> S3 --> S4 --> S5 --> S6
    ```

5. **Hotfix**

   Se crea una rama `hotfix/<nombre>` desde `main` (opcionalmente con el workflow manual *Iniciar Hotfix*, que crea
   `hotfix/vX.Y.Z` con la versión siguiente a la actual). Al hacer push a esa rama, el mismo workflow del punto 3 genera la
   rama `release/vX.Y.Z` con la versión (patch si solo hay `fix`) y el changelog, y abre el pull request hacia `main`.
   Se publica como cualquier release. La devolución a `develop` suele tener conflictos de versión, así que siempre queda
   como pull request manual.

6. **Validar título de PR**

   Comprueba que el título del pull request sigue Conventional Commits (`feat(api): add bulk export`), porque con
   *squash* pasa a ser el mensaje del commit que alimenta la versión y el changelog.

(*): cacheable


## Uso y versionado

Los repositorios consumidores deben referenciar los workflows por **tag mayor**, nunca por rama:

```yaml
uses: wakamiti/wakamiti-github-actions/.github/workflows/validate_code.yml@v1
```

- Los cambios compatibles se publican moviendo el tag `v1` (y creando `v1.x.y`). Los cambios que rompen la
  compatibilidad van a `v2`.
- Para publicar una versión (tras mergear a `main`):
  ```shell
  git tag -f v1 && git tag v1.x.y && git push -f origin v1 v1.x.y
  ```
- Los workflows reutilizables usan la composite action `.github/actions/setup-maven` (JDK, caché de Maven,
  `settings.xml` y cachés de JRI/Go). Se referencia también por `@v1`, así que un cambio en ella no se aplica hasta
  mover el tag.
- Las actions de terceros están fijadas por SHA (con el tag como comentario); Dependabot propone las actualizaciones.
- Requiere Maven 3.9+ (el `settings.xml` de GitHub Packages se inyecta mediante `MAVEN_ARGS`).

### Secretos y variables

| Nombre | Tipo | Uso |
|---|---|---|
| `APP_ID`, `APP_KEY` | secret (organización) | GitHub App para empujar ramas `release`/`hotfix` y crear el pull request. |
| `API_TOKEN` | secret | *Deprecado*. Sustituto del token de la App al crear el PR. |
| `SONAR_TOKEN`, `CENTRAL_USER`, `CENTRAL_PASSWORD`, `GPG_SECRET_KEY`, `GPG_SECRET_KEY_PASSWORD` | secret | Análisis y despliegue. |
| `PACKAGES_URL`, `SONAR_HOST_URL` | variable | URL del repositorio de GitHub Packages y de SonarQube. |

La App (la misma que usa `sync-workflows`) debe estar instalada en los repositorios y tener permisos de
*Contents* (lectura y escritura), *Pull requests* (lectura y escritura) y *Members* de la organización (lectura).
Sin `APP_ID`, `init_release` e `init_hotfix` usan `GITHUB_TOKEN`, cuyos pushes **no** disparan el workflow de crear
PR, y `create_pr` recurre a `API_TOKEN`.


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

Variables de entorno (dentro del contenedor): `JOBS` (pruebas en paralelo, por defecto 1; las que ejecutan el mismo workflow
no pueden coincidir), `TEST_TIMEOUT` (segundos por prueba, 900) y `ACT_VERBOSE` (salida de depuración de act).
Los logs quedan en `target/logs/test`: `<prueba>.log` (el script) y `<prueba>.act.log` (el workflow).

### Estructura

```
test/
├── harness/
│   ├── run              ejecuta las pruebas y muestra el resumen
│   ├── lib.sh           funciones comunes de las pruebas
│   ├── lint             comprobaciones estáticas
│   └── lint.ignore      workflows en desarrollo que no se comprueban
├── scripts/             una prueba por caso: Test_<área>-<caso>
└── resources/
    ├── workdirs/        proyectos Maven de ejemplo (snapshot, release, revision)
    ├── workflows/       callers solo para pruebas (p. ej. back_merge)
    ├── wiremock/        respuestas de la API de GitHub simulada
    └── patches/         redirigen los checkout al servidor git local
```

Los callers que se ejecutan son los de `src/`, igual que en producción. Cada prueba usa un repositorio propio
(`tester/<nombre de la prueba>`), por lo que no interfieren entre sí ni dependen del orden.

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
