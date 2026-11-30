import DefaultTheme from 'vitepress/theme'
import './custom.css'
// @ts-ignore
import PostComments from '../components/post-comments.vue'

export default {
  ...DefaultTheme,
  enhanceApp(ctx) {
    DefaultTheme.enhanceApp(ctx)
    ctx.app.component('PostComments', PostComments)
    ctx.router.onAfterRouteChanged = async (href) => {
      if (import.meta.env.SSR || !ctx.router.route.data.isNotFound) return
      // 客户端缺页先交由服务器确认，避免将资源加载失败也直接跳转到百度。
      try {
        const response = await fetch(href, { method: 'HEAD', redirect: 'manual' })
        if (response.type === 'opaqueredirect') window.location.replace(href)
      } catch {
        // 网络故障保留当前状态，不反复刷新页面。
      }
    }
  },
}
