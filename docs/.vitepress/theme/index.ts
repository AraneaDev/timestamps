import { h } from 'vue'
import DefaultTheme from 'vitepress/theme-without-fonts'
import type { Theme } from 'vitepress'
import overview from '../../../assets/pane.webp'
import './style.css'

export default {
  extends: DefaultTheme,
  Layout: () =>
    h(DefaultTheme.Layout, null, {
      'home-hero-image': () =>
        h('figure', { class: 'panel-preview' }, [
          h('img', {
            src: overview,
            alt: 'Overview showing time spent waiting, slow calls and the longest turns',
            fetchpriority: 'high',
          }),
          h('figcaption', '/timestamps · Overview in Claude Code'),
        ]),
    }),
} satisfies Theme
