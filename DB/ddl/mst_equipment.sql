-- ============================================================
-- Equipment master + Tank subtype (1:1)
-- Tables:
--   - mst_equipment        : all physical assets (tank/pump/filler/etc.)
--   - mst_equipment_tank   : tank-only fields (capacity, working volume...)
-- Notes:
--   - Uses mst_sites(id) for location
--   - Uses JSONB attr_doc for extensions
-- ============================================================

CREATE EXTENSION IF NOT EXISTS pgcrypto;

-- ------------------------------------------------------------
-- Shared updated_at trigger
-- ------------------------------------------------------------
CREATE OR REPLACE FUNCTION trg_set_updated_at()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
  NEW.updated_at := now();
  RETURN NEW;
END;
$$;

-- ------------------------------------------------------------
-- mst_equipment (base asset)
-- ------------------------------------------------------------
CREATE TABLE IF NOT EXISTS mst_equipment (
  id                uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  tenant_id          uuid NOT NULL,
  industry_id        uuid NULL,

  equipment_code     text NOT NULL,                          -- e.g. FV-01, PUMP-01, FILLER-01
  name_i18n          jsonb NOT NULL DEFAULT '{}'::jsonb,
  description        text NULL,

  -- classification (recommend: type_def.id)
  equipment_type_id  uuid NULL,                              -- e.g. tank / pump / filler / chiller
  equipment_kind     text NULL
    CHECK (
      equipment_kind IS NULL
      OR equipment_kind IN ('tank','pump','filler','labeler','kettle','mash_tun','lauter_tun','chiller','other')
    ),

  -- location
  site_id            uuid NOT NULL REFERENCES mst_sites(id),

  -- lifecycle/state
  equipment_status   text NOT NULL DEFAULT 'available'
    CHECK (equipment_status IN ('available','in_use','cleaning','maintenance','retired')),

  asset_lifecycle_status text NOT NULL DEFAULT 'draft'
    CHECK (asset_lifecycle_status IN ('draft','commissioned','active','decommissioned','retired')),
  operational_condition text NOT NULL DEFAULT 'serviceable'
    CHECK (operational_condition IN ('serviceable','cleaning','maintenance','out_of_service')),
  record_status text NOT NULL DEFAULT 'active'
    CHECK (record_status IN ('active','archived')),
  row_version bigint NOT NULL DEFAULT 1 CHECK (row_version > 0),
  legacy_state_review_required boolean NOT NULL DEFAULT false,
  legacy_usage_unverified boolean NOT NULL DEFAULT false,
  calibration_status text NOT NULL DEFAULT 'not_configured'
    CHECK (calibration_status IN ('not_configured','valid','invalid_legacy')),
  archived_at timestamptz NULL,
  archived_by uuid NULL,
  archive_reason text NULL,

  commissioned_at    date NULL,
  decommissioned_at  date NULL,

  -- generic extension
  attr_doc           jsonb NOT NULL DEFAULT '{}'::jsonb,

  is_active          boolean NOT NULL DEFAULT true,
  sort_order         integer NOT NULL DEFAULT 0,

  created_at         timestamptz NOT NULL DEFAULT now(),
  updated_at         timestamptz NOT NULL DEFAULT now(),

  CONSTRAINT mst_equipment_uq_tenant_industry_code
    UNIQUE (tenant_id, industry_id, equipment_code),

  CONSTRAINT mst_equipment_decom_chk
    CHECK (decommissioned_at IS NULL OR commissioned_at IS NULL OR decommissioned_at >= commissioned_at)
);

CREATE INDEX IF NOT EXISTS ix_mst_equipment_lookup
  ON mst_equipment (tenant_id, industry_id, is_active, sort_order, equipment_code);

CREATE INDEX IF NOT EXISTS ix_mst_equipment_site
  ON mst_equipment (tenant_id, site_id);

CREATE INDEX IF NOT EXISTS ix_mst_equipment_status
  ON mst_equipment (tenant_id, equipment_status);

CREATE INDEX IF NOT EXISTS ix_mst_equipment_kind
  ON mst_equipment (tenant_id, equipment_kind)
  WHERE equipment_kind IS NOT NULL;

