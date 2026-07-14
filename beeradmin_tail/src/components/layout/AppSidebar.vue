<template>
  <aside
    :class="[
      'fixed mt-16 flex flex-col lg:mt-0 top-0 px-[5px] left-0 bg-white dark:bg-gray-900 dark:border-gray-800 text-gray-900 h-screen transition-all duration-300 ease-in-out z-99999 border-r border-gray-200',
      {
        'lg:w-[220px]': isExpanded || isMobileOpen || isHovered,
        'lg:w-[80px]': !isExpanded && !isHovered,
        'translate-x-0 w-[220px]': isMobileOpen,
        '-translate-x-full': !isMobileOpen,
        'lg:translate-x-0': true,
      },
    ]"
    @mouseenter="!isExpanded && (isHovered = true)"
    @mouseleave="isHovered = false"
  >
    <div
      :class="[
        'py-8 flex',
        !isExpanded && !isHovered ? 'lg:justify-center' : 'justify-start',
      ]"
    >
      <router-link to="/">
        <img
          v-if="isExpanded || isHovered || isMobileOpen"
          class="dark:hidden"
          src="/images/logo/beer.svg"
          alt="Logo"
          width="180"
        />
        <img
          v-if="isExpanded || isHovered || isMobileOpen"
          class="hidden dark:block"
          src="/images/logo/beer.svg"
          alt="Logo"
          width="150"
          height="40"
        />
        <img
          v-else
          src="/images/logo/beer-icon.svg"
          alt="Logo"
          width="32"
          height="32"
        />
      </router-link>
    </div>
    <div
      class="flex flex-col overflow-y-auto duration-300 ease-linear no-scrollbar"
    >
      <nav class="mb-6">
        <div class="flex flex-col gap-4">
          <div v-for="(menuGroup, groupIndex) in menuGroups" :key="groupIndex">
            <h2
              :class="[
                'mb-4 text-xs uppercase flex leading-[20px] text-gray-400',
                !isExpanded && !isHovered
                  ? 'lg:justify-center'
                  : 'justify-start',
              ]"
            >
              <template v-if="isExpanded || isHovered || isMobileOpen">
                {{ menuGroup.title }}
              </template>
              <HorizontalDots v-else />
            </h2>
            <ul class="flex flex-col gap-4">
              <li v-for="(item, index) in menuGroup.items" :key="item.name">
                <button
                  v-if="item.subItems"
                  @click="toggleSubmenu(groupIndex, index)"
                  :class="[
                    'menu-item group w-full',
                    {
                      'menu-item-active': isSubmenuOpen(groupIndex, index),
                      'menu-item-inactive': !isSubmenuOpen(groupIndex, index),
                    },
                    !isExpanded && !isHovered
                      ? 'lg:justify-center'
                      : 'lg:justify-start',
                  ]"
                >
                  <span
                    :class="[
                      isSubmenuOpen(groupIndex, index)
                        ? 'menu-item-icon-active'
                        : 'menu-item-icon-inactive',
                    ]"
                  >
                    <component :is="item.icon" class="h-5 w-5 shrink-0" />
                  </span>
                  <span
                    v-if="isExpanded || isHovered || isMobileOpen"
                    class="menu-item-text"
                    >{{ item.name }}</span
                  >
                  <ChevronDownIcon
                    v-if="isExpanded || isHovered || isMobileOpen"
                    :class="[
                      'ml-auto w-5 h-5 transition-transform duration-200',
                      {
                        'rotate-180 text-brand-500': isSubmenuOpen(
                          groupIndex,
                          index
                        ),
                      },
                    ]"
                  />
                </button>
                <router-link
                  v-else-if="item.path"
                  :to="item.path"
                  :class="[
                    'menu-item group',
                    {
                      'menu-item-active': isActive(item.path),
                      'menu-item-inactive': !isActive(item.path),
                    },
                  ]"
                >
                  <span
                    :class="[
                      isActive(item.path)
                        ? 'menu-item-icon-active'
                        : 'menu-item-icon-inactive',
                    ]"
                  >
                    <component :is="item.icon" class="h-5 w-5 shrink-0" />
                  </span>
                  <span
                    v-if="isExpanded || isHovered || isMobileOpen"
                    class="menu-item-text"
                    >{{ item.name }}</span
                  >
                </router-link>
                <transition
                  @enter="startTransition"
                  @after-enter="endTransition"
                  @before-leave="startTransition"
                  @after-leave="endTransition"
                >
                  <div
                    v-show="
                      isSubmenuOpen(groupIndex, index) &&
                      (isExpanded || isHovered || isMobileOpen)
                    "
                  >
                    <ul class="mt-2 space-y-1 ml-9">
                      <li v-for="(subItem, subIndex) in item.subItems" :key="subItem.name">
                        <button
                          v-if="subItem.subItems"
                          type="button"
                          @click="toggleSubmenuChild(groupIndex, index, subIndex)"
                          :class="[
                            'menu-dropdown-item w-full text-left flex items-center',
                            {
                              'menu-dropdown-item-active': isSubmenuChildOpen(
                                groupIndex,
                                index,
                                subIndex
                              ),
                              'menu-dropdown-item-inactive': !isSubmenuChildOpen(
                                groupIndex,
                                index,
                                subIndex
                              ),
                            },
                          ]"
                        >
                          <span
                            v-if="subItem.icon"
                            class="inline-flex h-4 w-4 shrink-0 items-center justify-center"
                          >
                            <component :is="subItem.icon" class="h-4 w-4" />
                          </span>
                          {{ subItem.name }}
                          <ChevronDownIcon
                            class="ml-auto w-4 h-4 transition-transform duration-200"
                            :class="{
                              'rotate-180 text-brand-500': isSubmenuChildOpen(
                                groupIndex,
                                index,
                                subIndex
                              ),
                            }"
                          />
                        </button>
                        <router-link
                          v-else-if="subItem.path"
                          :to="subItem.path"
                          :class="[
                            'menu-dropdown-item',
                            {
                              'menu-dropdown-item-active': isActive(
                                subItem.path
                              ),
                              'menu-dropdown-item-inactive': !isActive(
                                subItem.path
                              ),
                            },
                            subItem.textClass,
                          ]"
                        >
                          <span
                            v-if="subItem.icon"
                            class="inline-flex h-4 w-4 shrink-0 items-center justify-center"
                          >
                            <component :is="subItem.icon" class="h-4 w-4" />
                          </span>
                          {{ subItem.name }}
                          <span class="flex items-center gap-1 ml-auto">
                            <span
                              v-if="subItem.new"
                              :class="[
                                'menu-dropdown-badge',
                                {
                                  'menu-dropdown-badge-active': isActive(
                                    subItem.path
                                  ),
                                  'menu-dropdown-badge-inactive': !isActive(
                                    subItem.path
                                  ),
                                },
                              ]"
                            >
                              new
                            </span>
                            <span
                              v-if="subItem.pro"
                              :class="[
                                'menu-dropdown-badge',
                                {
                                  'menu-dropdown-badge-active': isActive(
                                    subItem.path
                                  ),
                                  'menu-dropdown-badge-inactive': !isActive(
                                    subItem.path
                                  ),
                                },
                              ]"
                            >
                              pro
                            </span>
                          </span>
                        </router-link>
                        <transition
                          @enter="startTransition"
                          @after-enter="endTransition"
                          @before-leave="startTransition"
                          @after-leave="endTransition"
                        >
                          <div
                            v-if="subItem.subItems"
                            v-show="
                              isSubmenuChildOpen(groupIndex, index, subIndex) &&
                              (isExpanded || isHovered || isMobileOpen)
                            "
                          >
                            <ul class="mt-1 space-y-1 ml-4">
                              <li v-for="child in subItem.subItems" :key="child.name">
                                <router-link
                                  v-if="child.path"
                                  :to="child.path"
                                  :class="[
                                    'menu-dropdown-item',
                                    {
                                      'menu-dropdown-item-active': isActive(
                                        child.path
                                      ),
                                      'menu-dropdown-item-inactive': !isActive(
                                        child.path
                                      ),
                                    },
                                    child.textClass,
                                  ]"
                                >
                                  <span
                                    v-if="child.icon"
                                    class="inline-flex h-4 w-4 shrink-0 items-center justify-center"
                                  >
                                    <component :is="child.icon" class="h-4 w-4" />
                                  </span>
                                  {{ child.name }}
                                </router-link>
                              </li>
                            </ul>
                          </div>
                        </transition>
                      </li>
                    </ul>
                  </div>
                </transition>
              </li>
            </ul>
          </div>
        </div>
      </nav>
      <SidebarWidget v-if="isExpanded || isHovered || isMobileOpen" />
    </div>
  </aside>
