<!--
  El título del PR debe seguir Conventional Commits, porque con "squash merge"
  será el mensaje del commit y generará la entrada del changelog.
  Formato del título: tipo(alcance opcional): resumen. Por ejemplo, el título
  "feat(api): add bulk export" sube la versión minor y "fix: handle empty steps"
  la versión patch. Un "!" tras el tipo marca un cambio incompatible (major).

  Tipos: feat, fix, perf, refactor, docs, test, build, ci, chore, revert, style.
  (chore, ci, test, style y build no aparecen en el changelog ni suben versión.)

  IMPORTANTE: esta descripción pasa al cuerpo del commit y cada línea que empiece
  por un tipo seguido de dos puntos se convierte en una entrada del changelog.
  No escribas ejemplos así al principio de una línea.
-->

## Qué cambia y por qué


## Entradas adicionales del changelog

<!--
  Solo si el PR no se puede dividir y necesita más de una línea en el changelog.
  Escribe una por línea, con el mismo formato que el título (tipo, alcance
  opcional, dos puntos y resumen), debajo de este comentario.
  Borra este bloque si no aplica.
-->

## Cambios que rompen la compatibilidad

<!-- Si los hay, usa "!" en el título o añade una línea que empiece por "BREAKING CHANGE" y dos puntos. -->
