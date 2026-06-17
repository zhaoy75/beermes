import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

type SystemAdminAction = "get_tenant_detail" | "create_tenant" | "invite_tenant_admin" | "update_tenant" | "update_tenant_member_role";
type DbRole = "owner" | "admin";
type TenantMemberRole = "owner" | "admin" | "editor" | "viewer";
type BillingRank = "free" | "standard" | "premium" | "enterprise";
type TenantStatus = "active" | "suspended" | "voided";
type InvitationStatus = "invited" | "accepted" | "revoked" | "expired";

type RequestPayload = {
  action?: string;
  payload?: Record<string, unknown>;
};

type TenantRow = {
  id: string;
  name: string;
  tenant_code?: string | null;
  billing_rank?: string | null;
  industry_id?: string | null;
  status?: string | null;
  rank?: number | null;
  created_at?: string | null;
  updated_at?: string | null;
};

type IndustryRow = {
  industry_id: string;
  name: string | null;
};

type InvitationRow = {
  id: string;
  status: string;
  role: DbRole;
};

type TenantMemberRow = {
  tenant_id: string;
  user_id: string;
  role: TenantMemberRole;
  created_at: string | null;
};

type TenantInvitationDetailRow = {
  id: string;
  tenant_id: string;
  email: string;
  role: TenantMemberRole;
  status: InvitationStatus;
  invited_user_id: string | null;
  invited_at: string | null;
};

const url = Deno.env.get("SUPABASE_URL")!;
const anonKey = Deno.env.get("SUPABASE_ANON_KEY")!;
const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const inviteRedirectTo = Deno.env.get("INVITE_REDIRECT_URL") ?? "http://localhost:5173/accept-invite";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

const uuidRegex =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const emailRegex = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;
const billingRanks = new Set<BillingRank>(["free", "standard", "premium", "enterprise"]);
const tenantStatuses = new Set<TenantStatus>(["active", "suspended", "voided"]);
const tenantMemberRoles = new Set<TenantMemberRole>(["owner", "admin", "editor", "viewer"]);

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

function normalizeEmail(value: unknown): string {
  return String(value ?? "").trim().toLowerCase();
}

function normalizeTenantName(value: unknown): string {
  return String(value ?? "").trim().replace(/\s+/g, " ");
}

function normalizeNullableText(value: unknown): string | null {
  const text = String(value ?? "").trim();
  return text || null;
}

function isSystemAdmin(appMetadata: Record<string, unknown> | null | undefined): boolean {
  return Boolean(appMetadata?.is_system_admin || appMetadata?.system_role);
}

async function recordAudit(
  admin: ReturnType<typeof createClient>,
  event: Record<string, unknown>,
) {
  try {
    const { error } = await admin.rpc("audit_log_write", { p_event: event });
    if (error) console.warn("audit_log_write failed", error.message);
  } catch (err) {
    console.warn("audit_log_write failed", err instanceof Error ? err.message : err);
  }
}

function parseAction(input: RequestPayload): SystemAdminAction | null {
  const action = String(input.action ?? "");
  if (
    action === "get_tenant_detail" ||
    action === "create_tenant" ||
    action === "invite_tenant_admin" ||
    action === "update_tenant" ||
    action === "update_tenant_member_role"
  ) return action;
  return null;
}

function parseGetTenantDetailPayload(payload: Record<string, unknown>) {
  const tenantId = String(payload.tenant_id ?? "").trim();

  if (!tenantId || !uuidRegex.test(tenantId)) {
    return { ok: false as const, error: "tenant_id must be a valid UUID." };
  }

  return { ok: true as const, tenantId };
}

