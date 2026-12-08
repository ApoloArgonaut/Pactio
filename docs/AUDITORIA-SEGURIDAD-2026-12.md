# Auditoría de seguridad — Pactio

Fecha: 2026-12-08
Alcance: código, historial de git, dependencias y superficie del build.
Método: revisión del código y del historial, análisis de dependencias y pruebas
de lectura sobre el servidor de desarrollo. Todo lo que sigue se comprobó con un
comando, no se infirió.

---

## Resumen

| # | Hallazgo | Severidad | Estado |
|---|---|---|---|
| 1 | Secreto HMAC con fallback hardcodeado en el código | **Alta** | Corregido |
| 2 | Dev server de Vite escuchando en todas las interfaces | **Media** | Corregido |
| 3 | Vite 5.4.21 con path traversal en `.map` (GHSA-4w7w-66w2-5vf9) | **Media** | Sin parche en 5.x |
| 4 | Zod 3.25.76 con agotamiento de memoria (GHSA-mrhx-c7xc-m3w5) | **Media** | Deuda técnica |
| 5 | Rutas de API sin autenticación | **Informativa** | Código muerto |
| 6 | Contenedor Docker sin usuario no-root | **Baja** | Corregido |
| 7 | nginx sin Content-Security-Policy | **Baja** | Corregido |

Lo que **no** se encontró: tokens, claves privadas, `.env` reales ni datos
personales filtrados en el repositorio. Detalle al final.

---

## 1. Secreto HMAC con fallback hardcodeado

`src/core/auth/magic-link.ts`

```ts
// antes
constructor(secretKey: string = process.env.MAGIC_LINK_SECRET
  || 'pactio-dev-secret-key-32bytes-long-min') {
```

Si la variable de entorno no estaba definida, el sistema firmaba los magic links
con una clave **publicada en el repositorio**. Cualquiera que leyera el código
podía forjar un token válido y acceder a un contrato ajeno.

No era explotable todavía porque el frontend es una SPA sin servidor: los enlaces
se generan en memoria del navegador del creador. Era una bomba de tiempo para el
día que exista backend.

**Corregido.** El constructor ya no cae en un literal. Si no hay secreto de al
menos 32 caracteres, genera uno efímero por proceso y avisa por consola:

```ts
// después
constructor(secretKey?: string) {
  const fromEnv = secretKey ?? process.env.MAGIC_LINK_SECRET ?? '';
  if (fromEnv.length >= 32) {
    this.secretKey = fromEnv;
  } else {
    const bytes = new Uint8Array(32);
    crypto.getRandomValues(bytes);
    this.secretKey = Array.from(bytes, (b) => b.toString(16).padStart(2, '0')).join('');
    console.warn('[MagicLinkService] MAGIC_LINK_SECRET no configurada…');
  }
}
```

Se eligió un secreto efímero en lugar de lanzar una excepción para no romper el
arranque en desarrollo. El efecto secundario es que los enlaces emitidos antes de
un reinicio dejan de validar, que es exactamente lo que se quiere cuando falta la
configuración: fallar cerrado, no abrir con una clave conocida.

---

## 2. Dev server de Vite escuchando en todas las interfaces

```
package.json   →  "dev": "vite --host 0.0.0.0 --port 3001"
vite.config.ts →  host: '0.0.0.0', allowedHosts: true, cors: true
```

Tres problemas encadenados:

- El servidor de desarrollo escuchaba en todas las interfaces.
- `allowedHosts: true` acepta cualquier cabecera `Host`, lo que habilita **DNS
  rebinding**: una página externa puede resolver un dominio propio a `127.0.0.1`
  y hablar con el dev server usando el navegador de la víctima.
- `cors: true` abría la lectura entre orígenes.

**Qué se pudo leer en la prueba**, desde la propia máquina:

```
/package.json                       HTTP 200  contenido real
/node_modules/.vite/deps/*.js.map   HTTP 200  source maps
/@fs/etc/passwd                     HTTP 403  bloqueado
/@fs/<ruta de un archivo sensible>  HTTP 403  bloqueado
```

El escape por `../../..` devolvía `index.html` (el fallback de SPA), no el
archivo pedido. **No se logró leer nada fuera del proyecto.**

**Corregido.** El servidor escucha solo en loopback y la lista de hosts es
explícita:

```ts
// después
server: {
  host: '127.0.0.1',
  port: 3001,
  strictPort: true,
  allowedHosts: ['localhost', '127.0.0.1', '[::1]'],
  cors: false,
}
```

---

## 3. Vite 5.4.21 vulnerable a path traversal

```
instalada:  5.4.21
advisory:   GHSA-4w7w-66w2-5vf9, afecta <=6.4.1
```

El fallo está en el manejo de `.map` de dependencias optimizadas. Con el servidor
expuesto (hallazgo 2) era la vía teórica para leer archivos vecinos. En la prueba
real no logró salir del proyecto.

**Sin arreglo en la rama actual.** 5.4.21 es la última versión publicada de la
serie 5.x, así que no existe parche sin saltar a una versión mayor. Se documenta
como deuda técnica y se mitiga con el hallazgo 2: en loopback, el vector deja de
estar alcanzable.

---

## 4. Zod 3.25.76 con agotamiento de memoria

