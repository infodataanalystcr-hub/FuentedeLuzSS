import { createClient } from 'npm:@supabase/supabase-js@2.118.0'

const cors = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
}
const reply = (body: Record<string, unknown>, status = 200) => new Response(JSON.stringify(body), {
  status, headers: { ...cors, 'Content-Type': 'application/json', 'Cache-Control': 'no-store' },
})
function environmentKey(legacy: string, named: string, single: string): string {
  const direct = Deno.env.get(legacy) || Deno.env.get(single)
  if (direct) return direct
  try { return JSON.parse(Deno.env.get(named) || '{}').default || '' } catch { return '' }
}

Deno.serve(async (request: Request) => {
  if (request.method === 'OPTIONS') return new Response('ok', { headers: cors })
  if (request.method !== 'POST') return reply({ error: 'Método no permitido.' }, 405)
  let createdId: string | null = null
  try {
    const authorization = request.headers.get('Authorization') || ''
    if (!/^Bearer\s+\S+$/i.test(authorization)) return reply({ error: 'Se requiere una sesión válida.' }, 401)
    const url = Deno.env.get('SUPABASE_URL') || ''
    const publicKey = environmentKey('SUPABASE_ANON_KEY', 'SUPABASE_PUBLISHABLE_KEYS', 'SUPABASE_PUBLISHABLE_KEY')
    const privilegedKey = environmentKey('SUPABASE_SERVICE_ROLE_KEY', 'SUPABASE_SECRET_KEYS', 'SUPABASE_SECRET_KEY')
    if (!url || !publicKey || !privilegedKey) return reply({ error: 'Falta configuración del servidor de Supabase.' }, 503)
    const caller = createClient(url, publicKey, {
      global: { headers: { Authorization: authorization } },
      auth: { persistSession: false, autoRefreshToken: false },
    })
    const identity = await caller.auth.getUser(authorization.replace(/^Bearer\s+/i, ''))
    if (identity.error || !identity.data.user) return reply({ error: 'La sesión no es válida.' }, 401)
    const permission = await caller.rpc('usuarios_admin_version')
    if (permission.error || permission.data !== 1) return reply({ error: 'Solo un Administrador activo puede crear cuentas. Revisa la migración de Usuarios.' }, 403)
    if (Number(request.headers.get('Content-Length') || 0) > 16000) return reply({ error: 'Solicitud demasiado grande.' }, 413)
    const text = await request.text()
    if (text.length > 16000) return reply({ error: 'Solicitud demasiado grande.' }, 413)
    let body: Record<string, unknown>
    try { body = JSON.parse(text) } catch { return reply({ error: 'Solicitud no válida.' }, 400) }
    if (!body || typeof body !== 'object' || Array.isArray(body) || body.action !== 'create') return reply({ error: 'Operación no permitida.' }, 400)
    const email = typeof body.email === 'string' ? body.email.trim().toLowerCase() : ''
    const password = typeof body.password === 'string' ? body.password : ''
    const name = typeof body.name === 'string' ? body.name.trim() : ''
    const role = body.role
    if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email) || email.length > 254 || name.length < 2 || name.length > 200
      || password.length < 12 || new TextEncoder().encode(password).byteLength > 72
      || (role !== 'Administrador' && role !== 'Usuario') || typeof body.active !== 'boolean' || body.email_verified !== true) {
      return reply({ error: 'Revisa correo, nombre, rol, verificación del correo y contraseña de 12 caracteres o más (máximo 72 bytes).' }, 400)
    }
    const admin = createClient(url, privilegedKey, { auth: { persistSession: false, autoRefreshToken: false } })
    const creation = await admin.auth.admin.createUser({
      email, password, email_confirm: true, user_metadata: { nombre_completo: name },
    })
    if (creation.error || !creation.data.user) return reply({ error: creation.error?.message || 'No se pudo crear la cuenta.' }, 400)
    createdId = creation.data.user.id
    // Conserva identidad del Administrador en la RPC: auth.uid() nunca procede
    // del cuerpo de la petición ni del cliente privilegiado.
    const assignment = await caller.rpc('guardar_usuario_admin', {
      p_usuario_id: createdId, p_nombre: name, p_rol: role, p_activo: body.active,
    })
    if (assignment.error || assignment.data !== createdId) {
      return reply({ id: createdId, email, account_created: true, ok: false,
        error: 'La cuenta Auth se creó, pero no se confirmó su rol. Busca el correo en Usuarios y usa Editar; no vuelvas a crearla.' }, 202)
    }
    return reply({ id: createdId, email, account_created: true, ok: true }, 201)
  } catch {
    // No registrar cuerpo, contraseña, tokens ni claves. No borrar una identidad
    // si una respuesta se pierde: una transacción remota pudo haberse confirmado.
    return reply(createdId ? { id: createdId, account_created: true, ok: false,
      error: 'La cuenta se creó. Revisa su rol en Usuarios antes de repetir la operación.' }
      : { error: 'No se confirmó la operación. Busca el correo en Usuarios antes de volver a crear la cuenta.' }, createdId ? 202 : 503)
  }
})