function parseCreateTenantPayload(payload: Record<string, unknown>) {
  const tenantName = normalizeTenantName(payload.tenant_name);
  const adminEmail = normalizeEmail(payload.admin_email);

  if (!tenantName) return { ok: false as const, error: "tenant_name is required." };
  if (tenantName.length > 120) {
    return { ok: false as const, error: "tenant_name must be 120 characters or less." };
  }
  if (!adminEmail || !emailRegex.test(adminEmail)) {
    return { ok: false as const, error: "admin_email must be a valid email address." };
  }

  return { ok: true as const, tenantName, adminEmail };
}

function parseInviteTenantAdminPayload(payload: Record<string, unknown>) {
  const tenantId = String(payload.tenant_id ?? "").trim();
  const adminEmail = normalizeEmail(payload.admin_email);
  const roleRaw = String(payload.role ?? "admin").trim().toLowerCase();

  if (!tenantId || !uuidRegex.test(tenantId)) {
    return { ok: false as const, error: "tenant_id must be a valid UUID." };
  }
  if (!adminEmail || !emailRegex.test(adminEmail)) {
    return { ok: false as const, error: "admin_email must be a valid email address." };
  }
  if (roleRaw !== "admin" && roleRaw !== "owner") {
    return { ok: false as const, error: "role must be admin or owner." };
  }

  return { ok: true as const, tenantId, adminEmail, role: roleRaw as DbRole };
}

function parseUpdateTenantPayload(payload: Record<string, unknown>) {
  const tenantId = String(payload.tenant_id ?? "").trim();
  const tenantName = normalizeTenantName(payload.tenant_name);
  const tenantCode = normalizeNullableText(payload.tenant_code);
  const billingRankRaw = normalizeNullableText(payload.billing_rank);
  const statusRaw = normalizeNullableText(payload.status);
  const industryId = normalizeNullableText(payload.industry_id);
  const rankRaw = payload.rank;

  if (!tenantId || !uuidRegex.test(tenantId)) {
    return { ok: false as const, error: "tenant_id must be a valid UUID." };
  }
  if (!tenantName) return { ok: false as const, error: "tenant_name is required." };
  if (tenantName.length > 120) {
    return { ok: false as const, error: "tenant_name must be 120 characters or less." };
  }
  if (tenantCode && tenantCode.length > 80) {
    return { ok: false as const, error: "tenant_code must be 80 characters or less." };
  }
  if (billingRankRaw && !billingRanks.has(billingRankRaw as BillingRank)) {
    return { ok: false as const, error: "billing_rank is invalid." };
  }
  if (statusRaw && !tenantStatuses.has(statusRaw as TenantStatus)) {
    return { ok: false as const, error: "status is invalid." };
  }
  if (industryId && !uuidRegex.test(industryId)) {
    return { ok: false as const, error: "industry_id must be a valid UUID." };
  }

  let rank: number | null = null;
  if (rankRaw !== undefined && rankRaw !== null && String(rankRaw).trim() !== "") {
    const parsedRank = Number(rankRaw);
    if (!Number.isInteger(parsedRank)) {
      return { ok: false as const, error: "rank must be an integer." };
    }
    rank = parsedRank;
  }

  return {
    ok: true as const,
    tenantId,
    tenantName,
    tenantCode,
    billingRank: billingRankRaw as BillingRank | null,
    status: statusRaw as TenantStatus | null,
    rank,
    industryId,
  };
}

function parseUpdateTenantMemberRolePayload(payload: Record<string, unknown>) {
  const tenantId = String(payload.tenant_id ?? "").trim();
  const userId = String(payload.user_id ?? "").trim();
  const roleRaw = String(payload.role ?? "").trim().toLowerCase();

  if (!tenantId || !uuidRegex.test(tenantId)) {
    return { ok: false as const, error: "tenant_id must be a valid UUID." };
  }
  if (!userId || !uuidRegex.test(userId)) {
    return { ok: false as const, error: "user_id must be a valid UUID." };
  }
  if (!tenantMemberRoles.has(roleRaw as TenantMemberRole)) {
    return { ok: false as const, error: "role must be owner, admin, editor, or viewer." };
  }

  return { ok: true as const, tenantId, userId, role: roleRaw as TenantMemberRole };
}

