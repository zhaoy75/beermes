-- B0349 recipe seed for Highly Lively IPA #10.
--
-- Usage:
--   select set_config('app.seed_tenant_id', '<tenant-uuid>', false);
--   \i DB/dml/uom_dml.sql
--   \i DB/dml/mes/craft_beer_material_equipment_master_seed.sql
--   \i DB/dml/mes/mst_material_from_raw_material_ledger.sql
--   \i DB/dml/registry_def/recipe_body_schema_v2.sql
--   \i DB/dml/mes/mes_recipe_highly_lively_ipa_10_b0349.sql
--
-- Source:
--   Uploaded PDF: "製造レシピ - B0349.pdf"
--
-- Assumptions:
--   - public.industry contains an active row with code = 'CRAFT_BEER'
--   - public.registry_def contains active recipe schema recipe_body_v2
--   - public.mst_uom contains kg, g, L, C, min, hour, and %
--   - public.type_def contains craft-beer material_type rows seeded by
--     craft_beer_material_equipment_master_seed.sql
--   - mes.mst_material contains workbook-derived material rows seeded by
--     mst_material_from_raw_material_ledger.sql. This seed inserts missing
--     B0349-only process-aid/material rows when needed.
--   - mes.mst_recipe and mes.mst_recipe_version exist from DB/ddl/mes_recipe.sql

DO $seed$
DECLARE
  v_tenant uuid := COALESCE(
    NULLIF(current_setting('app.seed_tenant_id', true), '')::uuid,
    app_current_tenant_id(),
    '2a231822-aa8d-452a-aa5f-9f5e4293cdaa'::uuid
  );
  v_industry_id uuid;
  v_recipe_id uuid;
  v_recipe_version_id uuid;
  v_recipe_body jsonb;
  v_resolved_reference_json jsonb;
  v_missing_material_refs text;
