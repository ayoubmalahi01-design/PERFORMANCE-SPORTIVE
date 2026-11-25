// Local preparation helper for Edge Function placeholders.
// No secret, network client, or remote configuration is present.

export const JSON_HEADERS = {
  'content-type': 'application/json; charset=utf-8',
  'cache-control': 'no-store'
}

export function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), { status, headers: JSON_HEADERS })
}

export function notImplemented(name: string): Response {
  return json(
    {
      error: 'not_implemented',
      function: name,
      deployed: false,
      note: 'local preparation placeholder only'
    },
    501
  )
}