```
instalada:  3.25.76
advisory:   GHSA-mrhx-c7xc-m3w5, afecta <4.6.6
severidad:  high (la única de producción en npm audit --omit=dev)
```

Un validador con una colección muy anidada puede consumir toda la memoria del
proceso. Pactio tiene 31 esquemas Zod.

**Por qué no es urgente aquí**: no hay servidor que reciba payloads de un
atacante. La validación ocurre en el navegador del usuario, sobre sus propios
datos. Nadie puede enviar un payload.

**Cuándo importaría**: el día que exista backend, se vuelve una denegación de
servicio trivial.

**Arreglo**: Zod 4 es un cambio mayor. No se hace ahora por el riesgo de romper
31 esquemas y 159 pruebas. Queda como deuda técnica con red de seguridad: las
pruebas son el contrato.

---

## 5. Rutas de API sin autenticación

`src/app/api/v1/contracts/**` no valida sesión ni token en ninguna ruta:

```
grep -rniE "authorization|bearer|session|requireAuth" src/app/api/
→ sin resultados
```

Parecería grave. **No lo es, porque ese código nunca se ejecuta.** Son rutas con
forma de Next.js en un proyecto que es Vite + React:

```
dependencias del package.json:  react, react-dom, zod, zustand, js-sha256
frameworks de servidor:          ninguno
build:                           tsc --noEmit
dist/:                           index.html + assets
llamadas del frontend a /api/:   ninguna
```

Verificado también que las rutas no entran al bundle. Es código muerto que
aparenta ser un backend.

**Riesgo**: quien lea esas rutas puede creer que hay un backend sin
autenticación. Es un problema de credibilidad, no de seguridad.

**Pendiente de decisión**: borrarlas o marcarlas como no implementadas.

---

## 6. Docker sin usuario no-root

`Dockerfile` no tenía directiva `USER`. El contenedor corría como root sobre
`nginx:alpine`, que ya trae su propio usuario `nginx` sin usar.

**Corregido**: `USER nginx` en el stage final, con los permisos del directorio
estático ajustados.

---

## 7. nginx sin Content-Security-Policy

```
add_header X-Frame-Options          ✓
add_header X-Content-Type-Options   ✓
add_header X-XSS-Protection         ✓
add_header Referrer-Policy          ✓
Content-Security-Policy             ✗ ausente
```

El código **sí** define una CSP en `ZERO_CLICK_ANTI_BOT_HEADERS`
(`src/core/auth/magic-link.ts`), pero esa constante nunca llega a una respuesta
HTTP porque no hay servidor que la emita. nginx, que sí sirve, no la ponía.

**Corregido**: la CSP de `nginx.conf` restringe `default-src` a `'self'`,
bloquea `object-src` y `frame-ancestors`, y permite `data:` solo en imágenes por
las firmas en canvas.

---

## Lo que se revisó y está limpio

### Secretos en el código
```
grep de api_key|secret|password|token con valor literal
→ 0 resultados reales
```

### Claves privadas
```
BEGIN PRIVATE KEY → 1 coincidencia
```
Falso positivo: `test/security/zero-knowledge-efirma.test.ts` verifica que el
esquema **rechace** `privateKey`, `keyPassword` y `keyFileBase64`. El PEM que
contiene es `MOCK_PEM_BASE64` y el PKCS7 es `MOCK_PKCS7_DER`. No hay clave real.

### Tokens de GitHub, AWS u OpenAI
```
gh[pousr]_… · AKIA… · sk-… · xox[baprs]-
→ 0 coincidencias en el código
→ 0 en todo el historial de commits
```

### Datos personales
```
correo, teléfono, RFC reales  →  solo en LICENSE y en la autoría del README,
                                 que es intencional
RFC en pruebas                →  fixtures inventados (GARM920315HA0, GASR701115AB1)
IPs privadas 10.x             →  versiones de npm en package-lock.json
```

### `.env`
```
.env reales en el historial:     ninguno
.env.example:                    placeholders reconocibles
                                 ('dev', 'replace_in_production', 'sandbox', 'sample')
coverage/ en el índice de git:   0 archivos
```

### Rutas internas del sistema de archivos
```
rutas absolutas de usuario o de directorios de herramientas
→ 0 en el repositorio
```

### Dependencias de desarrollo
```
12 vulnerabilidades (6 moderate, 2 high, 4 critical)
```
**Todas en dev**: vitest, tinypool, cross-spawn, @vitest/coverage-v8. No llegan
al bundle de producción. La única de producción es Zod (hallazgo 4).

---

## Qué queda

1. **Decidir** qué hacer con `src/app/api/` — borrar o documentar. Es lo único
   que sigue abierto y no es un riesgo de seguridad.
2. **Cuando exista backend**: subir Vite a la rama con parche y evaluar Zod 4,
   con las 159 pruebas como red.

---

## Nota sobre el alcance

Esto es una auditoría de repositorio y de superficie del build, no un pentest. No
se probó explotación contra un despliegue productivo porque no existe uno: Pactio
es un prototipo y su frontend es una SPA estática.

El reporte de ciberseguridad que ya está en `docs/CYBERSECURITY_AUDIT_REPORT.md`
cubre el modelo STRIDE y OWASP ASVS. Este documento lo complementa desde el lado
del repositorio.
