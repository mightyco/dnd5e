export const message = (error: unknown) => (error instanceof Error ? error.message : 'Something went wrong');

/** True on the site, where the page lives under a path of its own. False with scripts/sim_server.rb. */
export const onSite = import.meta.env.BASE_URL !== '/';

export async function api(method: 'GET' | 'POST', path: string, body?: unknown) {
  const response = await fetch(`${import.meta.env.BASE_URL}api${path}`, {
    method,
    headers: method === 'GET' ? {} : { 'Content-Type': 'application/json' },
    body: method === 'GET' ? undefined : JSON.stringify(body ?? {}),
  });
  const data = await response.json().catch(() => ({}));
  if (response.ok) return data;
  if (response.status === 401 && onSite) location.reload();
  throw new Error(data.error ?? 'The simulator did not answer. Try again in a minute.');
}
