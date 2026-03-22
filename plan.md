# Plan: Aplicar autoresearch para mejorar Skills de Claude

## Contexto

**autoresearch** (por @karpathy) es un framework de investigación autónoma donde un agente LLM modifica código, entrena modelos 5 min, evalúa resultados, y descarta o conserva mejoras en un loop infinito. El patrón clave es:

```
LOOP: modificar → ejecutar → evaluar → keep/discard → repetir
```

Este mismo patrón puede aplicarse para **optimizar skills, prompts, hooks y configuraciones** de Claude Code, Claude App y sesiones de Cowork.

---

## Análisis: Patrones transferibles de autoresearch

| Patrón en autoresearch | Aplicación a Skills |
|---|---|
| `program.md` como "skill ligera" | Skills como archivos `.md` iterables por el agente |
| Loop autónomo con keep/discard | Optimización iterativa de prompts/configs |
| `results.tsv` como registro | Log de rendimiento de skills por sesión |
| Métrica fija (`val_bpb`) | Métricas definidas por usuario (tiempo, calidad, éxito) |
| `train.py` como único archivo mutable | Skill target como único archivo a optimizar |
| Git branches por experimento | Branches por variante de skill |

---

## Alternativa A: Skill Auto-Optimizer (Loop de mejora de prompts)

**Concepto**: Aplicar el loop de autoresearch para optimizar iterativamente el contenido de una skill.

**Cómo funciona**:
1. Se define una skill existente como "target" (equivalente a `train.py`)
2. Se crea un `skill-program.md` con instrucciones de optimización (equivalente a `program.md`)
3. El agente modifica la skill, la ejecuta contra casos de prueba, evalúa calidad, y decide keep/discard
4. Se registran resultados en `skill-results.tsv`

**Métrica de evaluación**: El usuario define qué mide "mejor" — puede ser:
- Tiempo de ejecución de la skill
- Calidad del output (evaluada por otro LLM o checklist)
- Tasa de éxito en N casos de prueba
- Satisfacción del usuario (feedback manual)

**Archivos a crear**:
- `skills/optimize/skill-program.md` — instrucciones del loop
- `skills/optimize/evaluate.py` — script de evaluación de skills
- `skills/optimize/skill-results.tsv` — log de iteraciones

**Pros**: Directamente análogo a autoresearch, fácil de entender
**Contras**: Requiere definir métricas de calidad para cada skill, lo cual no siempre es trivial

---

## Alternativa B: Research-Augmented Skills (Skills que investigan antes de actuar)

**Concepto**: Crear skills que usen el patrón de autoresearch para investigar un tema antes de ejecutar su tarea principal.

**Cómo funciona**:
1. Una skill recibe una tarea del usuario
2. Antes de ejecutar, lanza un mini-loop de investigación (web search, lectura de docs, análisis de código)
3. Cada iteración del loop acumula contexto y evalúa si tiene suficiente información
4. Una vez satisfecha la métrica de "suficiente contexto", ejecuta la tarea con toda la información recopilada

**Ejemplo**: Una skill `/deep-review` que antes de revisar un PR:
- Investiga el historial del repo para entender patrones
- Lee issues relacionados
- Analiza el estilo de código del proyecto
- Solo entonces genera la review con todo ese contexto

**Archivos a crear**:
- `skills/research-skill/` — template de skill con fase de investigación
- Hook `SessionStart` que precarga contexto relevante

**Pros**: Mejora calidad de skills existentes sin rediseñarlas completamente
**Contras**: Aumenta latencia de ejecución, consume más tokens

---

## Alternativa C: Skill Swarm para Cowork (Múltiples agentes especializados)

**Concepto**: Inspirado en la visión de autoresearch de "swarms de agentes", crear un sistema donde múltiples skills trabajan en paralelo durante sesiones de Cowork.

**Cómo funciona**:
1. Un `coordinator-program.md` orquesta N agentes especializados
2. Cada agente tiene su propia skill optimizada para una tarea
3. Los agentes trabajan en parallel (como múltiples instancias de autoresearch en GPUs distintas)
4. Un evaluador central decide qué resultados conservar

**Ejemplo en Cowork**:
- Agente 1: Escribe código (skill `/implement`)
- Agente 2: Escribe tests (skill `/test-gen`)
- Agente 3: Revisa seguridad (skill `/security-audit`)
- Coordinador: Integra resultados y resuelve conflictos

**Archivos a crear**:
- `skills/swarm/coordinator.md` — programa del coordinador
- `skills/swarm/agents/` — skills individuales por agente
- `skills/swarm/results/` — logs de cada agente

**Pros**: Maximiza paralelismo, cada skill se especializa
**Contras**: Mayor complejidad, requiere orquestación cuidadosa

---

## Alternativa D: Hook-Driven Skill Evolution (Evolución automática via hooks)

**Concepto**: Usar hooks de Claude Code para que las skills evolucionen automáticamente basándose en el uso real.

**Cómo funciona**:
1. Un hook `PostToolUse` registra cada vez que una skill se ejecuta y su resultado
2. Periódicamente (o al final de sesión), un meta-agente analiza los logs
3. El meta-agente propone modificaciones a la skill basándose en patrones de uso
4. Las modificaciones se testean contra casos históricos (keep/discard)

**Ejemplo**:
- Hook detecta que `/commit` frecuentemente necesita correcciones manuales
- Meta-agente analiza los patrones de corrección
- Propone nueva versión de la skill que incorpora esas correcciones
- Testea contra los últimos 10 commits como casos de prueba

**Archivos a crear**:
- Hook en `settings.json` para logging de uso de skills
- `skills/evolve/analyzer.py` — analiza logs de uso
- `skills/evolve/evolution-log.tsv` — historial de cambios

**Pros**: Mejora continua sin intervención manual, data-driven
**Contras**: Requiere volumen de uso suficiente para detectar patrones

---

## Recomendación para prueba inicial

Recomiendo comenzar con **Alternativa A** (Skill Auto-Optimizer) por estas razones:

1. Es la más directamente análoga a autoresearch — mínima adaptación conceptual
2. Produce resultados tangibles rápido (una skill mejorada)
3. Sirve como fundación para las otras alternativas
4. El usuario puede elegir cualquier skill existente como target

### Implementación propuesta para la prueba:

1. Crear estructura `skills/optimize/` en el repo
2. Crear `skill-program.md` adaptando el loop de `program.md` al contexto de skills
3. Crear script de evaluación simple que compare versiones de una skill
4. Elegir una skill target del usuario para optimizar
5. Ejecutar el loop y registrar resultados
6. Documentar aprendizajes

---

## Decisiones pendientes del usuario

1. **Qué alternativa(s) implementar primero** — A, B, C, D, o combinación
2. **Qué skill existente usar como target** de la prueba inicial
3. **Qué métrica de éxito** usar para evaluar mejoras
4. **Scope de la prueba** — sesión de Claude Code, Cowork, o Claude App
5. **Nivel de autonomía** — loop completamente autónomo (como autoresearch) vs. con aprobación humana por iteración