async function findAuthUserByEmail(admin: ReturnType<typeof createClient>, email: string): Promise<string | null> {
  for (let page = 1; page <= 100; page += 1) {
    const { data, error } = await admin.auth.admin.listUsers({ page, perPage: 1000 });
    if (error) throw error;
    const users = data.users ?? [];
    const match = users.find((user) => String(user.email ?? "").trim().toLowerCase() === email);
    if (match?.id) return match.id;
    if (users.length < 1000) return null;
  }
  return null;
}

async function mapWithConcurrency<T, R>(
  items: T[],
  limit: number,
  mapper: (item: T) => Promise<R>,
): Promise<R[]> {
  const results = new Array<R>(items.length);
  let nextIndex = 0;

  async function worker() {
    while (nextIndex < items.length) {
      const currentIndex = nextIndex;
      nextIndex += 1;
      results[currentIndex] = await mapper(items[currentIndex]);
    }
  }

  const workerCount = Math.min(Math.max(limit, 1), items.length);
  await Promise.all(Array.from({ length: workerCount }, () => worker()));
  return results;
}

async function getTenantDetail(
  admin: ReturnType<typeof createClient>,
  payload: Record<string, unknown>,
) {
  const parsed = parseGetTenantDetailPayload(payload);
  if (!parsed.ok) return json({ error: parsed.error }, 400);

  const tenantSelect = "id, name, tenant_code, billing_rank, industry_id, status, rank, created_at, updated_at";
  const { data: tenant, error: tenantErr } = await admin
    .from("tenants")
    .select(tenantSelect)
    .eq("id", parsed.tenantId)
    .maybeSingle();
  if (tenantErr) return json({ error: tenantErr.message }, 400);
  if (!tenant) return json({ error: "Tenant not found." }, 404);

  const tenantRow = tenant as TenantRow;
  const memberSelect = "tenant_id, user_id, role, created_at";
  const { data: memberData, error: memberErr } = await admin
    .from("tenant_members")
    .select(memberSelect)
    .eq("tenant_id", parsed.tenantId);
  if (memberErr) return json({ error: memberErr.message }, 400);

  const invitationSelect = "id, tenant_id, email, role, status, invited_user_id, invited_at";
  const { data: invitationData, error: invitationErr } = await admin
    .from("tenant_invitations")
    .select(invitationSelect)
    .eq("tenant_id", parsed.tenantId)
    .in("status", ["invited", "accepted", "revoked", "expired"]);
  if (invitationErr) return json({ error: invitationErr.message }, 400);

  const members = (memberData ?? []) as TenantMemberRow[];
  const invitations = (invitationData ?? []) as TenantInvitationDetailRow[];
  let industryName: string | null = null;

  if (tenantRow.industry_id) {
    const { data: industry, error: industryErr } = await admin
      .from("industry")
      .select("industry_id, name")
      .eq("industry_id", tenantRow.industry_id)
      .maybeSingle();
    if (industryErr) return json({ error: industryErr.message }, 400);
    industryName = ((industry as IndustryRow | null)?.name ?? null);
  }

  const invitationEmailByUserId = new Map(
    invitations
      .filter((row) => row.invited_user_id)
      .map((row) => [row.invited_user_id as string, row.email]),
  );

  const membersWithEmail = await mapWithConcurrency(members, 5, async (member) => {
    let email: string | null = null;
    try {
      const { data, error } = await admin.auth.admin.getUserById(member.user_id);
      if (error) {
        console.warn("system-admin get_tenant_detail auth lookup failed", {
          tenant_id: parsed.tenantId,
          user_id: member.user_id,
          message: error.message,
        });
      } else {
        email = data.user?.email ?? null;
      }
    } catch (err) {
      console.warn("system-admin get_tenant_detail auth lookup failed", {
        tenant_id: parsed.tenantId,
        user_id: member.user_id,
        message: err instanceof Error ? err.message : String(err),
      });
    }

    return {
      user_id: member.user_id,
      email: email || invitationEmailByUserId.get(member.user_id) || null,
      role: member.role,
      created_at: member.created_at,
    };
  });

  return json({
    ok: true,
    tenant: {
      id: tenantRow.id,
      name: tenantRow.name,
      tenant_code: tenantRow.tenant_code ?? null,
      billing_rank: tenantRow.billing_rank ?? null,
      industry_id: tenantRow.industry_id ?? null,
      industry_name: industryName,
      status: tenantRow.status ?? null,
      rank: tenantRow.rank ?? null,
      created_at: tenantRow.created_at ?? null,
      updated_at: tenantRow.updated_at ?? null,
      owner_count: members.filter((member) => member.role === "owner").length,
      user_count: members.length,
    },
    members: membersWithEmail,
    invitations: invitations.map((invitation) => ({
      id: invitation.id,
      email: invitation.email,
      role: invitation.role,
      status: invitation.status,
      invited_user_id: invitation.invited_user_id,
      invited_at: invitation.invited_at,
    })),
  });
}

