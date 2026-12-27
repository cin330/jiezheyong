const paths = {
  code: 'm7 7-5 5 5 5m10-10 5 5-5 5M14 4l-4 16',
  link: 'm10 14 4-4m-5 0-3 1-2 2a5 5 0 0 0 7 7l3-3 1-2M9 9l1-2 3-3a5 5 0 1 1 7 7l-2 2-3 1',
  text: 'M5 3h10l4 4v14H5zM14 3v5h5M9 12h6M9 16h4',
  image:
    'M5 3h14q2 0 2 2v14q0 2-2 2H5q-2 0-2-2V5q0-2 2-2ZM3 17l6-6 5 5 3-3 4 4M16 7a1.5 1.5 0 1 0 .01 3A1.5 1.5 0 0 0 16 7',
  copy: 'M10 8h9q2 0 2 2v9q0 2-2 2h-9q-2 0-2-2v-9q0-2 2-2ZM15 5q0-2-2-2H5Q3 3 3 5v8q0 2 2 2',
  refresh: 'M20 10a8 8 0 0 0-14-4L3 9m0-5v5h5m-4 5a8 8 0 0 0 14 4l3-3m0 5v-5h-5',
  done: 'M22 12a10 10 0 1 1-20 0 10 10 0 0 1 20 0Zm-15 0 3.5 3.5L17 9',
  restore: 'M4 4v6h6m-6 0a8.5 8.5 0 1 1 2 8M12 7v5l3 2',
  more: 'M5 12h.01M12 12h.01M19 12h.01',
  open: 'M14 3h7v7m0-7L11 13M9 5H5a2 2 0 0 0-2 2v12q0 2 2 2h12q2 0 2-2v-4',
  save: 'M12 3v12m-5-5 5 5 5-5M4 15v4q0 2 2 2h12q2 0 2-2v-4',
  inbox: 'M2 13l4-9h12l4 9v7H2zM2 13h6l2 3h4l2-3h6',
  settings:
    'M4 6h5m4 0h7M4 12h10m4 0h2M4 18h2m4 0h10M13 6a2 2 0 1 1-4 0 2 2 0 1 1 4 0M18 12a2 2 0 1 1-4 0 2 2 0 1 1 4 0M10 18a2 2 0 1 1-4 0 2 2 0 1 1 4 0',
  close: 'M6 6l12 12M6 18 18 6',
  send: 'm21 3-7 18-4-8-8-4 19-6ZM10 13 21 3',
  delete: 'M3 6h18M9 3h6M5 6l1 15h12l1-15M10 10v7m4-7v7',
  shield: 'm12 2 9 4c0 9-3 13-9 16-6-3-9-7-9-16ZM8 12l3 3 5-6',
  down: 'm6 9 6 6 6-6',
  folder: 'M3 5h7l2 3h9v12H3Z',
  archive: 'M21 8v13H3V8M1 3h22v5H1zM10 12h4',
  wifi: 'M2 8q10-9 20 0M5 12q7-7 14 0M8.5 16q3.5-3.5 7 0M12 20h.01',
}
export function icon(name) {
  const svg = document.createElementNS('http://www.w3.org/2000/svg', 'svg')
  svg.setAttribute('viewBox', '0 0 24 24')
  svg.setAttribute('aria-hidden', 'true')
  const path = document.createElementNS(svg.namespaceURI, 'path')
  path.setAttribute('d', paths[name])
  if (name === 'more') path.setAttribute('stroke-width', '4')
  svg.append(path)
  return svg
}
document.querySelectorAll('[data-icon]').forEach((el) => el.prepend(icon(el.dataset.icon)))
