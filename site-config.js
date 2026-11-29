// Public client configuration only. Never put service-role, Stripe, Resend, or BTCPay secrets here.
window.SOCIETY_CONFIG = {
  supabaseUrl: 'https://rqwibzthjjlpqorauswt.supabase.co',
  publishableKey: 'sb_publishable_EIJmrOUU3c5BjMdA9iiRZQ_3jWqn33a',
};
window.societyFunction = async function (name, { method = 'POST', body, accessToken } = {}) {
  const config = window.SOCIETY_CONFIG || {};
  if (!config.supabaseUrl || !config.publishableKey) throw new Error('Connect the backend in site-config.js first.');
  const headers = { apikey: config.publishableKey, 'Content-Type': 'application/json' };
  if (accessToken) headers.Authorization = `Bearer ${accessToken}`;
  const response = await fetch(`${config.supabaseUrl.replace(/\/$/, '')}/functions/v1/${name}`, {
    method, headers, ...(body === undefined ? {} : { body: JSON.stringify(body) }),
  });
  const data = await response.json().catch(() => ({}));
  if (!response.ok) throw new Error(data.error || `Request failed (${response.status})`);
  return data;
};
