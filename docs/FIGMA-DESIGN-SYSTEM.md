# Pactio — Design System en Figma

Archivo: `AZunfFEmfHulvJNnYApMLA`
URL: https://www.figma.com/design/AZunfFEmfHulvJNnYApMLA/Pactio

Construido el 2026-12-07 con el MCP oficial de Figma.
Fuente de verdad: el código React del repositorio y los tokens de
`docs/figma_design_tokens.json` (v2.0.0). NO es una propuesta nueva: es el sistema
que ya existe, reconstruido para poder editarlo.

## Estructura

### 00 · Foundations
| Frame | Tamaño | Contenido |
|---|---|---|
| Cover · Pactio Design System | 1600×900 | Nombre, tagline, 5 métricas reales (SUS 87.8, 95.8%, 3m42s, 159 tests, 8 participantes) |
| Foundations · Paletas | 1600×1240 | Los 3 temas con 12 swatches cada uno |
| Foundations · Tipografía y Espaciado | 1600×1000 | 3 familias, escala de 10 pasos, espaciado base 4px |

### 01 · Componentes
| Frame | Tamaño | Contenido |
|---|---|---|
| Componentes · Base | 1600×866 | 12 componentes nativos de Figma |

Componentes: Button/primary, Button/secondary, Button/danger, Button/ghost,
Badge/Borrador, Badge/En revisión, Badge/Firmado, Badge/Timbrado NOM-151,
Badge/Expirado, Field/normal, Field/focus, Field/error.

### 02 · Pantallas
| Frame | Tamaño | Posición |
|---|---|---|
| 01 · Landing del creador | 1440×900 | (0,0) |
| 02 · Wizard · Partes | 1440×940 | (1520,0) |
| 03 · Compilador dual | 1440×940 | (3040,0) |
| 04 · Bóveda de contratos | 1440×940 | (0,1000) |
| 05 · Signature hub + NOM-151 | 1440×940 | (1521,1000) |

## Variables

| Colección | Variables |
|---|---|
| Pactio · Midnight Slate | 29 (color) |
| Pactio · Warm Paper | 29 (color) |
| Pactio · High Contrast | 29 (color) |
| Pactio · Scale | 31 (números: tamaño, espacio, radio, peso) |

**Total: 118 variables.**

## Límites encontrados en el plan Starter

1. **3 páginas máximo.** `createPage` falla con "The Starter plan only comes with
   3 pages".
2. **1 modo por colección de variables.** `addMode` falla con "Limited to 1 modes
   only". Por eso los 3 temas son 3 colecciones separadas en vez de 1 colección
   con 3 modos. En Professional sería una sola colección con 3 modos.
3. **Límite de llamadas MCP.** Se agota a mitad de la sesión; después todo
   devuelve `rate_limit_paywall`. Planear el trabajo en pocas llamadas grandes.

## Lo que falta

- Los 5 pasos restantes del wizard (Alcance, Pagos, Propiedad, Gobierno) y el
  drawer de negociación.
- Componentes de layout: Navbar, Sidebar, Modal, Toast.
- Revisar a ojo el render: el límite de MCP se agotó antes de poder exportar
  screenshots.
- Conectar los componentes a las variables (hoy usan hex directo donde el color
  no venía de un token).

## Regenerar desde cero

Los datos están en:
- `docs/figma_design_tokens.json` — los 3 temas completos, 29 tokens cada uno
- `src/components/` — 17 pantallas reales en React
- `docs/pactio_wireframes_and_visual_flows.md` — 10 estados documentados