CREATE INDEX IF NOT EXISTS ix_mst_equipment_attr_doc_gin
  ON mst_equipment USING gin (attr_doc);

DROP TRIGGER IF EXISTS trg_mst_equipment_updated_at ON mst_equipment;
CREATE TRIGGER trg_mst_equipment_updated_at
BEFORE UPDATE ON mst_equipment
FOR EACH ROW
EXECUTE FUNCTION trg_set_updated_at();

-- ------------------------------------------------------------
-- mst_equipment_tank (subtype: tank-only)
-- 1:1 with mst_equipment (PK = FK)
-- ------------------------------------------------------------
CREATE TABLE IF NOT EXISTS mst_equipment_tank (
  equipment_id       uuid PRIMARY KEY REFERENCES mst_equipment(id) ON DELETE CASCADE,

  -- Capacity (core for transfers/planning)
  capacity_volume    numeric(18,6) NOT NULL CHECK (capacity_volume > 0),
  volume_uom         text NOT NULL DEFAULT 'L',              -- should be volume domain

  -- Optional working volume limit
  max_work_volume    numeric(18,6) NULL,
  max_work_uom       text NULL,

  -- Optional tank semantics
  is_pressurized     boolean NOT NULL DEFAULT false,
  is_jacketed        boolean NOT NULL DEFAULT false,
  cip_supported      boolean NOT NULL DEFAULT true,

  -- Tank-specific extension (ports, zones, ratings, etc.)
  tank_attr_doc      jsonb NOT NULL DEFAULT '{}'::jsonb,
  calibration_table  jsonb NOT NULL DEFAULT '{}'::jsonb, -- depth/volume calibration map

  created_at         timestamptz NOT NULL DEFAULT now(),
  updated_at         timestamptz NOT NULL DEFAULT now(),

  CONSTRAINT mst_equipment_tank_max_work_chk
    CHECK (
      (max_work_volume IS NULL AND max_work_uom IS NULL)
      OR
      (max_work_volume IS NOT NULL AND max_work_uom IS NOT NULL)
    ),

  CONSTRAINT mst_equipment_tank_max_le_capacity_chk
    CHECK (
      max_work_volume IS NULL
      OR max_work_volume <= capacity_volume
    )
);

ALTER TABLE IF EXISTS mst_equipment_tank
  ADD COLUMN IF NOT EXISTS calibration_table jsonb NOT NULL DEFAULT '{}'::jsonb;

CREATE INDEX IF NOT EXISTS ix_mst_equipment_tank_attr_doc_gin
  ON mst_equipment_tank USING gin (tank_attr_doc);

CREATE INDEX IF NOT EXISTS ix_mst_equipment_tank_calibration_table_gin
  ON mst_equipment_tank USING gin (calibration_table);

DROP TRIGGER IF EXISTS trg_mst_equipment_tank_updated_at ON mst_equipment_tank;
CREATE TRIGGER trg_mst_equipment_tank_updated_at
BEFORE UPDATE ON mst_equipment_tank
FOR EACH ROW
EXECUTE FUNCTION trg_set_updated_at();

ALTER TABLE public.mst_equipment
  ADD COLUMN IF NOT EXISTS asset_lifecycle_status text,
  ADD COLUMN IF NOT EXISTS operational_condition text,
  ADD COLUMN IF NOT EXISTS record_status text,
  ADD COLUMN IF NOT EXISTS row_version bigint,
  ADD COLUMN IF NOT EXISTS legacy_state_review_required boolean,
  ADD COLUMN IF NOT EXISTS legacy_usage_unverified boolean,
  ADD COLUMN IF NOT EXISTS calibration_status text,
  ADD COLUMN IF NOT EXISTS archived_at timestamptz,
  ADD COLUMN IF NOT EXISTS archived_by uuid,
  ADD COLUMN IF NOT EXISTS archive_reason text;

