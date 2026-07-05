-- Material master seed generated from 原材料受払簿.xlsx.
--
-- Source sheets:
--   - Malt
--   - Hop
--   - Yeast
--
-- Usage:
--   select set_config('app.seed_tenant_id', '<tenant-uuid>', false);
--   \i DB/dml/mes/mst_material_from_raw_material_ledger.sql
--
-- Behavior:
--   - Inserts or updates mes.mst_material only.
--   - Does not create receipt/issue inventory movement rows.
--   - Stores ledger source context and summary quantities in meta_json.
--
-- Assumptions:
--   - public.industry contains an active row with code = 'CRAFT_BEER'
--   - public.mst_uom contains kg
--   - public.type_def contains craft-beer material_type rows seeded by
--     DB/dml/mes/craft_beer_material_equipment_master_seed.sql

DO $seed$
DECLARE
  v_tenant uuid := COALESCE(
    NULLIF(current_setting('app.seed_tenant_id', true), '')::uuid,
    app_current_tenant_id(),
    '2a231822-aa8d-452a-aa5f-9f5e4293cdaa'::uuid
  );
  v_industry_id uuid;
  v_uom_kg uuid;
  v_missing_types text;
  v_upserted integer;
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

  SELECT id INTO v_uom_kg
    FROM public.mst_uom
   WHERE code = 'kg'
     AND (tenant_id = v_tenant OR tenant_id IS NULL)
   ORDER BY CASE WHEN tenant_id = v_tenant THEN 0 ELSE 1 END
   LIMIT 1;

  IF v_uom_kg IS NULL THEN
    RAISE EXCEPTION 'Required UOM row kg is missing.';
  END IF;

  DROP TABLE IF EXISTS pg_temp.source_material_ledger;

  CREATE TEMP TABLE source_material_ledger ON COMMIT DROP AS
  SELECT *
    FROM (
      VALUES
        ('MAT_LEDGER_MALT_006', 'BESTMALZ Red X', 'MALT', 'Malt', 6, 250::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_MALT_007', '(CMC) Flaked Wheat', 'ADJUNCT', 'Malt', 7, 430::numeric, 135::numeric, 116.5::numeric),
        ('MAT_LEDGER_MALT_008', '(CMC) Superior Quick Oats', 'ADJUNCT', 'Malt', 8, 400::numeric, 67.5::numeric, 49.5::numeric),
        ('MAT_LEDGER_MALT_009', 'Crisp Amber', 'MALT', 'Malt', 9, 275::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_MALT_010', 'Crisp Best ale', 'MALT', 'Malt', 10, 275::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_MALT_011', 'Crisp Black Malt', 'MALT', 'Malt', 11, 316::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_MALT_012', 'Crisp Brown', 'MALT', 'Malt', 12, 275::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_MALT_013', 'Crisp Cara Malt (10-14)', 'MALT', 'Malt', 13, 275::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_MALT_014', 'Crisp Chocolate Malt', 'MALT', 'Malt', 14, 285::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_MALT_015', 'Crisp Crystal 150', 'MALT', 'Malt', 15, 275::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_MALT_016', 'Crisp Dextrin Malt', 'MALT', 'Malt', 16, 275::numeric, 0::numeric, 5.3::numeric),
        ('MAT_LEDGER_MALT_017', 'Crisp Extra Pale', 'MALT', 'Malt', 17, 275::numeric, 350::numeric, 269::numeric),
        ('MAT_LEDGER_MALT_018', 'Crisp Flaked Oats', 'ADJUNCT', 'Malt', 18, 300::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_MALT_019', 'Crisp Maris Otter', 'MALT', 'Malt', 19, 242::numeric, 75::numeric, 0::numeric),
        ('MAT_LEDGER_MALT_020', 'Crisp Naked Oat Malt', 'MALT', 'Malt', 20, 355::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_MALT_021', 'Crisp Pilsen', 'MALT', 'Malt', 21, 235::numeric, 275::numeric, 200::numeric),
        ('MAT_LEDGER_MALT_022', 'Crisp Roated Barley', 'MALT', 'Malt', 22, 310::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_MALT_023', 'Great Western Premium 2-row', 'MALT', 'Malt', 23, 280::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_MALT_024', 'Ireks Crystal Ebony(140-160)', 'MALT', 'Malt', 24, 277::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_MALT_025', 'Ireks Crystal Oak', 'MALT', 'Malt', 25, NULL::numeric, 25::numeric, 19::numeric),
        ('MAT_LEDGER_MALT_026', 'Ireks Spelt', 'MALT', 'Malt', 26, 261::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_MALT_027', 'Ireks Wheat Malt Black', 'MALT', 'Malt', 27, 261::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_MALT_028', 'Rahr OIO Rolled Oats', 'ADJUNCT', 'Malt', 28, 330::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_MALT_029', 'Rahr Pale Ale', 'MALT', 'Malt', 29, 235::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_MALT_030', 'Rahr Pils', 'MALT', 'Malt', 30, 235::numeric, 275::numeric, 275::numeric),
        ('MAT_LEDGER_MALT_031', 'Rahr Premium Pils', 'MALT', 'Malt', 31, 235::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_MALT_032', 'Simposons Crystal Extra Dark', 'MALT', 'Malt', 32, 308.8::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_MALT_033', 'Simpsons Crystal T50', 'MALT', 'Malt', 33, 295.6::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_MALT_034', 'Simpsons Finest Pale Ale Maris Otter', 'MALT', 'Malt', 34, 305.6::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_MALT_035', 'Weyermann Acidulated', 'MALT', 'Malt', 35, 275::numeric, 125::numeric, 73::numeric),
        ('MAT_LEDGER_MALT_036', 'Weyermann Beech Smoked Barley Malt', 'MALT', 'Malt', 36, 275::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_MALT_037', 'Weyermann Cara Amber', 'MALT', 'Malt', 37, 235::numeric, 25::numeric, 0::numeric),
        ('MAT_LEDGER_MALT_038', 'Weyermann Cara Munich 1', 'MALT', 'Malt', 38, 275::numeric, 0::numeric, 2::numeric),
        ('MAT_LEDGER_MALT_039', 'Weyermann Cara Munich 2', 'MALT', 'Malt', 39, 275::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_MALT_040', 'Weyermann Caraaroma', 'MALT', 'Malt', 40, 275::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_MALT_041', 'Weyermann Carafa Special Type3', 'MALT', 'Malt', 41, 290::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_MALT_042', 'Weyermann Carafa Type1', 'MALT', 'Malt', 42, 285::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_MALT_043', 'Weyermann Cara Pils', 'MALT', 'Malt', 43, 275::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_MALT_044', 'Weyermann Cara Red', 'MALT', 'Malt', 44, 0::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_MALT_045', 'Weyermann Melanoidin', 'MALT', 'Malt', 45, 275::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_MALT_046', 'Weyermann Munich 1', 'MALT', 'Malt', 46, 245::numeric, 50::numeric, 0::numeric),
        ('MAT_LEDGER_MALT_047', 'Weyermann Munich 2', 'MALT', 'Malt', 47, 245::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_MALT_048', 'Weyermann Pils', 'MALT', 'Malt', 48, 235::numeric, 575::numeric, 805::numeric),
        ('MAT_LEDGER_MALT_049', 'Weyermann Premium Pils', 'MALT', 'Malt', 49, 225::numeric, 450::numeric, 250::numeric),
        ('MAT_LEDGER_MALT_050', 'Weyermann Rye Malt', 'MALT', 'Malt', 50, 225::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_MALT_051', 'Weyermann Vienna Malt', 'MALT', 'Malt', 51, 253::numeric, 25::numeric, 12::numeric),
        ('MAT_LEDGER_MALT_052', 'Weyermann Wheat Malt', 'MALT', 'Malt', 52, 235::numeric, 50::numeric, 71::numeric),
        ('MAT_LEDGER_MALT_053', 'ブドウ糖', 'ADJUNCT', 'Malt', 53, 225::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_MALT_054', '乳糖', 'ADJUNCT', 'Malt', 54, 300::numeric, 25::numeric, 23::numeric),
        ('MAT_LEDGER_MALT_055', '米', 'ADJUNCT', 'Malt', 55, 100::numeric, 60::numeric, 60::numeric),
        ('MAT_LEDGER_MALT_056', '精白小麦', 'ADJUNCT', 'Malt', 56, 227::numeric, 90::numeric, 103.5::numeric),
        ('MAT_LEDGER_MALT_057', '和三盆', 'ADJUNCT', 'Malt', 57, 3024::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_HOP_006', 'Amarillo', 'HOPS', 'Hop', 6, 6250::numeric, 5::numeric, 0::numeric),
        ('MAT_LEDGER_HOP_007', 'Amarillo(Lupulinator)', 'HOPS', 'Hop', 7, 5500::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_HOP_008', 'Aramis', 'HOPS', 'Hop', 8, 3500::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_HOP_009', 'Barbe Rouge', 'HOPS', 'Hop', 9, 3800::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_HOP_010', 'Callista(Lupulinator)', 'HOPS', 'Hop', 10, 3100::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_HOP_011', 'Cascade', 'HOPS', 'Hop', 11, 4250::numeric, 5::numeric, 1::numeric),
        ('MAT_LEDGER_HOP_012', 'Cashmere', 'HOPS', 'Hop', 12, 5250::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_HOP_013', 'Cashmere CGX', 'HOPS', 'Hop', 13, 9900::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_HOP_014', 'Centennial', 'HOPS', 'Hop', 14, 5250::numeric, 15::numeric, 6::numeric),
        ('MAT_LEDGER_HOP_015', 'Chinook', 'HOPS', 'Hop', 15, 3220::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_HOP_016', 'Citra Cryo', 'HOPS', 'Hop', 16, 14000::numeric, 5::numeric, 2.25::numeric),
        ('MAT_LEDGER_HOP_017', 'Citra', 'HOPS', 'Hop', 17, 6250::numeric, 0::numeric, 2::numeric),
        ('MAT_LEDGER_HOP_018', 'Columbus Cryo', 'HOPS', 'Hop', 18, 8250::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_HOP_019', 'Columbus', 'HOPS', 'Hop', 19, 4250::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_HOP_020', 'Comet', 'HOPS', 'Hop', 20, 3620::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_HOP_021', 'Crystal', 'HOPS', 'Hop', 21, 3620::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_HOP_022', 'Diamant', 'HOPS', 'Hop', 22, 4100::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_HOP_023', 'El Dorado', 'HOPS', 'Hop', 23, 5250::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_HOP_024', 'EKG(Kent Golding)', 'HOPS', 'Hop', 24, 3600::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_HOP_025', 'Equanot', 'HOPS', 'Hop', 25, 5000::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_HOP_026', 'Galaxy', 'HOPS', 'Hop', 26, 5500::numeric, 5::numeric, 5.1::numeric),
        ('MAT_LEDGER_HOP_027', 'Hallertau Blanc', 'HOPS', 'Hop', 27, 2500::numeric, 5::numeric, 3::numeric),
        ('MAT_LEDGER_HOP_028', 'HBC586', 'HOPS', 'Hop', 28, 2500::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_HOP_029', 'HHA(ミッテルフリュー)', 'HOPS', 'Hop', 29, 2500::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_HOP_030', 'HHE (ヘルスブルッカー)', 'HOPS', 'Hop', 30, 2800::numeric, 5::numeric, 3.9::numeric),
        ('MAT_LEDGER_HOP_031', 'HHT (トラディショナル)', 'HOPS', 'Hop', 31, 2800::numeric, 0::numeric, 1.2::numeric),
        ('MAT_LEDGER_HOP_032', 'Idaho7', 'HOPS', 'Hop', 32, 4360::numeric, 0::numeric, 2.45::numeric),
        ('MAT_LEDGER_HOP_033', 'Kohatu', 'HOPS', 'Hop', 33, 5700::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_HOP_034', 'Loral', 'HOPS', 'Hop', 34, 4750::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_HOP_035', 'Lorien', 'HOPS', 'Hop', 35, 4300::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_HOP_036', 'Lotus', 'HOPS', 'Hop', 36, 5750::numeric, 10::numeric, 0.4::numeric),
        ('MAT_LEDGER_HOP_037', 'Luminosa', 'HOPS', 'Hop', 37, 4980::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_HOP_038', 'Magnum', 'HOPS', 'Hop', 38, 3500::numeric, 0::numeric, 1.3::numeric),
        ('MAT_LEDGER_HOP_039', 'Mandarina Bavaria(Lupulinator)', 'HOPS', 'Hop', 39, 5700::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_HOP_040', 'Meridian', 'HOPS', 'Hop', 40, 4000::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_HOP_041', 'Meridian(日ノ丸)', 'HOPS', 'Hop', 41, 4000::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_HOP_042', 'Merkur', 'HOPS', 'Hop', 42, 3520::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_HOP_043', 'Mistral', 'HOPS', 'Hop', 43, 4000::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_HOP_044', 'Monroe', 'HOPS', 'Hop', 44, 4200::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_HOP_045', 'Mosaic', 'HOPS', 'Hop', 45, 6250::numeric, 10::numeric, 8.5::numeric),
        ('MAT_LEDGER_HOP_046', 'Mosaic Cryo', 'HOPS', 'Hop', 46, 13500::numeric, 0::numeric, 0.95::numeric),
        ('MAT_LEDGER_HOP_047', 'Motueka CGX', 'HOPS', 'Hop', 47, 13990::numeric, 0::numeric, 0.75::numeric),
        ('MAT_LEDGER_HOP_048', 'Nugget', 'HOPS', 'Hop', 48, 0::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_HOP_049', 'Nactaron', 'HOPS', 'Hop', 49, 0::numeric, 0::numeric, 1::numeric),
        ('MAT_LEDGER_HOP_050', 'Nelson Sauvin', 'HOPS', 'Hop', 50, 6140::numeric, 5::numeric, 1.6::numeric),
        ('MAT_LEDGER_HOP_051', 'Pacific Jade', 'HOPS', 'Hop', 51, 0::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_HOP_052', 'Pacific Sunrise', 'HOPS', 'Hop', 52, 4980::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_HOP_053', 'Pacifica', 'HOPS', 'Hop', 53, 4000::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_HOP_054', 'Riwaka', 'HOPS', 'Hop', 54, 0::numeric, 5::numeric, 3::numeric),
        ('MAT_LEDGER_HOP_055', 'Riwaka CGX', 'HOPS', 'Hop', 55, 14890::numeric, 0::numeric, 3::numeric),
        ('MAT_LEDGER_HOP_056', 'Saaz', 'HOPS', 'Hop', 56, 4100::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_HOP_057', 'Sabro', 'HOPS', 'Hop', 57, 4800::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_HOP_058', 'Saphir', 'HOPS', 'Hop', 58, 3900::numeric, 0::numeric, 1.5::numeric),
        ('MAT_LEDGER_HOP_059', 'Simcoe', 'HOPS', 'Hop', 59, 4800::numeric, 10::numeric, 7.5::numeric),
        ('MAT_LEDGER_HOP_060', 'Spalter', 'HOPS', 'Hop', 60, 3570::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_HOP_061', 'Strata', 'HOPS', 'Hop', 61, 4160::numeric, 0::numeric, 4::numeric),
        ('MAT_LEDGER_HOP_062', 'Strata CGX', 'HOPS', 'Hop', 62, 10900::numeric, 5::numeric, 0.5::numeric),
        ('MAT_LEDGER_HOP_063', 'Superdelic', 'HOPS', 'Hop', 63, 0::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_HOP_064', 'Talus', 'HOPS', 'Hop', 64, 0::numeric, 0::numeric, 0.6::numeric),
        ('MAT_LEDGER_HOP_065', 'Talus Cryo', 'HOPS', 'Hop', 65, 13000::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_HOP_066', 'Triskel', 'HOPS', 'Hop', 66, 3500::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_HOP_067', 'Triumph', 'HOPS', 'Hop', 67, 4670::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_HOP_068', 'Vic Secret #2020', 'HOPS', 'Hop', 68, 4000::numeric, 0::numeric, 0.5::numeric),
        ('MAT_LEDGER_HOP_069', 'Vic Secret #2020（日ノ丸）', 'HOPS', 'Hop', 69, 4000::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_HOP_070', 'Vista', 'HOPS', 'Hop', 70, 6430::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_HOP_071', 'Wai-iti', 'HOPS', 'Hop', 71, 6430::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_HOP_072', 'Wakatu', 'HOPS', 'Hop', 72, 3000::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_HOP_073', 'オレンジピール', 'ADJUNCT', 'Hop', 73, 6800::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_HOP_074', '山椒', 'ADJUNCT', 'Hop', 74, NULL::numeric, 0::numeric, 2::numeric),
        ('MAT_LEDGER_HOP_075', 'コリアンダー', 'ADJUNCT', 'Hop', 75, NULL::numeric, 0.2::numeric, 0.2::numeric),
        ('MAT_LEDGER_HOP_076', 'カラカラオレンジピューレ', 'ADJUNCT', 'Hop', 76, NULL::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_HOP_077', 'レモン果汁', 'ADJUNCT', 'Hop', 77, NULL::numeric, 30::numeric, 30::numeric),
        ('MAT_LEDGER_HOP_078', 'パイナップルピューレ', 'ADJUNCT', 'Hop', 78, NULL::numeric, 38::numeric, 38::numeric),
        ('MAT_LEDGER_HOP_080', 'INCOGNITO Citra', 'HOPS', 'Hop', 80, 40000::numeric, 0::numeric, 0.5::numeric),
        ('MAT_LEDGER_YEAST_006', 'Lallemand Belle Saison', 'YEAST', 'Yeast', 6, 31000::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_YEAST_007', 'Lallemand BRY97', 'YEAST', 'Yeast', 7, 28000::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_YEAST_008', 'Lallemand Diamond', 'YEAST', 'Yeast', 8, 39000::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_YEAST_009', 'Lallemand Farmhouse', 'YEAST', 'Yeast', 9, 42000::numeric, 1::numeric, 2::numeric),
        ('MAT_LEDGER_YEAST_010', 'Lallemand KOLSCH', 'YEAST', 'Yeast', 10, 44000::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_YEAST_011', 'Lallemand Kveik', 'YEAST', 'Yeast', 11, NULL::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_YEAST_012', 'Lallemand NewEngland', 'YEAST', 'Yeast', 12, 44000::numeric, 1.5::numeric, 1.2::numeric),
        ('MAT_LEDGER_YEAST_013', 'Lallemand NOVA LAGER', 'YEAST', 'Yeast', 13, 55000::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_YEAST_014', 'Lallemand PhillySour', 'YEAST', 'Yeast', 14, 42000::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_YEAST_015', 'Lallemand Verdant IPA', 'YEAST', 'Yeast', 15, 40000::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_YEAST_016', 'Lallemand VOSS', 'YEAST', 'Yeast', 16, 40000::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_YEAST_017', 'Lallemand LONDON', 'YEAST', 'Yeast', 17, 38000::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_YEAST_018', 'Lallemand Windsor', 'YEAST', 'Yeast', 18, 32000::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_YEAST_019', 'Lallemand WIT', 'YEAST', 'Yeast', 19, 20000::numeric, 1::numeric, 1::numeric),
        ('MAT_LEDGER_YEAST_020', 'Lallemand HelveticusPitch', 'YEAST', 'Yeast', 20, 16000::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_YEAST_021', 'SafAle K-97', 'YEAST', 'Yeast', 21, 16000::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_YEAST_022', 'SafAle S-04', 'YEAST', 'Yeast', 22, 17000::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_YEAST_023', 'SafAle US-05', 'YEAST', 'Yeast', 23, NULL::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_YEAST_024', 'SafAle W-68', 'YEAST', 'Yeast', 24, NULL::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_YEAST_025', 'SafAle WB-06', 'YEAST', 'Yeast', 25, 19000::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_YEAST_026', 'SafLager S-189', 'YEAST', 'Yeast', 26, 21000::numeric, 1::numeric, 1::numeric),
        ('MAT_LEDGER_YEAST_027', 'SafLager S-23', 'YEAST', 'Yeast', 27, NULL::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_YEAST_028', 'SafLager W-34/70', 'YEAST', 'Yeast', 28, 21000::numeric, 3::numeric, 2::numeric),
        ('MAT_LEDGER_YEAST_029', 'SafAle S-33', 'YEAST', 'Yeast', 29, NULL::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_YEAST_030', 'Saf Sour LP652 (L. plantarum)', 'YEAST', 'Yeast', 30, 120000::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_YEAST_031', 'FERMOALE AY4', 'YEAST', 'Yeast', 31, 20000::numeric, 1::numeric, 1::numeric),
        ('MAT_LEDGER_YEAST_032', 'FERMOALE New-E', 'YEAST', 'Yeast', 32, 22000::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_YEAST_033', 'FERMOBREW ACID', 'YEAST', 'Yeast', 33, 32000::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_YEAST_034', 'FERMOLAGER W', 'YEAST', 'Yeast', 34, 21000::numeric, 0::numeric, 0::numeric),
        ('MAT_LEDGER_YEAST_036', 'YeastLife O', 'PROCESS_AID', 'Yeast', 36, NULL::numeric, 0::numeric, 0.5::numeric),
        ('MAT_LEDGER_YEAST_037', 'Koppakleer', 'FINING', 'Yeast', 37, 14000::numeric, 0::numeric, 0::numeric)
    ) AS v(
      material_code,
      material_name,
      material_type_code,
      source_sheet,
      source_row,
      unit_price_jpy_per_kg,
      ledger_received_qty_kg,
      ledger_issued_qty_kg
    );

  WITH type_candidates AS (
    SELECT *
      FROM (
        VALUES
          ('MALT', ARRAY['MALT', 'BASE_MALT', 'RAW_MATERIAL']),
          ('HOPS', ARRAY['HOPS', 'HOP_PELLET', 'RAW_MATERIAL']),
          ('YEAST', ARRAY['YEAST', 'DRY_YEAST', 'RAW_MATERIAL']),
          ('ADJUNCT', ARRAY['ADJUNCT', 'RAW_MATERIAL']),
          ('PROCESS_AID', ARRAY['PROCESS_AID', 'RAW_MATERIAL']),
          ('FINING', ARRAY['FINING', 'PROCESS_AID', 'RAW_MATERIAL'])
      ) AS c(material_type_code, candidate_codes)
  ),
  resolved AS (
    SELECT
      source.material_type_code,
      source.material_code,
      type_def.type_id
    FROM source_material_ledger source
    JOIN type_candidates candidate
      ON candidate.material_type_code = source.material_type_code
    LEFT JOIN LATERAL (
      SELECT type_id
        FROM public.type_def type_def
       WHERE type_def.tenant_id = v_tenant
         AND type_def.domain = 'material_type'
         AND type_def.industry_id = v_industry_id
         AND type_def.code = ANY(candidate.candidate_codes)
       ORDER BY array_position(candidate.candidate_codes, type_def.code), type_def.created_at
       LIMIT 1
    ) type_def ON true
  )
  SELECT string_agg(DISTINCT material_type_code, ', ' ORDER BY material_type_code)
    INTO v_missing_types
    FROM resolved
   WHERE type_id IS NULL;

  IF v_missing_types IS NOT NULL THEN
    RAISE EXCEPTION 'Required craft-beer material_type rows are missing for type code(s): %. Run craft_beer_material_equipment_master_seed.sql first.', v_missing_types;
  END IF;

  WITH type_candidates AS (
    SELECT *
      FROM (
        VALUES
          ('MALT', ARRAY['MALT', 'BASE_MALT', 'RAW_MATERIAL']),
          ('HOPS', ARRAY['HOPS', 'HOP_PELLET', 'RAW_MATERIAL']),
          ('YEAST', ARRAY['YEAST', 'DRY_YEAST', 'RAW_MATERIAL']),
          ('ADJUNCT', ARRAY['ADJUNCT', 'RAW_MATERIAL']),
          ('PROCESS_AID', ARRAY['PROCESS_AID', 'RAW_MATERIAL']),
          ('FINING', ARRAY['FINING', 'PROCESS_AID', 'RAW_MATERIAL'])
      ) AS c(material_type_code, candidate_codes)
  ),
  resolved AS (
    SELECT
      source.*,
      type_def.type_id AS material_type_id
    FROM source_material_ledger source
    JOIN type_candidates candidate
      ON candidate.material_type_code = source.material_type_code
    LEFT JOIN LATERAL (
      SELECT type_id
        FROM public.type_def type_def
       WHERE type_def.tenant_id = v_tenant
         AND type_def.domain = 'material_type'
         AND type_def.industry_id = v_industry_id
         AND type_def.code = ANY(candidate.candidate_codes)
       ORDER BY array_position(candidate.candidate_codes, type_def.code), type_def.created_at
       LIMIT 1
    ) type_def ON true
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
    v_uom_kg,
    'raw_material',
    true,
    true,
    jsonb_strip_nulls(jsonb_build_object(
      'material_key', material_code,
      'source', 'raw_material_ledger',
      'source_workbook', '原材料受払簿.xlsx',
      'source_sheet', source_sheet,
      'source_row', source_row,
      'ledger_month', '2024-08-01',
      'ledger_group', source_sheet,
      'ledger_material_type_code', material_type_code,
      'unit_price_jpy_per_kg', unit_price_jpy_per_kg,
      'ledger_received_qty_kg', ledger_received_qty_kg,
      'ledger_issued_qty_kg', ledger_issued_qty_kg
    )),
    'active'
  FROM resolved
  ON CONFLICT (tenant_id, material_code)
  DO UPDATE SET
    material_name = EXCLUDED.material_name,
    material_type_id = EXCLUDED.material_type_id,
    base_uom_id = EXCLUDED.base_uom_id,
    material_category = EXCLUDED.material_category,
    is_batch_managed = EXCLUDED.is_batch_managed,
    is_lot_managed = EXCLUDED.is_lot_managed,
    meta_json = EXCLUDED.meta_json,
    status = EXCLUDED.status,
    updated_at = now();

  GET DIAGNOSTICS v_upserted = ROW_COUNT;
  RAISE NOTICE 'Raw material ledger material seed upserted % row(s) for tenant %.', v_upserted, v_tenant;
END;
$seed$;
