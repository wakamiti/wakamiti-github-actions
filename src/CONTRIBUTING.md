# Cómo contribuir

Este proyecto usa *git-flow* con la versión y el changelog automatizados. Lo que necesitas saber para contribuir cabe
aquí; el detalle de los workflows está en
[wakamiti-github-actions](https://github.com/wakamiti/wakamiti-github-actions#readme).

## Flujo de ramas

- `develop`: integración. Todos los cambios llegan aquí mediante pull request. De esta rama sale la versión `SNAPSHOT`.
- `main`: lo que está en producción. Solo se actualiza al fusionar un pull request de release.
- `release/vX.Y.Z`: la crea y la actualiza automáticamente un bot. No se edita a mano.
- `hotfix/<nombre>`: corrección urgente, creada desde `main`.

## Pull requests

1. Crea una rama desde `develop` y abre un pull request hacia `develop`.
2. **El título debe seguir [Conventional Commits](https://www.conventionalcommits.org)**, con el formato
   `tipo(alcance opcional): resumen`; un check lo valida. Qué tipo poner: [Qué título poner](#qué-título-poner).
3. Se fusiona con **squash merge** ("Squash and merge"): los commits de tu rama se convierten en uno, cuyo mensaje es el título
   (y la descripción) del PR. Se fusionan con *merge commit* el PR de release y los PR `merge/...` que devuelven `main` a
   `develop`, no los tuyos.
4. Un PR debería hacer **un único cambio lógico**. Si no se puede dividir y necesita varias líneas en el changelog,
   añádelas en la descripción, una por línea y con el mismo formato:

   ```
   feat(api): add bulk export endpoint
   fix(parser): handle empty steps
   ```

   Las líneas que no tienen este formato se ignoran. Para un cambio incompatible, usa `!` en el título o una línea
   `BREAKING CHANGE: descripción`.

## Qué título poner

El título decide si hay release, qué versión sale y qué entrada aparece en el changelog. Los ejemplos de versión parten de la
`1.2.3`.

| Tipo | Cuándo usarlo | Ejemplo de título | Changelog | Versión |
|---|---|---|---|---|
| `feat` | Funcionalidad nueva para quien usa el proyecto | `feat(api): add bulk export` | *Added* | *minor*: `1.3.0` |
| `fix` | Corrige algo que no funcionaba | `fix(parser): handle empty steps` | *Fixed* | *patch*: `1.2.4` |
| `perf` | Mejora el rendimiento sin cambiar el comportamiento | `perf(core): cache the step lookup` | *Changed* | *patch*: `1.2.4` |
| `refactor` | Reorganiza el código sin cambiar el comportamiento ni la API pública | `refactor(core): extract the step loader` | *Changed* | *patch*: `1.2.4` |
| `revert` | Deshace un cambio anterior | `revert: remove the bulk export` | *Reverted* | *patch*: `1.2.4` |
| `docs` | Documentación del código del repositorio (README, guías para desarrolladores) | `docs(readme): explain the launcher options` | no aparece | no genera release |
| `chore` | Mantenimiento: dependencias, configuración | `chore(deps): bump a library` | no aparece | no genera release |
| `ci` | Pipelines y automatización | `ci: run the lint on pull requests` | no aparece | no genera release |
| `test` | Solo tests | `test(parser): cover the empty case` | no aparece | no genera release |
| `style` | Formato, sin cambiar el código | `style: format the imports` | no aparece | no genera release |
| `build` | Construcción y empaquetado | `build: update the Maven wrapper` | no aparece | no genera release |

Los tipos de las seis últimas filas no suben la versión por sí solos: si entre dos releases solo hay de esos tipos, no se abre
el PR de release, y esos cambios salen con la siguiente release que sí exista.

**Casos concretos**

| Situación | Cómo escribirlo | Resultado |
|---|---|---|
| El cambio **rompe la compatibilidad** (quien actualiza tiene que cambiar su código, su configuración o cómo lo usa) | `!` tras el tipo, sea cual sea: `feat!: drop the legacy launcher`, `refactor(api)!: remove the old Step class`, `fix!: change the default format` | *major*: `1.2.3` → `2.0.0`. La entrada sale marcada como incompatible. |
| Lo mismo, pero el título no cabe | Una línea `BREAKING CHANGE: descripción` en el cuerpo de la descripción del PR | *major* |
| Un refactor que no toca la API pública | `refactor(core): extract the step loader` | *patch*, sin `!` |
| Un refactor que cambia o quita algo público | `refactor(api)!: ...` | *major* |
| Un PR que mezcla varios cambios y no se puede dividir | El título para el principal y, en la descripción, una línea por cada entrada extra con el mismo formato (punto 4 de [Pull requests](#pull-requests)) | Cada línea es una entrada. La versión sube por la más alta. |
| No sabes si es `feat` o `fix` | ¿Añade una capacidad que no existía? `feat`. ¿Arregla algo que no funcionaba como se esperaba? `fix` | |
| Contenido de la documentación en `wakamiti-docs` | `feat(guide): add the section on hooks` si es contenido nuevo, `fix(guide): correct the install steps` si es una corrección. `docs` no: se reserva para la documentación del código de la web | Entra en el changelog y sube la versión |

## Qué pasa al fusionar

- En `develop` se publica la versión `SNAPSHOT` y se actualiza el pull request de release (`release/vX.Y.Z` → `main`),
  con la versión y el changelog calculados a partir de los commits.
- Fusionar ese pull request sube la versión a Maven Central (queda pendiente de publicar en el Central Portal), crea el tag y la GitHub Release y devuelve `main` a `develop`, que
  pasa a la siguiente `SNAPSHOT`. Revisa el pull request de release antes de fusionarlo: es la decisión de publicar. Se fusiona con **merge commit** (no
  *squash*), a diferencia de los demás PRs.

## Versión y changelog

**No se editan a mano**: ni la versión del `pom.xml` ni `CHANGELOG.md`. Los genera el workflow de release a partir de los
commits. Editarlos genera conflictos al devolver la release a `develop`. Si el changelog no queda como querías, corrige el
título del PR, que es de donde sale.

## Hotfix

1. Crea `hotfix/<nombre>` desde `main`, haz los commits (`fix: ...`) y haz push.
2. El bot genera `release/vX.Y.Z` y abre el pull request hacia `main`. Revísalo y fusiónalo (con *merge commit*). El PR sale
   de esa rama `release/*`, no de `hotfix/<nombre>`: un PR de `hotfix/*` a `main` no se valida ni se publica.
3. Tras publicar, se intenta fusionar `main` en `develop`. Si hay conflicto (lo normal con una versión distinta), se abre un
   pull request `merge/vX.Y.Z`: resuélvelo conservando la versión `SNAPSHOT` de `develop`.

## Algo no funciona

- *El pull request de release no aparece o no se valida*, *falla por la versión*, *se abrió un PR `merge/...`*: mira la
  [solución de problemas](https://github.com/wakamiti/wakamiti-github-actions#solución-de-problemas).