UPDATE public.mst_equipment e
SET asset_lifecycle_status = CASE
      WHEN e.equipment_status = 'retired' THEN 'retired'
      WHEN e.is_active THEN 'active'
      ELSE 'decommissioned'
    END,
    operational_condition = CASE
      WHEN e.equipment_status = 'cleaning' THEN 'cleaning'
      WHEN e.equipment_status = 'maintenance' THEN 'maintenance'
      WHEN e.equipment_status = 'retired' THEN 'out_of_service'
      ELSE 'serviceable'
    END,
    record_status = 'active',
    row_version = 1,
    legacy_state_review_required = (
      NOT e.is_active
      AND e.equipment_status <> 'retired'
    ),
    legacy_usage_unverified = (e.equipment_status = 'in_use'),
    calibration_status = CASE
      WHEN tank.equipment_id IS NULL THEN 'not_configured'
      WHEN tank.calibration_table = '{}'::jsonb THEN 'not_configured'
      WHEN jsonb_typeof(tank.calibration_table) <> 'object' THEN 'invalid_legacy'
      WHEN jsonb_typeof(tank.calibration_table -> 'points') <> 'array' THEN 'invalid_legacy'
      WHEN jsonb_array_length(tank.calibration_table -> 'points') < 2 THEN 'invalid_legacy'
      WHEN EXISTS (
        SELECT 1
        FROM jsonb_array_elements(tank.calibration_table -> 'points') point(value)
        WHERE jsonb_typeof(point.value) IS DISTINCT FROM 'object'
           OR jsonb_typeof(point.value -> 'depth_mm') IS DISTINCT FROM 'number'
           OR jsonb_typeof(point.value -> 'volume_l') IS DISTINCT FROM 'number'
      ) THEN 'invalid_legacy'
      WHEN EXISTS (
        SELECT 1
        FROM (
          SELECT
            (point ->> 'depth_mm')::numeric AS depth_mm,
            (point ->> 'volume_l')::numeric AS volume_l,
            lag((point ->> 'depth_mm')::numeric) OVER (ORDER BY ordinality) AS prior_depth,
            lag((point ->> 'volume_l')::numeric) OVER (ORDER BY ordinality) AS prior_volume
          FROM jsonb_array_elements(tank.calibration_table -> 'points')
            WITH ORDINALITY rows(point, ordinality)
        ) ordered_points
        WHERE depth_mm < 0
           OR volume_l < 0
           OR (prior_depth IS NOT NULL AND depth_mm <= prior_depth)
           OR (prior_volume IS NOT NULL AND volume_l < prior_volume)
      ) THEN 'invalid_legacy'
      ELSE 'valid'
    END
FROM public.mst_equipment base
LEFT JOIN public.mst_equipment_tank tank
  ON tank.equipment_id = base.id
WHERE e.id = base.id
  AND e.asset_lifecycle_status IS NULL;

-- Calibration remediation is intentionally independent from lifecycle bootstrap.
-- Reapplying this DDL repairs rows classified by an earlier migration version.
UPDATE public.mst_equipment e
SET calibration_status = CASE
      WHEN tank.equipment_id IS NULL THEN 'not_configured'
      WHEN tank.calibration_table = '{}'::jsonb THEN 'not_configured'
      WHEN jsonb_typeof(tank.calibration_table) <> 'object' THEN 'invalid_legacy'
      WHEN jsonb_typeof(tank.calibration_table -> 'points') <> 'array' THEN 'invalid_legacy'
      WHEN jsonb_array_length(tank.calibration_table -> 'points') < 2 THEN 'invalid_legacy'
      WHEN EXISTS (
        SELECT 1
        FROM jsonb_array_elements(tank.calibration_table -> 'points') point(value)
        WHERE jsonb_typeof(point.value) IS DISTINCT FROM 'object'
           OR jsonb_typeof(point.value -> 'depth_mm') IS DISTINCT FROM 'number'
           OR jsonb_typeof(point.value -> 'volume_l') IS DISTINCT FROM 'number'
      ) THEN 'invalid_legacy'
      WHEN EXISTS (
        SELECT 1
        FROM (
          SELECT
            (point ->> 'depth_mm')::numeric AS depth_mm,
            (point ->> 'volume_l')::numeric AS volume_l,
            lag((point ->> 'depth_mm')::numeric) OVER (ORDER BY ordinality) AS prior_depth,
            lag((point ->> 'volume_l')::numeric) OVER (ORDER BY ordinality) AS prior_volume
          FROM jsonb_array_elements(tank.calibration_table -> 'points')
            WITH ORDINALITY rows(point, ordinality)
        ) ordered_points
        WHERE depth_mm < 0
           OR volume_l < 0
           OR (prior_depth IS NOT NULL AND depth_mm <= prior_depth)
           OR (prior_volume IS NOT NULL AND volume_l < prior_volume)
      ) THEN 'invalid_legacy'
      ELSE 'valid'
    END
