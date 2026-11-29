# Cómo contribuir

## Flujo de ramas

- `develop`: integración. Todos los cambios llegan aquí mediante pull request. De esta rama sale la versión SNAPSHOT.
- `main`: lo que está en producción. Solo se actualiza al fusionar un pull request de release.
- `release/vX.Y.Z`: la crea y actualiza automáticamente el workflow *Release PR*. No se edita a mano.

## Pull requests

1. Crea una rama desde `develop` y abre un pull request hacia `develop`.
2. **El título debe seguir [Conventional Commits](https://www.conventionalcommits.org)**; un check lo valida:

   | Título | Efecto |
   |---|---|
   | `feat(api): add bulk export` | entrada en *Added*, versión minor |
   | `fix(parser): handle empty steps` | entrada en *Fixed*, versión patch |
   | `feat!: drop deprecated option` | cambio incompatible, versión major |
   | `docs`, `refactor`, `perf` | entrada en el changelog |
   | `chore`, `ci`, `test`, `style`, `build` | no aparecen en el changelog ni suben versión |

3. Se fusiona con **squash merge**: el título (y la descripción) del PR pasa a ser el mensaje del commit.
4. Un PR debería hacer **un único cambio lógico**. Si no se puede dividir y necesita varias líneas en el changelog,
   añádelas en la descripción, una por línea y con el mismo formato:

   ```
   feat(api): add bulk export endpoint
   fix(parser): handle empty steps
   ```

   Las líneas que no tienen este formato se ignoran.

## Versión y changelog

**No se editan a mano**: ni la versión del `pom.xml` ni `CHANGELOG.md`. Los genera el workflow de release a partir de los
commits. Editarlos genera conflictos al devolver la release a `develop`.

## Publicar una release

1. Al fusionar cambios en `develop` se mantiene abierto un pull request `release/vX.Y.Z` → `main` con la versión calculada
   y el changelog. Revísalo.
2. Fusionar ese pull request publica la versión. Después se devuelve `main` a `develop` y se pasa a la siguiente SNAPSHOT.
