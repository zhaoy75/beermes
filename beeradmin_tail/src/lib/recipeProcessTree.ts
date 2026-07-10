export type JsonObject = Record<string, unknown>

export type RecipeExecutionMode = 'group' | 'executable' | 'milestone' | string

export interface RecipeProcessNode extends JsonObject {
  node_id: string
  node_code: string
  node_name: string
  node_type: string
  sequence: number
  execution_mode: RecipeExecutionMode
  children?: RecipeProcessNode[]
  step_type?: string
  step_template_code?: string
  instructions?: string
  duration_sec?: number
  material_requirements?: JsonObject[]
  material_inputs?: JsonObject[]
  material_outputs?: JsonObject[]
  data_capture_templates?: JsonObject[]
  data_capture_template_codes?: string[]
  completion_rules?: JsonObject
  equipment_requirements?: JsonObject[]
  parameters?: JsonObject[]
  quality_checks?: JsonObject[]
  hold_constraints?: JsonObject[]
  notes?: string
}

export interface RecipeFlowStep extends JsonObject {
  node_id?: string
  step_no: number
  step_code: string
  step_name: string
  step_type?: string
  step_template_code?: string
  instructions?: string
  duration_sec?: number
  material_requirements?: JsonObject[]
  material_inputs?: JsonObject[]
  material_outputs?: JsonObject[]
  equipment_requirements?: JsonObject[]
  parameters?: JsonObject[]
  quality_checks?: JsonObject[]
  data_capture_templates?: JsonObject[]
  data_capture_template_codes?: string[]
  hold_constraints?: JsonObject[]
  hierarchy?: JsonObject
  notes?: string
}

export interface RecipeTreeRow {
  node: RecipeProcessNode
  indexPath: number[]
  ancestorNodeIds: string[]
  depth: number
  parentNodeId: string | null
  parentNodeCode: string | null
  rootNodeCode: string | null
  path: string[]
  pathNames: string[]
  displaySequence: string
  executableStepNo: number | null
}

type LocatedProcessNode = {
  node: RecipeProcessNode
  parent: RecipeProcessNode | null
  siblings: RecipeProcessNode[]
  index: number
  indexPath: number[]
}

export function isJsonObject(value: unknown): value is JsonObject {
  return Boolean(value) && typeof value === 'object' && !Array.isArray(value)
}

export function deepCloneJson<T>(value: T): T {
  return JSON.parse(JSON.stringify(value)) as T
}

export function generateNodeId(prefix = 'node') {
  const cryptoObject = globalThis.crypto as Crypto | undefined
  const random = typeof cryptoObject?.randomUUID === 'function'
    ? cryptoObject.randomUUID()
    : `${Date.now().toString(36)}-${Math.random().toString(36).slice(2, 10)}`
  return `${prefix}-${random}`
}

export function isProcessTreeRecipeBody(body: unknown, schemaCode?: string | null) {
  if (!isJsonObject(body)) return schemaCode === 'recipe_body_v2'
  const flow = isJsonObject(body.flow) ? body.flow : {}
  return schemaCode === 'recipe_body_v2'
    || body.schema_version === 'recipe_body_v2'
    || Array.isArray(flow.process_tree)
}

export function normalizeProcessTree(value: unknown): RecipeProcessNode[] {
  return Array.isArray(value)
    ? value.map((node, index) => normalizeProcessNode(node, (index + 1) * 10)).filter((node): node is RecipeProcessNode => Boolean(node))
    : []
}

export function normalizeProcessNode(value: unknown, fallbackSequence = 10): RecipeProcessNode | null {
  if (!isJsonObject(value)) return null

  const nodeCode = asTrimmedString(value.node_code) || asTrimmedString(value.step_code) || `NODE_${fallbackSequence}`
  const nodeName = asTrimmedString(value.node_name) || asTrimmedString(value.step_name) || nodeCode
  const sequence = asPositiveInteger(value.sequence) ?? asPositiveInteger(value.step_no) ?? fallbackSequence
  const children = normalizeProcessTree(value.children)
  const executionMode = asTrimmedString(value.execution_mode)
    || (children.length > 0 ? 'group' : 'executable')
  const nodeType = asTrimmedString(value.node_type) || asTrimmedString(value.step_type) || (executionMode === 'group' ? 'process_group' : 'operation')

  const normalized: RecipeProcessNode = {
    ...deepCloneJson(value),
    node_id: asTrimmedString(value.node_id) || generateNodeId('node'),
    node_code: nodeCode,
    node_name: nodeName,
    node_type: nodeType,
    sequence,
    execution_mode: executionMode,
  }

  if (children.length > 0) normalized.children = children
  else delete normalized.children

  return normalized
}

