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
      "additionalProperties": true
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
            "type": "object",
            "additionalProperties": true
          }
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