FROM public.mst_equipment base
LEFT JOIN public.mst_equipment_tank tank
  ON tank.equipment_id = base.id
WHERE e.id = base.id
  AND e.calibration_status IS DISTINCT FROM CASE
      WHEN tank.equipment_id IS NULL THEN 'not_configured'
      WHEN tank.calibration_table = '{}'::jsonb THEN 'not_configured'
      WHEN jsonb_typeof(tank.calibration_table) <> 'object' THEN 'invalid_legacy'
      WHEN jsonb_typeof(tank.calibration_table -> 'points') <> 'array' THEN 'invalid_legacy'
      WHEN jsonb_array_length(tank.calibration_table -> 'points') < 2 THEN 'invalid_legacy'
      WHEN EXISTS (
        SELECT 1
        FROM jsonb_array_elements(tank.calibration_table -> 'points') point(value)
        WHERE jsonb_typeof(point.value) IS DISTINCT FROM 'object'
           OR jsonb_typeof(point.value -> 'depth_mm') IS DISTINCT FROM 'number'
           OR jsonb_typeof(point.value -> 'volume_l') IS DISTINCT FROM 'number'
      ) THEN 'invalid_legacy'
      WHEN EXISTS (
        SELECT 1
        FROM (
          SELECT
            (point ->> 'depth_mm')::numeric AS depth_mm,
            (point ->> 'volume_l')::numeric AS volume_l,
            lag((point ->> 'depth_mm')::numeric) OVER (ORDER BY ordinality) AS prior_depth,
            lag((point ->> 'volume_l')::numeric) OVER (ORDER BY ordinality) AS prior_volume
          FROM jsonb_array_elements(tank.calibration_table -> 'points')
            WITH ORDINALITY rows(point, ordinality)
        ) ordered_points
        WHERE depth_mm < 0
           OR volume_l < 0
           OR (prior_depth IS NOT NULL AND depth_mm <= prior_depth)
           OR (prior_volume IS NOT NULL AND volume_l < prior_volume)
      ) THEN 'invalid_legacy'
      ELSE 'valid'
    END;

ALTER TABLE public.mst_equipment
  ALTER COLUMN asset_lifecycle_status SET DEFAULT 'draft',
  ALTER COLUMN asset_lifecycle_status SET NOT NULL,
  ALTER COLUMN operational_condition SET DEFAULT 'serviceable',
  ALTER COLUMN operational_condition SET NOT NULL,
  ALTER COLUMN record_status SET DEFAULT 'active',
  ALTER COLUMN record_status SET NOT NULL,
  ALTER COLUMN row_version SET DEFAULT 1,
  ALTER COLUMN row_version SET NOT NULL,
  ALTER COLUMN legacy_state_review_required SET DEFAULT false,
  ALTER COLUMN legacy_state_review_required SET NOT NULL,
  ALTER COLUMN legacy_usage_unverified SET DEFAULT false,
  ALTER COLUMN legacy_usage_unverified SET NOT NULL,
  ALTER COLUMN calibration_status SET DEFAULT 'not_configured',
  ALTER COLUMN calibration_status SET NOT NULL;

