# Auditoría de seguridad — Pactio

Fecha: 2026-12-08
Alcance: repositorio local en la VPS y despliegue vivo en ella.
Método: revisión del código, del historial de git, de las dependencias y de la
superficie de red real. Todo lo que sigue fue comprobado con un comando, no
inferido.

---

## Resumen

| # | Hallazgo | Severidad | Estado |
|---|---|---|---|
| 1 | Secreto HMAC con fallback hardcodeado en el código | **Alta** | Corregir |
| 2 | Dev server de Vite expuesto en 0.0.0.0:3001 | **Media** | Contenido por firewall |
| 3 | Vite 5.4.21 con path traversal en `.map` (GHSA-4w7w-66w2-5vf9) | **Media** | Actualizar |
| 4 | Zod 3.25.76 con agotamiento de memoria (GHSA-mrhx-c7xc-m3w5) | **Media** | Evaluar |
| 5 | Rutas de API sin autenticación | **Informativa** | Código muerto |
| 6 | Contenedor Docker sin usuario no-root | **Baja** | Mejorar |
| 7 | nginx sin Content-Security-Policy | **Baja** | Mejorar |

Lo que **no** se encontró: tokens, claves privadas, `.env` reales ni datos
personales filtrados en el repositorio público. Detalle al final.

---

## 1. Secreto HMAC con fallback hardcodeado

`src/core/auth/magic-link.ts:153`

```ts
constructor(secretKey: string = process.env.MAGIC_LINK_SECRET
  || 'pactio-dev-secret-key-32bytes-long-min') {
```

Si `MAGIC_LINK_SECRET` no está definida, el sistema firma los magic links con
una clave que **está publicada en el repositorio**. Cualquiera que lea el código
puede forjar un token válido y acceder a un contrato ajeno.

Hoy no es explotable porque el frontend es una SPA sin servidor: los magic links
se generan en memoria del navegador del creador. Pero es una bomba de tiempo
para el día que exista backend.

**Arreglo**: que el constructor falle en vez de caer en un valor por defecto.

```ts
constructor(secretKey: string = process.env.MAGIC_LINK_SECRET ?? '') {
  if (secretKey.length < 32) {
    throw new Error('MAGIC_LINK_SECRET no configurada o demasiado corta');
  }
  ...
}
```

---

## 2. Dev server de Vite escuchando en 0.0.0.0:3001

```
package.json  →  "dev": "vite --host 0.0.0.0 --port 3001"
ss -tlnp      →  LISTEN 0.0.0.0:3001
ufw status    →  3001/tcp ALLOW Anywhere
```

El servidor de desarrollo está escuchando en todas las interfaces y la regla de
ufw lo permite. Eso significa que, en principio, cualquiera podría pedirle
archivos del proyecto.

**Qué se pudo leer de verdad**, desde la propia máquina:

```
/package.json                       HTTP 200  contenido real (nombre, versión, scripts)
/node_modules/.vite/deps/*.js.map   HTTP 200  source maps (vacíos en este build)
/@fs/.../Pactio/package.json        HTTP 200  dentro del allow list del proyecto
/@fs/etc/passwd                     HTTP 403  bloqueado
/@fs/<archivo sensible>                 HTTP 403  bloqueado
/@fs/.../Pactio/.env                fallback a index.html (el archivo no existe)
```

El escape por `../../..` devuelve `index.html` (el fallback de SPA), no el
archivo pedido. **No se logró leer nada fuera del proyecto.**

**Y desde fuera está cerrado.** Verificado con check-host.net desde tres países
distintos (Israel, Rusia, Ucrania) y luego dos más:

```
:3001  Connection timed out
:8080  Connection timed out
```

El firewall del proveedor de nube bloquea antes de que la
petición llegue a ufw. Esa es la única razón por la que esto no es un incidente.

**Riesgo real**: el día que abras esos puertos, o que alguien cambie de
proveedor, el dev server queda expuesto con su allow list abierto.

**Arreglo**: `vite` sin `--host 0.0.0.0`, o `--host 127.0.0.1` y acceder por
túnel. Y quitar la regla `3001/tcp ALLOW` de ufw, que no está sirviendo nada
porque el firewall de arriba ya lo bloquea.

---

## 3. Vite 5.4.21 vulnerable a path traversal

```
instalada:  5.4.21
advisory:   GHSA-4w7w-66w2-5vf9, afecta <=6.4.1
```

El fallo está en el manejo de `.map` de dependencias optimizadas. Con el server
expuesto (hallazgo 2), es la vía teórica para leer archivos.

En la prueba real no logró salir del proyecto, pero eso puede ser porque el
allow list por defecto lo tapa, no porque el fallo no exista.

**Arreglo**: subir Vite. Requiere probar que el build sigue pasando.

---

## 4. Zod 3.25.76 con agotamiento de memoria