BEGIN
  SELECT industry_id
    INTO v_industry_id
    FROM public.industry
   WHERE code = 'CRAFT_BEER'
     AND is_active = true
   ORDER BY sort_order, created_at
   LIMIT 1;

  IF v_industry_id IS NULL THEN
    RAISE EXCEPTION 'Active industry code CRAFT_BEER is required before running this script.';
  END IF;

  IF NOT EXISTS (
    SELECT 1
      FROM public.registry_def
     WHERE kind = 'recipe_schema'
       AND def_key = 'recipe_body_v2'
       AND is_active = true
  ) THEN
    RAISE EXCEPTION 'Active recipe schema recipe_body_v2 is required before running this script.';
  END IF;

  IF EXISTS (
    SELECT 1
      FROM (VALUES
        ('kg'),
        ('g'),
        ('L'),
        ('C'),
        ('min'),
        ('hour'),
        ('%')
      ) AS required_uom(code)
     WHERE NOT EXISTS (
       SELECT 1
         FROM public.mst_uom u
        WHERE u.code = required_uom.code
          AND (u.tenant_id = v_tenant OR u.tenant_id IS NULL)
     )
  ) THEN
    RAISE EXCEPTION 'Required UOM rows (kg, g, L, C, min, hour, %%) are missing.';
  END IF;

  IF EXISTS (
    SELECT 1
      FROM (VALUES
        ('WATER'),
        ('BASE_MALT'),
        ('SPECIALTY_MALT'),
        ('HOP_PELLET'),
        ('PROCESS_AID'),
        ('ENZYME'),
        ('FINING'),
        ('DRY_YEAST'),
        ('BEER')
      ) AS required_type(code)
     WHERE NOT EXISTS (
       SELECT 1
         FROM public.type_def td
        WHERE td.tenant_id = v_tenant
          AND td.domain = 'material_type'
          AND td.industry_id = v_industry_id
          AND td.code = required_type.code
     )
  ) THEN
    RAISE EXCEPTION 'Required craft-beer material_type rows are missing. Run craft_beer_material_equipment_master_seed.sql first.';
  END IF;

  CREATE TEMP TABLE b0349_material_ref ON COMMIT DROP AS
  SELECT *
    FROM (
      VALUES
        ('MAT_B0349_BREWING_WATER', 'Brewing water', 'WATER', 'L', 'raw_material', '{"source":"b0349_recipe_seed","material_key":"B0349_BREWING_WATER"}'::jsonb),
        ('MAT_LEDGER_MALT_019', 'Crisp Maris Otter', 'BASE_MALT', 'kg', 'raw_material', '{"source":"b0349_recipe_seed","material_key":"MAT_LEDGER_MALT_019"}'::jsonb),
        ('MAT_LEDGER_MALT_048', 'Weyermann Pils', 'BASE_MALT', 'kg', 'raw_material', '{"source":"b0349_recipe_seed","material_key":"MAT_LEDGER_MALT_048"}'::jsonb),
        ('MAT_LEDGER_MALT_046', 'Weyermann Munich 1', 'SPECIALTY_MALT', 'kg', 'raw_material', '{"source":"b0349_recipe_seed","material_key":"MAT_LEDGER_MALT_046"}'::jsonb),
        ('MAT_LEDGER_MALT_037', 'Weyermann Cara Amber', 'SPECIALTY_MALT', 'kg', 'raw_material', '{"source":"b0349_recipe_seed","material_key":"MAT_LEDGER_MALT_037"}'::jsonb),
        ('MAT_LEDGER_MALT_045', 'Weyermann Melanoidin', 'SPECIALTY_MALT', 'kg', 'raw_material', '{"source":"b0349_recipe_seed","material_key":"MAT_LEDGER_MALT_045"}'::jsonb),
        ('MAT_LEDGER_MALT_035', 'Weyermann Acidulated', 'SPECIALTY_MALT', 'kg', 'raw_material', '{"source":"b0349_recipe_seed","material_key":"MAT_LEDGER_MALT_035"}'::jsonb),
        ('MAT_B0349_CASO4', 'CaSO4', 'PROCESS_AID', 'g', 'raw_material', '{"source":"b0349_recipe_seed","material_key":"B0349_CASO4"}'::jsonb),
        ('MAT_B0349_CACL2', 'CaCl2', 'PROCESS_AID', 'g', 'raw_material', '{"source":"b0349_recipe_seed","material_key":"B0349_CACL2"}'::jsonb),
        ('MAT_B0349_MGSO4', 'MgSO4', 'PROCESS_AID', 'g', 'raw_material', '{"source":"b0349_recipe_seed","material_key":"B0349_MGSO4"}'::jsonb),
        ('MAT_B0349_SERVOMYCES', 'Servomyces', 'PROCESS_AID', 'g', 'raw_material', '{"source":"b0349_recipe_seed","material_key":"B0349_SERVOMYCES"}'::jsonb),
        ('MAT_B0349_ALDC', 'ALDC', 'ENZYME', 'g', 'raw_material', '{"source":"b0349_recipe_seed","material_key":"B0349_ALDC"}'::jsonb),
        ('MAT_LEDGER_YEAST_037', 'Koppakleer', 'FINING', 'kg', 'raw_material', '{"source":"b0349_recipe_seed","material_key":"MAT_LEDGER_YEAST_037"}'::jsonb),
        ('MAT_LEDGER_YEAST_007', 'LalBrew BRY-97', 'DRY_YEAST', 'kg', 'raw_material', '{"source":"b0349_recipe_seed","material_key":"MAT_LEDGER_YEAST_007"}'::jsonb),
        ('MAT_LEDGER_HOP_014', 'Centennial', 'HOP_PELLET', 'kg', 'raw_material', '{"source":"b0349_recipe_seed","material_key":"MAT_LEDGER_HOP_014"}'::jsonb),
        ('MAT_LEDGER_HOP_019', 'Columbus', 'HOP_PELLET', 'kg', 'raw_material', '{"source":"b0349_recipe_seed","material_key":"MAT_LEDGER_HOP_019"}'::jsonb),
        ('MAT_LEDGER_HOP_006', 'Amarillo', 'HOP_PELLET', 'kg', 'raw_material', '{"source":"b0349_recipe_seed","material_key":"MAT_LEDGER_HOP_006"}'::jsonb),
        ('MAT_LEDGER_HOP_011', 'Cascade', 'HOP_PELLET', 'kg', 'raw_material', '{"source":"b0349_recipe_seed","material_key":"MAT_LEDGER_HOP_011"}'::jsonb)
    ) AS ref(
      material_code,
      material_name,
      material_type_code,
      uom_code,
      material_category,
      meta_json
    );

  WITH resolved AS (
    SELECT
      ref.*,
      td.type_id AS material_type_id,
      u.id AS uom_id
    FROM b0349_material_ref ref
    LEFT JOIN LATERAL (
      SELECT type_id
        FROM public.type_def td
       WHERE td.tenant_id = v_tenant
         AND td.domain = 'material_type'
         AND td.industry_id = v_industry_id
         AND td.code = ref.material_type_code
       ORDER BY td.created_at
       LIMIT 1
    ) td ON true
    LEFT JOIN LATERAL (
      SELECT id
        FROM public.mst_uom u
       WHERE u.code = ref.uom_code
         AND (u.tenant_id = v_tenant OR u.tenant_id IS NULL)
       ORDER BY CASE WHEN u.tenant_id = v_tenant THEN 0 ELSE 1 END
       LIMIT 1
    ) u ON true
  )
  SELECT string_agg(material_code || ':' || coalesce(material_type_code, '?') || '/' || coalesce(uom_code, '?'), ', ' ORDER BY material_code)
    INTO v_missing_material_refs
    FROM resolved
   WHERE material_type_id IS NULL
      OR uom_id IS NULL;

  IF v_missing_material_refs IS NOT NULL THEN
    RAISE EXCEPTION 'B0349 material master references could not resolve type/uom: %', v_missing_material_refs;
  END IF;

  WITH resolved AS (
    SELECT
      ref.*,
      td.type_id AS material_type_id,
      u.id AS uom_id
    FROM b0349_material_ref ref
    JOIN LATERAL (
      SELECT type_id
        FROM public.type_def td
       WHERE td.tenant_id = v_tenant
         AND td.domain = 'material_type'
         AND td.industry_id = v_industry_id
         AND td.code = ref.material_type_code
       ORDER BY td.created_at
       LIMIT 1
    ) td ON true
    JOIN LATERAL (
      SELECT id
        FROM public.mst_uom u
       WHERE u.code = ref.uom_code
         AND (u.tenant_id = v_tenant OR u.tenant_id IS NULL)
       ORDER BY CASE WHEN u.tenant_id = v_tenant THEN 0 ELSE 1 END
       LIMIT 1
    ) u ON true
  )
  INSERT INTO mes.mst_material (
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
    material_type_id,
    uom_id,
    material_category,
    true,
    true,
    meta_json,
    'active'
  FROM resolved
  ON CONFLICT (tenant_id, material_code) DO NOTHING;

  v_recipe_body := $json$
{
  "schema_version": "recipe_body_v2",
  "recipe_info": {
    "source_document": "製造レシピ - B0349.pdf",
    "source_recipe_code": "B0349",
    "recipe_type": "process_manufacturing",
    "industry_type": "craft_beer",
    "description": "Highly Lively IPA #10 recipe captured from the uploaded B0349 recipe PDF.",
    "batch_strategy": "fixed",
    "style": "American IPA",
    "targets": {
      "first_wort_plato": 18,
      "og_plato": 15,
      "fg_plato": 3.1,
      "srm": 8,
      "ibu": 30,
      "abv_pct": 6.4,
      "gv": 2.8
    },
    "water_summary": {
      "mashing_l": 659,
      "under_lt_plate_l": 80,
      "sparge_l": 452,
      "total_l": 1191,
      "malt_water_ratio": 3
    },
    "notes": "Zero-quantity water-adjustment rows in the source PDF are kept in notes instead of material plans."
  },
  "base": {
    "quantity": 810,
    "uom_code": "L",
    "scaling_method": "linear",
    "basis_note": "Post-boil amount from the source recipe."
  },
  "outputs": {
    "primary": [
      {
        "output_material_type": "BEER",
        "output_name": "Highly Lively IPA #10",
        "output_type": "primary",
        "qty": 810,
        "uom_code": "L",
        "basis": "per_batch",
        "style": "American IPA",
        "target_abv_pct": 6.4,
        "target_ibu": 30,
        "target_srm": 8
      }
    ],
    "co_products": [],
    "waste": []
  },
  "materials": {
    "required": [
      {
        "material_type": "BASE_MALT",
        "material_name": "Crisp Maris Otter",
        "material_role": "grist",
        "qty": 100,
        "uom_code": "kg",
        "basis": "per_batch",
        "attr_values": {
          "grist_pct": 51.8
        },
        "material_code": "MAT_LEDGER_MALT_019"
      },
      {
        "material_type": "BASE_MALT",
        "material_name": "Weyermann Pils",
        "material_role": "grist",
        "qty": 45,
        "uom_code": "kg",
        "basis": "per_batch",
        "attr_values": {
          "grist_pct": 23.3
        },
        "material_code": "MAT_LEDGER_MALT_048"
      },
      {
        "material_type": "SPECIALTY_MALT",
        "material_name": "Weyermann Munich1",
        "material_role": "grist",
        "qty": 25,
        "uom_code": "kg",
        "basis": "per_batch",
        "attr_values": {
          "grist_pct": 13
        },
        "material_code": "MAT_LEDGER_MALT_046"
      },
      {
        "material_type": "SPECIALTY_MALT",
        "material_name": "Weyermann Cara amber",
        "material_role": "grist",
        "qty": 13,
        "uom_code": "kg",
        "basis": "per_batch",
        "attr_values": {
          "grist_pct": 6.7
        },
        "material_code": "MAT_LEDGER_MALT_037"
      },
      {
        "material_type": "SPECIALTY_MALT",
        "material_name": "Weyermann Melanoidin",
        "material_role": "grist",
        "qty": 6,
        "uom_code": "kg",
        "basis": "per_batch",
        "attr_values": {
          "grist_pct": 3.1
        },
        "material_code": "MAT_LEDGER_MALT_045"
      },
      {
        "material_type": "SPECIALTY_MALT",
        "material_name": "Weyermann Acid",
        "material_role": "grist",
        "qty": 4,
        "uom_code": "kg",
        "basis": "per_batch",
        "attr_values": {
          "grist_pct": 2.1
        },
        "material_code": "MAT_LEDGER_MALT_035"
      },
      {
        "material_type": "WATER",
        "material_name": "Brewing water",
        "material_role": "process_water",
        "qty": 1191,
        "uom_code": "L",
        "basis": "per_batch",
        "material_code": "MAT_B0349_BREWING_WATER"
      },
      {
        "material_type": "PROCESS_AID",
        "material_name": "CaSO4",
        "material_role": "water_adjustment",
        "qty": 90,
        "uom_code": "g",
        "basis": "per_batch",
        "material_code": "MAT_B0349_CASO4"
      },
      {
        "material_type": "PROCESS_AID",
        "material_name": "CaCl2",
        "material_role": "water_adjustment",
        "qty": 120,
        "uom_code": "g",
        "basis": "per_batch",
        "material_code": "MAT_B0349_CACL2"
      },
      {
        "material_type": "PROCESS_AID",
        "material_name": "MgSO4",
        "material_role": "water_adjustment",
        "qty": 25,
        "uom_code": "g",
        "basis": "per_batch",
        "material_code": "MAT_B0349_MGSO4"
      },
      {
        "material_type": "PROCESS_AID",
        "material_name": "Servomyces",
        "material_role": "boil_nutrient",
        "qty": 10,
        "uom_code": "g",
        "basis": "per_batch",
        "attr_values": {
          "source_timing_mark": "b"
        },
        "material_code": "MAT_B0349_SERVOMYCES"
      },
      {
        "material_type": "ENZYME",
        "material_name": "ALDC",
        "material_role": "enzyme",
        "qty": 45,
        "uom_code": "g",
        "basis": "per_batch",
        "attr_values": {
          "source_timing_mark": "b"
        },
        "material_code": "MAT_B0349_ALDC"
      },
      {
        "material_type": "FINING",
        "material_name": "Koppakleer",
        "material_role": "fining",
        "qty": 45,
        "uom_code": "g",
        "basis": "per_batch",
        "attr_values": {
          "source_timing_mark": "a"
        },
        "material_code": "MAT_LEDGER_YEAST_037"
      },
      {
        "material_type": "DRY_YEAST",
        "material_name": "LalBrew BRY-97",
        "material_role": "yeast",
        "qty": 500,
        "uom_code": "g",
        "basis": "per_batch",
        "material_code": "MAT_LEDGER_YEAST_007"
      },
      {
        "material_type": "HOP_PELLET",
        "material_name": "Centennial",
        "material_role": "kettle_hop",
        "qty": 750,
        "uom_code": "g",
        "basis": "per_batch",
        "attr_values": {
          "alpha_acid_pct": 9.7,
          "timing": "70 min"
        },
        "material_code": "MAT_LEDGER_HOP_014"
      },
      {
        "material_type": "HOP_PELLET",
        "material_name": "Columbus",
        "material_role": "kettle_hop",
        "qty": 300,
        "uom_code": "g",
        "basis": "per_batch",
        "attr_values": {
          "alpha_acid_pct": 14.3,
          "timing": "30 min"
        },
        "material_code": "MAT_LEDGER_HOP_019"
      },
      {
        "material_type": "HOP_PELLET",
        "material_name": "Amarillo",
        "material_role": "whirlpool_hop",
        "qty": 500,
        "uom_code": "g",
        "basis": "per_batch",
        "attr_values": {
          "alpha_acid_pct": 7.3,
          "timing": "78 C WP"
        },
        "material_code": "MAT_LEDGER_HOP_006"
      },
      {
        "material_type": "HOP_PELLET",
        "material_name": "Centennial",
        "material_role": "whirlpool_hop",
        "qty": 500,
        "uom_code": "g",
        "basis": "per_batch",
        "attr_values": {
          "alpha_acid_pct": 9.7,
          "timing": "78 C WP"
        },
        "material_code": "MAT_LEDGER_HOP_014"
      },
      {
        "material_type": "HOP_PELLET",
        "material_name": "Columbus",
        "material_role": "whirlpool_hop",
        "qty": 500,
        "uom_code": "g",
        "basis": "per_batch",
        "attr_values": {
          "alpha_acid_pct": 14.3,
          "timing": "78 C WP"
        },
        "material_code": "MAT_LEDGER_HOP_019"
      },
      {
        "material_type": "HOP_PELLET",
        "material_name": "Amarillo",
        "material_role": "dry_hop",
        "qty": 1500,
        "uom_code": "g",
        "basis": "per_batch",
        "attr_values": {
          "alpha_acid_pct": 7.3,
          "timing": "DH"
        },
        "material_code": "MAT_LEDGER_HOP_006"
      },
      {
        "material_type": "HOP_PELLET",
        "material_name": "Centennial",
        "material_role": "dry_hop",
        "qty": 1250,
        "uom_code": "g",
        "basis": "per_batch",
        "attr_values": {
          "alpha_acid_pct": 9.7,
          "timing": "DH"
        },
        "material_code": "MAT_LEDGER_HOP_014"
      },
      {
        "material_type": "HOP_PELLET",
        "material_name": "Cascade",
        "material_role": "dry_hop",
        "qty": 700,
        "uom_code": "g",
        "basis": "per_batch",
        "attr_values": {
          "alpha_acid_pct": 5.9,
          "timing": "DH"
        },
        "material_code": "MAT_LEDGER_HOP_011"
      }
    ],
    "optional": []
  },
  "flow": {
    "process_tree": [
      {
        "node_id": "b0349-brewing",
        "node_code": "BREWING",
        "node_name": "Brewing",
        "node_type": "process_group",
        "sequence": 10,
        "execution_mode": "group",
        "children": [
          {
            "node_id": "b0349-milling",
            "node_code": "MILLING",
            "node_name": "Milling",
            "node_type": "operation",
            "sequence": 10,
            "execution_mode": "executable",
            "step_template_code": "STEP_MILLING",
            "instructions": "Mill all malt for the grist.",
            "material_inputs": [
              {
                "material_type": "BASE_MALT",
                "material_name": "Crisp Maris Otter",
                "qty": 100,
                "uom_code": "kg",
                "basis": "per_batch",
                "material_code": "MAT_LEDGER_MALT_019"
              },
              {
                "material_type": "BASE_MALT",
                "material_name": "Weyermann Pils",
                "qty": 45,
                "uom_code": "kg",
                "basis": "per_batch",
                "material_code": "MAT_LEDGER_MALT_048"
              },
              {
                "material_type": "SPECIALTY_MALT",
                "material_name": "Weyermann Munich1",
                "qty": 25,
                "uom_code": "kg",
                "basis": "per_batch",
                "material_code": "MAT_LEDGER_MALT_046"
              },
              {
                "material_type": "SPECIALTY_MALT",
                "material_name": "Weyermann Cara amber",
                "qty": 13,
                "uom_code": "kg",
                "basis": "per_batch",
                "material_code": "MAT_LEDGER_MALT_037"
              },
              {
                "material_type": "SPECIALTY_MALT",
                "material_name": "Weyermann Melanoidin",
                "qty": 6,
                "uom_code": "kg",
                "basis": "per_batch",
                "material_code": "MAT_LEDGER_MALT_045"
              },
              {
                "material_type": "SPECIALTY_MALT",
                "material_name": "Weyermann Acid",
                "qty": 4,
                "uom_code": "kg",
                "basis": "per_batch",
                "material_code": "MAT_LEDGER_MALT_035"
              }
            ],
            "parameters": [
              {
                "parameter_code": "GRIST_TOTAL",
                "target": 193,
                "uom_code": "kg",
                "required": true
              }
            ],
            "material_requirements": [
              {
                "material_type": "BASE_MALT",
                "material_name": "Crisp Maris Otter",
                "qty": 100,
                "uom_code": "kg",
                "basis": "per_batch",
                "requirement_code": "MILLING_CRISP_MARIS_OTTER_1",
                "requirement_name": "Crisp Maris Otter",
                "sequence": 10,
                "material_role": "grist",
                "planning": {
                  "required": true,
                  "reservation_mode": "planned"
                },
                "execution": {
                  "action_type": "consume",
                  "consumption_mode": "backflush",
                  "timing": {
                    "mode": "step_start"
                  },
                  "condition": {
                    "type": "always"
                  },
                  "operator_confirmation_required": true
                },
                "attributes": [
                  {
                    "attribute_code": "GRIST_PERCENT",
                    "label": "Grist percent",
                    "data_type": "number",
                    "value": 51.8,
                    "uom_code": "%"
                  }
                ],
                "material_code": "MAT_LEDGER_MALT_019"
              },
              {
                "material_type": "BASE_MALT",
                "material_name": "Weyermann Pils",
                "qty": 45,
                "uom_code": "kg",
                "basis": "per_batch",
                "requirement_code": "MILLING_WEYERMANN_PILS_2",
                "requirement_name": "Weyermann Pils",
                "sequence": 20,
                "material_role": "grist",
                "planning": {
                  "required": true,
                  "reservation_mode": "planned"
                },
                "execution": {
                  "action_type": "consume",
                  "consumption_mode": "backflush",
                  "timing": {
                    "mode": "step_start"
                  },
                  "condition": {
                    "type": "always"
                  },
                  "operator_confirmation_required": true
                },
                "attributes": [
                  {
                    "attribute_code": "GRIST_PERCENT",
                    "label": "Grist percent",
                    "data_type": "number",
                    "value": 23.3,
                    "uom_code": "%"
                  }
                ],
                "material_code": "MAT_LEDGER_MALT_048"
              },
              {
                "material_type": "SPECIALTY_MALT",
                "material_name": "Weyermann Munich1",
                "qty": 25,
                "uom_code": "kg",
                "basis": "per_batch",
                "requirement_code": "MILLING_WEYERMANN_MUNICH1_3",
                "requirement_name": "Weyermann Munich1",
                "sequence": 30,
                "material_role": "grist",
                "planning": {
                  "required": true,
                  "reservation_mode": "planned"
                },
                "execution": {
                  "action_type": "consume",
                  "consumption_mode": "backflush",
                  "timing": {
                    "mode": "step_start"
                  },
                  "condition": {
                    "type": "always"
                  },
                  "operator_confirmation_required": true
                },
                "attributes": [
                  {
                    "attribute_code": "GRIST_PERCENT",
                    "label": "Grist percent",
                    "data_type": "number",
                    "value": 13,
                    "uom_code": "%"
                  }
                ],
                "material_code": "MAT_LEDGER_MALT_046"
              },
              {
                "material_type": "SPECIALTY_MALT",
                "material_name": "Weyermann Cara amber",
                "qty": 13,
                "uom_code": "kg",
                "basis": "per_batch",
                "requirement_code": "MILLING_WEYERMANN_CARA_AMBER_4",
                "requirement_name": "Weyermann Cara amber",
                "sequence": 40,
                "material_role": "grist",
                "planning": {
                  "required": true,
                  "reservation_mode": "planned"
                },
                "execution": {
                  "action_type": "consume",
                  "consumption_mode": "backflush",
                  "timing": {
                    "mode": "step_start"
                  },
                  "condition": {
                    "type": "always"
                  },
                  "operator_confirmation_required": true
                },
                "attributes": [
                  {
                    "attribute_code": "GRIST_PERCENT",
                    "label": "Grist percent",
                    "data_type": "number",
                    "value": 6.7,
                    "uom_code": "%"
                  }
                ],
                "material_code": "MAT_LEDGER_MALT_037"
              },
              {
                "material_type": "SPECIALTY_MALT",
                "material_name": "Weyermann Melanoidin",
                "qty": 6,
                "uom_code": "kg",
                "basis": "per_batch",
                "requirement_code": "MILLING_WEYERMANN_MELANOIDIN_5",
                "requirement_name": "Weyermann Melanoidin",
                "sequence": 50,
                "material_role": "grist",
                "planning": {
                  "required": true,
                  "reservation_mode": "planned"
                },
                "execution": {
                  "action_type": "consume",
                  "consumption_mode": "backflush",
                  "timing": {
                    "mode": "step_start"
                  },
                  "condition": {
                    "type": "always"
                  },
                  "operator_confirmation_required": true
                },
                "attributes": [
                  {
                    "attribute_code": "GRIST_PERCENT",
                    "label": "Grist percent",
                    "data_type": "number",
                    "value": 3.1,
                    "uom_code": "%"
                  }
                ],
                "material_code": "MAT_LEDGER_MALT_045"
              },
              {
                "material_type": "SPECIALTY_MALT",
                "material_name": "Weyermann Acid",
                "qty": 4,
                "uom_code": "kg",
                "basis": "per_batch",
                "requirement_code": "MILLING_WEYERMANN_ACID_6",
                "requirement_name": "Weyermann Acid",
                "sequence": 60,
                "material_role": "grist",
                "planning": {
                  "required": true,
                  "reservation_mode": "planned"
                },
                "execution": {
                  "action_type": "consume",
                  "consumption_mode": "backflush",
                  "timing": {
                    "mode": "step_start"
                  },
                  "condition": {
                    "type": "always"
                  },
                  "operator_confirmation_required": true
                },
                "attributes": [
                  {
                    "attribute_code": "GRIST_PERCENT",
                    "label": "Grist percent",
                    "data_type": "number",
                    "value": 2.1,
                    "uom_code": "%"
                  }
                ],
                "material_code": "MAT_LEDGER_MALT_035"
              }
            ]
          },
          {
            "node_id": "b0349-mashing",
            "node_code": "MASHING",
            "node_name": "Mashing",
            "node_type": "phase",
            "sequence": 20,
            "execution_mode": "group",
            "children": [
              {
                "node_id": "b0349-mash-in",
                "node_code": "MASH_IN",
                "node_name": "Mash In",
                "node_type": "operation",
                "sequence": 10,
                "execution_mode": "executable",
                "step_template_code": "STEP_MASH_IN",
                "instructions": "Mash in at 65 C.",
                "material_inputs": [
                  {
                    "material_type": "WATER",
                    "material_name": "Mashing water",
                    "qty": 659,
                    "uom_code": "L",
                    "basis": "per_batch",
                    "material_code": "MAT_B0349_BREWING_WATER"
                  },
                  {
                    "material_type": "PROCESS_AID",
                    "material_name": "CaSO4",
                    "qty": 90,
                    "uom_code": "g",
                    "basis": "per_batch",
                    "material_code": "MAT_B0349_CASO4"
                  },
                  {
                    "material_type": "PROCESS_AID",
                    "material_name": "CaCl2",
                    "qty": 120,
                    "uom_code": "g",
                    "basis": "per_batch",
                    "material_code": "MAT_B0349_CACL2"
                  },
                  {
                    "material_type": "PROCESS_AID",
                    "material_name": "MgSO4",
                    "qty": 25,
                    "uom_code": "g",
                    "basis": "per_batch",
                    "material_code": "MAT_B0349_MGSO4"
                  }
                ],
                "parameters": [
                  {
                    "parameter_code": "MASH_IN_TEMP",
                    "target": 65,
                    "uom_code": "C",
                    "required": true
                  },
                  {
                    "parameter_code": "MASH_IN_HOLD",
                    "target": 0,
                    "uom_code": "min",
                    "required": false
                  }
                ],
                "material_requirements": [
                  {
                    "material_type": "WATER",
                    "material_name": "Mashing water",
                    "qty": 659,
                    "uom_code": "L",
                    "basis": "per_batch",
                    "requirement_code": "MASH_IN_MASHING_WATER_1",
                    "requirement_name": "Mashing water",
                    "sequence": 10,
                    "material_role": "process_water",
                    "planning": {
                      "required": true,
                      "reservation_mode": "planned"
                    },
                    "execution": {
                      "action_type": "consume",
                      "consumption_mode": "backflush",
                      "timing": {
                        "mode": "step_start"
                      },
                      "condition": {
                        "type": "always"
                      },
                      "operator_confirmation_required": true
                    },
                    "material_code": "MAT_B0349_BREWING_WATER"
                  },
                  {
                    "material_type": "PROCESS_AID",
                    "material_name": "CaSO4",
                    "qty": 90,
                    "uom_code": "g",
                    "basis": "per_batch",
                    "requirement_code": "MASH_IN_CASO4_2",
                    "requirement_name": "CaSO4",
                    "sequence": 20,
                    "material_role": "process_adjustment",
                    "planning": {
                      "required": true,
                      "reservation_mode": "planned"
                    },
                    "execution": {
                      "action_type": "consume",
                      "consumption_mode": "backflush",
                      "timing": {
                        "mode": "step_start"
                      },
                      "condition": {
                        "type": "always"
                      },
                      "operator_confirmation_required": true
                    },
                    "material_code": "MAT_B0349_CASO4"
                  },
                  {
                    "material_type": "PROCESS_AID",
                    "material_name": "CaCl2",
                    "qty": 120,
                    "uom_code": "g",
                    "basis": "per_batch",
                    "requirement_code": "MASH_IN_CACL2_3",
                    "requirement_name": "CaCl2",
                    "sequence": 30,
                    "material_role": "process_adjustment",
                    "planning": {
                      "required": true,
                      "reservation_mode": "planned"
                    },
                    "execution": {
                      "action_type": "consume",
                      "consumption_mode": "backflush",
                      "timing": {
                        "mode": "step_start"
                      },
                      "condition": {
                        "type": "always"
                      },
                      "operator_confirmation_required": true
                    },
                    "material_code": "MAT_B0349_CACL2"
                  },
                  {
                    "material_type": "PROCESS_AID",
                    "material_name": "MgSO4",
                    "qty": 25,
                    "uom_code": "g",
                    "basis": "per_batch",
                    "requirement_code": "MASH_IN_MGSO4_4",
                    "requirement_name": "MgSO4",
                    "sequence": 40,
                    "material_role": "process_adjustment",
                    "planning": {
                      "required": true,
                      "reservation_mode": "planned"
                    },
                    "execution": {
                      "action_type": "consume",
                      "consumption_mode": "backflush",
                      "timing": {
                        "mode": "step_start"
                      },
                      "condition": {
                        "type": "always"
                      },
                      "operator_confirmation_required": true
                    },
                    "material_code": "MAT_B0349_MGSO4"
                  }
                ]
              },
              {
                "node_id": "b0349-saccharification-1",
                "node_code": "SACCHARIFICATION_1",
                "node_name": "1st Saccharification",
                "node_type": "operation",
                "sequence": 20,
                "execution_mode": "executable",
                "step_template_code": "STEP_MASH_REST",
                "instructions": "Hold mash at 65 C for 60 min.",
                "duration_sec": 3600,
                "parameters": [
                  {
                    "parameter_code": "MASH_REST_TEMP",
                    "target": 65,
                    "uom_code": "C",
                    "required": true
                  },
                  {
                    "parameter_code": "MASH_REST_TIME",
                    "target": 60,
                    "uom_code": "min",
                    "required": true
                  }
                ]
              },
              {
                "node_id": "b0349-saccharification-2",
                "node_code": "SACCHARIFICATION_2",
                "node_name": "2nd Saccharification",
                "node_type": "operation",
                "sequence": 30,
                "execution_mode": "executable",
                "step_template_code": "STEP_MASH_REST",
                "notes": "Source recipe lists 2nd mashing row but no target value."
              },
              {
                "node_id": "b0349-saccharification-3",
                "node_code": "SACCHARIFICATION_3",
                "node_name": "3rd Saccharification",
                "node_type": "operation",
                "sequence": 40,
                "execution_mode": "executable",
                "step_template_code": "STEP_MASH_REST",
                "instructions": "Raise or hold mash at 72 C.",
                "parameters": [
                  {
                    "parameter_code": "MASH_TARGET_TEMP",
                    "target": 72,
                    "uom_code": "C",
                    "required": true
                  }
                ]
              },
              {
                "node_id": "b0349-mash-out",
                "node_code": "MASH_OUT",
                "node_name": "Mash Out",
                "node_type": "operation",
                "sequence": 50,
                "execution_mode": "executable",
                "step_template_code": "STEP_MASH_OUT",
                "notes": "Source recipe lists Mash out but no target value."
              }
            ]
          },
          {
            "node_id": "b0349-lautering",
            "node_code": "LAUTERING",
            "node_name": "Lautering",
            "node_type": "phase",
            "sequence": 30,
            "execution_mode": "group",
            "children": [
              {
                "node_id": "b0349-transfer-from-mt",
                "node_code": "TRANSFER_FROM_MT",
                "node_name": "Transfer from MT",
                "node_type": "operation",
                "sequence": 10,
                "execution_mode": "executable",
                "step_template_code": "STEP_LAUTER_TRANSFER",
                "material_inputs": [
                  {
                    "material_type": "WATER",
                    "material_name": "Under LT plate water",
                    "qty": 80,
                    "uom_code": "L",
                    "basis": "per_batch",
                    "material_code": "MAT_B0349_BREWING_WATER"
                  }
                ],
                "material_requirements": [
                  {
                    "material_type": "WATER",
                    "material_name": "Under LT plate water",
                    "qty": 80,
                    "uom_code": "L",
                    "basis": "per_batch",
                    "requirement_code": "TRANSFER_FROM_MT_UNDER_LT_PLATE_WATER_1",
                    "requirement_name": "Under LT plate water",
                    "sequence": 10,
                    "material_role": "process_water",
                    "planning": {
                      "required": true,
                      "reservation_mode": "planned"
                    },
                    "execution": {
                      "action_type": "consume",
                      "consumption_mode": "backflush",
                      "timing": {
                        "mode": "step_start"
                      },
                      "condition": {
                        "type": "always"
                      },
                      "operator_confirmation_required": true
                    },
                    "material_code": "MAT_B0349_BREWING_WATER"
                  }
                ]
              },
              {
                "node_id": "b0349-lauter-letting-sit",
                "node_code": "LAUTER_LETTING_SIT",
                "node_name": "Letting sit",
                "node_type": "operation",
                "sequence": 20,
                "execution_mode": "executable",
                "step_template_code": "STEP_LAUTER_REST"
              },
              {
                "node_id": "b0349-circulation",
                "node_code": "CIRCULATION",
                "node_name": "Circulation",
                "node_type": "operation",
                "sequence": 30,
                "execution_mode": "executable",
                "step_template_code": "STEP_VORLAUF"
              },
              {
                "node_id": "b0349-transfer-to-kw",
                "node_code": "TRANSFER_TO_KW",
                "node_name": "Transfer to KW",
                "node_type": "operation",
                "sequence": 40,
                "execution_mode": "executable",
                "step_template_code": "STEP_KETTLE_TRANSFER",
                "material_inputs": [
                  {
                    "material_type": "WATER",
                    "material_name": "Sparge water",
                    "qty": 452,
                    "uom_code": "L",
                    "basis": "per_batch",
                    "material_code": "MAT_B0349_BREWING_WATER"
                  }
                ],
                "parameters": [
                  {
                    "parameter_code": "FIRST_WORT_PLATO",
                    "target": 18,
                    "uom_code": "P",
                    "required": true
                  }
                ],
                "material_requirements": [
                  {
                    "material_type": "WATER",
                    "material_name": "Sparge water",
                    "qty": 452,
                    "uom_code": "L",
                    "basis": "per_batch",
                    "requirement_code": "TRANSFER_TO_KW_SPARGE_WATER_1",
                    "requirement_name": "Sparge water",
                    "sequence": 10,
                    "material_role": "process_water",
                    "planning": {
                      "required": true,
                      "reservation_mode": "planned"
                    },
                    "execution": {
                      "action_type": "consume",
                      "consumption_mode": "backflush",
                      "timing": {
                        "mode": "step_start"
                      },
                      "condition": {
                        "type": "always"
                      },
                      "operator_confirmation_required": true
                    },
                    "material_code": "MAT_B0349_BREWING_WATER"
                  }
                ]
              }
            ]
          },
          {
            "node_id": "b0349-boiling",
            "node_code": "BOILING",
            "node_name": "Boiling",
            "node_type": "operation",
            "sequence": 40,
            "execution_mode": "executable",
            "step_template_code": "STEP_BOIL",
            "instructions": "Boil wort for 70 min. Includes kettle hop additions and process aids from the source recipe.",
            "duration_sec": 4200,
            "material_inputs": [
              {
                "material_type": "HOP_PELLET",
                "material_name": "Centennial",
                "qty": 750,
                "uom_code": "g",
                "basis": "per_batch",
                "alpha_acid_pct": 9.7,
                "timing": "70 min",
                "material_code": "MAT_LEDGER_HOP_014"
              },
              {
                "material_type": "HOP_PELLET",
                "material_name": "Columbus",
                "qty": 300,
                "uom_code": "g",
                "basis": "per_batch",
                "alpha_acid_pct": 14.3,
                "timing": "30 min",
                "material_code": "MAT_LEDGER_HOP_019"
              },
              {
                "material_type": "PROCESS_AID",
                "material_name": "Servomyces",
                "qty": 10,
                "uom_code": "g",
                "basis": "per_batch",
                "material_code": "MAT_B0349_SERVOMYCES"
              },
              {
                "material_type": "ENZYME",
                "material_name": "ALDC",
                "qty": 45,
                "uom_code": "g",
                "basis": "per_batch",
                "material_code": "MAT_B0349_ALDC"
              }
            ],
            "parameters": [
              {
                "parameter_code": "BOIL_TIME",
                "target": 70,
                "uom_code": "min",
                "required": true
              }
            ],
            "material_requirements": [
              {
                "material_type": "HOP_PELLET",
                "material_name": "Centennial",
                "qty": 750,
                "uom_code": "g",
                "basis": "per_batch",
                "alpha_acid_pct": 9.7,
                "timing": "70 min",
                "requirement_code": "BOILING_CENTENNIAL_1",
                "requirement_name": "Centennial",
                "sequence": 10,
                "material_role": "hop_addition",
                "planning": {
                  "required": true,
                  "reservation_mode": "planned"
                },
                "execution": {
                  "action_type": "consume",
                  "consumption_mode": "backflush",
                  "timing": {
                    "mode": "before_step_end",
                    "offset_sec": 4200,
                    "source_label": "70 min"
                  },
                  "condition": {
                    "type": "always"
                  },
                  "operator_confirmation_required": true
                },
                "attributes": [
                  {
                    "attribute_code": "ALPHA_ACID",
                    "label": "Alpha acid",
                    "data_type": "number",
                    "value": 9.7,
                    "uom_code": "%"
                  }
                ],
                "material_code": "MAT_LEDGER_HOP_014"
              },
              {
                "material_type": "HOP_PELLET",
                "material_name": "Columbus",
                "qty": 300,
                "uom_code": "g",
                "basis": "per_batch",
                "alpha_acid_pct": 14.3,
                "timing": "30 min",
                "requirement_code": "BOILING_COLUMBUS_2",
                "requirement_name": "Columbus",
                "sequence": 20,
                "material_role": "hop_addition",
                "planning": {
                  "required": true,
                  "reservation_mode": "planned"
                },
                "execution": {
                  "action_type": "consume",
                  "consumption_mode": "backflush",
                  "timing": {
                    "mode": "before_step_end",
                    "offset_sec": 1800,
                    "source_label": "30 min"
                  },
                  "condition": {
                    "type": "always"
                  },
                  "operator_confirmation_required": true
                },
                "attributes": [
                  {
                    "attribute_code": "ALPHA_ACID",
                    "label": "Alpha acid",
                    "data_type": "number",
                    "value": 14.3,
                    "uom_code": "%"
                  }
                ],
                "material_code": "MAT_LEDGER_HOP_019"
              },
              {
                "material_type": "PROCESS_AID",
                "material_name": "Servomyces",
                "qty": 10,
                "uom_code": "g",
                "basis": "per_batch",
                "requirement_code": "BOILING_SERVOMYCES_3",
                "requirement_name": "Servomyces",
                "sequence": 30,
                "material_role": "process_adjustment",
                "planning": {
                  "required": true,
                  "reservation_mode": "planned"
                },
                "execution": {
                  "action_type": "consume",
                  "consumption_mode": "backflush",
                  "timing": {
                    "mode": "step_start"
                  },
                  "condition": {
                    "type": "always"
                  },
                  "operator_confirmation_required": true
                },
                "material_code": "MAT_B0349_SERVOMYCES"
              },
              {
                "material_type": "ENZYME",
                "material_name": "ALDC",
                "qty": 45,
                "uom_code": "g",
                "basis": "per_batch",
                "requirement_code": "BOILING_ALDC_4",
                "requirement_name": "ALDC",
                "sequence": 40,
                "material_role": "process_adjustment",
                "planning": {
                  "required": true,
                  "reservation_mode": "planned"
                },
                "execution": {
                  "action_type": "consume",
                  "consumption_mode": "backflush",
                  "timing": {
                    "mode": "step_start"
                  },
                  "condition": {
                    "type": "always"
                  },
                  "operator_confirmation_required": true
                },
                "material_code": "MAT_B0349_ALDC"
              }
            ],
            "quality_checks": [
              {
                "check_code": "PRE_BOIL_AMOUNT",
                "check_name": "Pre Boil Volume",
                "check_type": "measurement",
                "data_type": "number",
                "target": 918,
                "uom_code": "L",
                "required": true,
                "sample_timing": {
                  "mode": "step_start"
                }
              },
              {
                "check_code": "PRE_BOIL_PLATO",
                "check_name": "Pre Boil Plato",
                "check_type": "measurement",
                "data_type": "number",
                "target": 13.2,
                "uom_code": "P",
                "required": true,
                "sample_timing": {
                  "mode": "step_start"
                }
              },
              {
                "check_code": "POST_BOIL_AMOUNT",
                "check_name": "Post Boil Volume",
                "check_type": "measurement",
                "data_type": "number",
                "target": 810,
                "uom_code": "L",
                "required": true,
                "sample_timing": {
                  "mode": "step_end"
                }
              },
              {
                "check_code": "POST_BOIL_PLATO",
                "check_name": "Post Boil Plato",
                "check_type": "measurement",
                "data_type": "number",
                "target": 15,
                "uom_code": "P",
                "required": true,
                "sample_timing": {
                  "mode": "step_end"
                }
              }
            ]
          },
          {
            "node_id": "b0349-whirlpool",
            "node_code": "WHIRLPOOL",
            "node_name": "Whirlpool",
            "node_type": "phase",
            "sequence": 50,
            "execution_mode": "group",
            "children": [
              {
                "node_id": "b0349-whirlpool-step",
                "node_code": "WHIRLPOOL",
                "node_name": "Whirlpool",
                "node_type": "operation",
                "sequence": 10,
                "execution_mode": "executable",
                "step_template_code": "STEP_WHIRLPOOL",
                "material_inputs": [
                  {
                    "material_type": "HOP_PELLET",
                    "material_name": "Amarillo",
                    "qty": 500,
                    "uom_code": "g",
                    "basis": "per_batch",
                    "alpha_acid_pct": 7.3,
                    "timing": "78 C WP",
                    "material_code": "MAT_LEDGER_HOP_006"
                  },
                  {
                    "material_type": "HOP_PELLET",
                    "material_name": "Centennial",
                    "qty": 500,
                    "uom_code": "g",
                    "basis": "per_batch",
                    "alpha_acid_pct": 9.7,
                    "timing": "78 C WP",
                    "material_code": "MAT_LEDGER_HOP_014"
                  },
                  {
                    "material_type": "HOP_PELLET",
                    "material_name": "Columbus",
                    "qty": 500,
                    "uom_code": "g",
                    "basis": "per_batch",
                    "alpha_acid_pct": 14.3,
                    "timing": "78 C WP",
                    "material_code": "MAT_LEDGER_HOP_019"
                  },
                  {
                    "material_type": "FINING",
                    "material_name": "Koppakleer",
                    "qty": 45,
                    "uom_code": "g",
                    "basis": "per_batch",
                    "material_code": "MAT_LEDGER_YEAST_037"
                  }
                ],
                "parameters": [
                  {
                    "parameter_code": "WHIRLPOOL_TEMP",
                    "target": 78,
                    "uom_code": "C",
                    "required": true
                  }
                ],
                "material_requirements": [
                  {
                    "material_type": "HOP_PELLET",
                    "material_name": "Amarillo",
                    "qty": 500,
                    "uom_code": "g",
                    "basis": "per_batch",
                    "alpha_acid_pct": 7.3,
                    "timing": "78 C WP",
                    "requirement_code": "WHIRLPOOL_AMARILLO_1",
                    "requirement_name": "Amarillo",
                    "sequence": 10,
                    "material_role": "hop_addition",
                    "planning": {
                      "required": true,
                      "reservation_mode": "planned"
                    },
                    "execution": {
                      "action_type": "consume",
                      "consumption_mode": "backflush",
                      "timing": {
                        "mode": "manual",
                        "source_label": "78 C WP"
                      },
                      "condition": {
                        "type": "always"
                      },
                      "operator_confirmation_required": true
                    },
                    "attributes": [
                      {
                        "attribute_code": "ALPHA_ACID",
                        "label": "Alpha acid",
                        "data_type": "number",
                        "value": 7.3,
                        "uom_code": "%"
                      }
                    ],
                    "material_code": "MAT_LEDGER_HOP_006"
                  },
                  {
                    "material_type": "HOP_PELLET",
                    "material_name": "Centennial",
                    "qty": 500,
                    "uom_code": "g",
                    "basis": "per_batch",
                    "alpha_acid_pct": 9.7,
                    "timing": "78 C WP",
                    "requirement_code": "WHIRLPOOL_CENTENNIAL_2",
                    "requirement_name": "Centennial",
                    "sequence": 20,
                    "material_role": "hop_addition",
                    "planning": {
                      "required": true,
                      "reservation_mode": "planned"
                    },
                    "execution": {
                      "action_type": "consume",
                      "consumption_mode": "backflush",
                      "timing": {
                        "mode": "manual",
                        "source_label": "78 C WP"
                      },
                      "condition": {
                        "type": "always"
                      },
                      "operator_confirmation_required": true
                    },
                    "attributes": [
                      {
                        "attribute_code": "ALPHA_ACID",
                        "label": "Alpha acid",
                        "data_type": "number",
                        "value": 9.7,
                        "uom_code": "%"
                      }
                    ],
                    "material_code": "MAT_LEDGER_HOP_014"
                  },
                  {
                    "material_type": "HOP_PELLET",
                    "material_name": "Columbus",
                    "qty": 500,
                    "uom_code": "g",
                    "basis": "per_batch",
                    "alpha_acid_pct": 14.3,
                    "timing": "78 C WP",
                    "requirement_code": "WHIRLPOOL_COLUMBUS_3",
                    "requirement_name": "Columbus",
                    "sequence": 30,
                    "material_role": "hop_addition",
                    "planning": {
                      "required": true,
                      "reservation_mode": "planned"
                    },
                    "execution": {
                      "action_type": "consume",
                      "consumption_mode": "backflush",
                      "timing": {
                        "mode": "manual",
                        "source_label": "78 C WP"
                      },
                      "condition": {
                        "type": "always"
                      },
                      "operator_confirmation_required": true
                    },
                    "attributes": [
                      {
                        "attribute_code": "ALPHA_ACID",
                        "label": "Alpha acid",
                        "data_type": "number",
                        "value": 14.3,
                        "uom_code": "%"
                      }
                    ],
                    "material_code": "MAT_LEDGER_HOP_019"
                  },
                  {
                    "material_type": "FINING",
                    "material_name": "Koppakleer",
                    "qty": 45,
                    "uom_code": "g",
                    "basis": "per_batch",
                    "requirement_code": "WHIRLPOOL_KOPPAKLEER_4",
                    "requirement_name": "Koppakleer",
                    "sequence": 40,
                    "material_role": "process_adjustment",
                    "planning": {
                      "required": true,
                      "reservation_mode": "planned"
                    },
                    "execution": {
                      "action_type": "consume",
                      "consumption_mode": "backflush",
                      "timing": {
                        "mode": "step_start"
                      },
                      "condition": {
                        "type": "always"
                      },
                      "operator_confirmation_required": true
                    },
                    "material_code": "MAT_LEDGER_YEAST_037"
                  }
                ]
              },
              {
                "node_id": "b0349-whirlpool-letting-sit",
                "node_code": "WHIRLPOOL_LETTING_SIT",
                "node_name": "Letting sit",
                "node_type": "operation",
                "sequence": 20,
                "execution_mode": "executable",
                "step_template_code": "STEP_WHIRLPOOL_REST"
              }
            ]
          },
          {
            "node_id": "b0349-cooling",
            "node_code": "COOLING",
            "node_name": "Cooling",
            "node_type": "operation",
            "sequence": 60,
            "execution_mode": "executable",
            "step_template_code": "STEP_COOLING"
          }
        ]
      },
      {
        "node_id": "b0349-fermentation",
        "node_code": "FERMENTATION",
        "node_name": "Fermentation",
        "node_type": "operation",
        "sequence": 20,
        "execution_mode": "executable",
        "step_template_code": "STEP_FERMENTATION",
        "instructions": "Fermentation memo: 20 C start; at 7 P raise to 23 C; D-check OK then cool to 5 C; DH pump 3 h.",
        "material_inputs": [
          {
            "material_type": "DRY_YEAST",
            "material_name": "LalBrew BRY-97",
            "qty": 500,
            "uom_code": "g",
            "basis": "per_batch",
            "material_code": "MAT_LEDGER_YEAST_007"
          },
          {
            "material_type": "HOP_PELLET",
            "material_name": "Amarillo",
            "qty": 1500,
            "uom_code": "g",
            "basis": "per_batch",
            "alpha_acid_pct": 7.3,
            "timing": "DH",
            "material_code": "MAT_LEDGER_HOP_006"
          },
          {
            "material_type": "HOP_PELLET",
            "material_name": "Centennial",
            "qty": 1250,
            "uom_code": "g",
            "basis": "per_batch",
            "alpha_acid_pct": 9.7,
            "timing": "DH",
            "material_code": "MAT_LEDGER_HOP_014"
          },
          {
            "material_type": "HOP_PELLET",
            "material_name": "Cascade",
            "qty": 700,
            "uom_code": "g",
            "basis": "per_batch",
            "alpha_acid_pct": 5.9,
            "timing": "DH",
            "material_code": "MAT_LEDGER_HOP_011"
          }
        ],
        "parameters": [
          {
            "parameter_code": "FERMENTATION_START_TEMP",
            "target": 20,
            "uom_code": "C",
            "required": true
          },
          {
            "parameter_code": "TEMP_RAISE_TRIGGER_PLATO",
            "target": 7,
            "uom_code": "P",
            "required": true
          },
          {
            "parameter_code": "FERMENTATION_RAISE_TEMP",
            "target": 23,
            "uom_code": "C",
            "required": true
          },
          {
            "parameter_code": "COOLING_TARGET_TEMP",
            "target": 5,
            "uom_code": "C",
            "required": true
          },
          {
            "parameter_code": "DRY_HOP_PUMP_TIME",
            "target": 3,
            "uom_code": "hour",
            "required": true
          },
          {
            "parameter_code": "GV_TARGET",
            "target": 2.8,
            "required": true
          }
        ],
        "quality_checks": [
          {
            "check_code": "QC_DCHECK",
            "check_name": "D-Check",
            "required": true,
            "expected_result": "OK"
          }
        ],
        "material_requirements": [
          {
            "material_type": "DRY_YEAST",
            "material_name": "LalBrew BRY-97",
            "qty": 500,
            "uom_code": "g",
            "basis": "per_batch",
            "requirement_code": "FERMENTATION_LALBREW_BRY_97_1",
            "requirement_name": "LalBrew BRY-97",
            "sequence": 10,
            "material_role": "fermentation_agent",
            "planning": {
              "required": true,
              "reservation_mode": "planned"
            },
            "execution": {
              "action_type": "consume",
              "consumption_mode": "backflush",
              "timing": {
                "mode": "step_start"
              },
              "condition": {
                "type": "always"
              },
              "operator_confirmation_required": true
            },
            "material_code": "MAT_LEDGER_YEAST_007"
          },
          {
            "material_type": "HOP_PELLET",
            "material_name": "Amarillo",
            "qty": 1500,
            "uom_code": "g",
            "basis": "per_batch",
            "alpha_acid_pct": 7.3,
            "timing": "DH",
            "requirement_code": "FERMENTATION_AMARILLO_2",
            "requirement_name": "Amarillo",
            "sequence": 20,
            "material_role": "dry_hop",
            "planning": {
              "required": true,
              "reservation_mode": "planned"
            },
            "execution": {
              "action_type": "consume",
              "consumption_mode": "backflush",
              "timing": {
                "mode": "manual",
                "source_label": "DH"
              },
              "condition": {
                "type": "always"
              },
              "operator_confirmation_required": true
            },
            "attributes": [
              {
                "attribute_code": "ALPHA_ACID",
                "label": "Alpha acid",
                "data_type": "number",
                "value": 7.3,
                "uom_code": "%"
              }
            ],
            "material_code": "MAT_LEDGER_HOP_006"
          },
          {
            "material_type": "HOP_PELLET",
            "material_name": "Centennial",
            "qty": 1250,
            "uom_code": "g",
            "basis": "per_batch",
            "alpha_acid_pct": 9.7,
            "timing": "DH",
            "requirement_code": "FERMENTATION_CENTENNIAL_3",
            "requirement_name": "Centennial",
            "sequence": 30,
            "material_role": "dry_hop",
            "planning": {
              "required": true,
              "reservation_mode": "planned"
            },
            "execution": {
              "action_type": "consume",
              "consumption_mode": "backflush",
              "timing": {
                "mode": "manual",
                "source_label": "DH"
              },
              "condition": {
                "type": "always"
              },
              "operator_confirmation_required": true
            },
            "attributes": [
              {
                "attribute_code": "ALPHA_ACID",
                "label": "Alpha acid",
                "data_type": "number",
                "value": 9.7,
                "uom_code": "%"
              }
            ],
            "material_code": "MAT_LEDGER_HOP_014"
          },
          {
            "material_type": "HOP_PELLET",
            "material_name": "Cascade",
            "qty": 700,
            "uom_code": "g",
            "basis": "per_batch",
            "alpha_acid_pct": 5.9,
            "timing": "DH",
            "requirement_code": "FERMENTATION_CASCADE_4",
            "requirement_name": "Cascade",
            "sequence": 40,
            "material_role": "dry_hop",
            "planning": {
              "required": true,
              "reservation_mode": "planned"
            },
            "execution": {
              "action_type": "consume",
              "consumption_mode": "backflush",
              "timing": {
                "mode": "manual",
                "source_label": "DH"
              },
              "condition": {
                "type": "always"
              },
              "operator_confirmation_required": true
            },
            "attributes": [
              {
                "attribute_code": "ALPHA_ACID",
                "label": "Alpha acid",
                "data_type": "number",
                "value": 5.9,
                "uom_code": "%"
              }
            ],
            "material_code": "MAT_LEDGER_HOP_011"
          }
        ]
      }
    ],
    "steps": [
      {
        "node_id": "b0349-milling",
        "step_no": 1,
        "step_code": "MILLING",
        "step_name": "Milling",
        "step_type": "operation",
        "step_template_code": "STEP_MILLING",
        "instructions": "Mill all malt for the grist.",
        "material_inputs": [
          {
            "material_type": "BASE_MALT",
            "material_name": "Crisp Maris Otter",
            "qty": 100,
            "uom_code": "kg",
            "basis": "per_batch",
            "material_code": "MAT_LEDGER_MALT_019"
          },
          {
            "material_type": "BASE_MALT",
            "material_name": "Weyermann Pils",
            "qty": 45,
            "uom_code": "kg",
            "basis": "per_batch",
            "material_code": "MAT_LEDGER_MALT_048"
          },
          {
            "material_type": "SPECIALTY_MALT",
            "material_name": "Weyermann Munich1",
            "qty": 25,
            "uom_code": "kg",
            "basis": "per_batch",
            "material_code": "MAT_LEDGER_MALT_046"
          },
          {
            "material_type": "SPECIALTY_MALT",
            "material_name": "Weyermann Cara amber",
            "qty": 13,
            "uom_code": "kg",
            "basis": "per_batch",
            "material_code": "MAT_LEDGER_MALT_037"
          },
          {
            "material_type": "SPECIALTY_MALT",
            "material_name": "Weyermann Melanoidin",
            "qty": 6,
            "uom_code": "kg",
            "basis": "per_batch",
            "material_code": "MAT_LEDGER_MALT_045"
          },
          {
            "material_type": "SPECIALTY_MALT",
            "material_name": "Weyermann Acid",
            "qty": 4,
            "uom_code": "kg",
            "basis": "per_batch",
            "material_code": "MAT_LEDGER_MALT_035"
          }
        ],
        "parameters": [
          {
            "parameter_code": "GRIST_TOTAL",
            "target": 193,
            "uom_code": "kg",
            "required": true
          }
        ],
        "hierarchy": {
          "path": [
            "BREWING",
            "MILLING"
          ],
          "path_names": [
            "Brewing",
            "Milling"
          ],
          "display_sequence": "10.10",
          "parent_node_code": "BREWING",
          "root_node_code": "BREWING",
          "depth": 1
        },
        "material_requirements": [
          {
            "material_type": "BASE_MALT",
            "material_name": "Crisp Maris Otter",
            "qty": 100,
            "uom_code": "kg",
            "basis": "per_batch",
            "requirement_code": "MILLING_CRISP_MARIS_OTTER_1",
            "requirement_name": "Crisp Maris Otter",
            "sequence": 10,
            "material_role": "grist",
            "planning": {
              "required": true,
              "reservation_mode": "planned"
            },
            "execution": {
              "action_type": "consume",
              "consumption_mode": "backflush",
              "timing": {
                "mode": "step_start"
              },
              "condition": {
                "type": "always"
              },
              "operator_confirmation_required": true
            },
            "attributes": [
              {
                "attribute_code": "GRIST_PERCENT",
                "label": "Grist percent",
                "data_type": "number",
                "value": 51.8,
                "uom_code": "%"
              }
            ],
            "material_code": "MAT_LEDGER_MALT_019"
          },
          {
            "material_type": "BASE_MALT",
            "material_name": "Weyermann Pils",
            "qty": 45,
            "uom_code": "kg",
            "basis": "per_batch",
            "requirement_code": "MILLING_WEYERMANN_PILS_2",
            "requirement_name": "Weyermann Pils",
            "sequence": 20,
            "material_role": "grist",
            "planning": {
              "required": true,
              "reservation_mode": "planned"
            },
            "execution": {
              "action_type": "consume",
              "consumption_mode": "backflush",
              "timing": {
                "mode": "step_start"
              },
              "condition": {
                "type": "always"
              },
              "operator_confirmation_required": true
            },
            "attributes": [
              {
                "attribute_code": "GRIST_PERCENT",
                "label": "Grist percent",
                "data_type": "number",
                "value": 23.3,
                "uom_code": "%"
              }
            ],
            "material_code": "MAT_LEDGER_MALT_048"
          },
          {
            "material_type": "SPECIALTY_MALT",
            "material_name": "Weyermann Munich1",
            "qty": 25,
            "uom_code": "kg",
            "basis": "per_batch",
            "requirement_code": "MILLING_WEYERMANN_MUNICH1_3",
            "requirement_name": "Weyermann Munich1",
            "sequence": 30,
            "material_role": "grist",
            "planning": {
              "required": true,
              "reservation_mode": "planned"
            },
            "execution": {
              "action_type": "consume",
              "consumption_mode": "backflush",
              "timing": {
                "mode": "step_start"
              },
              "condition": {
                "type": "always"
              },
              "operator_confirmation_required": true
            },
            "attributes": [
              {
                "attribute_code": "GRIST_PERCENT",
                "label": "Grist percent",
                "data_type": "number",
                "value": 13,
                "uom_code": "%"
              }
            ],
            "material_code": "MAT_LEDGER_MALT_046"
          },
          {
            "material_type": "SPECIALTY_MALT",
            "material_name": "Weyermann Cara amber",
            "qty": 13,
            "uom_code": "kg",
            "basis": "per_batch",
            "requirement_code": "MILLING_WEYERMANN_CARA_AMBER_4",
            "requirement_name": "Weyermann Cara amber",
            "sequence": 40,
            "material_role": "grist",
            "planning": {
              "required": true,
              "reservation_mode": "planned"
            },
            "execution": {
              "action_type": "consume",
              "consumption_mode": "backflush",
              "timing": {
                "mode": "step_start"
              },
              "condition": {
                "type": "always"
              },
              "operator_confirmation_required": true
            },
            "attributes": [
              {
                "attribute_code": "GRIST_PERCENT",
                "label": "Grist percent",
                "data_type": "number",
                "value": 6.7,
                "uom_code": "%"
              }
            ],
            "material_code": "MAT_LEDGER_MALT_037"
          },
          {
            "material_type": "SPECIALTY_MALT",
            "material_name": "Weyermann Melanoidin",
            "qty": 6,
            "uom_code": "kg",
            "basis": "per_batch",
            "requirement_code": "MILLING_WEYERMANN_MELANOIDIN_5",
            "requirement_name": "Weyermann Melanoidin",
            "sequence": 50,
            "material_role": "grist",
            "planning": {
              "required": true,
              "reservation_mode": "planned"
            },
            "execution": {
              "action_type": "consume",
              "consumption_mode": "backflush",
              "timing": {
                "mode": "step_start"
              },
              "condition": {
                "type": "always"
              },
              "operator_confirmation_required": true
            },
            "attributes": [
              {
                "attribute_code": "GRIST_PERCENT",
                "label": "Grist percent",
                "data_type": "number",
                "value": 3.1,
                "uom_code": "%"
              }
            ],
            "material_code": "MAT_LEDGER_MALT_045"
          },
          {
            "material_type": "SPECIALTY_MALT",
            "material_name": "Weyermann Acid",
            "qty": 4,
            "uom_code": "kg",
            "basis": "per_batch",
            "requirement_code": "MILLING_WEYERMANN_ACID_6",
            "requirement_name": "Weyermann Acid",
            "sequence": 60,
            "material_role": "grist",
            "planning": {
              "required": true,
              "reservation_mode": "planned"
            },
            "execution": {
              "action_type": "consume",
              "consumption_mode": "backflush",
              "timing": {
                "mode": "step_start"
              },
              "condition": {
                "type": "always"
              },
              "operator_confirmation_required": true
            },
            "attributes": [
              {
                "attribute_code": "GRIST_PERCENT",
                "label": "Grist percent",
                "data_type": "number",
                "value": 2.1,
                "uom_code": "%"
              }
            ],
            "material_code": "MAT_LEDGER_MALT_035"
          }
        ]
      },
      {
        "node_id": "b0349-mash-in",
        "step_no": 2,
        "step_code": "MASH_IN",
        "step_name": "Mash In",
        "step_type": "operation",
        "step_template_code": "STEP_MASH_IN",
        "instructions": "Mash in at 65 C.",
        "material_inputs": [
          {
            "material_type": "WATER",
            "material_name": "Mashing water",
            "qty": 659,
            "uom_code": "L",
            "basis": "per_batch",
            "material_code": "MAT_B0349_BREWING_WATER"
          },
          {
            "material_type": "PROCESS_AID",
            "material_name": "CaSO4",
            "qty": 90,
            "uom_code": "g",
            "basis": "per_batch",
            "material_code": "MAT_B0349_CASO4"
          },
          {
            "material_type": "PROCESS_AID",
            "material_name": "CaCl2",
            "qty": 120,
            "uom_code": "g",
            "basis": "per_batch",
            "material_code": "MAT_B0349_CACL2"
          },
          {
            "material_type": "PROCESS_AID",
            "material_name": "MgSO4",
            "qty": 25,
            "uom_code": "g",
            "basis": "per_batch",
            "material_code": "MAT_B0349_MGSO4"
          }
        ],
        "parameters": [
          {
            "parameter_code": "MASH_IN_TEMP",
            "target": 65,
            "uom_code": "C",
            "required": true
          },
          {
            "parameter_code": "MASH_IN_HOLD",
            "target": 0,
            "uom_code": "min",
            "required": false
          }
        ],
        "hierarchy": {
          "path": [
            "BREWING",
            "MASHING",
            "MASH_IN"
          ],
          "path_names": [
            "Brewing",
            "Mashing",
            "Mash In"
          ],
          "display_sequence": "10.20.10",
          "parent_node_code": "MASHING",
          "root_node_code": "BREWING",
          "depth": 2
        },
        "material_requirements": [
          {
            "material_type": "WATER",
            "material_name": "Mashing water",
            "qty": 659,
            "uom_code": "L",
            "basis": "per_batch",
            "requirement_code": "MASH_IN_MASHING_WATER_1",
            "requirement_name": "Mashing water",
            "sequence": 10,
            "material_role": "process_water",
            "planning": {
              "required": true,
              "reservation_mode": "planned"
            },
            "execution": {
              "action_type": "consume",
              "consumption_mode": "backflush",
              "timing": {
                "mode": "step_start"
              },
              "condition": {
                "type": "always"
              },
              "operator_confirmation_required": true
            },
            "material_code": "MAT_B0349_BREWING_WATER"
          },
          {
            "material_type": "PROCESS_AID",
            "material_name": "CaSO4",
            "qty": 90,
            "uom_code": "g",
            "basis": "per_batch",
            "requirement_code": "MASH_IN_CASO4_2",
            "requirement_name": "CaSO4",
            "sequence": 20,
            "material_role": "process_adjustment",
            "planning": {
              "required": true,
              "reservation_mode": "planned"
            },
            "execution": {
              "action_type": "consume",
              "consumption_mode": "backflush",
              "timing": {
                "mode": "step_start"
              },
              "condition": {
                "type": "always"
              },
              "operator_confirmation_required": true
            },
            "material_code": "MAT_B0349_CASO4"
          },
          {
            "material_type": "PROCESS_AID",
            "material_name": "CaCl2",
            "qty": 120,
            "uom_code": "g",
            "basis": "per_batch",
            "requirement_code": "MASH_IN_CACL2_3",
            "requirement_name": "CaCl2",
            "sequence": 30,
            "material_role": "process_adjustment",
            "planning": {
              "required": true,
              "reservation_mode": "planned"
            },
            "execution": {
              "action_type": "consume",
              "consumption_mode": "backflush",
              "timing": {
                "mode": "step_start"
              },
              "condition": {
                "type": "always"
              },
              "operator_confirmation_required": true
            },
            "material_code": "MAT_B0349_CACL2"
          },
          {
            "material_type": "PROCESS_AID",
            "material_name": "MgSO4",
            "qty": 25,
            "uom_code": "g",
            "basis": "per_batch",
            "requirement_code": "MASH_IN_MGSO4_4",
            "requirement_name": "MgSO4",
            "sequence": 40,
            "material_role": "process_adjustment",
            "planning": {
              "required": true,
              "reservation_mode": "planned"
            },
            "execution": {
              "action_type": "consume",
              "consumption_mode": "backflush",
              "timing": {
                "mode": "step_start"
              },
              "condition": {
                "type": "always"
              },
              "operator_confirmation_required": true
            },
            "material_code": "MAT_B0349_MGSO4"
          }
        ]
      },
      {
        "node_id": "b0349-saccharification-1",
        "step_no": 3,
        "step_code": "SACCHARIFICATION_1",
        "step_name": "1st Saccharification",
        "step_type": "operation",
        "step_template_code": "STEP_MASH_REST",
        "instructions": "Hold mash at 65 C for 60 min.",
        "duration_sec": 3600,
        "parameters": [
          {
            "parameter_code": "MASH_REST_TEMP",
            "target": 65,
            "uom_code": "C",
            "required": true
          },
          {
            "parameter_code": "MASH_REST_TIME",
            "target": 60,
            "uom_code": "min",
            "required": true
          }
        ],
        "hierarchy": {
          "path": [
            "BREWING",
            "MASHING",
            "SACCHARIFICATION_1"
          ],
          "path_names": [
            "Brewing",
            "Mashing",
            "1st Saccharification"
          ],
          "display_sequence": "10.20.20",
          "parent_node_code": "MASHING",
          "root_node_code": "BREWING",
          "depth": 2
        }
      },
      {
        "node_id": "b0349-saccharification-2",
        "step_no": 4,
        "step_code": "SACCHARIFICATION_2",
        "step_name": "2nd Saccharification",
        "step_type": "operation",
        "step_template_code": "STEP_MASH_REST",
        "notes": "Source recipe lists 2nd mashing row but no target value.",
        "hierarchy": {
          "path": [
            "BREWING",
            "MASHING",
            "SACCHARIFICATION_2"
          ],
          "path_names": [
            "Brewing",
            "Mashing",
            "2nd Saccharification"
          ],
          "display_sequence": "10.20.30",
          "parent_node_code": "MASHING",
          "root_node_code": "BREWING",
          "depth": 2
        }
      },
      {
        "node_id": "b0349-saccharification-3",
        "step_no": 5,
        "step_code": "SACCHARIFICATION_3",
        "step_name": "3rd Saccharification",
        "step_type": "operation",
        "step_template_code": "STEP_MASH_REST",
        "instructions": "Raise or hold mash at 72 C.",
        "parameters": [
          {
            "parameter_code": "MASH_TARGET_TEMP",
            "target": 72,
            "uom_code": "C",
            "required": true
          }
        ],
        "hierarchy": {
          "path": [
            "BREWING",
            "MASHING",
            "SACCHARIFICATION_3"
          ],
          "path_names": [
            "Brewing",
            "Mashing",
            "3rd Saccharification"
          ],
          "display_sequence": "10.20.40",
          "parent_node_code": "MASHING",
          "root_node_code": "BREWING",
          "depth": 2
        }
      },
      {
        "node_id": "b0349-mash-out",
        "step_no": 6,
        "step_code": "MASH_OUT",
        "step_name": "Mash Out",
        "step_type": "operation",
        "step_template_code": "STEP_MASH_OUT",
        "notes": "Source recipe lists Mash out but no target value.",
        "hierarchy": {
          "path": [
            "BREWING",
            "MASHING",
            "MASH_OUT"
          ],
          "path_names": [
            "Brewing",
            "Mashing",
            "Mash Out"
          ],
          "display_sequence": "10.20.50",
          "parent_node_code": "MASHING",
          "root_node_code": "BREWING",
          "depth": 2
        }
      },
      {
        "node_id": "b0349-transfer-from-mt",
        "step_no": 7,
        "step_code": "TRANSFER_FROM_MT",
        "step_name": "Transfer from MT",
        "step_type": "operation",
        "step_template_code": "STEP_LAUTER_TRANSFER",
        "material_inputs": [
          {
            "material_type": "WATER",
            "material_name": "Under LT plate water",
            "qty": 80,
            "uom_code": "L",
            "basis": "per_batch",
            "material_code": "MAT_B0349_BREWING_WATER"
          }
        ],
        "hierarchy": {
          "path": [
            "BREWING",
            "LAUTERING",
            "TRANSFER_FROM_MT"
          ],
          "path_names": [
            "Brewing",
            "Lautering",
            "Transfer from MT"
          ],
          "display_sequence": "10.30.10",
          "parent_node_code": "LAUTERING",
          "root_node_code": "BREWING",
          "depth": 2
        },
        "material_requirements": [
          {
            "material_type": "WATER",
            "material_name": "Under LT plate water",
            "qty": 80,
            "uom_code": "L",
            "basis": "per_batch",
            "requirement_code": "TRANSFER_FROM_MT_UNDER_LT_PLATE_WATER_1",
            "requirement_name": "Under LT plate water",
            "sequence": 10,
            "material_role": "process_water",
            "planning": {
              "required": true,
              "reservation_mode": "planned"
            },
            "execution": {
              "action_type": "consume",
              "consumption_mode": "backflush",
              "timing": {
                "mode": "step_start"
              },
              "condition": {
                "type": "always"
              },
              "operator_confirmation_required": true
            },
            "material_code": "MAT_B0349_BREWING_WATER"
          }
        ]
      },
      {
        "node_id": "b0349-lauter-letting-sit",
        "step_no": 8,
        "step_code": "LAUTER_LETTING_SIT",
        "step_name": "Letting sit",
        "step_type": "operation",
        "step_template_code": "STEP_LAUTER_REST",
        "hierarchy": {
          "path": [
            "BREWING",
            "LAUTERING",
            "LAUTER_LETTING_SIT"
          ],
          "path_names": [
            "Brewing",
            "Lautering",
            "Letting sit"
          ],
          "display_sequence": "10.30.20",
          "parent_node_code": "LAUTERING",
          "root_node_code": "BREWING",
          "depth": 2
        }
      },
      {
        "node_id": "b0349-circulation",
        "step_no": 9,
        "step_code": "CIRCULATION",
        "step_name": "Circulation",
        "step_type": "operation",
        "step_template_code": "STEP_VORLAUF",
        "hierarchy": {
          "path": [
            "BREWING",
            "LAUTERING",
            "CIRCULATION"
          ],
          "path_names": [
            "Brewing",
            "Lautering",
            "Circulation"
          ],
          "display_sequence": "10.30.30",
          "parent_node_code": "LAUTERING",
          "root_node_code": "BREWING",
          "depth": 2
        }
      },
      {
        "node_id": "b0349-transfer-to-kw",
        "step_no": 10,
        "step_code": "TRANSFER_TO_KW",
        "step_name": "Transfer to KW",
        "step_type": "operation",
        "step_template_code": "STEP_KETTLE_TRANSFER",
        "material_inputs": [
          {
            "material_type": "WATER",
            "material_name": "Sparge water",
            "qty": 452,
            "uom_code": "L",
            "basis": "per_batch",
            "material_code": "MAT_B0349_BREWING_WATER"
          }
        ],
        "parameters": [
          {
            "parameter_code": "FIRST_WORT_PLATO",
            "target": 18,
            "uom_code": "P",
            "required": true
          }
        ],
        "hierarchy": {
          "path": [
            "BREWING",
            "LAUTERING",
            "TRANSFER_TO_KW"
          ],
          "path_names": [
            "Brewing",
            "Lautering",
            "Transfer to KW"
          ],
          "display_sequence": "10.30.40",
          "parent_node_code": "LAUTERING",
          "root_node_code": "BREWING",
          "depth": 2
        },
        "material_requirements": [
          {
            "material_type": "WATER",
            "material_name": "Sparge water",
            "qty": 452,
            "uom_code": "L",
            "basis": "per_batch",
            "requirement_code": "TRANSFER_TO_KW_SPARGE_WATER_1",
            "requirement_name": "Sparge water",
            "sequence": 10,
            "material_role": "process_water",
            "planning": {
              "required": true,
              "reservation_mode": "planned"
            },
            "execution": {
              "action_type": "consume",
              "consumption_mode": "backflush",
              "timing": {
                "mode": "step_start"
              },
              "condition": {
                "type": "always"
              },
              "operator_confirmation_required": true
            },
            "material_code": "MAT_B0349_BREWING_WATER"
          }
        ]
      },
      {
        "node_id": "b0349-boiling",
        "step_no": 11,
        "step_code": "BOILING",
        "step_name": "Boiling",
        "step_type": "operation",
        "step_template_code": "STEP_BOIL",
        "instructions": "Boil wort for 70 min. Includes kettle hop additions and process aids from the source recipe.",
        "duration_sec": 4200,
        "material_inputs": [
          {
            "material_type": "HOP_PELLET",
            "material_name": "Centennial",
            "qty": 750,
            "uom_code": "g",
            "basis": "per_batch",
            "alpha_acid_pct": 9.7,
            "timing": "70 min",
            "material_code": "MAT_LEDGER_HOP_014"
          },
          {
            "material_type": "HOP_PELLET",
            "material_name": "Columbus",
            "qty": 300,
            "uom_code": "g",
            "basis": "per_batch",
            "alpha_acid_pct": 14.3,
            "timing": "30 min",
            "material_code": "MAT_LEDGER_HOP_019"
          },
          {
            "material_type": "PROCESS_AID",
            "material_name": "Servomyces",
            "qty": 10,
            "uom_code": "g",
            "basis": "per_batch",
            "material_code": "MAT_B0349_SERVOMYCES"
          },
          {
            "material_type": "ENZYME",
            "material_name": "ALDC",
            "qty": 45,
            "uom_code": "g",
            "basis": "per_batch",
            "material_code": "MAT_B0349_ALDC"
          }
        ],
        "parameters": [
          {
            "parameter_code": "BOIL_TIME",
            "target": 70,
            "uom_code": "min",
            "required": true
          }
        ],
        "hierarchy": {
          "path": [
            "BREWING",
            "BOILING"
          ],
          "path_names": [
            "Brewing",
            "Boiling"
          ],
          "display_sequence": "10.40",
          "parent_node_code": "BREWING",
          "root_node_code": "BREWING",
          "depth": 1
        },
        "material_requirements": [
          {
            "material_type": "HOP_PELLET",
            "material_name": "Centennial",
            "qty": 750,
            "uom_code": "g",
            "basis": "per_batch",
            "alpha_acid_pct": 9.7,
            "timing": "70 min",
            "requirement_code": "BOILING_CENTENNIAL_1",
            "requirement_name": "Centennial",
            "sequence": 10,
            "material_role": "hop_addition",
            "planning": {
              "required": true,
              "reservation_mode": "planned"
            },
            "execution": {
              "action_type": "consume",
              "consumption_mode": "backflush",
              "timing": {
                "mode": "before_step_end",
                "offset_sec": 4200,
                "source_label": "70 min"
              },
              "condition": {
                "type": "always"
              },
              "operator_confirmation_required": true
            },
            "attributes": [
              {
                "attribute_code": "ALPHA_ACID",
                "label": "Alpha acid",
                "data_type": "number",
                "value": 9.7,
                "uom_code": "%"
              }
            ],
            "material_code": "MAT_LEDGER_HOP_014"
          },
          {
            "material_type": "HOP_PELLET",
            "material_name": "Columbus",
            "qty": 300,
            "uom_code": "g",
            "basis": "per_batch",
            "alpha_acid_pct": 14.3,
            "timing": "30 min",
            "requirement_code": "BOILING_COLUMBUS_2",
            "requirement_name": "Columbus",
            "sequence": 20,
            "material_role": "hop_addition",
            "planning": {
              "required": true,
              "reservation_mode": "planned"
            },
            "execution": {
              "action_type": "consume",
              "consumption_mode": "backflush",
              "timing": {
                "mode": "before_step_end",
                "offset_sec": 1800,
                "source_label": "30 min"
              },
              "condition": {
                "type": "always"
              },
              "operator_confirmation_required": true
            },
            "attributes": [
              {
                "attribute_code": "ALPHA_ACID",
                "label": "Alpha acid",
                "data_type": "number",
                "value": 14.3,
                "uom_code": "%"
              }
            ],
            "material_code": "MAT_LEDGER_HOP_019"
          },
          {
            "material_type": "PROCESS_AID",
            "material_name": "Servomyces",
            "qty": 10,
            "uom_code": "g",
            "basis": "per_batch",
            "requirement_code": "BOILING_SERVOMYCES_3",
            "requirement_name": "Servomyces",
            "sequence": 30,
            "material_role": "process_adjustment",
            "planning": {
              "required": true,
              "reservation_mode": "planned"
            },
            "execution": {
              "action_type": "consume",
              "consumption_mode": "backflush",
              "timing": {
                "mode": "step_start"
              },
              "condition": {
                "type": "always"
              },
              "operator_confirmation_required": true
            },
            "material_code": "MAT_B0349_SERVOMYCES"
          },
          {
            "material_type": "ENZYME",
            "material_name": "ALDC",
            "qty": 45,
            "uom_code": "g",
            "basis": "per_batch",
            "requirement_code": "BOILING_ALDC_4",
            "requirement_name": "ALDC",
            "sequence": 40,
            "material_role": "process_adjustment",
            "planning": {
              "required": true,
              "reservation_mode": "planned"
            },
            "execution": {
              "action_type": "consume",
              "consumption_mode": "backflush",
              "timing": {
                "mode": "step_start"
              },
              "condition": {
                "type": "always"
              },
              "operator_confirmation_required": true
            },
            "material_code": "MAT_B0349_ALDC"
          }
        ],
        "quality_checks": [
          {
            "check_code": "PRE_BOIL_AMOUNT",
            "check_name": "Pre Boil Volume",
            "check_type": "measurement",
            "data_type": "number",
            "target": 918,
            "uom_code": "L",
            "required": true,
            "sample_timing": {
              "mode": "step_start"
            }
          },
          {
            "check_code": "PRE_BOIL_PLATO",
            "check_name": "Pre Boil Plato",
            "check_type": "measurement",
            "data_type": "number",
            "target": 13.2,
            "uom_code": "P",
            "required": true,
            "sample_timing": {
              "mode": "step_start"
            }
          },
          {
            "check_code": "POST_BOIL_AMOUNT",
            "check_name": "Post Boil Volume",
            "check_type": "measurement",
            "data_type": "number",
            "target": 810,
            "uom_code": "L",
            "required": true,
            "sample_timing": {
              "mode": "step_end"
            }
          },
          {
            "check_code": "POST_BOIL_PLATO",
            "check_name": "Post Boil Plato",
            "check_type": "measurement",
            "data_type": "number",
            "target": 15,
            "uom_code": "P",
            "required": true,
            "sample_timing": {
              "mode": "step_end"
            }
          }
        ]
      },
      {
        "node_id": "b0349-whirlpool-step",
        "step_no": 12,
        "step_code": "WHIRLPOOL",
        "step_name": "Whirlpool",
        "step_type": "operation",
        "step_template_code": "STEP_WHIRLPOOL",
        "material_inputs": [
          {
            "material_type": "HOP_PELLET",
            "material_name": "Amarillo",
            "qty": 500,
            "uom_code": "g",
            "basis": "per_batch",
            "alpha_acid_pct": 7.3,
            "timing": "78 C WP",
            "material_code": "MAT_LEDGER_HOP_006"
          },
          {
            "material_type": "HOP_PELLET",
            "material_name": "Centennial",
            "qty": 500,
            "uom_code": "g",
            "basis": "per_batch",
            "alpha_acid_pct": 9.7,
            "timing": "78 C WP",
            "material_code": "MAT_LEDGER_HOP_014"
          },
          {
            "material_type": "HOP_PELLET",
            "material_name": "Columbus",
            "qty": 500,
            "uom_code": "g",
            "basis": "per_batch",
            "alpha_acid_pct": 14.3,
            "timing": "78 C WP",
            "material_code": "MAT_LEDGER_HOP_019"
          },
          {
            "material_type": "FINING",
            "material_name": "Koppakleer",
            "qty": 45,
            "uom_code": "g",
            "basis": "per_batch",
            "material_code": "MAT_LEDGER_YEAST_037"
          }
        ],
        "parameters": [
          {
            "parameter_code": "WHIRLPOOL_TEMP",
            "target": 78,
            "uom_code": "C",
            "required": true
          }
        ],
        "hierarchy": {
          "path": [
            "BREWING",
            "WHIRLPOOL",
            "WHIRLPOOL"
          ],
          "path_names": [
            "Brewing",
            "Whirlpool",
            "Whirlpool"
          ],
          "display_sequence": "10.50.10",
          "parent_node_code": "WHIRLPOOL",
          "root_node_code": "BREWING",
          "depth": 2
        },
        "material_requirements": [
          {
            "material_type": "HOP_PELLET",
            "material_name": "Amarillo",
            "qty": 500,
            "uom_code": "g",
            "basis": "per_batch",
            "alpha_acid_pct": 7.3,
            "timing": "78 C WP",
            "requirement_code": "WHIRLPOOL_AMARILLO_1",
            "requirement_name": "Amarillo",
            "sequence": 10,
            "material_role": "hop_addition",
            "planning": {
              "required": true,
              "reservation_mode": "planned"
            },
            "execution": {
              "action_type": "consume",
              "consumption_mode": "backflush",
              "timing": {
                "mode": "manual",
                "source_label": "78 C WP"
              },
              "condition": {
                "type": "always"
              },
              "operator_confirmation_required": true
            },
            "attributes": [
              {
                "attribute_code": "ALPHA_ACID",
                "label": "Alpha acid",
                "data_type": "number",
                "value": 7.3,
                "uom_code": "%"
              }
            ],
            "material_code": "MAT_LEDGER_HOP_006"
          },
          {
            "material_type": "HOP_PELLET",
            "material_name": "Centennial",
            "qty": 500,
            "uom_code": "g",
            "basis": "per_batch",
            "alpha_acid_pct": 9.7,
            "timing": "78 C WP",
            "requirement_code": "WHIRLPOOL_CENTENNIAL_2",
            "requirement_name": "Centennial",
            "sequence": 20,
            "material_role": "hop_addition",
            "planning": {
              "required": true,
              "reservation_mode": "planned"
            },
            "execution": {
              "action_type": "consume",
              "consumption_mode": "backflush",
              "timing": {
                "mode": "manual",
                "source_label": "78 C WP"
              },
              "condition": {
                "type": "always"
              },
              "operator_confirmation_required": true
            },
            "attributes": [
              {
                "attribute_code": "ALPHA_ACID",
                "label": "Alpha acid",
                "data_type": "number",
                "value": 9.7,
                "uom_code": "%"
              }
            ],
            "material_code": "MAT_LEDGER_HOP_014"
          },
          {
            "material_type": "HOP_PELLET",
            "material_name": "Columbus",
            "qty": 500,
            "uom_code": "g",
            "basis": "per_batch",
            "alpha_acid_pct": 14.3,
            "timing": "78 C WP",
            "requirement_code": "WHIRLPOOL_COLUMBUS_3",
            "requirement_name": "Columbus",
            "sequence": 30,
            "material_role": "hop_addition",
            "planning": {
              "required": true,
              "reservation_mode": "planned"
            },
            "execution": {
              "action_type": "consume",
              "consumption_mode": "backflush",
              "timing": {
                "mode": "manual",
                "source_label": "78 C WP"
              },
              "condition": {
                "type": "always"
              },
              "operator_confirmation_required": true
            },
            "attributes": [
              {
                "attribute_code": "ALPHA_ACID",
                "label": "Alpha acid",
                "data_type": "number",
                "value": 14.3,
                "uom_code": "%"
              }
            ],
            "material_code": "MAT_LEDGER_HOP_019"
          },
          {
            "material_type": "FINING",
            "material_name": "Koppakleer",
            "qty": 45,
            "uom_code": "g",
            "basis": "per_batch",
            "requirement_code": "WHIRLPOOL_KOPPAKLEER_4",
            "requirement_name": "Koppakleer",
            "sequence": 40,
            "material_role": "process_adjustment",
            "planning": {
              "required": true,
              "reservation_mode": "planned"
            },
            "execution": {
              "action_type": "consume",
              "consumption_mode": "backflush",
              "timing": {
                "mode": "step_start"
              },
              "condition": {
                "type": "always"
              },
              "operator_confirmation_required": true
            },
            "material_code": "MAT_LEDGER_YEAST_037"
          }
        ]
      },
      {
        "node_id": "b0349-whirlpool-letting-sit",
        "step_no": 13,
        "step_code": "WHIRLPOOL_LETTING_SIT",
        "step_name": "Letting sit",
        "step_type": "operation",
        "step_template_code": "STEP_WHIRLPOOL_REST",
        "hierarchy": {
          "path": [
            "BREWING",
            "WHIRLPOOL",
            "WHIRLPOOL_LETTING_SIT"
          ],
          "path_names": [
            "Brewing",
            "Whirlpool",
            "Letting sit"
          ],
          "display_sequence": "10.50.20",
          "parent_node_code": "WHIRLPOOL",
          "root_node_code": "BREWING",
          "depth": 2
        }
      },
      {
        "node_id": "b0349-cooling",
        "step_no": 14,
        "step_code": "COOLING",
        "step_name": "Cooling",
        "step_type": "operation",
        "step_template_code": "STEP_COOLING",
        "hierarchy": {
          "path": [
            "BREWING",
            "COOLING"
          ],
          "path_names": [
            "Brewing",
            "Cooling"
          ],
          "display_sequence": "10.60",
          "parent_node_code": "BREWING",
          "root_node_code": "BREWING",
          "depth": 1
        }
      },
      {
        "node_id": "b0349-fermentation",
        "step_no": 15,
        "step_code": "FERMENTATION",
        "step_name": "Fermentation",
        "step_type": "operation",
        "step_template_code": "STEP_FERMENTATION",
        "instructions": "Fermentation memo: 20 C start; at 7 P raise to 23 C; D-check OK then cool to 5 C; DH pump 3 h.",
        "material_inputs": [
          {
            "material_type": "DRY_YEAST",
            "material_name": "LalBrew BRY-97",
            "qty": 500,
            "uom_code": "g",
            "basis": "per_batch",
            "material_code": "MAT_LEDGER_YEAST_007"
          },
          {
            "material_type": "HOP_PELLET",
            "material_name": "Amarillo",
            "qty": 1500,
            "uom_code": "g",
            "basis": "per_batch",
            "alpha_acid_pct": 7.3,
            "timing": "DH",
            "material_code": "MAT_LEDGER_HOP_006"
          },
          {
            "material_type": "HOP_PELLET",
            "material_name": "Centennial",
            "qty": 1250,
            "uom_code": "g",
            "basis": "per_batch",
            "alpha_acid_pct": 9.7,
            "timing": "DH",
            "material_code": "MAT_LEDGER_HOP_014"
          },
          {
            "material_type": "HOP_PELLET",
            "material_name": "Cascade",
            "qty": 700,
            "uom_code": "g",
            "basis": "per_batch",
            "alpha_acid_pct": 5.9,
            "timing": "DH",
            "material_code": "MAT_LEDGER_HOP_011"
          }
        ],
        "parameters": [
          {
            "parameter_code": "FERMENTATION_START_TEMP",
            "target": 20,
            "uom_code": "C",
            "required": true
          },
          {
            "parameter_code": "TEMP_RAISE_TRIGGER_PLATO",
            "target": 7,
            "uom_code": "P",
            "required": true
          },
          {
            "parameter_code": "FERMENTATION_RAISE_TEMP",
            "target": 23,
            "uom_code": "C",
            "required": true
          },
          {
            "parameter_code": "COOLING_TARGET_TEMP",
            "target": 5,
            "uom_code": "C",
            "required": true
          },
          {
            "parameter_code": "DRY_HOP_PUMP_TIME",
            "target": 3,
            "uom_code": "hour",
            "required": true
          },
          {
            "parameter_code": "GV_TARGET",
            "target": 2.8,
            "required": true
          }
        ],
        "quality_checks": [
          {
            "check_code": "QC_DCHECK",
            "check_name": "D-Check",
            "required": true,
            "expected_result": "OK"
          }
        ],
        "hierarchy": {
          "path": [
            "FERMENTATION"
          ],
          "path_names": [
            "Fermentation"
          ],
          "display_sequence": "20",
          "parent_node_code": null,
          "root_node_code": "FERMENTATION",
          "depth": 0
        },
        "material_requirements": [
          {
            "material_type": "DRY_YEAST",
            "material_name": "LalBrew BRY-97",
            "qty": 500,
            "uom_code": "g",
            "basis": "per_batch",
            "requirement_code": "FERMENTATION_LALBREW_BRY_97_1",
            "requirement_name": "LalBrew BRY-97",
            "sequence": 10,
            "material_role": "fermentation_agent",
            "planning": {
              "required": true,
              "reservation_mode": "planned"
            },
            "execution": {
              "action_type": "consume",
              "consumption_mode": "backflush",
              "timing": {
                "mode": "step_start"
              },
              "condition": {
                "type": "always"
              },
              "operator_confirmation_required": true
            },
            "material_code": "MAT_LEDGER_YEAST_007"
          },
          {
            "material_type": "HOP_PELLET",
            "material_name": "Amarillo",
            "qty": 1500,
            "uom_code": "g",
            "basis": "per_batch",
            "alpha_acid_pct": 7.3,
            "timing": "DH",
            "requirement_code": "FERMENTATION_AMARILLO_2",
            "requirement_name": "Amarillo",
            "sequence": 20,
            "material_role": "dry_hop",
            "planning": {
              "required": true,
              "reservation_mode": "planned"
            },
            "execution": {
              "action_type": "consume",
              "consumption_mode": "backflush",
              "timing": {
                "mode": "manual",
                "source_label": "DH"
              },
              "condition": {
                "type": "always"
              },
              "operator_confirmation_required": true
            },
            "attributes": [
              {
                "attribute_code": "ALPHA_ACID",
                "label": "Alpha acid",
                "data_type": "number",
                "value": 7.3,
                "uom_code": "%"
              }
            ],
            "material_code": "MAT_LEDGER_HOP_006"
          },
          {
            "material_type": "HOP_PELLET",
            "material_name": "Centennial",
            "qty": 1250,
            "uom_code": "g",
            "basis": "per_batch",
            "alpha_acid_pct": 9.7,
            "timing": "DH",
            "requirement_code": "FERMENTATION_CENTENNIAL_3",
            "requirement_name": "Centennial",
            "sequence": 30,
            "material_role": "dry_hop",
            "planning": {
              "required": true,
              "reservation_mode": "planned"
            },
            "execution": {
              "action_type": "consume",
              "consumption_mode": "backflush",
              "timing": {
                "mode": "manual",
                "source_label": "DH"
              },
              "condition": {
                "type": "always"
              },
              "operator_confirmation_required": true
            },
            "attributes": [
              {
                "attribute_code": "ALPHA_ACID",
                "label": "Alpha acid",
                "data_type": "number",
                "value": 9.7,
                "uom_code": "%"
              }
            ],
            "material_code": "MAT_LEDGER_HOP_014"
          },
          {
            "material_type": "HOP_PELLET",
            "material_name": "Cascade",
            "qty": 700,
            "uom_code": "g",
            "basis": "per_batch",
            "alpha_acid_pct": 5.9,
            "timing": "DH",
            "requirement_code": "FERMENTATION_CASCADE_4",
            "requirement_name": "Cascade",
            "sequence": 40,
            "material_role": "dry_hop",
            "planning": {
              "required": true,
              "reservation_mode": "planned"
            },
            "execution": {
              "action_type": "consume",
              "consumption_mode": "backflush",
              "timing": {
                "mode": "manual",
                "source_label": "DH"
              },
              "condition": {
                "type": "always"
              },
              "operator_confirmation_required": true
            },
            "attributes": [
              {
                "attribute_code": "ALPHA_ACID",
                "label": "Alpha acid",
                "data_type": "number",
                "value": 5.9,
                "uom_code": "%"
              }
            ],
            "material_code": "MAT_LEDGER_HOP_011"
          }
        ]
      }
    ],
    "dependencies": [
      {
        "from_node_id": "b0349-milling",
        "to_node_id": "b0349-mash-in",
        "from_node_code": "MILLING",
        "to_node_code": "MASH_IN",
        "relation_type": "finish_start"
      },
      {
        "from_node_id": "b0349-mash-in",
        "to_node_id": "b0349-saccharification-1",
        "from_node_code": "MASH_IN",
        "to_node_code": "SACCHARIFICATION_1",
        "relation_type": "finish_start"
      },
      {
        "from_node_id": "b0349-saccharification-1",
        "to_node_id": "b0349-saccharification-2",
        "from_node_code": "SACCHARIFICATION_1",
        "to_node_code": "SACCHARIFICATION_2",
        "relation_type": "finish_start"
      },
      {
        "from_node_id": "b0349-saccharification-2",
        "to_node_id": "b0349-saccharification-3",
        "from_node_code": "SACCHARIFICATION_2",
        "to_node_code": "SACCHARIFICATION_3",
        "relation_type": "finish_start"
      },
      {
        "from_node_id": "b0349-saccharification-3",
        "to_node_id": "b0349-mash-out",
        "from_node_code": "SACCHARIFICATION_3",
        "to_node_code": "MASH_OUT",
        "relation_type": "finish_start"
      },
      {
        "from_node_id": "b0349-mash-out",
        "to_node_id": "b0349-transfer-from-mt",
        "from_node_code": "MASH_OUT",
        "to_node_code": "TRANSFER_FROM_MT",
        "relation_type": "finish_start"
      },
      {
        "from_node_id": "b0349-transfer-from-mt",
        "to_node_id": "b0349-lauter-letting-sit",
        "from_node_code": "TRANSFER_FROM_MT",
        "to_node_code": "LAUTER_LETTING_SIT",
        "relation_type": "finish_start"
      },
      {
        "from_node_id": "b0349-lauter-letting-sit",
        "to_node_id": "b0349-circulation",
        "from_node_code": "LAUTER_LETTING_SIT",
        "to_node_code": "CIRCULATION",
        "relation_type": "finish_start"
      },
      {
        "from_node_id": "b0349-circulation",
        "to_node_id": "b0349-transfer-to-kw",
        "from_node_code": "CIRCULATION",
        "to_node_code": "TRANSFER_TO_KW",
        "relation_type": "finish_start"
      },
      {
        "from_node_id": "b0349-transfer-to-kw",
        "to_node_id": "b0349-boiling",
        "from_node_code": "TRANSFER_TO_KW",
        "to_node_code": "BOILING",
        "relation_type": "finish_start"
      },
      {
        "from_node_id": "b0349-boiling",
        "to_node_id": "b0349-whirlpool-step",
        "from_node_code": "BOILING",
        "to_node_code": "WHIRLPOOL",
        "relation_type": "finish_start"
      },
      {
        "from_node_id": "b0349-whirlpool-step",
        "to_node_id": "b0349-whirlpool-letting-sit",
        "from_node_code": "WHIRLPOOL",
        "to_node_code": "WHIRLPOOL_LETTING_SIT",
        "relation_type": "finish_start"
      },
      {
        "from_node_id": "b0349-whirlpool-letting-sit",
        "to_node_id": "b0349-cooling",
        "from_node_code": "WHIRLPOOL_LETTING_SIT",
        "to_node_code": "COOLING",
        "relation_type": "finish_start"
      },
      {
        "from_node_id": "b0349-cooling",
        "to_node_id": "b0349-fermentation",
        "from_node_code": "COOLING",
        "to_node_code": "FERMENTATION",
        "relation_type": "finish_start"
      }
    ]
  },
  "quality": {
    "global_checks": [
      {
        "check_code": "QC_OG",
        "check_name": "Original Gravity / Plato",
        "target": 15,
        "uom_code": "P",
        "required": true
      },
      {
        "check_code": "QC_FG",
        "check_name": "Final Gravity / Plato",
        "target": 3.1,
        "uom_code": "P",
        "required": true
      },
      {
        "check_code": "QC_ABV",
        "check_name": "ABV",
        "target": 6.4,
        "uom_code": "%",
        "required": true
      }
    ],
    "release_criteria": {
      "style": "American IPA",
      "target_ibu": 30,
      "target_srm": 8,
      "target_gv": 2.8
    },
    "target_metrics": [
      {
        "metric_code": "FIRST_WORT",
        "label": "1st wort",
        "identity_locked": true,
        "data_type": "number",
        "target": 18,
        "uom_code": "P",
        "required": true
      },
      {
        "metric_code": "OG",
        "label": "Original gravity",
        "identity_locked": true,
        "data_type": "number",
        "target": 15,
        "uom_code": "P",
        "required": true
      },
      {
        "metric_code": "FG",
        "label": "Final gravity",
        "identity_locked": true,
        "data_type": "number",
        "target": 3.1,
        "uom_code": "P",
        "required": true
      },
      {
        "metric_code": "SRM",
        "label": "Color",
        "identity_locked": true,
        "data_type": "number",
        "target": 8,
        "uom_code": "SRM",
        "required": true
      },
      {
        "metric_code": "IBU",
        "label": "Bitterness",
        "identity_locked": true,
        "data_type": "number",
        "target": 30,
        "uom_code": "IBU",
        "required": true
      },
      {
        "metric_code": "ABV",
        "label": "Alcohol by volume",
        "identity_locked": true,
        "data_type": "number",
        "target": 6.4,
        "uom_code": "%",
        "required": true
      },
      {
        "metric_code": "GV",
        "label": "GV",
        "identity_locked": true,
        "data_type": "number",
        "target": 2.8,
        "required": true
      },
      {
        "metric_code": "MALT_WATER_RATIO",
        "label": "Malt : Water",
        "identity_locked": true,
        "data_type": "number",
        "target": 3,
        "uom_code": "L/kg",
        "required": true
      }
    ]
  },
  "documents": [
    {
      "document_type": "source_recipe_pdf",
      "title": "製造レシピ - B0349.pdf",
      "notes": "Uploaded recipe PDF used to create this seed."
    }
  ],
  "extensions": {
    "source_extract": {
      "malt_total_kg": 193,
      "hop_total_g": 6000,
      "pre_boil_amount_l": 918,
      "post_boil_amount_l": 810,
      "pre_boil_plato": 13.2,
      "post_boil_plato": 15,
      "fermentation_memo": [
        "20 C fermentation start",
        "7 P -> 23 C",
        "D-check OK -> 5 C",
        "DH pump 3 h"
      ],
      "zero_adjustment_rows": {
        "Ca(OH)2_g": 0,
        "NaHCO3_g": 0,
        "CaCO3_g": 0,
        "YeastLife O_g": 0
      }
    }
  }
}
$json$::jsonb;

  WITH RECURSIVE walk(value) AS (
    SELECT v_recipe_body
    UNION ALL
    SELECT child.value
      FROM walk
      CROSS JOIN LATERAL (
        SELECT array_child.value
          FROM jsonb_array_elements(
            CASE WHEN jsonb_typeof(walk.value) = 'array' THEN walk.value ELSE '[]'::jsonb END
          ) AS array_child(value)
        UNION ALL
        SELECT object_child.value
          FROM jsonb_each(
            CASE WHEN jsonb_typeof(walk.value) = 'object' THEN walk.value ELSE '{}'::jsonb END
          ) AS object_child(key, value)
      ) AS child(value)
  ),
  material_codes AS (
    SELECT DISTINCT nullif(btrim(value ->> 'material_code'), '') AS material_code
      FROM walk
     WHERE jsonb_typeof(value) = 'object'
       AND value ? 'material_code'
       AND nullif(btrim(value ->> 'material_code'), '') IS NOT NULL
  )
  SELECT string_agg(material_codes.material_code, ', ' ORDER BY material_codes.material_code)
    INTO v_missing_material_refs
    FROM material_codes
    LEFT JOIN mes.mst_material material
      ON material.tenant_id = v_tenant
     AND material.material_code = material_codes.material_code
   WHERE material.id IS NULL;

  IF v_missing_material_refs IS NOT NULL THEN
    RAISE EXCEPTION 'B0349 recipe material_code values are missing from mes.mst_material: %', v_missing_material_refs;
  END IF;

  WITH RECURSIVE walk(value) AS (
    SELECT v_recipe_body
    UNION ALL
    SELECT child.value
      FROM walk
      CROSS JOIN LATERAL (
        SELECT array_child.value
          FROM jsonb_array_elements(
            CASE WHEN jsonb_typeof(walk.value) = 'array' THEN walk.value ELSE '[]'::jsonb END
          ) AS array_child(value)
        UNION ALL
        SELECT object_child.value
          FROM jsonb_each(
            CASE WHEN jsonb_typeof(walk.value) = 'object' THEN walk.value ELSE '{}'::jsonb END
          ) AS object_child(key, value)
      ) AS child(value)
  ),
  material_codes AS (
    SELECT DISTINCT nullif(btrim(value ->> 'material_code'), '') AS material_code
      FROM walk
     WHERE jsonb_typeof(value) = 'object'
       AND value ? 'material_code'
       AND nullif(btrim(value ->> 'material_code'), '') IS NOT NULL
  ),
  material_refs AS (
    SELECT jsonb_agg(
             jsonb_build_object(
               'material_code', material.material_code,
               'material_id', material.id,
               'material_name', material.material_name,
               'material_type_id', material.material_type_id,
               'status', material.status
             )
             ORDER BY material.material_code
           ) AS refs
      FROM material_codes
      JOIN mes.mst_material material
        ON material.tenant_id = v_tenant
       AND material.material_code = material_codes.material_code
  )
  SELECT jsonb_build_object(
           'source', '製造レシピ - B0349.pdf',
           'recipe_code', 'B0349',
           'recipe_name', 'Highly Lively IPA #10',
           'material_reference_policy', 'recipe material_code values resolved to mes.mst_material.id during seed execution',
           'materials', coalesce((SELECT refs FROM material_refs), '[]'::jsonb)
         )
    INTO v_resolved_reference_json;

  INSERT INTO mes.mst_recipe (
    tenant_id,
    recipe_code,
    recipe_name,
    recipe_category,
    industry_type,
    status,
    current_version_id
  )
  VALUES (
    v_tenant,
    'RCP_B0349_HIGHLY_LIVELY_IPA_10',
    'Highly Lively IPA #10',
    'beer',
    'craft_beer',
    'active',
    NULL
  )
  ON CONFLICT (tenant_id, recipe_code)
  DO UPDATE SET
    recipe_name = EXCLUDED.recipe_name,
    recipe_category = EXCLUDED.recipe_category,
    industry_type = EXCLUDED.industry_type,
    status = EXCLUDED.status,
    updated_at = now()
  RETURNING id INTO v_recipe_id;

  INSERT INTO mes.mst_recipe_version (
    tenant_id,
    recipe_id,
    version_no,
    version_label,
    recipe_body_json,
    resolved_reference_json,
    schema_code,
    template_code,
    status,
    effective_from,
    effective_to,
    change_summary,
    approved_at,
    approved_by
  )
  VALUES (
    v_tenant,
    v_recipe_id,
    1,
    'B0349 v1.0',
    v_recipe_body,
    v_resolved_reference_json,
    'recipe_body_v2',
    'craft_beer_b0349',
    'approved',
    now(),
    NULL,
    'Seeded from uploaded B0349 recipe PDF.',
    now(),
    NULL
  )
  ON CONFLICT (tenant_id, recipe_id, version_no)
  DO UPDATE SET
    version_label = EXCLUDED.version_label,
    recipe_body_json = EXCLUDED.recipe_body_json,
    resolved_reference_json = EXCLUDED.resolved_reference_json,
    schema_code = EXCLUDED.schema_code,
    template_code = EXCLUDED.template_code,
    status = EXCLUDED.status,
    effective_from = EXCLUDED.effective_from,
    effective_to = EXCLUDED.effective_to,
    change_summary = EXCLUDED.change_summary,
    approved_at = EXCLUDED.approved_at,
    approved_by = EXCLUDED.approved_by,
    updated_at = now()
  RETURNING id INTO v_recipe_version_id;

  UPDATE mes.mst_recipe
     SET current_version_id = v_recipe_version_id,
         updated_at = now()
   WHERE id = v_recipe_id
     AND tenant_id = v_tenant;

  RAISE NOTICE 'Seeded recipe % version % for tenant %',
    'RCP_B0349_HIGHLY_LIVELY_IPA_10',
    v_recipe_version_id,
    v_tenant;
END;
$seed$;