ALTER TABLE public.mst_equipment
  DROP CONSTRAINT IF EXISTS mst_equipment_lifecycle_status_ck,
  ADD CONSTRAINT mst_equipment_lifecycle_status_ck
    CHECK (asset_lifecycle_status IN ('draft','commissioned','active','decommissioned','retired')),
  DROP CONSTRAINT IF EXISTS mst_equipment_operational_condition_ck,
  ADD CONSTRAINT mst_equipment_operational_condition_ck
    CHECK (operational_condition IN ('serviceable','cleaning','maintenance','out_of_service')),
  DROP CONSTRAINT IF EXISTS mst_equipment_record_status_ck,
  ADD CONSTRAINT mst_equipment_record_status_ck
    CHECK (record_status IN ('active','archived')),
  DROP CONSTRAINT IF EXISTS mst_equipment_row_version_ck,
  ADD CONSTRAINT mst_equipment_row_version_ck CHECK (row_version > 0),
  DROP CONSTRAINT IF EXISTS mst_equipment_calibration_status_ck,
  ADD CONSTRAINT mst_equipment_calibration_status_ck
    CHECK (calibration_status IN ('not_configured','valid','invalid_legacy')),
  DROP CONSTRAINT IF EXISTS mst_equipment_archive_fields_ck,
  ADD CONSTRAINT mst_equipment_archive_fields_ck CHECK (
    (record_status = 'active' AND archived_at IS NULL AND archived_by IS NULL AND archive_reason IS NULL)
    OR
    (record_status = 'archived' AND archived_at IS NOT NULL AND archive_reason IS NOT NULL)
  );

DO $$
BEGIN
  IF EXISTS (
    SELECT 1
    FROM public.mst_equipment equipment
    GROUP BY equipment.tenant_id, lower(btrim(equipment.equipment_code))
    HAVING count(*) > 1
  ) THEN
    RAISE EXCEPTION 'EOMD001: duplicate normalized equipment codes must be resolved before Phase 1A';
  END IF;
END $$;

CREATE UNIQUE INDEX IF NOT EXISTS ux_mst_equipment_tenant_normalized_code
  ON public.mst_equipment (tenant_id, lower(btrim(equipment_code)));

CREATE OR REPLACE FUNCTION public.trg_mst_equipment_sync_compatibility()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
  IF TG_OP = 'INSERT' THEN
    IF NEW.asset_lifecycle_status = 'draft' AND NEW.is_active THEN
      NEW.asset_lifecycle_status := 'active';
    END IF;
  ELSIF NEW.is_active IS DISTINCT FROM OLD.is_active
     OR NEW.equipment_status IS DISTINCT FROM OLD.equipment_status THEN
    IF NEW.asset_lifecycle_status IS NOT DISTINCT FROM OLD.asset_lifecycle_status
       AND NEW.operational_condition IS NOT DISTINCT FROM OLD.operational_condition
       AND NEW.record_status IS NOT DISTINCT FROM OLD.record_status THEN
      IF NOT NEW.is_active THEN
        NEW.asset_lifecycle_status := 'decommissioned';
        NEW.operational_condition := CASE
          WHEN NEW.equipment_status = 'retired' THEN 'out_of_service'
          ELSE NEW.operational_condition
        END;
        NEW.legacy_state_review_required := true;
      ELSIF NEW.equipment_status = 'retired' THEN
        NEW.asset_lifecycle_status := 'retired';
        NEW.operational_condition := 'out_of_service';
      ELSE
        NEW.asset_lifecycle_status := 'active';
        NEW.operational_condition := CASE NEW.equipment_status
          WHEN 'cleaning' THEN 'cleaning'
          WHEN 'maintenance' THEN 'maintenance'
          ELSE 'serviceable'
        END;
        NEW.legacy_usage_unverified := (NEW.equipment_status = 'in_use');
      END IF;
    END IF;
  END IF;

  IF NEW.record_status = 'archived' THEN
    NEW.is_active := false;
  ELSIF NEW.asset_lifecycle_status = 'active' THEN
    NEW.is_active := true;
  ELSIF NEW.asset_lifecycle_status IN ('draft','commissioned','decommissioned','retired') THEN
    NEW.is_active := false;
  END IF;

  NEW.equipment_status := CASE
    WHEN NEW.asset_lifecycle_status IN ('decommissioned','retired') THEN 'retired'
    WHEN NEW.operational_condition = 'cleaning' THEN 'cleaning'
    WHEN NEW.operational_condition IN ('maintenance','out_of_service') THEN 'maintenance'
    WHEN NEW.legacy_usage_unverified THEN 'in_use'
    ELSE 'available'
  END;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_mst_equipment_10_sync_compatibility ON public.mst_equipment;