async function ensureNotTenantMember(
  admin: ReturnType<typeof createClient>,
  tenantId: string,
  userId: string | null,
) {
  if (!userId) return;
  const { data, error } = await admin
    .from("tenant_members")
    .select("user_id")
    .eq("tenant_id", tenantId)
    .eq("user_id", userId)
    .maybeSingle();
  if (error) throw error;
  if (data) {
    throw new Response(JSON.stringify({ error: "User is already a tenant member." }), {
      status: 409,
      headers: { ...corsHeaders, "content-type": "application/json" },
    });
  }
}

async function getExistingInvitedInvitation(
  admin: ReturnType<typeof createClient>,
  tenantId: string,
  email: string,
): Promise<InvitationRow | null> {
  const { data, error } = await admin
    .from("tenant_invitations")
    .select("id, status, role")
    .eq("tenant_id", tenantId)
    .eq("status", "invited")
    .ilike("email", email)
    .maybeSingle();
  if (error) throw error;
  return data as InvitationRow | null;
}

async function insertInvitation(
  admin: ReturnType<typeof createClient>,
  params: {
    tenantId: string;
    email: string;
    role: DbRole;
    callerUserId: string;
    invitedUserId: string | null;
    source: string;
  },
): Promise<InvitationRow> {
  const { data, error } = await admin
    .from("tenant_invitations")
    .insert({
      tenant_id: params.tenantId,
      email: params.email,
      role: params.role,
      status: "invited",
      invited_by: params.callerUserId,
      invited_user_id: params.invitedUserId,
      meta: {
        source: params.source,
        requested_role: params.role,
      },
    })
    .select("id, status, role")
    .single();
  if (error) {
    if (error.code === "23505") {
      throw new Response(JSON.stringify({ error: "Invited invitation already exists." }), {
        status: 409,
        headers: { ...corsHeaders, "content-type": "application/json" },
      });
    }
    throw error;
  }
  return data as InvitationRow;
}

async function sendInviteEmail(
  admin: ReturnType<typeof createClient>,
  params: {
    email: string;
    tenantId: string;
    role: DbRole;
    callerUserId: string;
    invitationId: string;
  },
): Promise<{ invitedUserId: string | null; warning: string | null }> {
  const { data, error } = await admin.auth.admin.inviteUserByEmail(params.email, {
    redirectTo: inviteRedirectTo,
    data: {
      tenant_id: params.tenantId,
      invited_role: params.role,
      invited_by: params.callerUserId,
      invitation_id: params.invitationId,
    },
  });

  if (error) {
    return { invitedUserId: null, warning: error.message };
  }

  return { invitedUserId: data.user?.id ?? null, warning: null };
}