</template>

<script setup lang="ts">
import { ref, computed, onMounted, watch } from "vue";
import type { Component } from 'vue'
import { useRoute } from "vue-router";
import { useI18n } from 'vue-i18n'
import { DEVELOPMENT_MODE_ENABLED } from '@/lib/devMode'
import { useAuthStore } from '@/stores/auth'
import {
  getCurrentTenantContext,
  getCurrentTenantMembership,
} from '@/modules/tenant/services/tenantContext'
import {
  Beer,
  BookOpenText,
  Boxes,
  Building2,
  Calculator,
  CalendarDays,
  ClipboardCheck,
  ClipboardList,
  Factory,
  FileText,
  FlaskConical,
  KeyRound,
  Package,
  PackageCheck,
  ReceiptJapaneseYen,
  Ruler,
  ScrollText,
  Settings2,
  Ship,
  ShoppingCart,
  Tags,
  Undo2,
  UsersRound,
  Warehouse,
  Wrench,
} from 'lucide-vue-next'

import {
  ChevronDownIcon,
  HorizontalDots,
} from "../../icons";
import SidebarWidget from "./SidebarWidget.vue";
import { useSidebar } from "@/composables/useSidebar";

const route = useRoute();
const { t } = useI18n()
const auth = useAuthStore()
const canSeeUsers = ref(false)
const canSeeSystemAdmin = computed(() => auth.isSystemAdmin)
const canSeeDevelopmentFeatures = computed(() => DEVELOPMENT_MODE_ENABLED || auth.isSystemAdmin)
const developmentMenuTextClass = 'text-red-600 hover:text-red-700 dark:text-red-400 dark:hover:text-red-300'