CREATE TRIGGER trg_mst_equipment_10_sync_compatibility
BEFORE INSERT OR UPDATE ON public.mst_equipment
FOR EACH ROW
EXECUTE FUNCTION public.trg_mst_equipment_sync_compatibility();

CREATE OR REPLACE FUNCTION public.trg_mst_equipment_bump_version()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
  NEW.row_version := OLD.row_version + 1;
  NEW.updated_at := now();
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_mst_equipment_90_bump_version ON public.mst_equipment;
CREATE TRIGGER trg_mst_equipment_90_bump_version
BEFORE UPDATE ON public.mst_equipment
FOR EACH ROW
EXECUTE FUNCTION public.trg_mst_equipment_bump_version();

CREATE SCHEMA IF NOT EXISTS mes;

CREATE TABLE IF NOT EXISTS mes.equipment_state_event (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null,
  equipment_id uuid not null references public.mst_equipment(id) on delete restrict,
  event_kind text not null,
  command_code text not null,
  from_code text null,
  to_code text null,
  effective_at timestamptz not null default now(),
  reason text not null,
  request_key text not null,
  request_payload_hash text not null,
  command_receipt_id uuid not null references audit_internal.equipment_command_receipt(id) on delete restrict,
  correction_of_event_id uuid null references mes.equipment_state_event(id) on delete restrict,
  actor_user_id uuid null,
  metadata jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  constraint equipment_state_event_kind_ck
    check (event_kind in ('master_save','lifecycle_transition','condition_change','archive','correction')),
  constraint equipment_state_event_metadata_object_ck check (jsonb_typeof(metadata) = 'object')
);

CREATE INDEX IF NOT EXISTS idx_equipment_state_event_tenant_equipment_time
  ON mes.equipment_state_event (tenant_id, equipment_id, effective_at desc);

CREATE TABLE IF NOT EXISTS mes.equipment_location_history (
  id uuid primary key default gen_random_uuid(),
  tenant_id uuid not null,
  equipment_id uuid not null references public.mst_equipment(id) on delete restrict,
  site_id uuid not null references public.mst_sites(id) on delete restrict,
  valid_from timestamptz not null,
  valid_to timestamptz null,
  state_event_id uuid null references mes.equipment_state_event(id) on delete restrict,
  created_at timestamptz not null default now(),
  created_by uuid null,
  constraint equipment_location_history_range_ck check (valid_to is null or valid_from < valid_to)
);

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1
    FROM pg_constraint
    WHERE conname = 'equipment_location_history_no_overlap_excl'
      AND conrelid = 'mes.equipment_location_history'::regclass
  ) THEN
    ALTER TABLE mes.equipment_location_history
      ADD CONSTRAINT equipment_location_history_no_overlap_excl
      EXCLUDE USING gist (
        equipment_id WITH =,
        tstzrange(valid_from, coalesce(valid_to, 'infinity'::timestamptz), '[)') WITH &&
      );
  END IF;
END $$;

INSERT INTO mes.equipment_location_history (
  tenant_id,
  equipment_id,
  site_id,
  valid_from,
  created_at
)
SELECT
  equipment.tenant_id,
  equipment.id,
  equipment.site_id,
  coalesce(equipment.commissioned_at::timestamp at time zone 'Asia/Tokyo', equipment.created_at),
  now()
FROM public.mst_equipment equipment
WHERE NOT EXISTS (
  SELECT 1
  FROM mes.equipment_location_history history
  WHERE history.tenant_id = equipment.tenant_id
    AND history.equipment_id = equipment.id
);

ALTER TABLE mes.equipment_state_event ENABLE ROW LEVEL SECURITY;
ALTER TABLE mes.equipment_state_event FORCE ROW LEVEL SECURITY;
ALTER TABLE mes.equipment_location_history ENABLE ROW LEVEL SECURITY;
ALTER TABLE mes.equipment_location_history FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS equipment_state_event_select ON mes.equipment_state_event;
CREATE POLICY equipment_state_event_select
ON mes.equipment_state_event
FOR SELECT TO authenticated
USING (tenant_id = app_current_tenant_id());

