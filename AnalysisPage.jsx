import React, { useMemo, useState } from 'react'
import {
  AlertTriangle, BarChart3, Gauge, ShieldCheck, TrendingUp, Users
} from 'lucide-react'
import { useApp } from '../context/AppContext.jsx'
import { formatScore } from '../lib/calc.js'
import { listTrainingYears, sectionName, studentName } from '../lib/db.js'
import { buildTestAnalysis } from '../lib/analysis.js'
import { testLabel } from '../lib/reports.js'
import { BarChart } from '../components/charts.jsx'
import {
  Badge, Card, Empty, Field, InlineNote, PageHeader, Select, Stat
} from '../components/ui.jsx'

const TEST_KEYS = ['hold', 'forearm', 'abs', 'navette']

const MISSING_LABEL_KEYS = {
  no_result: 'analysis.missing.no_result',
  pending: 'analysis.missing.pending',
  exempt: 'analysis.missing.exempt',
  excluded: 'analysis.missing.excluded',
  score_missing: 'analysis.missing.score_missing'
}

function missingLabel(reason, t) {
  return t(MISSING_LABEL_KEYS[reason] || 'analysis.missing.unknown')
}

export default function AnalysisPage() {
  const { db, institutionId, lang, t, selectedYearId, setSelectedYearId } = useApp()
  const years = useMemo(
    () => listTrainingYears(db, institutionId, { includeArchived: false }),
    [db, institutionId]
  )
  const sections = useMemo(
    () => (db.sections || []).filter(section => section.institutionId === institutionId),
    [db, institutionId]
  )
  const definitions = useMemo(
    () => (db.tests || []).filter(test => test.institutionId === institutionId),
    [db, institutionId]
  )

  const [yearId, setYearId] = useState(
    selectedYearId || years.find(year => year.status === 'active')?.id || years[0]?.id || ''
  )
  const [sectionId, setSectionId] = useState('')
  const [testKey, setTestKey] = useState('hold')

  const effectiveYearId = years.some(year => year.id === yearId)
    ? yearId
    : (years.find(year => year.status === 'active')?.id || years[0]?.id || '')

  const analysis = useMemo(() => buildTestAnalysis(db, institutionId, {
    testKey,
    trainingYearId: effectiveYearId || null,
    sectionId: sectionId || null
  }), [db, institutionId, testKey, effectiveYearId, sectionId])

  const definition = definitions.find(item => item.key === testKey) || analysis.definition
  const missingCounts = useMemo(() => {
    const counts = new Map()
    for (const row of analysis.rows) {
      if (!row.missingReason) continue
      counts.set(row.missingReason, (counts.get(row.missingReason) || 0) + 1)
    }
    return [...counts.entries()].sort((a, b) => b[1] - a[1])
  }, [analysis.rows])

  const distributionData = analysis.summary.distribution.map(bucket => ({
    label: bucket.key,
    value: bucket.count
  }))
  const sectionData = analysis.sections.map(entry => ({
    label: sectionName(entry.section, lang),
    value: entry.summary.averageScore
  }))

  const isNavette = testKey === 'navette'
  const showsReps = analysis.summary.averageRepsPerSecond !== null
  const directionLabel = analysis.direction === 'lower'
    ? t('analysis.directionLower')
    : t('analysis.directionHigher')
  const unitLabel = analysis.summary.rawUnit || (definition?.unitByGender
    ? `${definition.unitByGender.male} / ${definition.unitByGender.female}`
    : definition?.canonicalUnit || '')

  return (
    <div className="page">
      <PageHeader
        title={t('analysis.title')}
        subtitle={t('analysis.subtitle')}
        actions={<Badge tone="info"><BarChart3 size={14} /> {t('analysis.readOnly')}</Badge>}
      />

      <Card>
        <div className="toolbar">
          <Field label={t('years.label')}>
            <Select value={effectiveYearId} onChange={event => {
              setYearId(event.target.value)
              setSelectedYearId(event.target.value)
            }}>
              {years.map(year => <option key={year.id} value={year.id}>{year.label}</option>)}
            </Select>
          </Field>
          <Field label={t('common.section')}>
            <Select value={sectionId} onChange={event => setSectionId(event.target.value)}>
              <option value="">{t('common.allSections')}</option>
              {sections.map(section => (
                <option key={section.id} value={section.id}>{sectionName(section, lang)}</option>
              ))}
            </Select>
          </Field>
          <Field label={t('tests.selectTest')}>
            <Select value={testKey} onChange={event => setTestKey(event.target.value)}>
              {TEST_KEYS.map(key => (
                <option key={key} value={key}>
                  {definitions.find(item => item.key === key)
                    ? (lang === 'ar'
                      ? definitions.find(item => item.key === key).nameAr
                      : lang === 'fr'
                        ? definitions.find(item => item.key === key).nameFr
                        : definitions.find(item => item.key === key).nameEn)
                    : testLabel(key, lang)}
                </option>
              ))}
            </Select>
          </Field>
        </div>
        <p className="muted small">{t('analysis.unit')}: <strong>{unitLabel || '—'}</strong> · {directionLabel}</p>
      </Card>

      {analysis.cancelled ? (
        <InlineNote tone="warning"><AlertTriangle size={16} /> {t('analysis.cancelled')}</InlineNote>
      ) : null}

      {isNavette && !analysis.protocolDocumented ? (
        <InlineNote tone="warning">
          <AlertTriangle size={16} /> {t('analysis.protocolUndocumented')}
        </InlineNote>
      ) : null}
      {isNavette && analysis.protocolDocumented ? (
        <InlineNote tone="info">
          <ShieldCheck size={16} /> {t('analysis.protocolDocumented')}: {definition?.protocol || definition?.protocolSource}
        </InlineNote>
      ) : null}

      {analysis.rows.length === 0 ? <Empty text={t('analysis.noStudents')} icon={Users} /> : (
        <>
          <div className="stats-grid">
            <Stat label={t('analysis.participants')} value={analysis.summary.participants} icon={Users} />
            <Stat label={t('analysis.withResult')} value={analysis.summary.withResult} icon={TrendingUp} tone="success" />
            <Stat label={t('analysis.missing')} value={analysis.summary.missing} icon={AlertTriangle} tone={analysis.summary.missing ? 'warning' : 'default'} />
            <Stat label={t('analysis.averageScore')} value={formatScore(analysis.summary.averageScore)} icon={Gauge} />
            <Stat label={t('analysis.medianScore')} value={formatScore(analysis.summary.medianScore)} />
            <Stat
              label={t('analysis.minMax')}
              value={`${formatScore(analysis.summary.minScore)} / ${formatScore(analysis.summary.maxScore)}`}
            />
          </div>

          {analysis.summary.mixedUnits ? (
            <InlineNote tone="warning">{t('analysis.mixedUnits')}</InlineNote>
          ) : null}
          {analysis.summary.averageRaw !== null ? (
            <p className="muted small">
              {t('analysis.rawAverage')}: <strong>{formatScore(analysis.summary.averageRaw)}</strong> {analysis.summary.rawUnit || ''}
            </p>
          ) : null}
          {isNavette ? (
            <div className="inline-summary">
              <span>{t('analysis.speedKmh')}: <strong>{formatScore(analysis.summary.averageSpeedKmh)}</strong> km/h</span>
              <span>{t('analysis.speedMs')}: <strong>{formatScore(analysis.summary.averageSpeedMs, 3)}</strong> m/s</span>
            </div>
          ) : null}
          {showsReps ? (
            <div className="inline-summary">
              <span>{t('analysis.repsPerSecond')}: <strong>{formatScore(analysis.summary.averageRepsPerSecond, 3)}</strong></span>
              <span className="muted small">{t('analysis.reps60Note')}</span>
            </div>
          ) : null}
          {analysis.summary.nonQuarterScores > 0 ? (
            <InlineNote tone="info">{t('analysis.nonQuarterNote', { count: analysis.summary.nonQuarterScores })}</InlineNote>
          ) : null}

          <div className="grid-2">
            <Card title={t('analysis.distribution')} subtitle={t('analysis.distributionHint')}>
              <BarChart
                data={distributionData}
                title={t('analysis.chartTitle.distribution', { test: testLabel(testKey, lang) })}
                xLabel={t('analysis.scoreBuckets')}
                yLabel={t('analysis.axis.students')}
                source={t('analysis.source')}
                emptyLabel={t('common.noData')}
                decimals={0}
              />
            </Card>
            <Card title={t('analysis.sectionBreakdown')} subtitle={t('analysis.sectionHint')}>
              {sectionData.length === 0 ? <Empty text={t('common.noData')} /> : (
                <BarChart
                  data={sectionData}
                  title={t('analysis.chartTitle.sections', { test: testLabel(testKey, lang) })}
                  xLabel={t('analysis.axis.section')}
                  yLabel={t('analysis.axis.score')}
                  source={t('analysis.source')}
                  emptyLabel={t('common.noData')}
                  unit="/20"
                />
              )}
            </Card>
          </div>

          <Card title={t('analysis.missingReasons')} subtitle={t('analysis.missingHint')}>
            {missingCounts.length === 0 ? <p className="muted small">{t('analysis.noMissing')}</p> : (
              <div className="table-wrap">
                <table className="data-table compact">
                  <thead><tr><th>{t('analysis.reason')}</th><th>{t('common.count')}</th></tr></thead>
                  <tbody>
                    {missingCounts.map(([reason, count]) => (
                      <tr key={reason}>
                        <td>{missingLabel(reason, t)}</td>
                        <td><strong>{count}</strong></td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
            )}
          </Card>

          <Card title={t('analysis.sectionBreakdown')} subtitle={t('analysis.sectionHint')}>
            <div className="table-wrap">
              <table className="data-table compact">
                <thead>
                  <tr>
                    <th>{t('common.section')}</th>
                    <th>{t('analysis.participants')}</th>
                    <th>{t('analysis.withResult')}</th>
                    <th>{t('analysis.missing')}</th>
                    <th>{t('analysis.averageScore')}</th>
                    <th>{t('analysis.medianScore')}</th>
                    <th>{t('analysis.minMax')}</th>
                  </tr>
                </thead>
                <tbody>
                  {analysis.sections.map(entry => (
                    <tr key={entry.section.id}>
                      <td>{sectionName(entry.section, lang)}</td>
                      <td>{entry.summary.participants}</td>
                      <td>{entry.summary.withResult}</td>
                      <td>{entry.summary.missing}</td>
                      <td><strong>{formatScore(entry.summary.averageScore)}</strong></td>
                      <td>{formatScore(entry.summary.medianScore)}</td>
                      <td>{formatScore(entry.summary.minScore)} / {formatScore(entry.summary.maxScore)}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          </Card>

          <Card title={t('analysis.studentsDetail')} subtitle={t('analysis.detailHint')}>
            <div className="table-wrap">
              <table className="data-table compact">
                <thead>
                  <tr>
                    <th>{t('common.code')}</th>
                    <th>{t('common.name')}</th>
                    <th>{t('common.section')}</th>
                    <th>{t('common.date')}</th>
                    <th>{t('students.rawResult')}</th>
                    <th>{t('tests.unit')}</th>
                    <th>{t('students.assignedScore')}</th>
                    <th>{t('results.mark')}</th>
                    {isNavette ? <th>{t('analysis.speedKmh')}</th> : null}
                    {isNavette ? <th>{t('analysis.speedMs')}</th> : null}
                    {showsReps ? <th>{t('analysis.repsPerSecond')}</th> : null}
                    <th>{t('common.status')}</th>
                  </tr>
                </thead>
                <tbody>
                  {analysis.rows.map(row => (
                    <tr key={row.student.id}>
                      <td><code>{row.student.code}</code></td>
                      <td>{studentName(row.student, lang)}</td>
                      <td>{sectionName(sections.find(section => section.id === row.student.sectionId), lang)}</td>
                      <td>{row.result?.date || '—'}</td>
                      <td>{row.metrics?.raw ?? '—'}</td>
                      <td>{row.metrics?.unit || '—'}</td>
                      <td>{formatScore(row.metrics?.score)}</td>
                      <td>{row.metrics?.score === null || row.metrics?.score === undefined ? '—' : `${formatScore(row.metrics.score)}/20`}</td>
                      {isNavette ? <td>{formatScore(row.metrics?.conversion?.speedKmh)}</td> : null}
                      {isNavette ? <td>{formatScore(row.metrics?.conversion?.speedMs, 3)}</td> : null}
                      {showsReps ? <td>{formatScore(row.metrics?.conversion?.repetitionsPerSecond, 3)}</td> : null}
                      <td>
                        {row.missingReason
                          ? <Badge tone={row.missingReason === 'no_result' ? 'neutral' : 'warning'}>{missingLabel(row.missingReason, t)}</Badge>
                          : <Badge tone="success">{t('analysis.scored')}</Badge>}
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          </Card>
        </>
      )}
    </div>
  )
}
