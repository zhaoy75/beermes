-- Shubo material master seed generated from 酒母受払管理表.xlsx.pdf.
--
-- Usage:
--   select set_config('app.seed_tenant_id', '<tenant-uuid>', false);
--   \i DB/dml/mes/shubo_material_seed_from_pdf.sql
--
-- Behavior:
--   - Inserts or updates mes.mst_material only.
--   - Does not create lot, inventory movement, or ledger rows.
--   - Stores source PDF context in meta_json for later historical ledger seeding.
--
-- Assumptions:
--   - public.type_def contains a tenant material_type row with code = 'SHUBO'.
--   - public.mst_uom contains L.

DO $seed$
DECLARE
  v_tenant uuid := COALESCE(
    NULLIF(current_setting('app.seed_tenant_id', true), '')::uuid,
    app_current_tenant_id(),
    '2a231822-aa8d-452a-aa5f-9f5e4293cdaa'::uuid
  );
  v_shubo_type_id uuid;
  v_uom_l uuid;
  v_upserted integer;
BEGIN
  SELECT td.type_id
    INTO v_shubo_type_id
    FROM public.type_def td
   WHERE td.tenant_id = v_tenant
     AND td.domain = 'material_type'
     AND td.code = 'SHUBO'
     AND td.is_active = true
   ORDER BY td.created_at
   LIMIT 1;

  IF v_shubo_type_id IS NULL THEN
    RAISE EXCEPTION 'Required material type SHUBO is missing for tenant %.', v_tenant;
  END IF;

  SELECT uom.id
    INTO v_uom_l
    FROM public.mst_uom uom
   WHERE upper(uom.code) = 'L'
     AND (uom.tenant_id = v_tenant OR uom.tenant_id IS NULL)
   ORDER BY CASE WHEN uom.tenant_id = v_tenant THEN 0 ELSE 1 END
   LIMIT 1;

  IF v_uom_l IS NULL THEN
    RAISE EXCEPTION 'Required UOM row L is missing.';
  END IF;

  WITH source_shubo_material AS (
    SELECT *
      FROM (
        VALUES
          ('SHUBO_WHITE_LABS_WLP802', 'White Labs WLP802', 1, 2, 2),
          ('SHUBO_SAFALE_US_05', 'SafAle US-05', 2, 3, 3),
          ('SHUBO_FERMOALE_AY4', 'FermoAle AY4', 3, 4, 4),
          ('SHUBO_IMPERIAL_A38_JUICE', 'Imperial Yeast A38 Juice', 4, 5, 5),
          ('SHUBO_SAFLAGER_W_34_70', 'SafLager W-34/70', 5, 6, 6),
          ('SHUBO_KOLN', 'KÖLN', 6, 7, 7),
          ('SHUBO_BELLE_SAISON', 'Belle Saison', 7, 8, 8),
          ('SHUBO_NEW_ENGLAND', 'New England', 8, 9, 9),
          ('SHUBO_STAR_PARTY', 'Star Party', 9, 10, 10),
          ('SHUBO_BRY_97', 'BRY-97', 10, 11, 12),
          ('SHUBO_NOVA_LAGER', 'Nova Lager', 11, 13, 13),
          ('SHUBO_FARMHOUSE', 'Farmhouse', 12, 14, 14),
          ('SHUBO_SAFALE_K_97', 'SafAle K-97', 13, 15, 15)
      ) AS seed(
        material_code,
        material_name,
        source_order,
        source_page_first,
        source_page_last
      )
  )
  INSERT INTO mes.mst_material AS target (
    tenant_id,
    material_code,
    material_name,
    material_type_id,
    base_uom_id,
    material_category,
    is_batch_managed,
    is_lot_managed,
    meta_json,
    status
  )
  SELECT
    v_tenant,
    material_code,
    material_name,
    v_shubo_type_id,
    v_uom_l,
    'yeast_starter',
    true,
    true,
    jsonb_build_object(
      'material_key', material_code,
      'source', 'shubo_material_seed_from_pdf',
      'seed_source', 'shubo_ledger_pdf',
      'source_file', '酒母受払管理表.xlsx.pdf',
      'source_starter_name', material_name,
      'source_order', source_order,
      'source_page_first', source_page_first,
      'source_page_last', source_page_last,
      'ledger_uom_code', 'L'
    ),
    'active'
  FROM source_shubo_material
  ON CONFLICT (tenant_id, material_code)
  DO UPDATE SET
    material_name = EXCLUDED.material_name,
    material_type_id = EXCLUDED.material_type_id,
    base_uom_id = EXCLUDED.base_uom_id,
    material_category = EXCLUDED.material_category,
    is_batch_managed = EXCLUDED.is_batch_managed,
    is_lot_managed = EXCLUDED.is_lot_managed,
    meta_json = COALESCE(target.meta_json, '{}'::jsonb) || EXCLUDED.meta_json,
    status = EXCLUDED.status,
    updated_at = now();

  GET DIAGNOSTICS v_upserted = ROW_COUNT;
  RAISE NOTICE 'Shubo material seed upserted % row(s) for tenant %.', v_upserted, v_tenant;
END;
$seed$;