export function createProcessNode(mode: RecipeExecutionMode, sequence: number, initial: Partial<RecipeProcessNode> = {}): RecipeProcessNode {
  const executable = mode === 'executable'
  const code = initial.node_code?.trim() || (executable ? `STEP_${sequence}` : `GROUP_${sequence}`)
  const node: RecipeProcessNode = {
    ...deepCloneJson(initial),
    node_id: initial.node_id?.trim() || generateNodeId(executable ? 'step' : 'node'),
    node_code: code,
    node_name: initial.node_name?.trim() || code,
    node_type: initial.node_type?.trim() || (executable ? 'operation' : 'process_group'),
    sequence,
    execution_mode: mode,
  }
  if (!executable && !Array.isArray(node.children)) node.children = []
  if (executable) delete node.children
  return node
}

export function convertStepsToProcessTree(steps: unknown): RecipeProcessNode[] {
  if (!Array.isArray(steps)) return []
  return steps
    .map((step, index) => {
      if (!isJsonObject(step)) return null
      const stepNo = asPositiveInteger(step.step_no) ?? (index + 1) * 10
      return createProcessNode('executable', stepNo, {
        node_id: asTrimmedString(step.node_id) || generateNodeId('step'),
        node_code: asTrimmedString(step.step_code) || `STEP_${stepNo}`,
        node_name: asTrimmedString(step.step_name) || asTrimmedString(step.step_code) || `Step ${stepNo}`,
        node_type: asTrimmedString(step.step_type) || 'operation',
        step_type: asTrimmedString(step.step_type) || undefined,
        step_template_code: asTrimmedString(step.step_template_code) || undefined,
        instructions: asTrimmedString(step.instructions) || undefined,
        duration_sec: asNonNegativeInteger(step.duration_sec) ?? undefined,
        material_requirements: toObjectArray(step.material_requirements),
        material_inputs: toObjectArray(step.material_inputs),
        material_outputs: toObjectArray(step.material_outputs),
        equipment_requirements: toObjectArray(step.equipment_requirements),
        parameters: toObjectArray(step.parameters),
        quality_checks: toObjectArray(step.quality_checks),
        data_capture_templates: toObjectArray(step.data_capture_templates),
        data_capture_template_codes: toStringArray(step.data_capture_template_codes),
        hold_constraints: toObjectArray(step.hold_constraints),
        notes: asTrimmedString(step.notes) || undefined,
      })
    })
    .filter((node): node is RecipeProcessNode => Boolean(node))
}

export function flattenProcessTree(tree: RecipeProcessNode[]): RecipeTreeRow[] {
  const rows: RecipeTreeRow[] = []
  let executableIndex = 0

  const visit = (
    siblings: RecipeProcessNode[],
    depth: number,
    parent: RecipeProcessNode | null,
    parentPath: string[],
    parentPathNames: string[],
    parentSequence: string[],
    parentIndexPath: number[],
    parentNodeIds: string[],
    rootNodeCode: string | null,
  ) => {
    const sorted = siblings
      .map((node, index) => ({ node, index }))
      .sort((a, b) => a.node.sequence - b.node.sequence || a.node.node_code.localeCompare(b.node.node_code))

    for (const entry of sorted) {
      const node = entry.node
      const path = [...parentPath, node.node_code]
      const pathNames = [...parentPathNames, node.node_name]
      const sequenceParts = [...parentSequence, String(node.sequence)]
      const isExecutable = node.execution_mode === 'executable'
      const executableStepNo = isExecutable ? ++executableIndex * 10 : null
      const row: RecipeTreeRow = {
        node,
        indexPath: [...parentIndexPath, entry.index],
        ancestorNodeIds: parentNodeIds,
        depth,
        parentNodeId: parent?.node_id ?? null,
        parentNodeCode: parent?.node_code ?? null,
        rootNodeCode: rootNodeCode ?? node.node_code,
        path,
        pathNames,
        displaySequence: sequenceParts.join('.'),
        executableStepNo,
      }
      rows.push(row)

      if (Array.isArray(node.children) && node.children.length > 0) {
        visit(node.children, depth + 1, node, path, pathNames, sequenceParts, row.indexPath, [...parentNodeIds, node.node_id], row.rootNodeCode)
      }
    }
  }

  visit(tree, 0, null, [], [], [], [], [], null)
  return rows
}

