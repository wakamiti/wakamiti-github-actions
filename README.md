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

3. **Preparar Release**

   Este workflow se activa al hacer push a la rama `develop` con un commit que contiene `#ready` o mediante 
   ejecución manual. Valida la versión y se crea la correspondiente rama `release` a partir del código de `develop`.
   En la rama `release` se cambia la versión del pom de `SNAPSHOT` a release, y el bloque `[unreleased]` del changelog 
   a la versión correspondiente.
    ```mermaid
    flowchart LR
        D1(("push"))
        D2(("workflow_dispatch"))
        subgraph SUB1 [ ]
            direction TB
            S1["Configurar maven *"]
            S2["Validar versión"]
            S3["Crear rama release"]
            S4["Actualiza versión"]
            S5["Push con commit #ready"]
        end
    
        D1 -- develop 
              (commit #ready) --> SUB1
        D2 --> SUB1
        S1 --> S2 --> S3 --> S4 --> S5
    ```

4. **Crear Pull Request**

   Este workflow se activa al hacer push a una rama `release` o `hotfix` o mediante ejecución manual. Prepara la 
   nueva versión y se crea un pull request a `main`.
    ```mermaid
    flowchart LR
        D1(("push"))
        D2(("workflow_dispatch"))
        subgraph SUB1 [ ]
            direction TB
            S1["Configurar maven *"]
            S2["Preparar versión"]
            S3["Crear pull request"]
        end
    
        D1 -- release
              hotfix
              (commit #ready) --> SUB1
        D2 --> SUB1
        S1 --> S2 --> S3 
    ```

5. **Publicar Release**

   Este workflow se activa cuando se cierra y fusiona un pull request desde una rama `release` o `hotfix` a la rama 
   `main` o mediante  ejecución manual. Despliega la versión final y crea una release en GitHub.
    ```mermaid
    flowchart LR
        D1(("pull_request"))
        D2{"Si 
            destino 'main' y
            origen 'release'
            o 'hotfix'"}
        subgraph SUB1 [ ]
            direction TB
            S1["Configurar maven *"]
            S2["Desplegar Release"]
            S3["Crear nueva Release"]
        end
    
        D1 -- closed
              merged --> D2 --> SUB1
        S1 --> S2 --> S3 
    ```

6. **Iniciar Hotfix**

   Este workflow se activa manualmente para crear una rama de hotfix a partir de la rama `main`. Valida la versión 
   actual y prepara la nueva versión incrementando el patch, creando la rama de `hotfix` correspondiente.
    ```mermaid
    flowchart LR
        D1(("workflow_dispatch"))
        subgraph SUB1 [ ]
            direction TB
            S1["Validar versión"]
            S2["Preparar nueva versión"]
            S3["Crear rama hotfix"]
        end
        
        D1 --> SUB1
        S1 --> S2 --> S3
    ```


(*): cacheable


## Release automático (piloto)

Alternativa al flujo manual de los puntos 3 y 4 (`#ready`, `init_release` y `release`), inspirada en release-please
pero manteniendo `develop` y `main`. La versión y el changelog los calcula un bot a partir de Conventional Commits.

1. **Pull requests a `develop`** con *squash merge*. El título del PR (validado por `pr_title`) es el mensaje del
   commit. Si un PR necesita varias entradas en el changelog, las lista en su descripción, una por línea.
2. **Release PR** (`release_pr`): en cada push a `develop` calcula con [git-cliff](https://git-cliff.org) la siguiente
   versión (`feat` → minor, `fix` → patch, `!` → major) y el changelog desde el último tag. Regenera la rama
   `release/vX.Y.Z` y crea o actualiza el pull request hacia `main`. Si no hay cambios publicables, no deja ninguno abierto.
3. **Publicar**: fusionar ese pull request ejecuta `publish` (deploy a Central, tag y GitHub Release).
4. **Reabrir `develop`** (`back_merge`): se fusiona `main` en `develop` y se pasa a la siguiente `-SNAPSHOT` (patch).
   Si hay conflicto, no se fuerza: se abre un pull request para resolverlo.

Reglas para que funcione:

- **Nadie edita a mano la versión ni `CHANGELOG.md`**; los escribe el bot. Un bloque `[unreleased]` escrito a mano
  se sustituye por las notas generadas (con un aviso en el log).
- El bot necesita poder hacer push a `develop` (excepción en el ruleset) y la App de las secciones de abajo.
- Para adoptarlo en un repo: `src/release_pr.yml`, `src/pr_title.yml`, el `publish.yml` actualizado (job `back_merge`),
  `src/pull_request_template.md` y `src/CONTRIBUTING.md`; y retirar `init_release.yml` y `release.yml`.
- Pendiente: el hotfix sigue con el flujo manual (`init_hotfix`), que todavía no se integra con este.

La configuración del changelog está en `.github/actions/release-notes/cliff.toml`.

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

Para ejecutar pruebas de las GitHub Actions localmente, se utiliza la herramienta [act](https://github.com/nektos/act). 
Esta herramienta permite simular la ejecución de flujos de trabajo de GitHub Actions en tu máquina local, facilitando 
la depuración y validación. Esta herramienta ha sido dockerizada, junto con una serie de servicios simulados.

> [!IMPORTANT]
> Es necesario poder conectarse a Git mediante clave pública SSH. 
> [Ver más](https://docs.github.com/en/authentication/connecting-to-github-with-ssh/generating-a-new-ssh-key-and-adding-it-to-the-ssh-agent).

### Comandos Disponibles

- **Instalar dependencias**:
  ```shell
  make install
  ```

- **Ejecutar pruebas**:
  ```shell
  make test
  ```

- **Limpiar pruebas**:
  
  Elimina los repositorios de las pruebas en el servidor git simulado.
  ```shell
  make clean
  ```

- **Actualizar workflows**:
  
  Carga los workflows en el contenedor de `act`.
  ```shell
  make workflows
  ```

- **Limpiar entorno**:

  Elimina las carpetas `target` y el contenedor de `act`.
  ```shell
  make shutdown
  ```