type MenuItem = {
  name: string
  path?: string
  subItems?: MenuItem[]
  icon?: Component
  new?: boolean
  pro?: boolean
  textClass?: string
}

type MenuGroup = {
  title: string
  items: MenuItem[]
}

const openSubmenuChild = ref<string | null>(null);

const { isExpanded, isMobileOpen, isHovered, openSubmenu } = useSidebar();

const loadUserManagementVisibility = async () => {
  try {
    const ctx = await getCurrentTenantContext()
    if (!ctx.tenantId) {
      canSeeUsers.value = false
      return
    }
    if (auth.isSystemAdmin) {
      canSeeUsers.value = true
      return
    }

    canSeeUsers.value = (await getCurrentTenantMembership()).isTenantAdmin
  } catch {
    canSeeUsers.value = false
  }
}

const menuGroups = computed<MenuGroup[]>(() => [
  {
    title: t('sidebar.group.main'),
    items: [
      // {
      //   icon: GridIcon,
      //   name: t('sidebar.items.dashboard'),
      //   path: "/",
      //   // subItems: [
      //   //   { name: "Ecommerce", path: "/", pro: false },
      //   //   { name: "DashBoard", path: "/beerdash", pro: false }
      //   // ],
      // },
      // {
      //   icon: GridIcon,
      //   name: t('sidebar.items.calendar'),
      //   path: "/calendar",
      //   // subItems: [
      //   //   { name: "Ecommerce", path: "/", pro: false },
      //   //   { name: "DashBoard", path: "/beerdash", pro: false }
      //   // ],
      // },
      // {
      //   icon: CalenderIcon,
      //   name: t('sidebar.items.recipemng'),
      //   subItems: [
      //      { name: t('sidebar.items.recipeList'), path: "/recipeList", pro: false },
      //      { name: t('sidebar.items.batchYield'), path: "/batchYieldSummary", pro: false },

      //   ],
      // },
      {
        icon: Factory,
        name: t('sidebar.items.production'),
        subItems: [
          ...(canSeeDevelopmentFeatures.value ? [{ name: t('sidebar.items.recipeList'), path: "/recipeList", pro: false, icon: BookOpenText, textClass: developmentMenuTextClass }] : []),
          { name: t('sidebar.items.batchList'), path: "/batches", pro: false, icon: ClipboardList },
          ...(canSeeDevelopmentFeatures.value ? [{ name: t('sidebar.items.equipmentScheduleBoard'), path: "/equipment-schedule", pro: false, icon: CalendarDays, textClass: developmentMenuTextClass }] : []),
          { name: t('sidebar.items.fillingReport'), path: "/fillingReport", pro: false, icon: ClipboardCheck },
          // { name: t('sidebar.items.waste'), path: "/waste", pro: false },
        ],
      },
      {
        icon: Warehouse,
        name: t('sidebar.items.inventory'),
        subItems: [
          { name: t('sidebar.items.beerInventory'), path: "/producedBeerInventory", pro: false, icon: Beer },
          ...(canSeeDevelopmentFeatures.value ? [{ name: t('sidebar.items.rawMaterialInventory'), path: "/rawMaterialInventory", pro: false, icon: Boxes, textClass: developmentMenuTextClass }] : []),
          { name: t('sidebar.items.materialPlanning'), path: "/material-planning", pro: false, icon: ClipboardList },
          { name: t('sidebar.items.purchaseOrders'), path: "/purchase-orders", pro: false, icon: ShoppingCart },
          ...(canSeeDevelopmentFeatures.value ? [{ name: t('sidebar.items.equipmentMaterialManagement'), path: "/equipment-materials?tab=stock", pro: false, icon: FlaskConical, textClass: developmentMenuTextClass }] : []),
          ...(canSeeDevelopmentFeatures.value ? [{ name: t('sidebar.items.shuboInventory'), path: "/shuboInventory", pro: false, icon: Boxes, textClass: developmentMenuTextClass }] : []),
        ],
      },
      // {
      //   icon: CalenderIcon,
      //   name: t('sidebar.items.producedBeer'),
      //   path: "/producedBeer",
      // },
      {
        icon: ReceiptJapaneseYen,
        name: t('sidebar.items.liquorTax'),
        subItems: [
          { name: t('sidebar.items.producedBeer'), path: "/producedBeer", pro: false, icon: PackageCheck },
          { name: t('sidebar.items.taxReport'), path: "/taxReports", pro: false, icon: FileText },

          {
            name: t('sidebar.items.reportList'),
            icon: ScrollText,
            subItems: [
              { name: t('sidebar.items.taxableRemovalReport'), path: "/taxableRemovalReport", pro: false, icon: ReceiptJapaneseYen },
              { name: t('sidebar.items.nonTaxableRemovalLedger'), path: "/nonTaxableRemovalLedger", pro: false, icon: FileText },
              { name: t('sidebar.items.exportExemptLedger'), path: "/exportExemptLedger", pro: false, icon: Ship },
              { name: t('sidebar.items.nonTaxableReceiptLedger'), path: "/nonTaxableReceiptLedger", pro: false, icon: Package },
              { name: t('sidebar.items.returnToFactoryLedger'), path: "/returnToFactoryLedger", pro: false, icon: Undo2 },
            ],
          },
          { name: t('sidebar.items.taxYearSummary'), path: "/taxYearSummary", pro: false, icon: Calculator },
          // { name: t('sidebar.items.siteMovements'), path: "/siteMovements", pro: false }
        ],
      },
      // {
      //   icon: CalenderIcon,
      //   name: t('sidebar.items.inventory'),
      //   subItems: [
      //     { name: t('sidebar.items.rawMaterialReceipts'), path: "/rawMaterialReceipts", pro: false },
      //     { name: t('sidebar.items.rawMaterialInventory'), path: "/rawMaterialInventory", pro: false },
      //   ],
      // },
      {
        icon: Wrench,
        name: t('sidebar.items.masterMaintenance'),
        subItems: [
          ...(canSeeDevelopmentFeatures.value ? [{ name: t('sidebar.items.materialMaster'), path: "/MaterialMaster", pro: false, icon: FlaskConical, textClass: developmentMenuTextClass }] : []),
          { name: t('sidebar.items.siteMaster'), path: "/siteMaster", pro: false, icon: Building2 },
          { name: t('sidebar.items.equipmentMaster'), path: "/equipmentMaster", pro: false, icon: Factory },
          { name: t('sidebar.items.packageMaster'), path: "/packageMaster", pro: false, icon: Package },
          // { name: t('sidebar.items.tankMaintenance'), path: "/tankMaintenance", pro: false }
        ],
      },
      {
        icon: Settings2,
        name: t('sidebar.items.systemMaintenance'),
        subItems: [
          { name: t('sidebar.items.alcoholTypeMaster'), path: "/alcoholTypeMaster", pro: false, icon: Tags },
          { name: t('sidebar.items.alcoholTaxMaster'), path: "/alcoholTaxMaster", pro: false, icon: ReceiptJapaneseYen },
          ...(canSeeDevelopmentFeatures.value ? [{ name: t('sidebar.items.TypeMaster'), path: "/TypeMaster", pro: false, icon: Tags, textClass: developmentMenuTextClass }] : []),
          { name: t('sidebar.items.siteTypeMaster'), path: "/siteTypeMaster", pro: false, icon: Building2 },
          { name: t('sidebar.items.uomMaster'), path: "/uomMaster", pro: false, icon: Ruler },
          { name: t('sidebar.items.taxReportProfile'), path: "/taxReportProfile", pro: false, icon: FileText },
        ],
      },
      {
        icon: UsersRound,
        name: t('sidebar.items.userManagement'),
        subItems: [
          ...(canSeeUsers.value ? [{ name: t('sidebar.items.users'), path: "/users", pro: false, icon: UsersRound }] : []),
          ...(canSeeSystemAdmin.value ? [{ name: t('sidebar.items.systemAdmin'), path: "/system-admin", pro: false, icon: Settings2 }] : []),
          { name: t('sidebar.items.changePassword'), path: "/change-password", pro: false, icon: KeyRound },
        ],
      },

      // {
      //   name: "Forms",
      //   icon: ListIcon,
      //   subItems: [
      //     { name: "Form Elements", path: "/form-elements", pro: false },
      //   ],
      // },
      // {
      //   name: "Tables",
      //   icon: TableIcon,
      //   subItems: [{ name: "Basic Tables", path: "/basic-tables", pro: false },
      //     { name: "Basic Tables1", path: "/basic-tables1", pro: false }],
      // },
      // {
      //   name: "Pages",
      //   icon: PageIcon,
      //   subItems: [
      //     { name: "Black Page", path: "/blank", pro: false },
      //     { name: "404 Page", path: "/error-404", pro: false },
      //   ],
      // },
    ],
  },
  // {
  //   title: t('sidebar.group.ai'),
  //   items: [
  //     {
  //       icon: PieChartIcon,
  //       name: t('sidebar.items.beerSalesForecast'),
  //       path: "/beer-sales-forecast",
  //     },
  //     {
  //       icon: BoxCubeIcon,
  //       name: t('sidebar.items.aiOrderAssistant'),
  //       path: "/ai-order-assistant",
  //     },
  //     {
  //       icon: ChatIcon,
  //       name: t('sidebar.items.aiAssistant'),
  //       path: "/ai-assistant",
  //     },
  //   ],
  // },
  // {
  //   title: "Others",
  //   items: [
  //     {
  //       icon: PieChartIcon,
  //       name: "Charts",
  //       subItems: [
  //         { name: "Line Chart", path: "/line-chart", pro: false },
  //         { name: "Bar Chart", path: "/bar-chart", pro: false },
  //       ],
  //     },
  //     {
  //       icon: BoxCubeIcon,
  //       name: "Ui Elements",
  //       subItems: [
  //         { name: "Alerts", path: "/alerts", pro: false },
  //         { name: "Avatars", path: "/avatars", pro: false },
  //         { name: "Badge", path: "/badge", pro: false },
  //         { name: "Buttons", path: "/buttons", pro: false },
  //         { name: "Images", path: "/images", pro: false },
  //         { name: "Videos", path: "/videos", pro: false },
  //       ],
  //     },
  //     {
  //       icon: PlugInIcon,
  //       name: "Authentication",
  //       subItems: [
  //         { name: "Signin", path: "/signin", pro: false },
  //         { name: "Signup", path: "/signup", pro: false },
  //       ],
  //     },
  //     // ... Add other menu items here
  //   ],
  // },
]);