export function buildCompatibilityStepsFromProcessTree(tree: RecipeProcessNode[]): RecipeFlowStep[] {
  return flattenProcessTree(tree)
    .filter((row) => row.node.execution_mode === 'executable')
    .map((row) => stripUndefined({
      node_id: row.node.node_id,
      step_no: row.executableStepNo ?? 10,
      step_code: row.node.node_code,
      step_name: row.node.node_name,
      step_type: asTrimmedString(row.node.step_type) || row.node.node_type,
      step_template_code: asTrimmedString(row.node.step_template_code) || undefined,
      instructions: asTrimmedString(row.node.instructions) || undefined,
      duration_sec: asNonNegativeInteger(row.node.duration_sec) ?? undefined,
      material_requirements: toObjectArray(row.node.material_requirements),
      material_inputs: compatibilityMaterialInputs(row.node),
      material_outputs: compatibilityMaterialOutputs(row.node),
      equipment_requirements: toObjectArray(row.node.equipment_requirements),
      parameters: toObjectArray(row.node.parameters),
      quality_checks: toObjectArray(row.node.quality_checks),
      data_capture_templates: toObjectArray(row.node.data_capture_templates),
      data_capture_template_codes: toStringArray(row.node.data_capture_template_codes),
      hold_constraints: toObjectArray(row.node.hold_constraints),
      hierarchy: buildHierarchy(row),
      notes: asTrimmedString(row.node.notes) || undefined,
    }))
}

export function buildHierarchy(row: RecipeTreeRow): JsonObject {
  return {
    node_id: row.node.node_id,
    path: row.path,
    path_names: row.pathNames,
    display_sequence: row.displaySequence,
    depth: row.depth,
    parent_node_code: row.parentNodeCode,
    root_node_code: row.rootNodeCode,
  }
}

export function formatProcessPath(rowOrHierarchy: RecipeTreeRow | JsonObject | null | undefined) {
  if (!rowOrHierarchy) return ''
  if ('pathNames' in rowOrHierarchy && Array.isArray(rowOrHierarchy.pathNames)) {
    return rowOrHierarchy.pathNames.join(' / ')
  }
  const hierarchy = rowOrHierarchy as JsonObject
  const pathNames = Array.isArray(hierarchy.path_names) ? hierarchy.path_names : []
  const path = Array.isArray(hierarchy.path) ? hierarchy.path : []
  const values = pathNames.length > 0 ? pathNames : path
  return values.map((value: unknown) => String(value ?? '').trim()).filter(Boolean).join(' / ')
}

export function findProcessNode(tree: RecipeProcessNode[], nodeId: string): LocatedProcessNode | null {
  const visit = (
    siblings: RecipeProcessNode[],
    parent: RecipeProcessNode | null,
    parentIndexPath: number[],
  ): LocatedProcessNode | null => {
    for (let index = 0; index < siblings.length; index += 1) {
      const node = siblings[index]
      const indexPath = [...parentIndexPath, index]
      if (node.node_id === nodeId) {
        return { node, parent, siblings, index, indexPath }
      }
      if (Array.isArray(node.children)) {
        const found = visit(node.children, node, indexPath)
        if (found) return found
      }
    }
    return null
  }
  return visit(tree, null, [])
}

export function replaceProcessNode(tree: RecipeProcessNode[], nodeId: string, replacement: RecipeProcessNode): RecipeProcessNode[] {
  return tree.map((node) => {
    if (node.node_id === nodeId) return deepCloneJson(replacement)
    if (!Array.isArray(node.children)) return deepCloneJson(node)
    return {
      ...deepCloneJson(node),
      children: replaceProcessNode(node.children, nodeId, replacement),
    }
  })
}

export function removeProcessNode(tree: RecipeProcessNode[], nodeId: string): RecipeProcessNode[] {
  return tree
    .filter((node) => node.node_id !== nodeId)
    .map((node) => {
      if (!Array.isArray(node.children)) return deepCloneJson(node)
      return {
        ...deepCloneJson(node),
        children: removeProcessNode(node.children, nodeId),
      }
    })
}