```
instalada:  3.25.76
advisory:   GHSA-mrhx-c7xc-m3w5, afecta <4.6.6
severidad:  high (npm audit --omit=dev: es la ÚNICA en producción)
```

Un validador con una colección enormemente anidada puede consumir toda la RAM.
Pactio tiene 31 validadores Zod.

**Por qué no es urgente aquí**: no hay servidor que reciba payloads de un
atacante. La validación ocurre en el navegador del usuario, sobre sus propios
datos. Nadie puede enviarte un payload.

**Cuando sí importaría**: el día que exista backend. Ahí se vuelve un DoS trivial.

**Arreglo**: Zod 4 es un cambio mayor. No lo haría ahora por el riesgo de romper
los 31 esquemas y 159 tests. Lo dejaría anotado como deuda técnica.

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
deps del package.json:  react, react-dom, zod, zustand, js-sha256
frameworks de servidor: ninguno
build:                  tsc --noEmit + vite build
dist/:                  2 archivos (index.html + assets)
frontend llama a /api/: ninguna vez
```

Verificado también que las rutas no entran al bundle. Es código muerto que
aparenta ser un backend.

**Riesgo**: alguien (un reclutador técnico, un colaborador) lee esas rutas y
cree que hay un backend sin autenticación. Es un problema de credibilidad, no de
seguridad.

**Arreglo**: o se borran, o se marcan como no implementadas en el README.

---

## 6. Docker sin usuario no-root

`Dockerfile` no tiene directiva `USER`. El contenedor corre como root, y encima
es `nginx:alpine`, que ya trae su propio usuario `nginx` sin usar.

**Arreglo**: añadir `USER nginx` al stage final y ajustar permisos de
`/usr/share/nginx/html`.

---

## 7. nginx sin Content-Security-Policy

```
add_header X-Frame-Options          ✓
add_header X-Content-Type-Options   ✓
add_header X-XSS-Protection         ✓
add_header Referrer-Policy          ✓
Content-Security-Policy             ✗ ausente
```

Curioso: el código **sí** define una CSP en
`ZERO_CLICK_ANTI_BOT_HEADERS` (`src/core/auth/magic-link.ts:25`), pero esa
constante nunca llega a una respuesta HTTP porque no hay servidor que la emita.
nginx, que sí sirve, no la pone.

**Arreglo**: copiar esa CSP al `nginx.conf`.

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
Falso positivo: `test/security/zero-knowledge-efirma.test.ts` es un test que
**verifica que el esquema rechace** `privateKey`, `keyPassword` y `keyFileBase64`.
El PEM que contiene es `MOCK_PEM_BASE64` y el PKCS7 es `MOCK_PKCS7_DER`. No hay
clave real.

### Tokens de GitHub, AWS u OpenAI
```
gh[pousr]_… · AKIA… · sk-… · xox[baprs]-
→ 0 coincidencias en el código
→ 0 en los 37 commits del historial
```

### Datos personales
```
ezrag / teléfono / RFC reales  →  solo en LICENSE y en la autoría del README,
                                  que es intencional
RFC en tests                   → fixtures (GARM920315HA0, GASR701115AB1)
IPs privadas 10.x              → eran versiones de npm en package-lock.json
```

### `.env`
```
.env reales en el historial:     ninguno
.env.example:                    placeholders reconocibles
                                 ('dev', 'replace_in_production', 'sandbox', 'sample')
```

### Rutas internas del servidor
```
rutas absolutas del entorno de desarrollo
→ 0 en el repo público (se limpiaron antes de publicar)
```

### Dependencias de desarrollo
```
12 vulnerabilidades (6 moderate, 2 high, 4 critical)
```
**Todas en dev**: vitest, tinypool, cross-spawn, @vitest/coverage-v8. No llegan
al bundle de producción. La única de producción es Zod (hallazgo 4).

---

## Qué haría, en orden

1. **Hoy**: quitar `--host 0.0.0.0` del script `dev` y la regla 3001 de ufw.
   Cinco minutos, elimina el hallazgo 2 completo.
2. **Hoy**: que el constructor de magic-link falle sin secreto (hallazgo 1).
3. **Esta semana**: decidir qué hacer con `src/app/api/` — borrar o documentar.
4. **Antes de publicar el post**: `USER nginx` en el Dockerfile y CSP en nginx.
5. **Cuando haya backend**: subir Vite y evaluar Zod 4 con los 159 tests como red.

---

## Nota sobre el alcance

Esto es una auditoría de repositorio y superficie de red, no un pentest. No se
probó explotación contra un despliegue productivo porque no existe uno: Pactio
es un prototipo y su frontend es una SPA estática.

El reporte de ciberseguridad que ya está en `docs/CYBERSECURITY_AUDIT_REPORT.md`
cubre el modelo STRIDE y OWASP ASVS. Este documento lo complementa desde el
lado del repositorio y de la máquina donde vive.