async function updateInvitationUserId(
  admin: ReturnType<typeof createClient>,
  invitationId: string,
  invitedUserId: string | null,
) {
  if (!invitedUserId) return;
  const { error } = await admin
    .from("tenant_invitations")
    .update({ invited_user_id: invitedUserId })
    .eq("id", invitationId);
  if (error) throw error;
}

async function cleanupTenantAfterInitialInviteFailure(
  admin: ReturnType<typeof createClient>,
  tenantId: string,
): Promise<string | null> {
  const { error } = await admin
    .from("tenants")
    .delete()
    .eq("id", tenantId);
  return error?.message ?? null;
}

async function createTenant(
  admin: ReturnType<typeof createClient>,
  callerUserId: string,
  callerEmail: string,
  callerAppMetadata: Record<string, unknown> | null | undefined,
  payload: Record<string, unknown>,
) {
  const parsed = parseCreateTenantPayload(payload);
  if (!parsed.ok) return json({ error: parsed.error }, 400);

  const { data: existingTenant, error: existingTenantErr } = await admin
    .from("tenants")
    .select("id, name")
    .ilike("name", parsed.tenantName)
    .limit(1)
    .maybeSingle();
  if (existingTenantErr) return json({ error: existingTenantErr.message }, 400);
  if (existingTenant) return json({ error: "Tenant name already exists." }, 409);

  const invitedUserId = await findAuthUserByEmail(admin, parsed.adminEmail);

  const { data: tenant, error: tenantErr } = await admin
    .from("tenants")
    .insert({ name: parsed.tenantName })
    .select("id, name")
    .single();
  if (tenantErr) {
    if (tenantErr.code === "23505") return json({ error: "Tenant name already exists." }, 409);
    return json({ error: tenantErr.message }, 400);
  }

  const tenantRow = tenant as TenantRow;
  let invitation: InvitationRow;
  try {
    invitation = await insertInvitation(admin, {
      tenantId: tenantRow.id,
      email: parsed.adminEmail,
      role: "owner",
      callerUserId,
      invitedUserId,
      source: "system-admin-create-tenant",
    });
  } catch (err) {
    const cleanupWarning = await cleanupTenantAfterInitialInviteFailure(admin, tenantRow.id);
    const body = {
      error: err instanceof Error ? err.message : "Initial tenant admin invitation could not be created.",
      ...(cleanupWarning ? { cleanup_warning: cleanupWarning } : {}),
    };
    if (err instanceof Response) {
      return json(body, err.status);
    }
    return json(body, 500);
  }

  const inviteResult = await sendInviteEmail(admin, {
    email: parsed.adminEmail,
    tenantId: tenantRow.id,
    role: "owner",
    callerUserId,
    invitationId: invitation.id,
  });
  await updateInvitationUserId(admin, invitation.id, inviteResult.invitedUserId);

  await recordAudit(admin, {
    tenant_id: tenantRow.id,
    tenant_scope: "tenant",
    actor_type: "user",
    actor_user_id: callerUserId,
    actor_email: callerEmail,
    actor_system_role: String(callerAppMetadata?.system_role ?? "system_admin"),
    actor_is_system_admin: true,
    action: "tenant.create",
    action_group: "tenant",
    action_kind: "create",
    severity: "security",
    source: "edge_function",
    source_name: "system-admin-action",
    status: "success",
    target_type: "tenant",
    target_id: tenantRow.id,
    target_label: tenantRow.name,
    change_summary: {
      initial_owner_email: parsed.adminEmail,
      invitation_id: invitation.id,
      email_sent: !inviteResult.warning,
    },
  });

  return json({
    ok: true,
    tenant: tenantRow,
    invitation: {
      id: invitation.id,
      status: invitation.status,
      role: invitation.role,
      email: parsed.adminEmail,
    },
    email_warning: inviteResult.warning,
  });
}