export function insertProcessNode(tree: RecipeProcessNode[], node: RecipeProcessNode, parentNodeId?: string | null, afterNodeId?: string | null): RecipeProcessNode[] {
  if (!parentNodeId) return insertIntoSiblings(tree, node, afterNodeId)

  return tree.map((candidate) => {
    const cloned = deepCloneJson(candidate)
    if (candidate.node_id === parentNodeId) {
      cloned.children = insertIntoSiblings(Array.isArray(candidate.children) ? candidate.children : [], node, afterNodeId)
      return cloned
    }
    if (Array.isArray(candidate.children)) {
      cloned.children = insertProcessNode(candidate.children, node, parentNodeId, afterNodeId)
    }
    return cloned
  })
}

export function moveProcessNode(tree: RecipeProcessNode[], nodeId: string, direction: -1 | 1): RecipeProcessNode[] {
  const cloned = deepCloneJson(tree)
  const found = findProcessNode(cloned, nodeId)
  if (!found) return cloned
  const targetIndex = found.index + direction
  if (targetIndex < 0 || targetIndex >= found.siblings.length) return cloned
  const current = found.siblings[found.index]
  found.siblings.splice(found.index, 1)
  found.siblings.splice(targetIndex, 0, current)
  resequenceSiblings(found.siblings)
  return cloned
}

export function moveProcessNodeTo(tree: RecipeProcessNode[], nodeId: string, targetParentNodeId?: string | null, afterNodeId?: string | null, insertAtStart = false): RecipeProcessNode[] {
  const cloned = deepCloneJson(tree)
  const source = findProcessNode(cloned, nodeId)
  if (!source) return cloned
  if (targetParentNodeId === nodeId || afterNodeId === nodeId) return cloned
  if ((targetParentNodeId ?? null) !== (source.parent?.node_id ?? null)) return cloned

  if (targetParentNodeId) {
    const targetParent = findProcessNode(cloned, targetParentNodeId)
    if (!targetParent || targetParent.node.execution_mode === 'executable') return cloned
    if (isDescendantIndexPath(source.indexPath, targetParent.indexPath)) return cloned
  }

  if (afterNodeId) {
    const afterNode = findProcessNode(cloned, afterNodeId)
    if (!afterNode) return cloned
    if (isDescendantIndexPath(source.indexPath, afterNode.indexPath)) return cloned
    const afterParentNodeId = afterNode.parent?.node_id ?? null
    if ((targetParentNodeId ?? null) !== afterParentNodeId) return cloned
  }

  const [movingNode] = source.siblings.splice(source.index, 1)
  if (!movingNode) return cloned
  resequenceSiblings(source.siblings)

  const targetSiblings = targetParentNodeId
    ? findProcessNode(cloned, targetParentNodeId)?.node.children ?? []
    : cloned

  if (targetParentNodeId) {
    const targetParent = findProcessNode(cloned, targetParentNodeId)
    if (!targetParent) return cloned
    if (!Array.isArray(targetParent.node.children)) targetParent.node.children = []
  }

  const destination = targetParentNodeId
    ? findProcessNode(cloned, targetParentNodeId)?.node.children ?? targetSiblings
    : targetSiblings
  const afterIndex = afterNodeId ? destination.findIndex((candidate) => candidate.node_id === afterNodeId) : -1
  if (afterNodeId && afterIndex < 0) return cloned
  destination.splice(insertAtStart ? 0 : afterIndex >= 0 ? afterIndex + 1 : destination.length, 0, movingNode)
  resequenceSiblings(destination)
  return cloned
}

export function duplicateProcessNode(tree: RecipeProcessNode[], nodeId: string): RecipeProcessNode[] {
  const cloned = deepCloneJson(tree)
  const found = findProcessNode(cloned, nodeId)
  if (!found) return cloned
  const duplicate = cloneNodeWithFreshIds(found.node)
  duplicate.node_code = `${duplicate.node_code}_COPY`
  duplicate.node_name = `${duplicate.node_name} Copy`
  found.siblings.splice(found.index + 1, 0, duplicate)
  resequenceSiblings(found.siblings)
  return cloned
}

export function nextProcessSequence(tree: RecipeProcessNode[], parentNodeId?: string | null) {
  const siblings = parentNodeId ? findProcessNode(tree, parentNodeId)?.node.children ?? [] : tree
  const max = siblings.reduce((value, node) => Math.max(value, node.sequence || 0), 0)
  return max + 10
}

