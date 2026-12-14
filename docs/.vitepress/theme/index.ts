import { h } from 'vue'
import DefaultTheme from 'vitepress/theme-without-fonts'
import type { Theme } from 'vitepress'
import recording from '../../../assets/timestamps.webp'
import './style.css'

export default {
  extends: DefaultTheme,
  Layout: () =>
    h(DefaultTheme.Layout, null, {
      'home-hero-image': () =>
        h('figure', { class: 'recording-preview' }, [
          h('img', {
            src: recording,
            alt: 'Two quick replies and a slow one in Claude Code, each with its time and duration',
            fetchpriority: 'high',
          }),
          h('figcaption', 'Each reply shows when it came and how long it took'),
        ]),
    }),
} satisfies Theme
