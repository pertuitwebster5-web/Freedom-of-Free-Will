import { options, reply, sha256Hex, supabaseAdmin } from '../_shared/core.ts';
Deno.serve(async (req) => {
  const preflight = options(req); if (preflight) return preflight;
  if (req.method !== 'POST') return reply({ error: 'Method not allowed' }, 405);
  try {
    const { code } = await req.json();
    if (typeof code !== 'string' || code.length < 30 || code.length > 100) return reply({ valid: false });
    const tokenHash = await sha256Hex(code.trim());
    const { data, error } = await supabaseAdmin.from('invitations')
      .select('id,poll_id,expires_at,used_at').eq('token_hash', tokenHash).maybeSingle();
    if (error) throw error;
    if (!data || data.used_at || new Date(data.expires_at) <= new Date()) return reply({ valid: false });
    const { data: poll, error: pollError } = await supabaseAdmin.from('polls')
      .select('opens_at,closes_at').eq('id', data.poll_id).single();
    if (pollError) throw pollError;
    const now = Date.now();
    const valid = new Date(poll.opens_at).getTime() <= now && (!poll.closes_at || new Date(poll.closes_at).getTime() > now);
    return reply({ valid });
  } catch { return reply({ error: 'Unable to validate invitation' }, 400); }
});