const isActive = (path: string) => route.path === path;

const toggleSubmenu = (groupIndex: number, itemIndex: number) => {
  const key = `${groupIndex}-${itemIndex}`;
  openSubmenu.value = openSubmenu.value === key ? null : key;
};

const toggleSubmenuChild = (groupIndex: number, itemIndex: number, subIndex: number) => {
  const key = `${groupIndex}-${itemIndex}-${subIndex}`;
  openSubmenuChild.value = openSubmenuChild.value === key ? null : key;
};

const isSubItemActive = (subItem: MenuItem) => {
  if (subItem?.path) return isActive(subItem.path);
  if (subItem?.subItems) {
    return subItem.subItems.some((child) => child.path && isActive(child.path));
  }
  return false;
};

const isAnySubmenuRouteActive = computed(() => {
  return menuGroups.value.some((group) =>
    group.items.some(
      (item) =>
        item.subItems && item.subItems.some((subItem) => isSubItemActive(subItem))
    )
  );
});

const isSubmenuOpen = (groupIndex: number, itemIndex: number) => {
  const key = `${groupIndex}-${itemIndex}`;
  return (
    openSubmenu.value === key ||
    (isAnySubmenuRouteActive.value &&
      menuGroups.value[groupIndex].items[itemIndex].subItems?.some((subItem) =>
        isSubItemActive(subItem)
      ))
  );
};

const isSubmenuChildOpen = (groupIndex: number, itemIndex: number, subIndex: number) => {
  const key = `${groupIndex}-${itemIndex}-${subIndex}`;
  const subItem = menuGroups.value[groupIndex].items[itemIndex].subItems?.[subIndex];
  if (!subItem?.subItems) return false;
  return (
    openSubmenuChild.value === key ||
    subItem.subItems.some((child) => child.path && isActive(child.path))
  );
};

const startTransition = (el: Element) => {
  const element = el as HTMLElement;
  element.style.height = "auto";
  const height = element.scrollHeight;
  element.style.height = "0px";
  void element.offsetHeight; // force reflow
  element.style.height = height + "px";
};

const endTransition = (el: Element) => {
  const element = el as HTMLElement;
  element.style.height = "";
};

onMounted(async () => {
  await loadUserManagementVisibility()
})

watch(
  () => [auth.tenantId, auth.isSystemAdmin],
  () => {
    loadUserManagementVisibility().catch(() => undefined)
  },
)
</script>
