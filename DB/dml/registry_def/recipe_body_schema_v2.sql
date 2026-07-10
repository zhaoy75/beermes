delete from public.registry_def where def_key = 'recipe_body_v2' and kind = 'recipe_schema';

INSERT INTO public.registry_def (
  kind,
  def_key,
  scope,
  owner_id,
  is_active,
  spec
)
VALUES (
  'recipe_schema',
  'recipe_body_v2',
  'system',
  NULL,
  true,
  $json$
{
  "$schema": "https://json-schema.org/draft/2020-12/schema",
  "$id": "https://example.com/schemas/mes/recipe_body_v2.json",
  "title": "MES Recipe Body v2",
  "description": "Schema for mes.mst_recipe_version.recipe_body_json with nested process-tree authoring.",
  "type": "object",
  "additionalProperties": false,
  "required": ["schema_version", "base", "materials", "flow"],
  "properties": {
    "schema_version": {
      "const": "recipe_body_v2"
    },
    "recipe_info": {
      "type": "object",
      "additionalProperties": true
    },
    "base": {
      "type": "object",
      "additionalProperties": true,
      "required": ["quantity", "uom_code"],
      "properties": {
        "quantity": {
          "type": "number",
          "exclusiveMinimum": 0
        },
        "uom_code": {
          "$ref": "#/$defs/code"
        }
      }
    },
    "outputs": {
      "type": "object",
      "additionalProperties": true
    },
    "materials": {
      "type": "object",
      "additionalProperties": true,
      "required": ["required"],
      "properties": {
        "required": {
          "type": "array",
          "items": {
            "type": "object",
            "additionalProperties": true
          }
        },
        "optional": {
          "type": "array",
          "items": {
            "type": "object",
            "additionalProperties": true
          }
        }
      }
    },
    "flow": {
      "type": "object",
      "additionalProperties": false,
      "required": ["process_tree", "steps"],
      "properties": {
        "process_tree": {
          "type": "array",
          "items": {
            "$ref": "#/$defs/processNode"
          }
        },
        "steps": {
          "description": "Generated compatibility view of executable process-tree leaves.",
          "type": "array",
          "items": {
            "$ref": "#/$defs/generatedFlowStep"
          }
        },
        "dependencies": {
          "type": "array",
          "items": {
            "$ref": "#/$defs/processDependency"
          }
        }
      }
    },
    "quality": {
      "type": "object",
      "additionalProperties": true,
      "properties": {
        "target_metrics": {
          "type": "array",
          "items": {
            "$ref": "#/$defs/targetMetric"
          }
        }
      }
    },
    "documents": {
      "type": "array",
      "items": {
        "type": "object",
        "additionalProperties": true
      }
    },
    "extensions": {
      "type": "object",
      "additionalProperties": true
    }
  },
  "$defs": {
    "code": {
      "type": "string",
      "minLength": 1
    },
    "processNode": {
      "type": "object",
      "additionalProperties": false,
      "required": ["node_id", "node_code", "node_name", "node_type", "sequence", "execution_mode"],
      "properties": {
        "node_id": {
          "$ref": "#/$defs/code"
        },
        "node_code": {
          "$ref": "#/$defs/code"
        },
        "node_name": {
          "type": "string",
          "minLength": 1
        },
        "node_type": {
          "type": "string",
          "minLength": 1
        },
        "sequence": {
          "type": "integer",
          "minimum": 1
        },
        "execution_mode": {
          "type": "string",
          "enum": ["group", "executable", "milestone"]
        },
        "step_template_code": {
          "$ref": "#/$defs/code"
        },
        "step_type": {
          "type": "string",
          "minLength": 1
        },
        "description": {
          "type": "string"
        },
        "instructions": {
          "type": "string"
        },
        "duration_sec": {
          "type": "integer",
          "minimum": 0
        },
        "material_inputs": {
          "type": "array",
          "items": {
            "type": "object",
            "additionalProperties": true
          }
        },
        "material_outputs": {
          "type": "array",
          "items": {
            "type": "object",
            "additionalProperties": true
          }
        },
        "material_requirements": {
          "type": "array",
          "items": {
            "$ref": "#/$defs/materialRequirement"
          }
        },
        "equipment_requirements": {
          "type": "array",
          "items": {
            "type": "object",
            "additionalProperties": true
          }
        },
        "parameters": {
          "type": "array",
          "items": {
            "type": "object",
            "additionalProperties": true
          }
        },
        "quality_checks": {
          "type": "array",
          "items": {
            "$ref": "#/$defs/qualityCheck"
          }
        },
        "data_capture_templates": {
          "type": "array",
          "items": {
            "$ref": "#/$defs/dataCaptureTemplate"
          }
        },
        "data_capture_template_codes": {
          "type": "array",
          "items": {
            "$ref": "#/$defs/code"
          }
        },
        "completion_rules": {
          "type": "object",
          "additionalProperties": true
        },
        "hold_constraints": {
          "type": "array",
          "items": {
            "type": "object",
            "additionalProperties": true
          }
        },
        "children": {
          "type": "array",
          "items": {
            "$ref": "#/$defs/processNode"
          }
        },
        "notes": {
          "type": "string"
        }
      }
    },
    "targetMetric": {
      "type": "object",
      "additionalProperties": true,
      "required": ["metric_code", "target"],
      "properties": {
        "metric_code": {
          "$ref": "#/$defs/code"
        },
        "label": {
          "type": "string"
        },
        "data_type": {
          "type": "string",
          "enum": ["text", "number", "date", "time", "timestamp", "bool", "select", "json"]
        },
        "target": {},
        "min": {
          "type": "number"
        },
        "max": {
          "type": "number"
        },
        "uom_code": {
          "$ref": "#/$defs/code"
        },
        "required": {
          "type": "boolean"
        }
      }
    },
    "materialRequirement": {
      "type": "object",
      "additionalProperties": true,
      "required": ["requirement_code", "qty", "uom_code", "planning"],
      "properties": {
        "requirement_code": {
          "$ref": "#/$defs/code"
        },
        "requirement_name": {
          "type": "string"
        },
        "sequence": {
          "type": "integer",
          "minimum": 1
        },
        "material_type": {
          "$ref": "#/$defs/code"
        },
        "material_type_code": {
          "$ref": "#/$defs/code"
        },
        "output_material_type": {
          "$ref": "#/$defs/code"
        },
        "material_role": {
          "type": "string"
        },
        "material_code": {
          "type": ["string", "null"]
        },
        "qty": {
          "type": "number",
          "minimum": 0
        },
        "uom_code": {
          "$ref": "#/$defs/code"
        },
        "basis": {
          "type": "string"
        },
        "attributes": {
          "type": "array",
          "items": {
            "$ref": "#/$defs/materialRequirementAttribute"
          }
        },
        "planning": {
          "$ref": "#/$defs/materialRequirementPlanning"
        },
        "execution": {
          "$ref": "#/$defs/materialRequirementExecution"
        }
      },
      "anyOf": [
        { "required": ["material_type"] },
        { "required": ["material_type_code"] },
        { "required": ["output_material_type"] }
      ]
    },
    "materialRequirementAttribute": {
      "type": "object",
      "additionalProperties": true,
      "required": ["attribute_code", "value"],
      "properties": {
        "attribute_code": {
          "$ref": "#/$defs/code"
        },
        "label": {
          "type": "string"
        },
        "data_type": {
          "type": "string",
          "enum": ["text", "number", "date", "time", "timestamp", "bool", "select", "json"]
        },
        "value": {},
        "uom_code": {
          "$ref": "#/$defs/code"
        }
      }
    },
    "materialRequirementPlanning": {
      "type": "object",
      "additionalProperties": true,
      "required": ["required"],
      "properties": {
        "required": {
          "type": "boolean"
        },
        "reservation_mode": {
          "type": "string"
        }
      }
    },
    "materialRequirementExecution": {
      "type": "object",
      "additionalProperties": true,
      "properties": {
        "action_type": {
          "type": "string",
          "enum": ["none", "consume", "produce", "adjust", "sample", "transfer"]
        },
        "timing": {
          "$ref": "#/$defs/materialRequirementTiming"
        },
        "condition": {
          "$ref": "#/$defs/materialRequirementCondition"
        },
        "operator_confirmation_required": {
          "type": "boolean"
        },
        "requires_reason": {
          "type": "boolean"
        }
      }
    },
    "materialRequirementTiming": {
      "type": "object",
      "additionalProperties": true,
      "properties": {
        "mode": {
          "type": "string",
          "enum": ["step_start", "step_end", "after_step_start", "before_step_end", "manual", "after_observation"]
        },
        "offset_sec": {
          "type": "integer"
        },
        "source_template_code": {
          "type": ["string", "null"]
        },
        "source_field_code": {
          "type": ["string", "null"]
        },
        "row_selector": {
          "type": ["string", "null"]
        },
        "aggregation": {
          "type": ["string", "null"]
        }
      }
    },
    "materialRequirementCondition": {
      "type": "object",
      "additionalProperties": true,
      "properties": {
        "type": {
          "type": "string",
          "enum": ["always", "manual_decision", "field_less_than", "field_less_than_or_equal", "field_greater_than", "field_greater_than_or_equal", "field_between", "field_equals"]
        },
        "value": {},
        "min": {
          "type": "number"
        },
        "max": {
          "type": "number"
        },
        "precision": {
          "type": "integer",
          "minimum": 0
        },
        "allowed_values": {
          "type": "array",
          "minItems": 1,
          "uniqueItems": true,
          "items": {
            "type": "string",
            "minLength": 1
          }
        }
      }
    },
    "qualityCheck": {
      "type": "object",
      "additionalProperties": true,
      "required": ["check_code"],
      "properties": {
        "check_code": {
          "$ref": "#/$defs/code"
        },
        "check_name": {
          "type": "string"
        },
        "label": {
          "type": "string"
        },
        "check_type": {
          "type": "string"
        },
        "data_type": {
          "type": "string",
          "enum": ["text", "number", "date", "time", "timestamp", "bool", "select", "json"]
        },
        "target": {},
        "min": {
          "type": "number"
        },
        "max": {
          "type": "number"
        },
        "uom_code": {
          "$ref": "#/$defs/code"
        },
        "required": {
          "type": "boolean"
        },
        "sample_timing": {
          "type": "object",
          "additionalProperties": true
        }
      }
    },
    "dataCaptureTemplate": {
      "type": "object",
      "additionalProperties": true,
      "required": ["template_code", "template_name", "fields"],
      "properties": {
        "template_code": {
          "$ref": "#/$defs/code"
        },
        "template_name": {
          "type": "string"
        },
        "template_version": {
          "type": "integer",
          "minimum": 1
        },
        "repeat_mode": {
          "type": "string"
        },
        "timezone": {
          "type": "string"
        },
        "required_for_completion": {
          "type": "boolean"
        },
        "fields": {
          "type": "array",
          "items": {
            "$ref": "#/$defs/dataCaptureField"
          }
        }
      }
    },
    "dataCaptureField": {
      "type": "object",
      "additionalProperties": true,
      "required": ["field_code", "label", "data_type"],
      "properties": {
        "field_code": {
          "$ref": "#/$defs/code"
        },
        "label": {
          "type": "string"
        },
        "data_type": {
          "type": "string",
          "enum": ["text", "number", "date", "time", "timestamp", "bool", "select", "json"]
        },
        "uom_code": {
          "$ref": "#/$defs/code"
        },
        "required": {
          "type": "boolean"
        },
        "min": {
          "type": "number"
        },
        "max": {
          "type": "number"
        }
      }
    },
    "generatedFlowStep": {
      "type": "object",
      "additionalProperties": true,
      "required": ["node_id", "step_code", "step_name", "step_no"],
      "properties": {
        "node_id": {
          "$ref": "#/$defs/code"
        },
        "step_no": {
          "type": "integer",
          "minimum": 1
        },
        "step_code": {
          "$ref": "#/$defs/code"
        },
        "step_name": {
          "type": "string",
          "minLength": 1
        },
        "hierarchy": {
          "type": "object",
          "additionalProperties": true
        }
      }
    },
    "processDependency": {
      "type": "object",
      "additionalProperties": false,
      "required": ["from_node_id", "to_node_id", "relation_type"],
      "properties": {
        "from_node_id": {
          "$ref": "#/$defs/code"
        },
        "to_node_id": {
          "$ref": "#/$defs/code"
        },
        "from_node_code": {
          "$ref": "#/$defs/code"
        },
        "to_node_code": {
          "$ref": "#/$defs/code"
        },
        "relation_type": {
          "type": "string",
          "enum": ["finish_start", "start_start", "finish_finish", "start_finish"]
        },
        "lag_sec": {
          "type": "integer"
        }
      }
    }
  }
}
$json$::jsonb
);