DROP POLICY IF EXISTS equipment_location_history_select ON mes.equipment_location_history;
CREATE POLICY equipment_location_history_select
ON mes.equipment_location_history
FOR SELECT TO authenticated
USING (tenant_id = app_current_tenant_id());

REVOKE ALL ON mes.equipment_state_event FROM anon, authenticated;
REVOKE ALL ON mes.equipment_location_history FROM anon, authenticated;
GRANT SELECT ON mes.equipment_state_event TO authenticated;
GRANT SELECT ON mes.equipment_location_history TO authenticated;
GRANT ALL ON mes.equipment_state_event TO service_role;
GRANT ALL ON mes.equipment_location_history TO service_role;

-- Master/profile mutations are command-only after the Phase 1A caller cutover.
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER
  ON public.mst_equipment FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER
  ON public.mst_equipment_tank FROM anon, authenticated;
GRANT SELECT ON public.mst_equipment TO authenticated;
GRANT SELECT ON public.mst_equipment_tank TO authenticated;

-- ============================================================
-- RLS + tenant auto-fill triggers for:
--   - mst_equipment
--   - mst_equipment_tank
--
-- Assumptions:
--   - app_current_tenant_id() already exists in your DB
--   - tenant_id is stored in JWT and resolved by app_current_tenant_id()
-- ============================================================

-- ------------------------------------------------------------
-- Enable RLS
-- ------------------------------------------------------------
ALTER TABLE mst_equipment ENABLE ROW LEVEL SECURITY;
ALTER TABLE mst_equipment FORCE ROW LEVEL SECURITY;

ALTER TABLE mst_equipment_tank ENABLE ROW LEVEL SECURITY;
ALTER TABLE mst_equipment_tank FORCE ROW LEVEL SECURITY;

-- ------------------------------------------------------------
-- Policies: mst_equipment
-- ------------------------------------------------------------
DROP POLICY IF EXISTS mst_equipment_select ON mst_equipment;
CREATE POLICY mst_equipment_select
ON mst_equipment
FOR SELECT
TO authenticated
USING (
  tenant_id = app_current_tenant_id()
);

DROP POLICY IF EXISTS mst_equipment_insert ON mst_equipment;
CREATE POLICY mst_equipment_insert
ON mst_equipment
FOR INSERT
TO authenticated
WITH CHECK (
  tenant_id = app_current_tenant_id()
);

DROP POLICY IF EXISTS mst_equipment_update ON mst_equipment;
CREATE POLICY mst_equipment_update
ON mst_equipment
FOR UPDATE
TO authenticated
USING (
  tenant_id = app_current_tenant_id()
)
WITH CHECK (
  tenant_id = app_current_tenant_id()
);

DROP POLICY IF EXISTS mst_equipment_delete ON mst_equipment;
CREATE POLICY mst_equipment_delete
ON mst_equipment
FOR DELETE
TO authenticated
USING (
  tenant_id = app_current_tenant_id()
);

-- ------------------------------------------------------------
-- Policies: mst_equipment_tank
-- IMPORTANT: table has no tenant_id, so enforce via join to mst_equipment
-- ------------------------------------------------------------
DROP POLICY IF EXISTS mst_equipment_tank_select ON mst_equipment_tank;
CREATE POLICY mst_equipment_tank_select
ON mst_equipment_tank
FOR SELECT
TO authenticated
USING (
  EXISTS (
    SELECT 1
    FROM mst_equipment e
    WHERE e.id = mst_equipment_tank.equipment_id
      AND e.tenant_id = app_current_tenant_id()
  )
);

DROP POLICY IF EXISTS mst_equipment_tank_insert ON mst_equipment_tank;
CREATE POLICY mst_equipment_tank_insert
ON mst_equipment_tank
FOR INSERT
TO authenticated
WITH CHECK (
  EXISTS (
    SELECT 1
    FROM mst_equipment e
    WHERE e.id = mst_equipment_tank.equipment_id
      AND e.tenant_id = app_current_tenant_id()
  )
);

