<!--
  El título del PR debe seguir Conventional Commits, porque con "squash merge"
  será el mensaje del commit y generará la entrada del changelog:

    feat(api): add bulk export        -> versión minor
    fix(parser): handle empty steps   -> versión patch
    feat!: drop deprecated option     -> versión major

  Tipos: feat, fix, perf, refactor, docs, test, build, ci, chore, revert, style.
  (chore, ci, test, style y build no aparecen en el changelog ni suben versión.)
-->

## Qué cambia y por qué


## Entradas adicionales del changelog

<!--
  Solo si el PR no se puede dividir y necesita más de una línea en el changelog.
  Una por línea, con el mismo formato que el título. Borra este bloque si no aplica.
-->

## Cambios que rompen la compatibilidad

<!-- Si los hay, usa "!" en el título o añade una línea "BREAKING CHANGE: ..." -->
