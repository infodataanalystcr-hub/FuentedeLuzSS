# Publicar Fuente de Luz SS en Streamlit

La interfaz se conserva en React. Streamlit la sirve como componente compilado mediante `declare_component(path=...)`, un mecanismo documentado oficialmente.[1] El paquete entregado ya incluye `streamlit_frontend/`: no necesitas compilar Node en Streamlit Community Cloud ni reconstruir los módulos.

## 1. Activar el SQL pendiente
En Supabase, abre SQL Editor. Copia y ejecuta completo `ACTIVACION_FINAL.sql`, incluido en el paquete para publicación. Contiene el cierre académico y la administración de usuarios; no repite el esquema ni los antiguos SQL. Recalcula nota final/resultado de inscripciones existentes sin eliminar notas ni entregas y habilita las funciones de Usuarios. No crea cuentas de ejemplo.

Esto conserva la regla confirmada: promedio final **igual o mayor a 70**, todas las notas y todos los versículos asignados entregados en la lección correcta. La ejecución desde Manus no se ha realizado: este paso requiere tu acceso al proyecto.

## 2. Desplegar la función para crear usuarios
En Supabase, abre **Edge Functions** y crea una función llamada exactamente `admin-users` usando el editor. Copia el contenido de `supabase/functions/admin-users/index.ts` del paquete y pulsa **Deploy**. Mantén activada la verificación de JWT; el código también verifica sesión y Administrador activo.[3]

Las variables internas de Supabase se leen en el servidor. No copies `service_role` ni claves `sb_secret_...` en React, GitHub o Streamlit. La creación administrativa de cuentas debe ejecutarse exclusivamente en el servidor.[4]

Si prefieres CLI, desde el código completo puedes utilizar `npx supabase login` y luego `npx supabase functions deploy admin-users --project-ref ygeohxmlrxfqtauxwfyz`. Es una alternativa al editor, no otro paso obligatorio.

La cuenta nueva requiere nombre, correo verificado, contraseña inicial, rol y estado de acceso. No se envía una invitación por correo; entrega la contraseña por un canal seguro. La persona puede cambiarla en Mi cuenta. Se desactiva el acceso mediante el perfil, sin borrar su identidad. Si Auth se crea pero no se confirma el rol, busca el correo y usa Editar: no vuelvas a crear la cuenta.

## 3. Subir el paquete a GitHub
Descarga y descomprime `FuenteDeLuzSS_Streamlit.zip`. En `https://github.com/infodataanalystcr-hub/FuentedeLuzSS`, selecciona **Add file → Upload files**. Sube el contenido del paquete en la raíz del repositorio, conservando las carpetas; no subas el ZIP como sustituto de sus archivos. Pulsa **Commit changes** en `main`.

Verifica que en la raíz se vean `streamlit_app.py`, `requirements.txt` y la carpeta `streamlit_frontend/` con `index.html` y `assets/`. Conserva también `.streamlit/config.toml`. El paquete contiene las funciones y el SQL para facilitar los pasos anteriores. El respaldo de código completo se entrega aparte para futuras modificaciones.

No sobrescribas la aplicación anterior ni sus datos. La URL anterior de Streamlit corresponde a otro despliegue.

## 4. Crear la aplicación en Streamlit
Entra en `https://share.streamlit.io/` y selecciona **Create app → Yup, I have an app**.[2]

Completa los campos:
- Repository: `infodataanalystcr-hub/FuentedeLuzSS`.
- Branch: `main`.
- Main file path: `streamlit_app.py`.
- En Advanced settings, elige Python **3.12**.
- Opcionalmente selecciona un subdominio disponible.

Pulsa **Deploy**. La dependencia Python está fijada en `requirements.txt`. No necesitas agregar la contraseña de Supabase ni claves privilegiadas en Secrets: el frontend ya contiene únicamente la URL y la clave pública del proyecto. Una clave pública no sustituye las políticas de seguridad de Supabase.

## 5. Comprobar después de publicar
Cuando Streamlit confirme el despliegue, abre su URL e inicia sesión con el Administrador existente. Las comprobaciones funcionales se harán allí, según tu instrucción. Este paquete no implica publicación completada ni pruebas de vista previa.

Si aparece «Falta el frontend compilado», faltó subir `streamlit_frontend/`. Si Usuarios solicita un SQL, falta el paso 1. Si no puede crear cuentas, revisa nombre/despliegue de `admin-users`, JWT y logs de la función; no registres contraseñas ni tokens en esos logs.

La interfaz se ejecuta dentro de un iframe de Streamlit, no como una aplicación Python nativa. Las restricciones del navegador sobre descargas o almacenamiento dentro de iframes deberán revisarse después de publicar. La lectura, captura y seguridad siguen dependiendo de Supabase.

## References
[1]: https://docs.streamlit.io/develop/concepts/custom-components/components-v1/intro "Streamlit: componentes React y frontend compilado"
[2]: https://docs.streamlit.io/deploy/streamlit-community-cloud/deploy-your-app/deploy "Streamlit Community Cloud: repositorio, archivo de entrada y despliegue"
[3]: https://supabase.com/docs/guides/functions/auth "Supabase: seguridad de Edge Functions y JWT"
[4]: https://supabase.com/docs/reference/javascript/auth-admin-createuser "Supabase: crear usuarios solo desde el servidor"
