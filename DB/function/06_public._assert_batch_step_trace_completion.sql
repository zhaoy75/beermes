create or replace function public._assert_batch_step_trace_completion(
  p_snapshot_json jsonb,
  p_planned_params jsonb,
  p_actual_params jsonb
)
returns void
language plpgsql
immutable
set search_path = public, pg_temp
as $$
declare
  v_templates jsonb;
  v_captures jsonb;
  v_template jsonb;
  v_capture jsonb;
  v_field jsonb;
  v_fields jsonb;
  v_template_code text;
  v_field_code text;
  v_field_value jsonb;
  v_numeric_value numeric;
  v_min numeric;
  v_max numeric;
  v_precision integer;
begin
  v_templates := case
    when jsonb_typeof(p_snapshot_json -> 'data_capture_templates') = 'array'
      and jsonb_array_length(p_snapshot_json -> 'data_capture_templates') > 0
      then p_snapshot_json -> 'data_capture_templates'
    when jsonb_typeof(p_planned_params -> 'data_capture_templates') = 'array'
      then p_planned_params -> 'data_capture_templates'
    else '[]'::jsonb
  end;
  v_captures := case
    when jsonb_typeof(p_actual_params -> 'data_capture') = 'array'
      then p_actual_params -> 'data_capture'
    else '[]'::jsonb
  end;

  for v_template in select value from jsonb_array_elements(v_templates)
  loop
    if jsonb_typeof(v_template) <> 'object'
       or nullif(btrim(coalesce(v_template ->> 'template_code', '')), '') is null
       or jsonb_typeof(v_template -> 'fields') <> 'array' then
      raise exception 'BSTC001: trace template definition is invalid';
    end if;

    v_template_code := btrim(v_template ->> 'template_code');
    if lower(coalesce(v_template ->> 'required_for_completion', 'false')) in ('true', 't', '1', 'yes', 'on')
       and not exists (
         select 1
         from jsonb_array_elements(v_captures) as capture_row(value)
         where jsonb_typeof(capture_row.value) = 'object'
           and capture_row.value ->> 'template_code' = v_template_code
           and nullif(btrim(coalesce(capture_row.value ->> 'captured_at', '')), '') is not null
           and jsonb_typeof(capture_row.value -> 'fields') = 'object'
       ) then
      raise exception 'BSTC002: required trace capture is missing'
        using detail = jsonb_build_object('template_code', v_template_code)::text;
    end if;

    for v_capture in
      select capture_row.value
      from jsonb_array_elements(v_captures) as capture_row(value)
      where jsonb_typeof(capture_row.value) = 'object'
        and capture_row.value ->> 'template_code' = v_template_code
    loop
      v_fields := v_capture -> 'fields';
      if jsonb_typeof(v_fields) <> 'object' then
        raise exception 'BSTC003: trace capture fields must be an object'
          using detail = jsonb_build_object('template_code', v_template_code)::text;
      end if;

      for v_field in select value from jsonb_array_elements(v_template -> 'fields')
      loop
        if jsonb_typeof(v_field) <> 'object'
           or nullif(btrim(coalesce(v_field ->> 'field_code', '')), '') is null then
          raise exception 'BSTC001: trace field definition is invalid'
            using detail = jsonb_build_object('template_code', v_template_code)::text;
        end if;

        v_field_code := btrim(v_field ->> 'field_code');
        v_field_value := v_fields -> v_field_code;
        if lower(coalesce(v_field ->> 'required', 'false')) in ('true', 't', '1', 'yes', 'on')
           and (
             not (v_fields ? v_field_code)
             or v_field_value is null
             or jsonb_typeof(v_field_value) = 'null'
             or (jsonb_typeof(v_field_value) = 'string' and nullif(btrim(v_field_value #>> '{}'), '') is null)
           ) then
          raise exception 'BSTC004: required trace field is missing'
            using detail = jsonb_build_object('template_code', v_template_code, 'field_code', v_field_code)::text;
        end if;

        if lower(coalesce(v_field ->> 'data_type', '')) in ('number', 'integer', 'decimal')
           and v_field_value is not null
           and jsonb_typeof(v_field_value) <> 'null'
           and not (jsonb_typeof(v_field_value) = 'string' and nullif(btrim(v_field_value #>> '{}'), '') is null) then
          begin
            if jsonb_typeof(v_field_value) not in ('number', 'string')
               or (jsonb_typeof(v_field_value) = 'string' and btrim(v_field_value #>> '{}') !~ '^[+-]?(([0-9]+([.][0-9]*)?)|([.][0-9]+))([eE][+-]?[0-9]+)?$') then
              raise exception 'BSTC005: trace field must be numeric'
                using detail = jsonb_build_object('template_code', v_template_code, 'field_code', v_field_code)::text;
            end if;
            v_numeric_value := btrim(v_field_value #>> '{}')::numeric;
          exception
            when invalid_text_representation or numeric_value_out_of_range then
              raise exception 'BSTC005: trace field must be numeric'
                using detail = jsonb_build_object('template_code', v_template_code, 'field_code', v_field_code)::text;
          end;

          begin
            v_min := nullif(btrim(coalesce(v_field ->> 'min', '')), '')::numeric;
            v_max := nullif(btrim(coalesce(v_field ->> 'max', '')), '')::numeric;
            v_precision := nullif(btrim(coalesce(v_field ->> 'precision', '')), '')::integer;
          exception
            when invalid_text_representation or numeric_value_out_of_range then
              raise exception 'BSTC001: numeric trace constraint is invalid'
                using detail = jsonb_build_object('template_code', v_template_code, 'field_code', v_field_code)::text;
          end;

          if v_min is not null and v_numeric_value < v_min then
            raise exception 'BSTC006: trace field is below its minimum'
              using detail = jsonb_build_object('template_code', v_template_code, 'field_code', v_field_code, 'min', v_min)::text;
          end if;
          if v_max is not null and v_numeric_value > v_max then
            raise exception 'BSTC007: trace field is above its maximum'
              using detail = jsonb_build_object('template_code', v_template_code, 'field_code', v_field_code, 'max', v_max)::text;
          end if;
          if v_precision is not null and (v_precision < 0 or scale(v_numeric_value) > v_precision) then
            raise exception 'BSTC008: trace field exceeds its decimal precision'
              using detail = jsonb_build_object('template_code', v_template_code, 'field_code', v_field_code, 'precision', v_precision)::text;
          end if;
        end if;
      end loop;
    end loop;
  end loop;
end;
$$;
comment on function public._assert_batch_step_trace_completion(jsonb, jsonb, jsonb) is '{"version":1}';

revoke execute on function public._assert_batch_step_trace_completion(jsonb, jsonb, jsonb) from public, anon, authenticated;
