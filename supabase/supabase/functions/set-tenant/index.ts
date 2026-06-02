// deno-lint-ignore-file no-explicit-any
import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

// Environment variables (auto-injected by Supabase CLI/platform)
const url = Deno.env.get("SUPABASE_URL")!;
const anonKey = Deno.env.get("SUPABASE_ANON_KEY")!;
const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

type SetTenantPayload = {
  tenant_id?: unknown;
  clear_tenant?: unknown;
};

type MembershipRow = {
  tenant_id: string;
  role: string | null;
  created_at: string | null;
};

type TenantRow = {
  id: string;
  name: string;
  tenant_code: string | null;
};

const uuidRegex =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;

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
  const h = req.headers.get("authorization") || "";
  const m = /^Bearer\s+(.+)$/.exec(h);
  return m ? m[1] : null;
}

function isSystemAdmin(appMetadata: Record<string, unknown> | null | undefined): boolean {
  return Boolean(appMetadata?.is_system_admin || appMetadata?.system_role);
}

function parsePayload(input: SetTenantPayload) {
  const tenantId = typeof input.tenant_id === "string" ? input.tenant_id.trim() : "";
  const clearTenant = input.clear_tenant === true;

  if (tenantId && clearTenant) {
    return { ok: false as const, error: "tenant_id and clear_tenant are mutually exclusive." };
  }
  if (tenantId && !uuidRegex.test(tenantId)) {
    return { ok: false as const, error: "tenant_id must be a valid UUID." };
  }

  return {
    ok: true as const,
    tenantId: tenantId || null,
    clearTenant,
  };
}

function tenantResponse(
  userId: string,
  tenant: TenantRow | null,
  mode: "member" | "system_admin" | "cleared" | "none",
) {
  return json({
    ok: true,
    user_id: userId,
    tenant_id: tenant?.id ?? null,
    tenant,
    mode,
    note: "Call supabase.auth.refreshSession() or sign in again to refresh JWT with tenant_id.",
  });
}

function clearTenantMetadata(appMetadata: Record<string, unknown> | null | undefined) {
  const next = { ...(appMetadata ?? {}) };
  delete next.tenant_id;
  return next;
}

function pickMembershipFallback(
  memberships: MembershipRow[],
  existingTenantId: string | null,
): MembershipRow | null {
  if (existingTenantId) {
    const existing = memberships.find((row) => row.tenant_id === existingTenantId);
    if (existing) return existing;
  }

  const roleRank = (role: string | null) => {
    if (role === "owner") return 0;
    if (role === "admin") return 1;
    if (role === "editor") return 2;
    return 3;
  };

  return [...memberships].sort((a, b) => {
    const roleDiff = roleRank(a.role) - roleRank(b.role);
    if (roleDiff !== 0) return roleDiff;
    const aTs = a.created_at ? Date.parse(a.created_at) : 0;
    const bTs = b.created_at ? Date.parse(b.created_at) : 0;
    if (aTs !== bTs) return bTs - aTs;
    return a.tenant_id.localeCompare(b.tenant_id);
  })[0] ?? null;
}

async function loadTenant(admin: ReturnType<typeof createClient>, tenantId: string) {
  const { data, error } = await admin
    .from("tenants")
    .select("id, name, tenant_code")
    .eq("id", tenantId)
    .maybeSingle();
  if (error) throw error;
  return data as TenantRow | null;
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  if (req.method !== "POST") return json({ error: "Use POST" }, 405);

  const token = getBearer(req);
  if (!token) return json({ error: "Missing Authorization header" }, 401);

  let body: SetTenantPayload;
  try {
    body = await req.json();
  } catch {
    body = {};
  }

  const parsed = parsePayload(body);
  if (!parsed.ok) return json({ error: parsed.error }, 400);

  // A client bound to the caller (respects RLS)
  const userClient = createClient(url, anonKey, {
    global: { headers: { Authorization: `Bearer ${token}` } },
  });
  const { data: me, error: meErr } = await userClient.auth.getUser();
  if (meErr || !me?.user) return json({ error: "Invalid or expired token" }, 401);

  const userId = me.user.id;
  const appMetadata = me.user.app_metadata ?? {};
  const currentTenantId = typeof appMetadata.tenant_id === "string" ? appMetadata.tenant_id : null;
  const systemAdmin = isSystemAdmin(appMetadata);

  // Admin client to bypass RLS
  const admin = createClient(url, serviceKey);

  if (parsed.clearTenant) {
    const { error: updErr } = await admin.auth.admin.updateUserById(userId, {
      app_metadata: clearTenantMetadata(appMetadata),
    });
    if (updErr) return json({ error: updErr.message }, 400);
    return tenantResponse(userId, null, "cleared");
  }

  // 1. Look up tenant memberships
  const { data: memberships, error: memErr } = await admin
    .from("tenant_members")
    .select("tenant_id, role, created_at")
    .eq("user_id", userId);

  if (memErr) return json({ error: memErr.message }, 400);

  const membershipRows = (memberships ?? []) as MembershipRow[];

  if (parsed.tenantId) {
    let tenant: TenantRow | null;
    try {
      tenant = await loadTenant(admin, parsed.tenantId);
    } catch (err) {
      const message = err instanceof Error ? err.message : "Failed to load tenant.";
      return json({ error: message }, 400);
    }
    if (!tenant) return json({ error: "Tenant not found." }, 404);

    const membership = membershipRows.find((row) => row.tenant_id === parsed.tenantId);
    if (!systemAdmin && !membership) {
      return json({ error: "User does not belong to the requested tenant." }, 403);
    }

    const { error: updErr } = await admin.auth.admin.updateUserById(userId, {
      app_metadata: { ...appMetadata, tenant_id: tenant.id },
    });
    if (updErr) return json({ error: updErr.message }, 400);

    return tenantResponse(userId, tenant, membership ? "member" : "system_admin");
  }

  if (membershipRows.length === 0) {
    if (systemAdmin) {
      const { error: updErr } = await admin.auth.admin.updateUserById(userId, {
        app_metadata: clearTenantMetadata(appMetadata),
      });
      if (updErr) return json({ error: updErr.message }, 400);
      return tenantResponse(userId, null, "none");
    }
    return json({ error: "User does not belong to any tenant" }, 404);
  }

  const selectedMembership = pickMembershipFallback(membershipRows, currentTenantId);
  if (!selectedMembership) return json({ error: "User does not belong to any tenant" }, 404);

  let tenant: TenantRow | null;
  try {
    tenant = await loadTenant(admin, selectedMembership.tenant_id);
  } catch (err) {
    const message = err instanceof Error ? err.message : "Failed to load tenant.";
    return json({ error: message }, 400);
  }
  if (!tenant) return json({ error: "Tenant not found." }, 404);

  // 2. Update app_metadata.tenant_id
  const { error: updErr } = await admin.auth.admin.updateUserById(userId, {
    app_metadata: { ...appMetadata, tenant_id: tenant.id },
  });
  if (updErr) return json({ error: updErr.message }, 400);

  return tenantResponse(userId, tenant, "member");
});
