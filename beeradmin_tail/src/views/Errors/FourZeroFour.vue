<template>
  <main class="flex min-h-screen items-center bg-white px-6 py-12 dark:bg-gray-950">
    <section class="mx-auto grid w-full max-w-5xl gap-10 lg:grid-cols-[minmax(0,1fr)_320px] lg:items-center">
      <div class="min-w-0">
        <router-link to="/" class="inline-flex items-center" aria-label="Craft Beer Admin">
          <img src="/images/logo/beer.svg" alt="Craft Beer Admin" class="h-9 w-auto dark:hidden" />
          <img src="/images/logo/beer.svg" alt="Craft Beer Admin" class="hidden h-9 w-auto dark:block" />
        </router-link>

        <p class="mt-10 text-sm font-semibold uppercase tracking-[0.16em] text-gray-500 dark:text-gray-400">
          404
        </p>
        <h1 class="mt-4 max-w-2xl text-3xl font-semibold text-gray-900 dark:text-white sm:text-4xl">
          Page not found
        </h1>
        <p class="mt-4 max-w-2xl text-base leading-7 text-gray-600 dark:text-gray-300">
          The page may have moved, the address may be incorrect, or your current account may not have
          access to this route.
        </p>

        <div class="mt-8 flex flex-wrap items-center gap-3">
          <router-link
            to="/"
            class="inline-flex h-11 items-center justify-center rounded-lg bg-brand-500 px-5 text-sm font-medium text-white shadow-theme-xs hover:bg-brand-600"
          >
            Back to home
          </router-link>
          <button
            type="button"
            class="inline-flex h-11 items-center justify-center rounded-lg border border-gray-300 bg-white px-5 text-sm font-medium text-gray-700 shadow-theme-xs hover:bg-gray-50 dark:border-gray-700 dark:bg-gray-900 dark:text-gray-300 dark:hover:bg-white/[0.03]"
            @click="goBack"
          >
            Go back
          </button>
        </div>
      </div>

      <aside class="hidden rounded-lg border border-gray-200 bg-gray-50 p-6 dark:border-gray-800 dark:bg-gray-900/60 lg:block">
        <div class="text-7xl font-semibold leading-none text-gray-900 dark:text-white">404</div>
        <div class="mt-5 h-px bg-gray-200 dark:bg-gray-800"></div>
        <p class="mt-5 text-sm leading-6 text-gray-600 dark:text-gray-300">
          If this page should exist, check the route, tenant context, and user permission settings.
        </p>
      </aside>
    </section>
  </main>
</template>

<script setup lang="ts">
function goBack() {
  if (window.history.length > 1) {
    window.history.back()
    return
  }

  window.location.assign('/')
}
</script>
