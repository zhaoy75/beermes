delete from public.registry_def
 where kind = 'batch_template'
   and def_key = 'craft_beer_batch_execution_v1';

insert into public.registry_def (
  kind,
  def_key,
  scope,
  owner_id,
  is_active,
  spec
)
values (
  'batch_template',
  'craft_beer_batch_execution_v1',
  'system',
  null,
  true,
  $json$
{
  "template_code": "CRAFT_BEER_BATCH_EXECUTION_V1",
  "template_name": "Craft beer batch execution template",
  "template_version": 1,
  "industry_type": "craft_beer",
  "description": "Execution-side template for craft beer batches. It defines trace capture templates, material action confirmation policy, step capture rules, and UI defaults used when a recipe is released to a batch.",
  "recipe_link": {
    "link_mode": "default_for_industry",
    "supported_recipe_schema_keys": [
      "recipe_body_v2"
    ],
    "supported_recipe_template_keys": [
      "craft_beer_process_v1"
    ],
    "recipe_reference_fields": {
      "recipe_id": "mes_batch.mes_recipe_id",
      "recipe_version_id": "mes_batch.recipe_version_id",
      "released_reference": "mes_batch.released_reference_json"
    },
    "release_contract": {
      "recipe_process_tree_path": "recipe_body_json.flow.process_tree",
      "batch_step_snapshot_path": "mes.batch_step.snapshot_json",
      "trace_template_snapshot_path": "mes.batch_step.snapshot_json.data_capture_templates",
      "actual_trace_path": "mes.batch_step.actual_params.data_capture",
      "material_action_confirmation_path": "mes.batch_material_actual.snapshot_json.material_action_confirmation"
    }
  },
  "data_capture_templates": [
    {
      "template_code": "MATERIAL_ACTION_CONFIRMATION",
      "template_name": "Material action confirmation",
      "template_version": 1,
      "repeat_mode": "per_action",
      "timezone": "Asia/Tokyo",
      "required_for_completion": false,
      "fields": [
        {
          "field_code": "action_time",
          "label": "Action Time",
          "data_type": "timestamp",
          "required": true
        },
        {
          "field_code": "requirement_code",
          "label": "Requirement Code",
          "data_type": "text",
          "required": true
        },
        {
          "field_code": "action_type",
          "label": "Action Type",
          "data_type": "text",
          "required": true
        },
        {
          "field_code": "confirmed_qty",
          "label": "Confirmed Qty",
          "data_type": "number",
          "required": false
        },
        {
          "field_code": "uom_code",
          "label": "UOM",
          "data_type": "text",
          "required": false
        },
        {
          "field_code": "lot_code",
          "label": "Lot Code",
          "data_type": "text",
          "required": false
        },
        {
          "field_code": "operator_name",
          "label": "Name",
          "data_type": "text",
          "required": false
        },
        {
          "field_code": "memo",
          "label": "Memo",
          "data_type": "text",
          "required": false
        }
      ]
    },
    {
      "template_code": "DAILY_PROCESS_OBSERVATION",
      "template_name": "Daily process observation",
      "template_version": 1,
      "repeat_mode": "daily",
      "timezone": "Asia/Tokyo",
      "required_for_completion": false,
      "fields": [
        {
          "field_code": "business_date",
          "label": "Date",
          "data_type": "date",
          "required": true
        },
        {
          "field_code": "observed_time",
          "label": "Time",
          "data_type": "time",
          "required": true
        },
        {
          "field_code": "sample",
          "label": "Sample",
          "data_type": "text",
          "required": false
        },
        {
          "field_code": "tank_temp",
          "label": "Tank Temp",
          "data_type": "number",
          "uom_code": "C",
          "required": false
        },
        {
          "field_code": "sample_temp",
          "label": "Sample Temp",
          "data_type": "number",
          "uom_code": "C",
          "required": false
        },
        {
          "field_code": "sg",
          "label": "S.G.",
          "data_type": "number",
          "required": false
        },
        {
          "field_code": "extract",
          "label": "Extract",
          "data_type": "number",
          "required": false
        },
        {
          "field_code": "ph",
          "label": "pH",
          "data_type": "number",
          "required": false
        },
        {
          "field_code": "operator_name",
          "label": "Name",
          "data_type": "text",
          "required": false
        },
        {
          "field_code": "memo",
          "label": "Memo",
          "data_type": "text",
          "required": false
        }
      ]
    }
  ],
  "step_capture_rules": [
    {
      "rule_code": "FERMENTATION_DAILY_OBSERVATION",
      "match": {
        "node_code": "FERMENTATION"
      },
      "data_capture_template_codes": [
        "DAILY_PROCESS_OBSERVATION"
      ],
      "required_for_completion": false
    },
    {
      "rule_code": "CONTROLLED_PROCESS_DAILY_OBSERVATION",
      "match": {
        "step_template_code": "BEER_CONTROLLED_PROCESS"
      },
      "data_capture_template_codes": [
        "DAILY_PROCESS_OBSERVATION"
      ],
      "required_for_completion": false
    },
    {
      "rule_code": "LEGACY_FERMENTATION_DAILY_OBSERVATION",
      "match": {
        "step_template_code": "STEP_FERMENTATION"
      },
      "data_capture_template_codes": [
        "DAILY_PROCESS_OBSERVATION"
      ],
      "required_for_completion": false
    },
    {
      "rule_code": "MATERIAL_ACTION_CONFIRMATION",
      "match": {
        "has_material_actions": true
      },
      "data_capture_template_codes": [
        "MATERIAL_ACTION_CONFIRMATION"
      ],
      "required_for_completion": false
    }
  ],
  "material_action_confirmation": {
    "source": "process_step_material_requirements",
    "confirmation_required_field": "execution.operator_confirmation_required",
    "reason_required_field": "execution.requires_reason",
    "confirmation_snapshot_path": "mes.batch_material_actual.snapshot_json.material_action_confirmation",
    "default_confirmed_by": "current_user_display_name",
    "default_confirmed_at": "now"
  },
  "completion_policy": {
    "trace_required_policy": "template_required_for_completion",
    "material_action_required_policy": "material_requirement_execution_flags",
    "block_completion_on_missing_required_trace": false,
    "block_completion_on_missing_required_material_action_confirmation": false
  },
  "ui_defaults": {
    "batch_step_execution": {
      "secondary_workspace_default_tab": "parameters",
      "show_trace_tab": true,
      "show_material_action_confirmation": true,
      "trace_row_add_mode": "template_select",
      "empty_trace_rows_are_not_saved": true
    }
  },
  "snapshot_policy": {
    "copy_data_capture_templates_to_batch_step_snapshot": true,
    "copy_data_capture_templates_to_planned_params": true,
    "copy_material_action_execution_to_material_plan_snapshot": true,
    "batch_release_must_not_depend_on_registry_after_snapshot": true
  }
}
$json$::jsonb
);
