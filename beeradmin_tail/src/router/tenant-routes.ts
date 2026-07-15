import type { RouteRecordRaw } from 'vue-router'

export const tenantRoutes: RouteRecordRaw[] = [
  {
    path: '/',
    name: '概要',
    component: () => import('@/views/Pages/BatchList.vue'),
    meta: {
      title: 'eCommerce Dashboard',
      requiresAuth: true,
    },
  },
  {
    path: '/recipeEdit/:recipeId/:versionId?',
    name: 'レシピ編集',
    component: () => import('@/views/Pages/RecipeEdit.vue'),
    meta: {
      title: 'レシピ編集',
      requiresAuth: true,
      requiresDevelopmentMode: true,
    },
  },
  {
    path: '/recipePreview/:recipeId/:versionId',
    name: 'recipePreview',
    component: () => import('@/views/Pages/RecipePreview.vue'),
    meta: {
      title: 'Recipe Preview',
      requiresAuth: true,
      requiresDevelopmentMode: true,
    },
  },
  {
    path: '/recipeEdit/:recipeId/:versionId/item/:kind/:section/:index?',
    name: 'recipeItemEditor',
    component: () => import('@/views/Pages/RecipeMaterialOutputEditor.vue'),
    meta: {
      title: 'Recipe Item Editor',
      requiresAuth: true,
      requiresDevelopmentMode: true,
    },
  },
  {
    path: '/recipeEdit/:recipeId/:versionId/step/:index?',
    name: 'recipeStepEditor',
    component: () => import('@/views/Pages/RecipeStepEditor.vue'),
    meta: {
      title: 'Recipe Step Editor',
      requiresAuth: true,
      requiresDevelopmentMode: true,
    },
  },
  {
    path: '/recipeEdit/:recipeId/:versionId/step-node/:nodeId?',
    name: 'recipeStepNodeEditor',
    component: () => import('@/views/Pages/RecipeStepEditor.vue'),
    meta: {
      title: 'Recipe Step Node Editor',
      requiresAuth: true,
      requiresDevelopmentMode: true,
    },
  },
  {
    path: '/recipeList',
    name: 'レシピ管理',
    component: () => import('@/views/Pages/RecipeList.vue'),
    meta: {
      title: 'レシピ管理',
      requiresAuth: true,
      requiresDevelopmentMode: true,
    },
  },
  {
    path: '/batches',
    name: 'batches',
    component: () => import('@/views/Pages/BatchList.vue'),
    meta: {
      title: 'Batch Management',
      requiresAuth: true,
    },
  },
  {
    path: '/batches/:batchId',
    name: 'batchEdit',
    component: () => import('@/views/Pages/BatchEdit.vue'),
    meta: {
      title: 'Batch Actual Entry',
      requiresAuth: true,
    },
  },
  {
    path: '/batches/:batchId/step/:stepId',
    name: 'batchStepExecution',
    component: () => import('@/views/Pages/BatchStepExecution.vue'),
    meta: {
      title: 'Batch Step Execution Detail',
      requiresAuth: true,
      requiresDevelopmentMode: true,
    },
  },
  {
    path: '/batches/:batchId/step-definition/new',
    name: 'batchStepDefinitionCreate',
    component: () => import('@/views/Pages/RecipeStepEditor.vue'),
    meta: {
      title: 'Batch Step Definition',
      requiresAuth: true,
      requiresAdmin: true,
      requiresDevelopmentMode: true,
    },
  },
  {
    path: '/batches/:batchId/execution-summary',
    name: 'batchExecutionSummary',
    component: () => import('@/views/Pages/BatchExecutionSummary.vue'),
    meta: {
      title: 'Batch Execution Summary',
      requiresAuth: true,
      requiresDevelopmentMode: true,
    },
  },
  {
    path: '/batches/:batchId/packing',
    name: 'batchPacking',
    component: () => import('@/views/Pages/BatchPacking.vue'),
    meta: {
      title: 'Batch Packing',
      requiresAuth: true,
    },
  },
  {
    path: '/batches/:batchId/lot-dag',
    name: 'batchLotDag',
    component: () => import('@/views/Pages/BatchLotDag.vue'),
    meta: {
      title: 'lot movement diagram for the batch',
      requiresAuth: true,
    },
  },
  {
    path: '/waste',
    name: 'waste',
    component: () => import('@/views/Pages/WasteList.vue'),
    meta: {
      title: 'Waste Management',
      requiresAuth: true,
    },
  },
  {
    path: '/calendar',
    name: 'Calendar',
    component: () => import('@/views/Others/Calendar.vue'),
    meta: {
      title: 'Calendar',
      requiresAuth: true,
    },
  },
  {
    path: '/beer-sales-forecast',
    name: 'BeerSalesForecast',
    component: () => import('@/views/Pages/BeerSalesForecast.vue'),
    meta: {
      title: 'AI Sales Forecast',
      requiresAuth: true,
    },
  },
  {
    path: '/ai-assistant',
    name: 'AIAssistant',
    component: () => import('@/views/Pages/AIAssistant.vue'),
    meta: {
      title: 'AI Assistant',
      requiresAuth: true,
    },
  },
  {
    path: '/ai-order-assistant',
    name: 'AIOrderAssistant',
    component: () => import('@/views/Pages/AIOrderAssistant.vue'),
    meta: {
      title: 'AI Order Assistant',
      requiresAuth: true,
    },
  },
  {
    path: '/alcoholTypeMaster',
    name: 'alcoholTypeMaster',
    component: () => import('@/views/Pages/AlcoholTypeMaster.vue'),
    meta: {
      title: 'Alcohol Type Master',
      requiresAuth: true,
    },
  },
  {
    path: '/alcoholTaxMaster',
    name: 'alcoholTaxMaster',
    component: () => import('@/views/Pages/AlcoholTaxMaster.vue'),
    meta: {
      title: 'Alcohol Tax Master',
      requiresAuth: true,
    },
  },
  {
    path: '/TypeMaster',
    name: 'TypeMaster',
    component: () => import('@/views/Pages/TypeMaster.vue'),
    meta: {
      title: 'Type Management',
      requiresAuth: true,
      requiresDevelopmentMode: true,
    },
  },
  {
    path: '/taxYearSummary',
    name: 'TaxYearSummary',
    component: () => import('@/views/Pages/TaxYearSummary.vue'),
    meta: {
      title: 'Tax Year Summary',
      requiresAuth: true,
    },
  },
  {
    path: '/taxReports',
    name: 'TaxReport',
    component: () => import('@/views/Pages/TaxReport.vue'),
    meta: {
      title: 'Tax Report',
      requiresAuth: true,
    },
  },
  {
    path: '/taxReportProfile',
    name: 'TaxReportProfile',
    component: () => import('@/views/Pages/TaxReportProfile.vue'),
    meta: {
      title: 'Tax Report Profile',
      requiresAuth: true,
    },
  },
  {
    path: '/taxReports/new',
    name: 'TaxReportCreate',
    component: () => import('@/views/Pages/TaxReportEditor.vue'),
    meta: {
      title: 'Create Tax Report',
      requiresAuth: true,
    },
  },
  {
    path: '/taxReports/:id',
    name: 'TaxReportEdit',
    component: () => import('@/views/Pages/TaxReportEditor.vue'),
    meta: {
      title: 'Edit Tax Report',
      requiresAuth: true,
    },
  },
  {
    path: '/taxableRemovalReport',
    name: 'TaxableRemovalReport',
    component: () => import('@/views/Pages/TaxableRemovalReport.vue'),
    meta: {
      title: 'Taxable Removal Report',
      requiresAuth: true,
    },
  },
  {
    path: '/nonTaxableRemovalLedger',
    name: 'NonTaxableRemovalLedger',
    component: () => import('@/views/Pages/TaxLedgerReport.vue'),
    meta: {
      title: 'Non-taxable Removal Ledger',
      requiresAuth: true,
      ledgerKey: 'nonTaxableRemoval',
    },
  },
  {
    path: '/exportExemptLedger',
    name: 'ExportExemptLedger',
    component: () => import('@/views/Pages/TaxLedgerReport.vue'),
    meta: {
      title: 'Export Exemption Ledger',
      requiresAuth: true,
      ledgerKey: 'exportExempt',
    },
  },
  {
    path: '/nonTaxableReceiptLedger',
    name: 'NonTaxableReceiptLedger',
    component: () => import('@/views/Pages/TaxLedgerReport.vue'),
    meta: {
      title: 'Non-taxable Receipt Ledger',
      requiresAuth: true,
      ledgerKey: 'nonTaxableReceipt',
    },
  },
  {
    path: '/returnToFactoryLedger',
    name: 'ReturnToFactoryLedger',
    component: () => import('@/views/Pages/TaxLedgerReport.vue'),
    meta: {
      title: 'Return Ledger',
      requiresAuth: true,
      ledgerKey: 'returnToFactory',
    },
  },
  {
    path: '/siteMovements',
    name: 'SiteMovements',
    component: () => import('@/views/Pages/SiteMovement.vue'),
    meta: {
      title: 'Site Movements',
      requiresAuth: true,
    },
  },
  {
    path: '/uomMaster',
    name: '単位マスタ',
    component: () => import('@/views/Pages/UomMaster.vue'),
    meta: {
      title: 'Unit of Measure',
      requiresAuth: true,
    },
  },
  {
    path: '/rawMaterialReceipts',
    name: 'RawMaterialReceipts',
    component: () => import('@/views/Pages/RawMaterialReceipts.vue'),
    meta: {
      title: 'Raw Material Receipts',
      requiresAuth: true,
    },
  },
  {
    path: '/rawMaterialInventory/edit/:lotId?',
    name: 'RawMaterialInventoryEdit',
    component: () => import('@/views/Pages/RawMaterialInventoryEdit.vue'),
    meta: {
      title: 'Raw Material Inventory Edit',
      requiresAuth: true,
    },
  },
  {
    path: '/intermediateInventory/edit/:lotId?',
    name: 'IntermediateInventoryEdit',
    component: () => import('@/views/Pages/RawMaterialInventoryEdit.vue'),
    meta: {
      title: 'Intermediate Inventory Edit',
      requiresAuth: true,
      requiresDevelopmentMode: true,
    },
  },
  {
    path: '/rawMaterialInventory',
    name: 'RawMaterialInventory',
    component: () => import('@/views/Pages/RawMaterialInventoryWorkspace.vue'),
    meta: {
      title: 'Raw Material Inventory',
      requiresAuth: true,
    },
  },
  {
    path: '/material-planning',
    name: 'MaterialPlanning',
    redirect: (to) => ({
      path: '/rawMaterialInventory',
      query: { ...to.query, tab: 'planning' },
    }),
    meta: {
      title: 'Material Planning',
      requiresAuth: true,
    },
  },
  {
    path: '/purchase-orders',
    name: 'PurchaseOrders',
    redirect: (to) => ({
      path: '/rawMaterialInventory',
      query: { ...to.query, tab: 'orders' },
    }),
    meta: {
      title: 'Purchase Orders',
      requiresAuth: true,
    },
  },
  {
    path: '/purchase-orders/:orderId',
    name: 'PurchaseOrderDetail',
    redirect: (to) => ({
      path: '/rawMaterialInventory',
      query: { ...to.query, tab: 'orders', orderId: String(to.params.orderId) },
    }),
    meta: {
      title: 'Purchase Order Detail',
      requiresAuth: true,
    },
  },
  {
    path: '/intermediateInventory',
    name: 'IntermediateInventory',
    component: () => import('@/views/Pages/RawMaterialInventory.vue'),
    meta: {
      title: 'Intermediate Inventory',
      requiresAuth: true,
      requiresDevelopmentMode: true,
    },
  },
  {
    path: '/equipment-materials',
    name: 'EquipmentMaterialManagement',
    component: () => import('@/views/Pages/EquipmentMaterialManagement.vue'),
    meta: {
      title: 'Equipment Material Management',
      requiresAuth: true,
      requiresDevelopmentMode: true,
    },
  },
  {
    path: '/equipment-material-inventory',
    name: 'EquipmentMaterialInventory',
    redirect: (to) => ({ path: '/equipment-materials', query: { ...to.query, tab: 'stock' } }),
    meta: {
      title: 'Equipment Material Inventory',
      requiresAuth: true,
      requiresDevelopmentMode: true,
    },
  },
  {
    path: '/equipment-material-movements',
    name: 'EquipmentMaterialMovements',
    redirect: (to) => ({
      path: '/equipment-materials',
      query: { ...to.query, tab: to.query.tab ?? (to.query.lot ? 'register' : 'history') },
    }),
    meta: {
      title: 'Equipment Material Movements',
      requiresAuth: true,
      requiresDevelopmentMode: true,
    },
  },
  {
    path: '/shuboInventory',
    name: 'ShuboInventory',
    component: () => import('@/views/Pages/ShuboInventory.vue'),
    meta: {
      title: 'Shubo Inventory',
      requiresAuth: true,
      requiresDevelopmentMode: true,
    },
  },
  {
    path: '/producedBeer',
    name: 'ProducedBeer',
    component: () => import('@/views/Pages/ProducedBeer.vue'),
    meta: {
      title: 'Inbound/Outbound Register',
      requiresAuth: true,
    },
  },
  {
    path: '/producedBeerInventory',
    name: 'ProducedBeerInventory',
    component: () => import('@/views/Pages/ProducedBeerInventory.vue'),
    meta: {
      title: 'Inventory Management',
      requiresAuth: true,
    },
  },
  {
    path: '/producedBeerInventory/unpack/:lotId',
    name: 'ProducedBeerUnpacking',
    component: () => import('@/views/Pages/ProducedBeerUnpacking.vue'),
    meta: {
      title: 'Packaged Beer Unpacking',
      requiresAuth: true,
    },
  },
  {
    path: '/fillingReport',
    name: 'FillingReport',
    component: () => import('@/views/Pages/FillingReport.vue'),
    meta: {
      title: 'Filling Report',
      requiresAuth: true,
    },
  },
  {
    path: '/equipment-schedule',
    name: 'equipmentScheduleBoard',
    component: () => import('@/views/Pages/EquipmentScheduleBoard.vue'),
    meta: {
      title: 'Equipment Schedule Board',
      requiresAuth: true,
    },
  },
  {
    path: '/producedBeerMovement',
    name: 'ProducedBeerMovement',
    component: () => import('@/views/Pages/ProducedBeerMovementEdit.vue'),
    meta: {
      title: 'Produced Beer Movement',
      requiresAuth: true,
    },
  },
  {
    path: '/producedBeerMovementFast',
    name: 'ProductMoveFast',
    component: () => import('@/views/Pages/ProductMoveFast.vue'),
    meta: {
      title: 'Product Move Fast',
      requiresAuth: true,
    },
  },
  {
    path: '/tankMaintenance',
    name: 'TankMaintenance',
    component: () => import('@/views/Pages/TankMaintenance.vue'),
    meta: {
      title: 'Tank Maintenance',
      requiresAuth: true,
    },
  },
  {
    path: '/siteTypeMaster',
    name: 'サイト種別マスタ',
    component: () => import('@/views/Pages/SiteTypeMaster.vue'),
    meta: {
      title: 'Site Type Master',
      requiresAuth: true,
    },
  },
  {
    path: '/siteMaster',
    name: 'サイトマスタ',
    component: () => import('@/views/Pages/SiteMaster.vue'),
    meta: {
      title: 'Site Master',
      requiresAuth: true,
    },
  },
  {
    path: '/equipmentMaster',
    name: '設備マスタ',
    component: () => import('@/views/Pages/EquipmentMaster.vue'),
    meta: {
      title: 'Equipment Master',
      requiresAuth: true,
    },
  },
  {
    path: '/batchYieldSummary',
    name: 'BatchYieldSummary',
    component: () => import('@/views/Pages/BatchYieldSummary.vue'),
    meta: {
      title: 'Batch Yield Summary',
      requiresAuth: true,
    },
  },
  {
    path: '/packageMaster',
    name: 'packageMaster',
    component: () => import('@/views/Pages/PackageMaster.vue'),
    meta: {
      title: 'Package Master',
      requiresAuth: true,
    },
  },
  {
    path: '/MaterialMaster',
    name: '原材料マスタ',
    component: () => import('@/views/Pages/MaterialMaster.vue'),
    meta: {
      title: 'Material Master',
      requiresAuth: true,
      requiresDevelopmentMode: true,
    },
  },
  {
    path: '/users',
    name: 'User Management',
    component: () => import('@/views/Pages/UserManagement.vue'),
    meta: {
      title: 'User Management',
      requiresAuth: true,
      requiresAdmin: true,
    },
  },
  {
    path: '/change-password',
    name: 'Change Password',
    component: () => import('@/views/Others/ChangePassword.vue'),
    meta: {
      title: 'Change Password',
      requiresAuth: true,
    },
  },
  {
    path: '/form-elements',
    name: 'Form Elements',
    component: () => import('@/views/Forms/FormElements.vue'),
    meta: {
      title: 'Form Elements',
      requiresAuth: true,
    },
  },
  {
    path: '/basic-tables',
    name: 'Basic Tables',
    component: () => import('@/views/Tables/BasicTables.vue'),
    meta: {
      title: 'Basic Tables',
      requiresAuth: true,
    },
  },
  {
    path: '/basic-tables1',
    name: 'Basic Tables1',
    component: () => import('@/views/Tables/BasicTables1.vue'),
    meta: {
      title: 'Basic Tables1',
      requiresAuth: true,
    },
  },
  {
    path: '/line-chart',
    name: 'Line Chart',
    component: () => import('@/views/Chart/LineChart/LineChart.vue'),
    meta: {
      title: 'Line Chart',
      requiresAuth: true,
    },
  },
  {
    path: '/bar-chart',
    name: 'Bar Chart',
    component: () => import('@/views/Chart/BarChart/BarChart.vue'),
    meta: {
      title: 'Bar Chart',
      requiresAuth: true,
    },
  },
  {
    path: '/alerts',
    name: 'Alerts',
    component: () => import('@/views/UiElements/Alerts.vue'),
    meta: {
      title: 'Alerts',
      requiresAuth: true,
    },
  },
  {
    path: '/avatars',
    name: 'Avatars',
    component: () => import('@/views/UiElements/Avatars.vue'),
    meta: {
      title: 'Avatars',
      requiresAuth: true,
    },
  },
  {
    path: '/badge',
    name: 'Badge',
    component: () => import('@/views/UiElements/Badges.vue'),
    meta: {
      title: 'Badge',
      requiresAuth: true,
    },
  },
  {
    path: '/buttons',
    name: 'Buttons',
    component: () => import('@/views/UiElements/Buttons.vue'),
    meta: {
      title: 'Buttons',
      requiresAuth: true,
    },
  },
  {
    path: '/images',
    name: 'Images',
    component: () => import('@/views/UiElements/Images.vue'),
    meta: {
      title: 'Images',
      requiresAuth: true,
    },
  },
  {
    path: '/videos',
    name: 'Videos',
    component: () => import('@/views/UiElements/Videos.vue'),
    meta: {
      title: 'Videos',
      requiresAuth: true,
    },
  },
  {
    path: '/blank',
    name: 'Blank',
    component: () => import('@/views/Pages/BlankPage.vue'),
    meta: {
      title: 'Blank',
      requiresAuth: true,
    },
  },
  {
    path: '/error-404',
    name: '404 Error',
    component: () => import('@/views/Errors/FourZeroFour.vue'),
    meta: {
      title: '404 Error',
    },
  },
  {
    path: '/signin',
    name: 'Signin',
    component: () => import('@/views/Auth/Signin.vue'),
    meta: {
      title: 'Signin',
    },
  },
  {
    path: '/signup',
    name: 'Signup',
    redirect: '/signin',
    meta: {
      title: 'Signup',
    },
  },
  {
    path: '/accept-invite',
    name: 'AcceptInvite',
    component: () => import('@/views/Auth/AcceptInvite.vue'),
    meta: {
      title: 'Accept Invite',
      public: true,
    },
  },
  {
    path: '/reset-password',
    name: 'ResetPassword',
    component: () => import('@/views/Auth/AcceptInvite.vue'),
    meta: {
      title: 'Reset Password',
      public: true,
    },
  },
]
