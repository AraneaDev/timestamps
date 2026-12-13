import { defineConfig } from 'vitepress'

const repository = 'https://github.com/AraneaDev/timestamps'
const base = '/timestamps/'

export default defineConfig({
  title: 'Timestamps',
  description: 'Message timestamps and a session panel in Claude Code, with timing reports for Claude Code and Codex.',
  base,
  appearance: 'dark',
  head: [['link', { rel: 'icon', href: base + 'clock.svg' }]],
  markdown: { theme: { light: 'github-light', dark: 'github-dark-default' } },
  themeConfig: {
    logo: '/clock.svg',
    nav: [
      { text: 'Guide', link: '/install' },
      { text: 'Reference', link: '/configuration' },
      { text: 'Releases', link: repository + '/releases' },
    ],
    sidebar: [
      { text: 'Guide', items: [
        { text: 'Install and upgrade', link: '/install' },
        { text: 'Reading timestamps', link: '/timestamps' },
        { text: 'Session panel', link: '/panel' },
        { text: 'Reports and history', link: '/reports' },
      ] },
      { text: 'Reference', items: [
        { text: 'Configuration', link: '/configuration' },
        { text: 'Agent notes', link: '/agent-notes' },
        { text: 'How it works', link: '/how-it-works' },
        { text: 'Troubleshooting', link: '/troubleshooting' },
      ] },
    ],
    search: { provider: 'local' },
    outline: [2, 3],
    socialLinks: [{ icon: 'github', link: repository }],
    editLink: { pattern: repository + '/edit/main/docs/:path' },
    footer: {
      message: 'Built by <a href="https://tim-schipper.nl/en">Tim Schipper</a> and released as open source under <a href="https://aranea.dev">aranea.dev</a>.',
      copyright: '<a href="https://aranea.dev/tools/timestamps">Timestamps on aranea.dev</a> · MIT license',
    },
  },
})