async function inviteTenantAdmin(
  admin: ReturnType<typeof createClient>,
  callerUserId: string,
  callerEmail: string,
  callerAppMetadata: Record<string, unknown> | null | undefined,
  payload: Record<string, unknown>,
) {
  const parsed = parseInviteTenantAdminPayload(payload);
  if (!parsed.ok) return json({ error: parsed.error }, 400);

  const { data: tenant, error: tenantErr } = await admin
    .from("tenants")
    .select("id, name")
    .eq("id", parsed.tenantId)
    .maybeSingle();
  if (tenantErr) return json({ error: tenantErr.message }, 400);
  if (!tenant) return json({ error: "Tenant not found." }, 404);

  const invitedUserId = await findAuthUserByEmail(admin, parsed.adminEmail);
  await ensureNotTenantMember(admin, parsed.tenantId, invitedUserId);

  const existingInvitation = await getExistingInvitedInvitation(admin, parsed.tenantId, parsed.adminEmail);
  if (existingInvitation) {
    return json({
      ok: true,
      tenant_id: parsed.tenantId,
      invitation: {
        id: existingInvitation.id,
        status: existingInvitation.status,
        role: existingInvitation.role,
        email: parsed.adminEmail,
        existing: true,
      },
    });
  }

  let invitation: InvitationRow;
  try {
    invitation = await insertInvitation(admin, {
      tenantId: parsed.tenantId,
      email: parsed.adminEmail,
      role: parsed.role,
      callerUserId,
      invitedUserId,
      source: "system-admin-invite-tenant-admin",
    });
  } catch (err) {
    if (err instanceof Response) return err;
    throw err;
  }

  const inviteResult = await sendInviteEmail(admin, {
    email: parsed.adminEmail,
    tenantId: parsed.tenantId,
    role: parsed.role,
    callerUserId,
    invitationId: invitation.id,
  });
  await updateInvitationUserId(admin, invitation.id, inviteResult.invitedUserId);

  await recordAudit(admin, {
    tenant_id: parsed.tenantId,
    tenant_scope: "tenant",
    actor_type: "user",
    actor_user_id: callerUserId,
    actor_email: callerEmail,
    actor_system_role: String(callerAppMetadata?.system_role ?? "system_admin"),
    actor_is_system_admin: true,
    action: "user.create",
    action_group: "user",
    action_kind: "create",
    severity: "security",
    source: "edge_function",
    source_name: "system-admin-action",
    status: "success",
    target_type: inviteResult.invitedUserId ? "auth_user" : "tenant_invitation",
    target_id: inviteResult.invitedUserId ?? invitation.id,
    target_label: parsed.adminEmail,
    parent_type: "tenant",
    parent_id: parsed.tenantId,
    parent_label: (tenant as TenantRow).name,
    change_summary: {
      role: parsed.role,
      invitation_id: invitation.id,
      email_sent: !inviteResult.warning,
    },
  });

  return json({
    ok: true,
    tenant_id: parsed.tenantId,
    invitation: {
      id: invitation.id,
      status: invitation.status,
      role: invitation.role,
      email: parsed.adminEmail,
    },
    email_warning: inviteResult.warning,
  });
}

