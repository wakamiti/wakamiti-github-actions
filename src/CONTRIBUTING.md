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
2. **El título debe seguir [Conventional Commits](https://www.conventionalcommits.org)**; un check lo valida:

   | Título | Efecto |
   |---|---|
   | `feat(api): add bulk export` | entrada en *Added*, versión minor |
   | `fix(parser): handle empty steps` | entrada en *Fixed*, versión patch |
   | `feat!: drop deprecated option` | cambio incompatible, versión major |
   | `docs`, `refactor`, `perf` | entrada en el changelog, versión patch |
   | `chore`, `ci`, `test`, `style`, `build` | no aparecen en el changelog ni suben versión |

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
2. El bot genera `release/vX.Y.Z` y abre el pull request hacia `main`. Revísalo y fusiónalo.
3. Tras publicar, se intenta fusionar `main` en `develop`. Si hay conflicto (lo normal con una versión distinta), se abre un
   pull request `merge/vX.Y.Z`: resuélvelo conservando la versión `SNAPSHOT` de `develop`.

## Algo no funciona

- *El pull request de release no aparece o no se valida*, *falla por la versión*, *se abrió un PR `merge/...`*: mira la
  [solución de problemas](https://github.com/wakamiti/wakamiti-github-actions#solución-de-problemas).
