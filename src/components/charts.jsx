import React from 'react'

const PALETTE = ['#1f7a5c', '#c2703d', '#3b6ea5', '#8b5cb8', '#a8425a']

function niceMax(values) {
  const max = Math.max(...values.filter(v => Number.isFinite(v)), 0)
  if (max <= 0) return 1
  const padded = max * 1.15
  const pow = 10 ** Math.floor(Math.log10(padded))
  return Math.ceil(padded / pow) * pow
}

export function BarChart({ data = [], height = 230, color = '#1f7a5c', unit = '', emptyLabel = '—' }) {
  const rows = data.filter(Boolean)
  const numeric = rows.map(row => {
    if (row.value === null || row.value === undefined || row.value === '') return null
    const value = Number(row.value)
    return Number.isFinite(value) ? value : null
  })
  const hasValue = numeric.some(value => value !== null)
  if (rows.length === 0 || !hasValue) {
    return <div className="chart-empty">{emptyLabel}</div>
  }
  const width = 640
  const padTop = 22
  const padBottom = 44
  const padSide = 18
  const plotHeight = height - padTop - padBottom
  const max = niceMax(rows.map(r => Number(r.value)))
  const slot = (width - padSide * 2) / rows.length
  const barWidth = Math.min(52, slot * 0.6)

  return (
    <svg className="chart" viewBox={`0 0 ${width} ${height}`} role="img" preserveAspectRatio="xMidYMid meet">
      {[0, 0.25, 0.5, 0.75, 1].map(ratio => {
        const y = padTop + plotHeight * (1 - ratio)
        return (
          <g key={ratio}>
            <line x1={padSide} x2={width - padSide} y1={y} y2={y} className="grid-line" />
            <text x={padSide - 4} y={y + 3} textAnchor="end" className="axis-text">{Math.round(max * ratio)}</text>
          </g>
        )
      })}
      {rows.map((row, index) => {
        const value = Number(row.value)
        const valid = Number.isFinite(value) && value >= 0
        const h = valid ? Math.max(2, (value / max) * plotHeight) : 0
        const x = padSide + slot * index + (slot - barWidth) / 2
        const y = padTop + plotHeight - h
        return (
          <g key={`${row.label}-${index}`}>
            {valid ? <rect x={x} y={y} width={barWidth} height={h} rx="4" fill={row.color || color} /> : null}
            <text x={x + barWidth / 2} y={y - 6} textAnchor="middle" className="value-text">
              {valid ? `${Math.round(value * 100) / 100}${unit}` : '—'}
            </text>
            <text x={x + barWidth / 2} y={height - 14} textAnchor="middle" className="axis-text">
              {row.label}
            </text>
          </g>
        )
      })}
    </svg>
  )
}

export function LineChart({ series = [], height = 250, emptyLabel = '—' }) {
  const usable = series.filter(s => s && Array.isArray(s.points) && s.points.length > 0)
  if (usable.length === 0) {
    return <div className="chart-empty">{emptyLabel}</div>
  }
  const width = 660
  const padTop = 20
  const padBottom = 42
  const padLeft = 34
  const padRight = 16
  const plotW = width - padLeft - padRight
  const plotH = height - padTop - padBottom

  const allDates = Array.from(new Set(usable.flatMap(s => s.points.map(p => p.date)))).sort()
  const allValues = usable.flatMap(s => s.points.map(p => Number(p.value))).filter(Number.isFinite)
  const max = niceMax(allValues)
  const min = 0

  const xFor = date => {
    if (allDates.length === 1) return padLeft + plotW / 2
    const index = allDates.indexOf(date)
    return padLeft + (index / (allDates.length - 1)) * plotW
  }
  const yFor = value => padTop + plotH - ((Number(value) - min) / (max - min || 1)) * plotH

  return (
    <div className="line-chart-wrap">
      <svg className="chart" viewBox={`0 0 ${width} ${height}`} role="img" preserveAspectRatio="xMidYMid meet">
        {[0, 0.25, 0.5, 0.75, 1].map(ratio => {
          const y = padTop + plotH * (1 - ratio)
          return (
            <g key={ratio}>
              <line x1={padLeft} x2={width - padRight} y1={y} y2={y} className="grid-line" />
              <text x={padLeft - 6} y={y + 3} textAnchor="end" className="axis-text">{Math.round(max * ratio)}</text>
            </g>
          )
        })}
        {usable.map((s, si) => {
          const points = [...s.points].sort((a, b) => String(a.date).localeCompare(String(b.date)))
          const path = points.map(p => `${xFor(p.date)},${yFor(p.value)}`).join(' ')
          const color = s.color || PALETTE[si % PALETTE.length]
          return (
            <g key={s.name || si}>
              <polyline points={path} fill="none" stroke={color} strokeWidth="2.4" strokeLinejoin="round" strokeLinecap="round" />
              {points.map((p, pi) => (
                <circle key={pi} cx={xFor(p.date)} cy={yFor(p.value)} r="3.2" fill={color} />
              ))}
            </g>
          )
        })}
        <text x={padLeft} y={height - 12} textAnchor="start" className="axis-text">{allDates[0]}</text>
        {allDates.length > 1 ? <text x={width - padRight} y={height - 12} textAnchor="end" className="axis-text">{allDates[allDates.length - 1]}</text> : null}
      </svg>
      <div className="legend">
        {usable.map((s, si) => (
          <span key={s.name || si} className="legend-item">
            <i style={{ background: s.color || PALETTE[si % PALETTE.length] }} />
            {s.name}
          </span>
        ))}
      </div>
    </div>
  )
}

export function Donut({ segments = [], size = 150, emptyLabel = '—' }) {
  const total = segments.reduce((sum, s) => sum + (Number(s.value) || 0), 0)
  if (total <= 0) return <div className="chart-empty">{emptyLabel}</div>
  const radius = 52
  const circumference = 2 * Math.PI * radius
  let offset = 0
  return (
    <div className="donut-wrap">
      <svg width={size} height={size} viewBox="0 0 140 140" role="img">
        <circle cx="70" cy="70" r={radius} fill="none" stroke="#e8ede9" strokeWidth="18" />
        {segments.map((segment, index) => {
          const value = Number(segment.value) || 0
          const length = (value / total) * circumference
          const dash = `${length} ${circumference - length}`
          const el = (
            <circle
              key={segment.label || index}
              cx="70"
              cy="70"
              r={radius}
              fill="none"
              stroke={segment.color || PALETTE[index % PALETTE.length]}
              strokeWidth="18"
              strokeDasharray={dash}
              strokeDashoffset={-offset}
              transform="rotate(-90 70 70)"
            />
          )
          offset += length
          return el
        })}
        <text x="70" y="66" textAnchor="middle" className="donut-total">{total}</text>
        <text x="70" y="84" textAnchor="middle" className="donut-sub">total</text>
      </svg>
      <div className="legend column">
        {segments.map((segment, index) => (
          <span key={segment.label || index} className="legend-item">
            <i style={{ background: segment.color || PALETTE[index % PALETTE.length] }} />
            {segment.label}: {segment.value}
          </span>
        ))}
      </div>
    </div>
  )
}

export { PALETTE }