async function updateTenant(
  admin: ReturnType<typeof createClient>,
  callerUserId: string,
  callerEmail: string,
  callerAppMetadata: Record<string, unknown> | null | undefined,
  payload: Record<string, unknown>,
) {
  const parsed = parseUpdateTenantPayload(payload);
  if (!parsed.ok) return json({ error: parsed.error }, 400);

  const selectFields = "id, name, tenant_code, billing_rank, industry_id, status, rank, updated_at";
  const { data: beforeTenant, error: tenantErr } = await admin
    .from("tenants")
    .select(selectFields)
    .eq("id", parsed.tenantId)
    .maybeSingle();
  if (tenantErr) return json({ error: tenantErr.message }, 400);
  if (!beforeTenant) return json({ error: "Tenant not found." }, 404);

  const { data: duplicateName, error: duplicateNameErr } = await admin
    .from("tenants")
    .select("id")
    .ilike("name", parsed.tenantName)
    .neq("id", parsed.tenantId)
    .limit(1)
    .maybeSingle();
  if (duplicateNameErr) return json({ error: duplicateNameErr.message }, 400);
  if (duplicateName) return json({ error: "Tenant name already exists." }, 409);

  if (parsed.tenantCode) {
    const { data: duplicateCode, error: duplicateCodeErr } = await admin
      .from("tenants")
      .select("id")
      .eq("tenant_code", parsed.tenantCode)
      .neq("id", parsed.tenantId)
      .limit(1)
      .maybeSingle();
    if (duplicateCodeErr) return json({ error: duplicateCodeErr.message }, 400);
    if (duplicateCode) return json({ error: "Tenant code already exists." }, 409);
  }

  if (parsed.industryId) {
    const { data: industry, error: industryErr } = await admin
      .from("industry")
      .select("industry_id")
      .eq("industry_id", parsed.industryId)
      .maybeSingle();
    if (industryErr) return json({ error: industryErr.message }, 400);
    if (!industry) return json({ error: "Industry not found." }, 400);
  }

  const updatePayload = {
    name: parsed.tenantName,
    tenant_code: parsed.tenantCode,
    billing_rank: parsed.billingRank,
    status: parsed.status,
    rank: parsed.rank,
    industry_id: parsed.industryId,
    updated_at: new Date().toISOString(),
  };

  const { data: tenant, error: updateErr } = await admin
    .from("tenants")
    .update(updatePayload)
    .eq("id", parsed.tenantId)
    .select(selectFields)
    .single();
  if (updateErr) {
    if (updateErr.code === "23505") return json({ error: "Tenant name or code already exists." }, 409);
    return json({ error: updateErr.message }, 400);
  }

  const tenantRow = tenant as TenantRow;
  await recordAudit(admin, {
    tenant_id: tenantRow.id,
    tenant_scope: "tenant",
    actor_type: "user",
    actor_user_id: callerUserId,
    actor_email: callerEmail,
    actor_system_role: String(callerAppMetadata?.system_role ?? "system_admin"),
    actor_is_system_admin: true,
    action: "tenant.update",
    action_group: "tenant",
    action_kind: "update",
    severity: "security",
    source: "edge_function",
    source_name: "system-admin-action",
    status: "success",
    target_type: "tenant",
    target_id: tenantRow.id,
    target_label: tenantRow.name,
    before_summary: beforeTenant,
    after_summary: tenantRow,
    change_summary: {
      fields: Object.keys(updatePayload),
    },
  });

  return json({
    ok: true,
    tenant: tenantRow,
  });
}

