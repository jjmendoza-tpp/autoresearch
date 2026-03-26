---
name: autoresearch
description: Optimizador autónomo de skills via mutación iterativa, evaluación y keep/revert. Inspirado en autoresearch de Karpathy. Usar cuando se quiera mejorar el prompt de un skill existente de forma sistemática — genera hipótesis, muta el SKILL.md, evalúa contra escenarios y conserva solo mejoras estadísticamente significativas.
---

# Autoresearch — Autonomous Skill Prompt Optimizer

Optimiza skills de Claude Code mediante un loop evolutivo: **hipótesis → mutación → evaluación → keep/revert**.

## Cuándo usar este skill

- Cuando el usuario quiera mejorar un skill existente de forma sistemática
- Cuando pida "optimizar", "mejorar", "afinar" o "iterar" sobre un skill
- Cuando quiera establecer un baseline de calidad para un skill
- Cuando quiera generar hipótesis de mejora para un skill

## Arquitectura del sistema

```
autoresearch/
├── autoresearch.sh          # Runner principal (orquestador)
├── SKILL.md                 # Este archivo
└── lib/
    ├── mutate-prompt.md     # Prompt para el agente mutador
    ├── judge-prompt.md      # Prompt para el agente evaluador
    ├── validate-skill.sh    # Validación de estructura SKILL.md
    ├── score.sh             # Cálculo de score compuesto
    ├── report.sh            # Generador de reportes
    └── run-baseline.sh      # Establece baseline inicial

Cada skill objetivo necesita:
<skill>/autoresearch/
├── program.yaml             # Hipótesis, métricas, constraints
├── scenarios.yaml           # Escenarios de prueba con behaviors esperados
├── baseline.json            # Score baseline (generado automáticamente)
├── best.md                  # Mejor variante encontrada
└── results/                 # JSONs de cada experimento
```

## Flujo de trabajo

### Fase 1: Setup (si no existe autoresearch/ en el skill objetivo)

Cuando el usuario pide optimizar un skill que NO tiene carpeta `autoresearch/`, créala con:

#### 1. `program.yaml`
```yaml
skill: <skill-name>
target_file: SKILL.md

metrics:
  - name: clarity
    weight: 0.25
    description: "<descripción contextual al skill>"
  - name: completeness
    weight: 0.30
    description: "<descripción contextual al skill>"
  - name: adherence
    weight: 0.30
    description: "<descripción contextual al skill>"
  - name: conciseness
    weight: 0.15
    description: "<descripción contextual al skill>"

hypotheses:
  - id: h1
    description: "<hipótesis basada en debilidades detectadas>"
    section: "<sección del SKILL.md afectada>"
  # ... hasta 5 hipótesis

constraints:
  max_skill_size_bytes: <tamaño actual + 3000 bytes margen>
  timeout_per_experiment_sec: 120
  runs_per_experiment: 3
  min_improvement_threshold: 0.05
```

#### 2. `scenarios.yaml`
```yaml
scenarios:
  - name: <nombre_snake_case>
    user_input: "<prompt realista que un usuario enviaría al skill>"
    expected_behaviors:
      - <comportamiento esperado 1>
      - <comportamiento esperado 2>
    judge_criteria:
      - <criterio de evaluación específico>
```

**Reglas para escenarios:**
- Mínimo 3 escenarios, máximo 5
- Cubrir casos edge (idioma mixto, datos faltantes, audiencias distintas)
- Los `user_input` deben ser prompts realistas, no sintéticos
- Los `expected_behaviors` deben ser verificables objetivamente

### Fase 2: Planificación de hipótesis

Antes de correr, SIEMPRE presenta las hipótesis al usuario para aprobación:

1. Lee el SKILL.md del skill objetivo completo
2. Si existe baseline.json previo, analiza los raw_scores para identificar debilidades
3. Genera 3-5 hipótesis fundamentadas en datos (no genéricas)
4. Presenta al usuario en formato tabla: ID | Hipótesis | Sección afectada | Justificación
5. Espera aprobación antes de ejecutar

