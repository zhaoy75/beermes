import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

type JwtClaims = Record<string, unknown>;

type AuthUser = {
  id: string;
  email?: string;
  app_metadata?: Record<string, unknown>;
  user_metadata?: Record<string, unknown>;
};

const url = Deno.env.get("SUPABASE_URL")!;
const anonKey = Deno.env.get("SUPABASE_ANON_KEY")!;
const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      ...corsHeaders,
      "content-type": "application/json",
    },
  });
}

function getBearer(req: Request): string | null {
  const header = req.headers.get("authorization") || "";
  const match = /^Bearer\s+(.+)$/.exec(header);
  return match ? match[1] : null;
}

function asRecord(value: unknown): Record<string, unknown> {
  return value && typeof value === "object" && !Array.isArray(value)
    ? value as Record<string, unknown>
    : {};
}

function stringOrNull(value: unknown): string | null {
  const text = String(value ?? "").trim();
  return text ? text : null;
}

function booleanFromMetadata(value: unknown): boolean {
  if (typeof value === "boolean") return value;
  if (typeof value === "string") return value.toLowerCase() === "true";
  return false;
}

function safeIpAddress(req: Request): string | null {
  const value = (
    req.headers.get("cf-connecting-ip") ||
    req.headers.get("x-forwarded-for")?.split(",")[0] ||
    ""
  ).trim();
  return /^[0-9a-fA-F:.]+$/.test(value) ? value : null;
}

function decodeJwtPayload(token: string): JwtClaims {
  try {
    const payload = token.split(".")[1];
    if (!payload) return {};
    const base64 = payload.replace(/-/g, "+").replace(/_/g, "/");
    const padded = base64.padEnd(base64.length + (4 - base64.length % 4) % 4, "=");
    const bytes = Uint8Array.from(atob(padded), (char) => char.charCodeAt(0));
    return asRecord(JSON.parse(new TextDecoder().decode(bytes)));
  } catch {
    return {};
  }
}

async function recordAudit(
  admin: ReturnType<typeof createClient>,
  event: Record<string, unknown>,
) {
  try {
    const { error } = await admin.rpc("audit_log_write", { p_event: event });
    if (error) {
      console.warn("audit_log_write failed", error.message);
      return false;
    }
    return true;
  } catch (err) {
    console.warn("audit_log_write failed", err instanceof Error ? err.message : err);
    return false;
  }
}

async function alreadyRecordedForSession(
  admin: ReturnType<typeof createClient>,
  userId: string,
  sessionId: string | null,
) {
  if (!sessionId) return false;

  try {
    const { data, error } = await admin
      .from("audit_logs")
      .select("id")
      .eq("action", "auth.login")
      .eq("actor_user_id", userId)
      .eq("session_id", sessionId)
      .limit(1)
      .maybeSingle();

    if (error) {
      console.warn("audit login dedupe check failed", error.message);
      return false;
    }

    return Boolean(data?.id);
  } catch (err) {
    console.warn("audit login dedupe check failed", err instanceof Error ? err.message : err);
    return false;
  }
}

async function tenantRoleForUser(
  admin: ReturnType<typeof createClient>,
  tenantId: string | null,
  userId: string,
  fallbackRole: string | null,
) {
  if (!tenantId) return fallbackRole;

  try {
    const { data, error } = await admin
      .from("tenant_members")
      .select("role")
      .eq("tenant_id", tenantId)
      .eq("user_id", userId)
      .maybeSingle();

    if (error) {
      console.warn("tenant role lookup failed", error.message);
      return fallbackRole;
    }

    return stringOrNull(data?.role) ?? fallbackRole;
  } catch (err) {
    console.warn("tenant role lookup failed", err instanceof Error ? err.message : err);
    return fallbackRole;
  }
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return json({ error: "Method not allowed." }, 405);

  const body = await req.json().catch(() => ({}));
  if (stringOrNull(asRecord(body).event) !== "login") {
    return json({ error: "event must be login." }, 400);
  }

  const bearer = getBearer(req);
  if (!bearer) return json({ error: "Missing bearer token." }, 401);

  const authClient = createClient(url, anonKey, {
    auth: { persistSession: false, autoRefreshToken: false },
    global: { headers: { Authorization: `Bearer ${bearer}` } },
  });
  const admin = createClient(url, serviceKey, {
    auth: { persistSession: false, autoRefreshToken: false },
  });

  const { data, error } = await authClient.auth.getUser();
  if (error || !data.user) return json({ error: "Invalid bearer token." }, 401);

  const user = data.user as AuthUser;
  const claims = decodeJwtPayload(bearer);
  const claimAppMetadata = asRecord(claims.app_metadata);
  const appMetadata = asRecord(user.app_metadata);
  const userMetadata = asRecord(user.user_metadata);
  const tenantId = stringOrNull(appMetadata.tenant_id);
  const systemRole = stringOrNull(appMetadata.system_role);
  const isSystemAdmin = booleanFromMetadata(appMetadata.is_system_admin) || Boolean(systemRole);
  const sessionId = stringOrNull(claims.session_id) ?? stringOrNull(claims.sid);

  if (await alreadyRecordedForSession(admin, user.id, sessionId)) {
    return json({ ok: true, recorded: false, reason: "already_recorded" });
  }

  const actorTenantRole = await tenantRoleForUser(
    admin,
    tenantId,
    user.id,
    stringOrNull(appMetadata.role),
  );
  const actorDisplayName =
    stringOrNull(userMetadata.full_name) ??
    stringOrNull(userMetadata.name) ??
    null;

  const recorded = await recordAudit(admin, {
    tenant_id: tenantId,
    tenant_scope: tenantId ? "tenant" : "platform",
    actor_type: "user",
    actor_user_id: user.id,
    actor_email: user.email ?? null,
    actor_display_name: actorDisplayName,
    actor_tenant_role: actorTenantRole,
    actor_system_role: systemRole,
    actor_is_system_admin: isSystemAdmin,
    action: "auth.login",
    action_group: "auth",
    action_kind: "login",
    severity: "security",
    source: "edge_function",
    source_name: "auth-audit",
    status: "success",
    target_type: "auth_user",
    target_id: user.id,
    target_label: user.email ?? null,
    request_id: req.headers.get("x-request-id"),
    session_id: sessionId,
    ip_address: safeIpAddress(req),
    user_agent: req.headers.get("user-agent"),
    idempotency_key: sessionId ? `auth.login:${user.id}:${sessionId}` : null,
    change_summary: {
      login_provider: stringOrNull(claimAppMetadata.provider) ?? stringOrNull(claims.provider) ?? "password",
      jwt_issued_at: claims.iat ?? null,
    },
  });

  return json({ ok: true, recorded });
});