async function updateTenantMemberRole(
  admin: ReturnType<typeof createClient>,
  callerUserId: string,
  callerEmail: string,
  callerAppMetadata: Record<string, unknown> | null | undefined,
  payload: Record<string, unknown>,
) {
  const parsed = parseUpdateTenantMemberRolePayload(payload);
  if (!parsed.ok) return json({ error: parsed.error }, 400);

  const { data: tenant, error: tenantErr } = await admin
    .from("tenants")
    .select("id, name")
    .eq("id", parsed.tenantId)
    .maybeSingle();
  if (tenantErr) return json({ error: tenantErr.message }, 400);
  if (!tenant) return json({ error: "Tenant not found." }, 404);

  const memberSelect = "tenant_id, user_id, role, created_at";
  const { data: beforeMember, error: memberErr } = await admin
    .from("tenant_members")
    .select(memberSelect)
    .eq("tenant_id", parsed.tenantId)
    .eq("user_id", parsed.userId)
    .maybeSingle();
  if (memberErr) return json({ error: memberErr.message }, 400);
  if (!beforeMember) return json({ error: "Tenant member not found." }, 404);

  const before = beforeMember as TenantMemberRow;
  if (before.role === parsed.role) {
    return json({ ok: true, member: before });
  }

  if (before.role === "owner" && parsed.role !== "owner") {
    const { count, error: ownerCountErr } = await admin
      .from("tenant_members")
      .select("user_id", { count: "exact", head: true })
      .eq("tenant_id", parsed.tenantId)
      .eq("role", "owner");
    if (ownerCountErr) return json({ error: ownerCountErr.message }, 400);
    if ((count ?? 0) <= 1) {
      return json({ error: "Cannot demote the last tenant owner." }, 409);
    }
  }

  const { data: member, error: updateErr } = await admin
    .from("tenant_members")
    .update({ role: parsed.role })
    .eq("tenant_id", parsed.tenantId)
    .eq("user_id", parsed.userId)
    .select(memberSelect)
    .single();
  if (updateErr) return json({ error: updateErr.message }, 400);

  const after = member as TenantMemberRow;
  await recordAudit(admin, {
    tenant_id: parsed.tenantId,
    tenant_scope: "tenant",
    actor_type: "user",
    actor_user_id: callerUserId,
    actor_email: callerEmail,
    actor_system_role: String(callerAppMetadata?.system_role ?? "system_admin"),
    actor_is_system_admin: true,
    action: "user.role_update",
    action_group: "user",
    action_kind: "update",
    severity: "security",
    source: "edge_function",
    source_name: "system-admin-action",
    status: "success",
    target_type: "auth_user",
    target_id: parsed.userId,
    target_label: parsed.userId,
    parent_type: "tenant",
    parent_id: parsed.tenantId,
    parent_label: (tenant as TenantRow).name,
    before_summary: { role: before.role },
    after_summary: { role: after.role },
    change_summary: {
      user_id: parsed.userId,
      old_role: before.role,
      new_role: after.role,
    },
  });

  return json({
    ok: true,
    member: after,
  });
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return json({ error: "Use POST" }, 405);

  const token = getBearer(req);
  if (!token) return json({ error: "Missing Authorization header" }, 401);

  let body: RequestPayload;
  try {
    body = await req.json();
  } catch {
    return json({ error: "Invalid JSON body." }, 400);
  }

  const action = parseAction(body);
  if (!action) return json({ error: "Unsupported system-admin action." }, 400);

  const userClient = createClient(url, anonKey, {
    global: { headers: { Authorization: `Bearer ${token}` } },
  });
  const admin = createClient(url, serviceKey);

  const { data: me, error: meErr } = await userClient.auth.getUser();
  if (meErr || !me?.user) return json({ error: "Invalid or expired token" }, 401);
  if (!isSystemAdmin(me.user.app_metadata)) return json({ error: "System admin permission is required." }, 403);

  try {
    const payload = body.payload && typeof body.payload === "object" && !Array.isArray(body.payload)
      ? body.payload
      : {};

    const callerEmail = String(me.user.email ?? "").trim().toLowerCase();
    if (action === "get_tenant_detail") {
      return await getTenantDetail(admin, payload);
    }
    if (action === "create_tenant") {
      return await createTenant(admin, me.user.id, callerEmail, me.user.app_metadata, payload);
    }
    if (action === "invite_tenant_admin") {
      return await inviteTenantAdmin(admin, me.user.id, callerEmail, me.user.app_metadata, payload);
    }
    if (action === "update_tenant") {
      return await updateTenant(admin, me.user.id, callerEmail, me.user.app_metadata, payload);
    }
    if (action === "update_tenant_member_role") {
      return await updateTenantMemberRole(admin, me.user.id, callerEmail, me.user.app_metadata, payload);
    }
    return json({ error: "Unsupported system-admin action." }, 400);
  } catch (err) {
    if (err instanceof Response) return err;
    const message = err instanceof Error ? err.message : "Unexpected backend failure.";
    return json({ error: message }, 500);
  }
});
