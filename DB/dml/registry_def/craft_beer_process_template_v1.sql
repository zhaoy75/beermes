delete from public.registry_def
 where kind = 'recipe_template'
   and def_key = 'craft_beer_process_v1';

insert into public.registry_def (
  kind,
  def_key,
  scope,
  owner_id,
  is_active,
  spec
)
values (
  'recipe_template',
  'craft_beer_process_v1',
  'system',
  null,
  true,
  $json$
{
  "template_code": "CRAFT_BEER_PROCESS_V1",
  "template_name": "Craft beer process template",
  "template_version": 1,
  "industry_type": "craft_beer",
  "recipe_schema_key": "recipe_body_v2",
  "description": "Starter process template for craft beer recipes. Recipe-specific materials, parameters, equipment, and quality targets are edited on the copied recipe version.",
  "base_defaults": {
    "quantity": 1000,
    "uom_code": "L"
  },
  "recipe_defaults": {
    "recipe_info": {
      "recipe_type": "process_manufacturing",
      "industry_type": "craft_beer"
    },
    "quality": {
      "target_metrics": [
        {
          "metric_code": "FIRST_WORT",
          "label": "1st wort",
          "identity_locked": true,
          "data_type": "number",
          "target": null,
          "uom_code": "P",
          "required": false
        },
        {
          "metric_code": "OG",
          "label": "Original gravity",
          "identity_locked": true,
          "data_type": "number",
          "target": null,
          "uom_code": "P",
          "required": false
        },
        {
          "metric_code": "FG",
          "label": "Final gravity",
          "identity_locked": true,
          "data_type": "number",
          "target": null,
          "uom_code": "P",
          "required": false
        },
        {
          "metric_code": "SRM",
          "label": "Color",
          "identity_locked": true,
          "data_type": "number",
          "target": null,
          "uom_code": "SRM",
          "required": false
        },
        {
          "metric_code": "IBU",
          "label": "Bitterness",
          "identity_locked": true,
          "data_type": "number",
          "target": null,
          "uom_code": "IBU",
          "required": false
        },
        {
          "metric_code": "ABV",
          "label": "Alcohol by volume",
          "identity_locked": true,
          "data_type": "number",
          "target": null,
          "uom_code": "%",
          "required": false
        },
        {
          "metric_code": "GV",
          "label": "GV",
          "identity_locked": true,
          "data_type": "number",
          "target": null,
          "required": false
        },
        {
          "metric_code": "MALT_WATER_RATIO",
          "label": "Malt : Water",
          "identity_locked": true,
          "data_type": "number",
          "target": null,
          "required": false
        }
      ]
    }
  },
  "definitions": {
    "step_templates": [
      {
        "template_code": "BEER_MILLING",
        "template_name": "Beer milling",
        "template_version": 1,
        "industry_type": "craft_beer",
        "node_type": "operation",
        "step_type": "operation",
        "description": "Mill malt and adjunct grist for mash preparation.",
        "material_requirements": [
          {
            "requirement_code": "MALT_GRAIN_BILL",
            "requirement_name": "Malt grain bill",
            "sequence": 10,
            "material_type": "BASE_MALT",
            "material_role": "grist",
            "material_code": null,
            "qty": 0,
            "uom_code": "kg",
            "basis": "per_batch",
            "attributes": [
              {
                "attribute_code": "GRIST_PERCENT",
                "label": "Grist percent",
                "data_type": "number",
                "value": 0,
                "uom_code": "%"
              }
            ],
            "planning": {
              "required": true,
              "reservation_mode": "planned"
            },
            "execution": {
              "action_type": "consume",
              "timing": {
                "mode": "step_start"
              },
              "condition": {
                "type": "always"
              },
              "operator_confirmation_required": true,
              "requires_reason": false
            }
          }
        ],
        "equipment_requirements": [],
        "parameters": [],
        "quality_checks": [],
        "data_capture_template_codes": [
          "MATERIAL_ACTION_CONFIRMATION"
        ],
        "completion_rules": {}
      },
      {
        "template_code": "BEER_MASH_IN",
        "template_name": "Beer mash in",
        "template_version": 1,
        "industry_type": "craft_beer",
        "node_type": "operation",
        "step_type": "operation",
        "description": "Combine grist and brewing water at planned mash-in targets.",
        "material_requirements": [
          {
            "requirement_code": "MASH_WATER",
            "requirement_name": "Mash water",
            "sequence": 10,
            "material_type": "WATER",
            "material_role": "process_water",
            "material_code": null,
            "qty": 0,
            "uom_code": "L",
            "basis": "per_batch",
            "attributes": [],
            "planning": {
              "required": true,
              "reservation_mode": "planned"
            },
            "execution": {
              "action_type": "consume",
              "timing": {
                "mode": "step_start"
              },
              "condition": {
                "type": "always"
              },
              "operator_confirmation_required": true,
              "requires_reason": false
            }
          },
          {
            "requirement_code": "MASH_WATER_ADJUSTMENT",
            "requirement_name": "Mash water adjustment",
            "sequence": 20,
            "material_type": "PROCESS_AID",
            "material_role": "water_adjustment",
            "material_code": null,
            "qty": 0,
            "uom_code": "g",
            "basis": "per_batch",
            "attributes": [],
            "planning": {
              "required": false,
              "reservation_mode": "planned"
            },
            "execution": {
              "action_type": "adjust",
              "timing": {
                "mode": "manual"
              },
              "condition": {
                "type": "manual_decision"
              },
              "operator_confirmation_required": true,
              "requires_reason": true
            }
          }
        ],
        "equipment_requirements": [],
        "parameters": [
          {
            "parameter_code": "PROCESS_TEMP",
            "parameter_name": "Process temperature",
            "data_type": "number",
            "uom_code": "C",
            "required": false
          },
          {
            "parameter_code": "PROCESS_TIME",
            "parameter_name": "Process time",
            "data_type": "number",
            "uom_code": "min",
            "required": false
          }
        ],
        "quality_checks": [],
        "data_capture_template_codes": [
          "MATERIAL_ACTION_CONFIRMATION"
        ],
        "completion_rules": {}
      },
      {
        "template_code": "BEER_SACCHARIFICATION",
        "template_name": "Beer saccharification rest",
        "template_version": 1,
        "industry_type": "craft_beer",
        "node_type": "operation",
        "step_type": "wait",
        "description": "Hold mash at planned rest temperature and duration.",
        "material_requirements": [],
        "equipment_requirements": [],
        "parameters": [
          {
            "parameter_code": "PROCESS_TEMP",
            "parameter_name": "Process temperature",
            "data_type": "number",
            "uom_code": "C",
            "required": false
          },
          {
            "parameter_code": "PROCESS_TIME",
            "parameter_name": "Process time",
            "data_type": "number",
            "uom_code": "min",
            "required": false
          }
        ],
        "quality_checks": [],
        "data_capture_template_codes": [],
        "completion_rules": {}
      },
      {
        "template_code": "BEER_MASH_OUT",
        "template_name": "Beer mash out",
        "template_version": 1,
        "industry_type": "craft_beer",
        "node_type": "operation",
        "step_type": "operation",
        "description": "Raise mash to mash-out target before lautering.",
        "material_requirements": [],
        "equipment_requirements": [],
        "parameters": [
          {
            "parameter_code": "PROCESS_TEMP",
            "parameter_name": "Process temperature",
            "data_type": "number",
            "uom_code": "C",
            "required": false
          },
          {
            "parameter_code": "PROCESS_TIME",
            "parameter_name": "Process time",
            "data_type": "number",
            "uom_code": "min",
            "required": false
          }
        ],
        "quality_checks": [],
        "data_capture_template_codes": [],
        "completion_rules": {}
      },
      {
        "template_code": "BEER_LAUTER_TRANSFER",
        "template_name": "Beer lauter transfer",
        "template_version": 1,
        "industry_type": "craft_beer",
        "node_type": "operation",
        "step_type": "operation",
        "description": "Transfer mash or wort through the lautering path.",
        "material_requirements": [
          {
            "requirement_code": "LAUTER_PROCESS_WATER",
            "requirement_name": "Lauter process water",
            "sequence": 10,
            "material_type": "WATER",
            "material_role": "process_water",
            "material_code": null,
            "qty": 0,
            "uom_code": "L",
            "basis": "per_batch",
            "attributes": [],
            "planning": {
              "required": false,
              "reservation_mode": "planned"
            },
            "execution": {
              "action_type": "consume",
              "timing": {
                "mode": "step_start"
              },
              "condition": {
                "type": "always"
              },
              "operator_confirmation_required": true,
              "requires_reason": false
            }
          }
        ],
        "equipment_requirements": [],
        "parameters": [],
        "quality_checks": [],
        "data_capture_template_codes": [
          "MATERIAL_ACTION_CONFIRMATION"
        ],
        "completion_rules": {}
      },
      {
        "template_code": "BEER_LAUTER_REST",
        "template_name": "Beer lauter rest",
        "template_version": 1,
        "industry_type": "craft_beer",
        "node_type": "operation",
        "step_type": "wait",
        "description": "Hold wort or grain bed before continuing lautering.",
        "material_requirements": [],
        "equipment_requirements": [],
        "parameters": [
          {
            "parameter_code": "PROCESS_TIME",
            "parameter_name": "Process time",
            "data_type": "number",
            "uom_code": "min",
            "required": false
          }
        ],
        "quality_checks": [],
        "data_capture_template_codes": [],
        "completion_rules": {}
      },
      {
        "template_code": "BEER_VORLAUF",
        "template_name": "Beer wort circulation",
        "template_version": 1,
        "industry_type": "craft_beer",
        "node_type": "operation",
        "step_type": "operation",
        "description": "Circulate wort until runoff is ready for kettle transfer.",
        "material_requirements": [],
        "equipment_requirements": [],
        "parameters": [],
        "quality_checks": [],
        "data_capture_template_codes": [],
        "completion_rules": {}
      },
      {
        "template_code": "BEER_BOILING",
        "template_name": "Beer boiling",
        "template_version": 1,
        "industry_type": "craft_beer",
        "node_type": "operation",
        "step_type": "operation",
        "description": "Boil wort according to planned boil time, additions, and quality checkpoints.",
        "material_requirements": [
          {
            "requirement_code": "BOIL_HOP_ADDITION",
            "requirement_name": "Boil hop addition",
            "sequence": 10,
            "material_type": "HOP_PELLET",
            "material_role": "boil_hop",
            "material_code": null,
            "qty": 0,
            "uom_code": "g",
            "basis": "per_batch",
            "attributes": [
              {
                "attribute_code": "ALPHA_ACID",
                "label": "Alpha acid",
                "data_type": "number",
                "value": 0,
                "uom_code": "%"
              }
            ],
            "planning": {
              "required": false,
              "reservation_mode": "planned"
            },
            "execution": {
              "action_type": "consume",
              "timing": {
                "mode": "before_step_end",
                "offset_sec": 0
              },
              "condition": {
                "type": "always"
              },
              "operator_confirmation_required": true,
              "requires_reason": false
            }
          },
          {
            "requirement_code": "BOIL_PROCESS_AID",
            "requirement_name": "Boil process aid",
            "sequence": 20,
            "material_type": "PROCESS_AID",
            "material_role": "process_aid",
            "material_code": null,
            "qty": 0,
            "uom_code": "g",
            "basis": "per_batch",
            "attributes": [],
            "planning": {
              "required": false,
              "reservation_mode": "planned"
            },
            "execution": {
              "action_type": "consume",
              "timing": {
                "mode": "manual"
              },
              "condition": {
                "type": "manual_decision"
              },
              "operator_confirmation_required": true,
              "requires_reason": true
            }
          }
        ],
        "equipment_requirements": [],
        "parameters": [
          {
            "parameter_code": "PROCESS_TIME",
            "parameter_name": "Process time",
            "data_type": "number",
            "uom_code": "min",
            "required": false
          }
        ],
        "quality_checks": [
          {
            "check_code": "PRE_BOIL_PLATO",
            "check_name": "Pre-boil Plato",
            "check_type": "measurement",
            "data_type": "number",
            "uom_code": "PLATO",
            "required": false,
            "sample_timing": {
              "mode": "step_start"
            }
          },
          {
            "check_code": "POST_BOIL_PLATO",
            "check_name": "Post-boil Plato",
            "check_type": "measurement",
            "data_type": "number",
            "uom_code": "PLATO",
            "required": false,
            "sample_timing": {
              "mode": "step_end"
            }
          },
          {
            "check_code": "PRE_BOIL_AMOUNT",
            "check_name": "Pre-boil amount",
            "check_type": "measurement",
            "data_type": "number",
            "uom_code": "L",
            "required": false,
            "sample_timing": {
              "mode": "step_start"
            }
          },
          {
            "check_code": "POST_BOIL_AMOUNT",
            "check_name": "Post-boil amount",
            "check_type": "measurement",
            "data_type": "number",
            "uom_code": "L",
            "required": false,
            "sample_timing": {
              "mode": "step_end"
            }
          }
        ],
        "data_capture_template_codes": [
          "MATERIAL_ACTION_CONFIRMATION"
        ],
        "completion_rules": {}
      },
      {
        "template_code": "BEER_WHIRLPOOL",
        "template_name": "Beer whirlpool",
        "template_version": 1,
        "industry_type": "craft_beer",
        "node_type": "operation",
        "step_type": "operation",
        "description": "Whirlpool wort and separate trub before cooling.",
        "material_requirements": [
          {
            "requirement_code": "WHIRLPOOL_HOP_ADDITION",
            "requirement_name": "Whirlpool hop addition",
            "sequence": 10,
            "material_type": "HOP_PELLET",
            "material_role": "whirlpool_hop",
            "material_code": null,
            "qty": 0,
            "uom_code": "g",
            "basis": "per_batch",
            "attributes": [
              {
                "attribute_code": "ALPHA_ACID",
                "label": "Alpha acid",
                "data_type": "number",
                "value": 0,
                "uom_code": "%"
              }
            ],
            "planning": {
              "required": false,
              "reservation_mode": "planned"
            },
            "execution": {
              "action_type": "consume",
              "timing": {
                "mode": "manual"
              },
              "condition": {
                "type": "manual_decision"
              },
              "operator_confirmation_required": true,
              "requires_reason": false
            }
          },
          {
            "requirement_code": "WHIRLPOOL_FINING",
            "requirement_name": "Whirlpool fining or clarification aid",
            "sequence": 20,
            "material_type": "FINING",
            "material_role": "process_aid",
            "material_code": null,
            "qty": 0,
            "uom_code": "g",
            "basis": "per_batch",
            "attributes": [],
            "planning": {
              "required": false,
              "reservation_mode": "planned"
            },
            "execution": {
              "action_type": "consume",
              "timing": {
                "mode": "manual"
              },
              "condition": {
                "type": "manual_decision"
              },
              "operator_confirmation_required": true,
              "requires_reason": true
            }
          }
        ],
        "equipment_requirements": [],
        "parameters": [
          {
            "parameter_code": "PROCESS_TEMP",
            "parameter_name": "Process temperature",
            "data_type": "number",
            "uom_code": "C",
            "required": false
          },
          {
            "parameter_code": "PROCESS_TIME",
            "parameter_name": "Process time",
            "data_type": "number",
            "uom_code": "min",
            "required": false
          }
        ],
        "quality_checks": [],
        "data_capture_template_codes": [
          "MATERIAL_ACTION_CONFIRMATION"
        ],
        "completion_rules": {}
      },
      {
        "template_code": "BEER_WHIRLPOOL_REST",
        "template_name": "Beer whirlpool rest",
        "template_version": 1,
        "industry_type": "craft_beer",
        "node_type": "operation",
        "step_type": "wait",
        "description": "Let wort sit after whirlpool.",
        "material_requirements": [],
        "equipment_requirements": [],
        "parameters": [
          {
            "parameter_code": "PROCESS_TIME",
            "parameter_name": "Process time",
            "data_type": "number",
            "uom_code": "min",
            "required": false
          }
        ],
        "quality_checks": [],
        "data_capture_template_codes": [],
        "completion_rules": {}
      },
      {
        "template_code": "BEER_COOLING",
        "template_name": "Beer cooling",
        "template_version": 1,
        "industry_type": "craft_beer",
        "node_type": "operation",
        "step_type": "operation",
        "description": "Cool wort to the planned next-process temperature.",
        "material_requirements": [
          {
            "requirement_code": "COOLED_WORT_TRANSFER",
            "requirement_name": "Cooled wort transfer",
            "sequence": 10,
            "output_material_type": "BEER",
            "material_role": "intermediate_output",
            "material_code": null,
            "qty": 0,
            "uom_code": "L",
            "basis": "per_batch",
            "attributes": [],
            "planning": {
              "required": false,
              "reservation_mode": "none"
            },
            "execution": {
              "action_type": "transfer",
              "timing": {
                "mode": "step_end"
              },
              "condition": {
                "type": "always"
              },
              "operator_confirmation_required": true,
              "requires_reason": false
            }
          }
        ],
        "equipment_requirements": [],
        "parameters": [
          {
            "parameter_code": "PROCESS_TEMP",
            "parameter_name": "Process temperature",
            "data_type": "number",
            "uom_code": "C",
            "required": false
          }
        ],
        "quality_checks": [],
        "data_capture_template_codes": [
          "MATERIAL_ACTION_CONFIRMATION"
        ],
        "completion_rules": {}
      },
      {
        "template_code": "BEER_CONTROLLED_PROCESS",
        "template_name": "Beer controlled process step",
        "template_version": 1,
        "industry_type": "craft_beer",
        "node_type": "phase",
        "step_type": "operation",
        "description": "Hold or transform beer-in-process under controlled temperature, pressure, time, or measurement targets.",
        "material_requirements": [
          {
            "requirement_code": "YEAST_PITCH",
            "requirement_name": "Yeast pitch",
            "sequence": 10,
            "material_type": "DRY_YEAST",
            "material_role": "yeast",
            "material_code": null,
            "qty": 0,
            "uom_code": "g",
            "basis": "per_batch",
            "attributes": [],
            "planning": {
              "required": false,
              "reservation_mode": "planned"
            },
            "execution": {
              "action_type": "consume",
              "timing": {
                "mode": "step_start"
              },
              "condition": {
                "type": "always"
              },
              "operator_confirmation_required": true,
              "requires_reason": false
            }
          },
          {
            "requirement_code": "DRY_HOP_ADDITION",
            "requirement_name": "Dry hop addition",
            "sequence": 20,
            "material_type": "HOP_PELLET",
            "material_role": "dry_hop",
            "material_code": null,
            "qty": 0,
            "uom_code": "g",
            "basis": "per_batch",
            "attributes": [
              {
                "attribute_code": "ALPHA_ACID",
                "label": "Alpha acid",
                "data_type": "number",
                "value": 0,
                "uom_code": "%"
              }
            ],
            "planning": {
              "required": false,
              "reservation_mode": "planned"
            },
            "execution": {
              "action_type": "consume",
              "timing": {
                "mode": "manual"
              },
              "condition": {
                "type": "manual_decision"
              },
              "operator_confirmation_required": true,
              "requires_reason": true
            }
          },
          {
            "requirement_code": "FERMENTATION_ADJUSTMENT",
            "requirement_name": "Fermentation adjustment",
            "sequence": 30,
            "material_type": "PROCESS_AID",
            "material_role": "process_adjustment",
            "material_code": null,
            "qty": 0,
            "uom_code": "g",
            "basis": "operator_entered",
            "attributes": [],
            "planning": {
              "required": false,
              "reservation_mode": "none"
            },
            "execution": {
              "action_type": "adjust",
              "timing": {
                "mode": "after_observation",
                "source_template_code": "DAILY_PROCESS_OBSERVATION",
                "source_field_code": "ph",
                "row_selector": "latest"
              },
              "condition": {
                "type": "manual_decision"
              },
              "operator_confirmation_required": true,
              "requires_reason": true
            }
          },
          {
            "requirement_code": "FERMENTED_BEER_OUTPUT",
            "requirement_name": "Fermented beer output",
            "sequence": 40,
            "output_material_type": "BEER",
            "material_role": "intermediate_output",
            "material_code": null,
            "qty": 0,
            "uom_code": "L",
            "basis": "per_batch",
            "attributes": [],
            "planning": {
              "required": false,
              "reservation_mode": "none"
            },
            "execution": {
              "action_type": "produce",
              "timing": {
                "mode": "step_end"
              },
              "condition": {
                "type": "always"
              },
              "operator_confirmation_required": true,
              "requires_reason": false
            }
          }
        ],
        "equipment_requirements": [],
        "parameters": [
          {
            "parameter_code": "PROCESS_TEMP",
            "parameter_name": "Process temperature",
            "data_type": "number",
            "uom_code": "C",
            "required": false
          },
          {
            "parameter_code": "PROCESS_TIME",
            "parameter_name": "Process time",
            "data_type": "number",
            "uom_code": "hour",
            "required": false
          }
        ],
        "quality_checks": [],
        "data_capture_template_codes": [
          "MATERIAL_ACTION_CONFIRMATION",
          "DAILY_PROCESS_OBSERVATION"
        ],
        "completion_rules": {}
      }
    ],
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
    ]
  },
  "process_tree": [
    {
      "node_id": "node-brewing",
      "node_code": "BREWING",
      "node_name": "Brewing",
      "node_type": "process_group",
      "sequence": 10,
      "execution_mode": "group",
      "children": [
        {
          "node_id": "node-milling",
          "node_code": "MILLING",
          "node_name": "Milling",
          "node_type": "operation",
          "sequence": 10,
          "execution_mode": "executable",
          "step_type": "operation",
          "step_template_code": "BEER_MILLING"
        },
        {
          "node_id": "node-mashing",
          "node_code": "MASHING",
          "node_name": "Mashing",
          "node_type": "phase",
          "sequence": 20,
          "execution_mode": "group",
          "children": [
            {
              "node_id": "node-mash-in",
              "node_code": "MASH_IN",
              "node_name": "Mash In",
              "node_type": "operation",
              "sequence": 10,
              "execution_mode": "executable",
              "step_type": "operation",
              "step_template_code": "BEER_MASH_IN"
            },
            {
              "node_id": "node-saccharification-1",
              "node_code": "SACCHARIFICATION_1",
              "node_name": "1st Saccharification",
              "node_type": "operation",
              "sequence": 20,
              "execution_mode": "executable",
              "step_type": "wait",
              "step_template_code": "BEER_SACCHARIFICATION"
            },
            {
              "node_id": "node-saccharification-2",
              "node_code": "SACCHARIFICATION_2",
              "node_name": "2nd Saccharification",
              "node_type": "operation",
              "sequence": 30,
              "execution_mode": "executable",
              "step_type": "wait",
              "step_template_code": "BEER_SACCHARIFICATION"
            },
            {
              "node_id": "node-saccharification-3",
              "node_code": "SACCHARIFICATION_3",
              "node_name": "3rd Saccharification",
              "node_type": "operation",
              "sequence": 40,
              "execution_mode": "executable",
              "step_type": "wait",
              "step_template_code": "BEER_SACCHARIFICATION"
            },
            {
              "node_id": "node-mash-out",
              "node_code": "MASH_OUT",
              "node_name": "Mash Out",
              "node_type": "operation",
              "sequence": 50,
              "execution_mode": "executable",
              "step_type": "operation",
              "step_template_code": "BEER_MASH_OUT"
            }
          ]
        },
        {
          "node_id": "node-lautering",
          "node_code": "LAUTERING",
          "node_name": "Lautering",
          "node_type": "phase",
          "sequence": 30,
          "execution_mode": "group",
          "children": [
            {
              "node_id": "node-transfer-from-mt",
              "node_code": "TRANSFER_FROM_MT",
              "node_name": "Transfer from MT",
              "node_type": "operation",
              "sequence": 10,
              "execution_mode": "executable",
              "step_type": "operation",
              "step_template_code": "BEER_LAUTER_TRANSFER"
            },
            {
              "node_id": "node-lauter-letting-sit",
              "node_code": "LAUTER_LETTING_SIT",
              "node_name": "Letting sit",
              "node_type": "operation",
              "sequence": 20,
              "execution_mode": "executable",
              "step_type": "wait",
              "step_template_code": "BEER_LAUTER_REST"
            },
            {
              "node_id": "node-circulation",
              "node_code": "CIRCULATION",
              "node_name": "Circulation",
              "node_type": "operation",
              "sequence": 30,
              "execution_mode": "executable",
              "step_type": "operation",
              "step_template_code": "BEER_VORLAUF"
            },
            {
              "node_id": "node-transfer-to-kw",
              "node_code": "TRANSFER_TO_KW",
              "node_name": "Transfer to KW",
              "node_type": "operation",
              "sequence": 40,
              "execution_mode": "executable",
              "step_type": "operation",
              "step_template_code": "BEER_LAUTER_TRANSFER"
            }
          ]
        },
        {
          "node_id": "node-boiling",
          "node_code": "BOILING",
          "node_name": "Boiling",
          "node_type": "operation",
          "sequence": 40,
          "execution_mode": "executable",
          "step_type": "operation",
          "step_template_code": "BEER_BOILING"
        },
        {
          "node_id": "node-whirlpool-group",
          "node_code": "WHIRLPOOL_GROUP",
          "node_name": "Whirlpool",
          "node_type": "phase",
          "sequence": 50,
          "execution_mode": "group",
          "children": [
            {
              "node_id": "node-whirlpool",
              "node_code": "WHIRLPOOL",
              "node_name": "Whirlpool",
              "node_type": "operation",
              "sequence": 10,
              "execution_mode": "executable",
              "step_type": "operation",
              "step_template_code": "BEER_WHIRLPOOL"
            },
            {
              "node_id": "node-whirlpool-letting-sit",
              "node_code": "WHIRLPOOL_LETTING_SIT",
              "node_name": "Letting sit",
              "node_type": "operation",
              "sequence": 20,
              "execution_mode": "executable",
              "step_type": "wait",
              "step_template_code": "BEER_WHIRLPOOL_REST"
            }
          ]
        },
        {
          "node_id": "node-cooling",
          "node_code": "COOLING",
          "node_name": "Cooling",
          "node_type": "operation",
          "sequence": 60,
          "execution_mode": "executable",
          "step_type": "operation",
          "step_template_code": "BEER_COOLING"
        }
      ]
    },
    {
      "node_id": "node-fermentation",
      "node_code": "FERMENTATION",
      "node_name": "Fermentation",
      "node_type": "phase",
      "sequence": 20,
      "execution_mode": "executable",
      "step_type": "operation",
      "step_template_code": "BEER_CONTROLLED_PROCESS",
      "data_capture_template_codes": [
        "DAILY_PROCESS_OBSERVATION"
      ]
    }
  ],
  "validation_rules": {
    "process_tree_required": true,
    "executable_nodes_must_be_leaves": true,
    "unique_node_id": true,
    "unique_executable_node_code": true
  }
}
$json$::jsonb
);