**Criterios para buenas hipótesis:**
- Basadas en debilidades detectadas por el judge (behaviors_missed, criteria_missed)
- Específicas y accionables (no "mejorar claridad" sino "agregar regla X en sección Y")
- Una hipótesis = un cambio focalizado
- No duplicar hipótesis que ya fueron probadas y revertidas (revisar results/)

### Fase 3: Ejecución

Ejecutar con Bash:
```bash
bash "<autoresearch-dir>/autoresearch.sh" <skill-name> --experiments <N> --runs-per <N> --threshold <F>
```

Donde `<autoresearch-dir>` es la ruta al directorio de autoresearch (este directorio).

**Parámetros recomendados por contexto:**
| Contexto | experiments | runs-per | threshold | Costo estimado |
|---|---|---|---|---|
| Prueba rápida | 1 | 1 | 0.05 | ~$0.50-1 |
| Validación controlada | 3-5 | 1 | 0.05 | ~$2-4 |
| Optimización seria | 10-20 | 2-3 | 0.03 | ~$10-30 |

**IMPORTANTE:** El script requiere:
- `claude` CLI disponible en PATH
- `python3` con `pyyaml` instalado
- `bc`, `jq` disponibles
- El skill objetivo debe existir en el directorio hermano: `../Skills y Plugins/<skill-name>/`

### Fase 4: Análisis de resultados

Después de cada run:

1. Ejecutar reporte: `bash "<autoresearch-dir>/lib/report.sh" <skill-name>`
2. Revisar `results/` para ver qué hipótesis mejoraron y cuáles no
3. Si hay `best.md`, comparar diff con SKILL.md original
4. Presentar resumen al usuario:
   - Score baseline → Score actual
   - Hipótesis que funcionaron vs. revertidas
   - Cambios concretos aplicados
   - Recomendaciones para siguiente ronda

### Fase 5: Iteración

Si el usuario quiere seguir optimizando:

1. Actualizar `program.yaml` con nuevas hipótesis (informadas por resultados previos)
2. NO repetir hipótesis ya probadas sin modificación
3. Considerar aumentar `runs-per` para mayor significancia estadística
4. Correr nueva ronda

## Ubicación de archivos

- **Autoresearch engine**: `/Users/josejuanmendoza/Documents/Projects/Skills y Plugins/autoresearch/`
- **Skills objetivo**: `/Users/josejuanmendoza/Documents/Projects/Skills y Plugins/<skill-name>/`
- **Cada skill mantiene su propia carpeta** `autoresearch/` con program.yaml, scenarios.yaml y results/

## Comandos de referencia rápida

```bash
# Directorio base del engine
AR_DIR="/Users/josejuanmendoza/Documents/Projects/Skills y Plugins/autoresearch"

# Establecer baseline para un skill
bash "$AR_DIR/lib/run-baseline.sh" <skill-name>

# Correr optimización (prueba mínima)
bash "$AR_DIR/autoresearch.sh" <skill-name> --experiments 1 --runs-per 1

# Correr optimización completa
bash "$AR_DIR/autoresearch.sh" <skill-name> --experiments 5 --runs-per 1 --threshold 0.05

# Generar reporte
bash "$AR_DIR/lib/report.sh" <skill-name>

# Aplicar mejor variante manualmente
cp "<skill-dir>/autoresearch/best.md" "<skill-dir>/SKILL.md"
```

## Reglas estrictas

1. **NUNCA** ejecutar autoresearch sin aprobación explícita del usuario (cuesta dinero)
2. **SIEMPRE** presentar hipótesis antes de correr
3. **SIEMPRE** mostrar costo estimado antes de ejecutar
4. Si un run falla, diagnosticar antes de reintentar (revisar logs en `autoresearch/run-*.log`)
5. No modificar los scripts del engine (`autoresearch.sh`, `lib/*`) durante un run — solo los archivos de configuración del skill (`program.yaml`, `scenarios.yaml`)
6. Después de mejoras exitosas, sugerir al usuario hacer commit del SKILL.md mejorado