function insertIntoSiblings(siblings: RecipeProcessNode[], node: RecipeProcessNode, afterNodeId?: string | null) {
  const result = deepCloneJson(siblings)
  const insertion = deepCloneJson(node)
  const afterIndex = afterNodeId ? result.findIndex((candidate) => candidate.node_id === afterNodeId) : -1
  if (afterIndex >= 0) result.splice(afterIndex + 1, 0, insertion)
  else result.push(insertion)
  resequenceSiblings(result)
  return result
}

function cloneNodeWithFreshIds(node: RecipeProcessNode): RecipeProcessNode {
  const cloned = deepCloneJson(node)
  cloned.node_id = generateNodeId(cloned.execution_mode === 'executable' ? 'step' : 'node')
  if (Array.isArray(cloned.children)) {
    cloned.children = cloned.children.map(cloneNodeWithFreshIds)
  }
  return cloned
}

function resequenceSiblings(siblings: RecipeProcessNode[]) {
  siblings.forEach((node, index) => {
    node.sequence = (index + 1) * 10
  })
}

function isDescendantIndexPath(sourcePath: number[], targetPath: number[]) {
  return targetPath.length > sourcePath.length && sourcePath.every((value, index) => targetPath[index] === value)
}

function asTrimmedString(value: unknown) {
  return typeof value === 'string' ? value.trim() : ''
}

function asPositiveInteger(value: unknown) {
  const parsed = asInteger(value)
  return parsed != null && parsed >= 1 ? parsed : null
}

function asNonNegativeInteger(value: unknown) {
  const parsed = asInteger(value)
  return parsed != null && parsed >= 0 ? parsed : null
}

function asInteger(value: unknown) {
  if (typeof value === 'number' && Number.isInteger(value)) return value
  if (typeof value === 'string' && value.trim()) {
    const parsed = Number(value)
    return Number.isInteger(parsed) ? parsed : null
  }
  return null
}

function toObjectArray(value: unknown): JsonObject[] {
  return Array.isArray(value) ? value.filter(isJsonObject).map((item) => deepCloneJson(item)) : []
}

function toStringArray(value: unknown): string[] {
  return Array.isArray(value) ? value.map(asTrimmedString).filter((item, index, values) => Boolean(item) && values.indexOf(item) === index) : []
}

function compatibilityMaterialInputs(node: RecipeProcessNode): JsonObject[] {
  const legacy = toObjectArray(node.material_inputs)
  if (legacy.length > 0) return legacy
  return toObjectArray(node.material_requirements)
    .filter((item) => {
      const actionType = asTrimmedString(isJsonObject(item.execution) ? item.execution.action_type : '')
      return Boolean(asTrimmedString(item.material_type) || asTrimmedString(item.material_type_code))
        && actionType !== 'produce'
    })
    .map((item) => stripUndefined({
      ...deepCloneJson(item),
      material_type: asTrimmedString(item.material_type) || asTrimmedString(item.material_type_code),
      material_type_code: asTrimmedString(item.material_type) || asTrimmedString(item.material_type_code),
      material_role: asTrimmedString(item.material_role) || undefined,
      qty: item.qty,
      uom_code: item.uom_code,
      basis: asTrimmedString(item.basis) || undefined,
      requirement_code: asTrimmedString(item.requirement_code) || undefined,
    }))
}

function compatibilityMaterialOutputs(node: RecipeProcessNode): JsonObject[] {
  const legacy = toObjectArray(node.material_outputs)
  if (legacy.length > 0) return legacy
  return toObjectArray(node.material_requirements)
    .filter((item) => Boolean(asTrimmedString(item.output_material_type)))
    .map((item) => stripUndefined({
      ...deepCloneJson(item),
      output_material_type: asTrimmedString(item.output_material_type),
      output_name: asTrimmedString(item.output_name) || asTrimmedString(item.requirement_name) || undefined,
      output_type: asTrimmedString(item.output_type) || undefined,
      qty: item.qty,
      uom_code: item.uom_code,
      basis: asTrimmedString(item.basis) || undefined,
      requirement_code: asTrimmedString(item.requirement_code) || undefined,
    }))
}

function stripUndefined<T extends JsonObject>(value: T): T {
  Object.keys(value).forEach((key) => {
    if (value[key] === undefined) delete value[key]
  })
  return value
}