DROP POLICY IF EXISTS mst_equipment_tank_update ON mst_equipment_tank;
CREATE POLICY mst_equipment_tank_update
ON mst_equipment_tank
FOR UPDATE
TO authenticated
USING (
  EXISTS (
    SELECT 1
    FROM mst_equipment e
    WHERE e.id = mst_equipment_tank.equipment_id
      AND e.tenant_id = app_current_tenant_id()
  )
)
WITH CHECK (
  EXISTS (
    SELECT 1
    FROM mst_equipment e
    WHERE e.id = mst_equipment_tank.equipment_id
      AND e.tenant_id = app_current_tenant_id()
  )
);

DROP POLICY IF EXISTS mst_equipment_tank_delete ON mst_equipment_tank;
CREATE POLICY mst_equipment_tank_delete
ON mst_equipment_tank
FOR DELETE
TO authenticated
USING (
  EXISTS (
    SELECT 1
    FROM mst_equipment e
    WHERE e.id = mst_equipment_tank.equipment_id
      AND e.tenant_id = app_current_tenant_id()
  )
);

-- ------------------------------------------------------------
-- Trigger: auto-fill and enforce tenant_id on mst_equipment
-- (same pattern as you used for mst_sites / mst_package)
-- ------------------------------------------------------------
CREATE OR REPLACE FUNCTION mst_equipment_enforce_tenant()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
  IF NEW.tenant_id IS NULL THEN
    NEW.tenant_id := app_current_tenant_id();
  END IF;

  IF NEW.tenant_id <> app_current_tenant_id() THEN
    RAISE EXCEPTION 'tenant_id mismatch';
  END IF;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_mst_equipment_enforce_tenant ON mst_equipment;
CREATE TRIGGER trg_mst_equipment_enforce_tenant
BEFORE INSERT OR UPDATE ON mst_equipment
FOR EACH ROW
EXECUTE FUNCTION mst_equipment_enforce_tenant();

-- ------------------------------------------------------------
-- Trigger: prevent creating tank subtype for equipment not owned by tenant
-- (RLS already does this, but trigger gives clearer error messages)
-- ------------------------------------------------------------
CREATE OR REPLACE FUNCTION mst_equipment_tank_enforce_owner()
RETURNS trigger
LANGUAGE plpgsql
AS $$
DECLARE
  owner_tenant uuid;
BEGIN
  SELECT tenant_id INTO owner_tenant
  FROM mst_equipment
  WHERE id = NEW.equipment_id;

  IF owner_tenant IS NULL THEN
    RAISE EXCEPTION 'equipment_id not found';
  END IF;

  IF owner_tenant <> app_current_tenant_id() THEN
    RAISE EXCEPTION 'equipment_id not owned by current tenant';
  END IF;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_mst_equipment_tank_enforce_owner ON mst_equipment_tank;
CREATE TRIGGER trg_mst_equipment_tank_enforce_owner
BEFORE INSERT OR UPDATE ON mst_equipment_tank
FOR EACH ROW
EXECUTE FUNCTION mst_equipment_tank_enforce_owner();

do $$
begin
  if to_regclass('public.inv_inventory') is not null and not exists (
    select 1
    from pg_constraint
    where conname = 'inv_inventory_equipment_id_fkey'
      and conrelid = 'public.inv_inventory'::regclass
  ) then
    alter table public.inv_inventory
      add constraint inv_inventory_equipment_id_fkey foreign key (equipment_id) references public.mst_equipment(id);
  end if;

  if to_regclass('public.inv_movement_lines') is not null and not exists (
    select 1
    from pg_constraint
    where conname = 'inv_movement_lines_src_equipment_id_fkey'
      and conrelid = 'public.inv_movement_lines'::regclass
  ) then
    alter table public.inv_movement_lines
      add constraint inv_movement_lines_src_equipment_id_fkey foreign key (src_equipment_id) references public.mst_equipment(id);
  end if;

  if to_regclass('public.inv_movement_lines') is not null and not exists (
    select 1
    from pg_constraint
    where conname = 'inv_movement_lines_dst_equipment_id_fkey'
      and conrelid = 'public.inv_movement_lines'::regclass
  ) then
    alter table public.inv_movement_lines
      add constraint inv_movement_lines_dst_equipment_id_fkey foreign key (dst_equipment_id) references public.mst_equipment(id);
  end if;
end $$;
